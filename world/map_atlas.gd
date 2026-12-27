class_name MapAtlas
extends RefCounted
## What the illustrated map (ui/map_relief.gdshader) draws, read once from the ground of this session:
##   height  the live height grid (`ForestWorld._bake`: the bake, its river heads, what was dug before it was read)
##   water   distance to running water: R to a river's centre line, G to a creek's
##   forest  the world's canopy mask, as the terrain and the far forest use it
## The climate comes from the same biome maps the terrain shader reads. Nothing here renders the 3D world.
## `request()` starts the work on a worker thread; `ready()` turns true when the textures can be used.

const RES := 2048
const RIVER_REACH := 96.0  # metres from the centre line at which R falls to 0
const CREEK_REACH := 48.0

var height: ImageTexture
var water: ImageTexture
var forest: ImageTexture
var ink: ImageTexture  # tiling noise for the brush and the engraving

var _images: Dictionary = {}
var _task := -1


func request(world: ForestWorld) -> void:
	if _task >= 0 or height != null:
		return
	# the fight arena is a ForestWorld without the valley: no bake, no canopy, and no map to open
	if world.forest_mask == null or ForestWorld._bake.size() != ForestWorld.BAKE_N * ForestWorld.BAKE_N or world is ArenaWorld:
		return
	var bake := ForestWorld._bake
	var lines: Array[PackedVector3Array] = []
	lines.append_array(world.creeks)
	for head: RefCounted in ForestWorld._heads.values():
		lines.append(head.path(true))
		lines.append(head.path(false))
	var canopy := world.forest_mask.duplicate() as Image
	_task = WorkerThreadPool.add_task(func() -> void: _images = build(bake, lines, canopy), true)


func ready() -> bool:
	if height != null:
		return true
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return false
	finish()
	return height != null


## Hands the textures and the world's measures to a material using map_relief.gdshader.
func dress(m: ShaderMaterial) -> void:
	for id: String in ["height", "water", "forest", "ink"]:
		m.set_shader_parameter(id + "_tex", get(id))
	m.set_shader_parameter("biome_a", load(ForestWorld.BIOME_A))
	m.set_shader_parameter("biome_b", load(ForestWorld.BIOME_B))
	m.set_shader_parameter("extent", Vector2(MapData.extent_x(), MapData.extent_z()))
	m.set_shader_parameter("world_size", ForestWorld.SIZE)
	m.set_shader_parameter("bake_n", float(ForestWorld.BAKE_N))


## Waits for the worker and uploads the textures.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	height = ImageTexture.create_from_image(_images.height)
	water = ImageTexture.create_from_image(_images.water)
	forest = ImageTexture.create_from_image(_images.forest)
	ink = ImageTexture.create_from_image(_images.ink)
	_images = {}


## The worker must not outlive the world it reads.
func drop() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_images = {}


## Thread-safe: only its arguments and the static river table are read.
static func build(bake: PackedFloat32Array, creek_lines: Array[PackedVector3Array], canopy: Image) -> Dictionary:
	var n := ForestWorld.BAKE_N
	var h := Image.create_from_data(n, n, false, Image.FORMAT_RF, bake.to_byte_array())
	h.resize(RES, RES, Image.INTERPOLATE_BILINEAR)
	h.generate_mipmaps()
	var noise := FastNoiseLite.new()
	noise.seed = ForestWorld.SEED + 406
	noise.frequency = 0.03
	noise.fractal_octaves = 4
	var grain := noise.get_seamless_image(512, 512)
	grain.generate_mipmaps()
	return {"height": h, "water": _water_image(creek_lines), "forest": canopy, "ink": grain}


## One byte per channel over the playable square (MapData uv), 255 on the centre line.
static func _water_image(creek_lines: Array[PackedVector3Array]) -> Image:
	var px := PackedByteArray()
	px.resize(RES * RES * 2)
	var step := 2.0 * MapData.extent_x() / RES
	var ex := MapData.extent_x()
	var ez := MapData.extent_z()
	var reach := ceili(RIVER_REACH / step)
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		var points: Array = river.points
		var z0 := float(points[0][0])
		var z1 := float(points[-1][0])
		for y in RES:
			var z := -ez + (y + 0.5) * step
			if z < z0 - RIVER_REACH or z > z1 + RIVER_REACH:
				continue
			var at := clampf(z, z0, z1)
			var cx := ForestWorld.Layout.river_x(river, at)
			var slope := (ForestWorld.Layout.river_x(river, at + 2.0) - ForestWorld.Layout.river_x(river, at - 2.0)) * 0.25
			var lean := sqrt(1.0 + slope * slope)
			var mid := int((cx + ex) / step)
			for x in range(maxi(mid - reach * 2, 0), mini(mid + reach * 2, RES - 1) + 1):
				var d := Vector2((-ex + (x + 0.5) * step - cx) / lean, z - at).length()
				var v := int(255.0 * (1.0 - d / RIVER_REACH))
				var i := (y * RES + x) * 2
				if v > px[i]:
					px[i] = v
	for pts: PackedVector3Array in creek_lines:
		for k in pts.size() - 1:
			var a := Vector2(pts[k].x, pts[k].z)
			var b := Vector2(pts[k + 1].x, pts[k + 1].z)
			var lo := (a.min(b) - Vector2.ONE * CREEK_REACH + Vector2(ex, ez)) / step
			var hi := (a.max(b) + Vector2.ONE * CREEK_REACH + Vector2(ex, ez)) / step
			for y in range(maxi(int(lo.y), 0), mini(int(hi.y), RES - 1) + 1):
				for x in range(maxi(int(lo.x), 0), mini(int(hi.x), RES - 1) + 1):
					var p := Vector2(-ex + (x + 0.5) * step, -ez + (y + 0.5) * step)
					var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					var v := int(255.0 * (1.0 - d / CREEK_REACH))
					var i := (y * RES + x) * 2 + 1
					if v > px[i]:
						px[i] = v
	return Image.create_from_data(RES, RES, false, Image.FORMAT_RG8, px)
