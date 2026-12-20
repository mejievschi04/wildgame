class_name FarForest
extends Node3D
## Forests to the horizon. The fellable trees are streamed only ~150 m around the player (Vegetation), which
## left distant hills bare. Every tree model is photographed once at start-up into an impostor (two crossed cards,
## 4 triangles) and those are placed over the whole map by the same regional density and forest mask, in 256 m
## MultiMesh chunks without shadows. Each card hides itself closer than BEGIN (vertex shader), where the real trees
## stand. Positions are computed on a worker thread.

const CHUNK := 640.0  # big chunks: each (chunk, tree model) is one draw call
const STEP := 6.0
const BANDS := 16
const BEGIN := 95.0  # = Vegetation.LOAD_RADIUS × CHUNK: real trees are always loaded at least this far
## Where the impostors stop, by video quality. Past this the aerial fog has already taken the crowns,
## so drawing them further only fills the screen. The fade margin dissolves the last band into that fog.
const END_FADE := 140.0
const IMPOSTOR_PX := 512
const CACHE_DIR := "res://assets/textures/impostors"
const PLACEMENT_CACHE := "user://world_layout_far_forest.bin"
const VERSION := 14  # wider village clearings
const SPAWN_CLEAR := 18.0
const SPECIES := [&"spruce", &"pine", &"alder", &"jungle", &"palm"]
## region -> [species, trees per m²] (as Vegetation._chunk)
const REGION_TREES := {
	&"tavren": [&"spruce", 0.011], &"meyra": [&"alder", 0.0052], &"kharum": [&"spruce", 0.0042],
	&"varkai": [&"pine", 0.0060], &"ossara": [&"pine", 0.0011], &"tundra": [&"pine", 0.00065], &"aruun": [&"alder", 0.0012],
	&"sakhal": [&"spruce", 0.004], &"ilmar": [&"pine", 0.0006], &"steppe": [&"alder", 0.0007],
	&"canyon": [&"pine", 0.0012], &"swamp": [&"alder", 0.006],
}

var world: ForestWorld
var instances := 0
var _meshes: Dictionary = {}  # species -> Array[Mesh] (far materials)
var _task := -1
var _io_task := -1
var _cache_read := true
var _placement_mask: Image
var _buffers := {}
var _upload_keys: Array = []
var _bands: Array = []  # per-band placement results
var _fingerprint := 0
var _abort := false  # set when the world goes away mid-computation (tests boot and free worlds quickly)


var _t0 := 0


func build(w: ForestWorld, mask: Image) -> void:
	world = w
	_t0 = Time.get_ticks_msec()
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return  # nothing to see (and no renderer to capture impostors with)
	# placement: from the cache when the terrain is unchanged, else computed on all cores (and cached)
	_fingerprint = _terrain_fingerprint()
	_placement_mask = mask
	grove_at(0.0, 0.0)
	_io_task = WorkerThreadPool.add_task(_load_placement)
	if not Settings.changed.is_connected(_on_settings):
		Settings.changed.connect(_on_settings)
	for sp: StringName in SPECIES:
		var list: Array[Mesh] = []
		for path: String in AssetLib.TREES[sp]:
			list.append(await _impostor(path))
		_meshes[sp] = list
	print_verbose("FarForest impostors ready in %d ms" % (Time.get_ticks_msec() - _t0))


## Photographs a tree model once (unlit, transparent background) and returns two crossed cards wearing it.
func _impostor(path: String) -> Mesh:
	var tree := AssetLib.instance(path)
	var box := AssetLib.aabb(tree)
	var h := box.end.y
	var r := maxf(maxf(absf(box.position.x), box.end.x), maxf(absf(box.position.z), box.end.z))
	# Photographed once, then kept with the project (instant on every later start, and in exported builds).
	var cache := "%s/T_Impostor_%s_%d.res" % [CACHE_DIR, path.get_file().get_basename(), IMPOSTOR_PX]
	var tex: Texture2D = load(cache) if ResourceLoader.exists(cache) else null
	if tex:
		tree.free()
		return _cards(tex, h, r)
	var vp := SubViewport.new()
	vp.size = Vector2i(IMPOSTOR_PX, int(IMPOSTOR_PX * h / (2.0 * r)))
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = h
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.position = Vector3(0, h * 0.5, r * 4.0)
	vp.add_child(cam)
	vp.add_child(tree)
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img and not img.is_empty():
		img.fix_alpha_edges()  # the clear background is black: without this every mip darkens the crown's outline
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
		if OS.has_feature("editor"):
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
			ResourceSaver.save(tex, cache, ResourceSaver.FLAG_COMPRESS)
	return _cards(tex, h, r)


## Two crossed cards wearing an impostor texture.
func _cards(tex: Texture2D, h: float, r: float) -> Mesh:
	h *= AssetLib.TREE_MODEL_SCALE
	r *= AssetLib.TREE_MODEL_SCALE
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis: Vector3 in [Vector3(1, 0, 0), Vector3(0, 0, 1)]:
		var n := axis.cross(Vector3.UP)
		var quad := [[-r, 0.0, 0.0, 1.0], [r, 0.0, 1.0, 1.0], [r, h, 1.0, 0.0], [-r, h, 0.0, 0.0]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			var q: Array = quad[k]
			st.set_normal(n)
			st.set_uv(Vector2(q[2], q[3]))
			st.add_vertex(axis * float(q[0]) + Vector3(0, q[1], 0))
	var mesh := st.commit()
	var m := ShaderMaterial.new()
	m.shader = preload("res://world/shaders/impostor.gdshader")
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("far_begin", BEGIN)
	m.set_shader_parameter("height", h)
	mesh.surface_set_material(0, m)
	return mesh


## One band of rows (BANDS bands share the map), run in parallel on the worker pool; each band has its own RNG.
func _compute_band(band: int, mask: Image) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = ForestWorld.SEED + 4242 + band
	var chunks := {}  # Vector2i -> {"sp:i": Array[Transform3D]}
	var lim_x := ForestWorld.PLAYABLE_X - 10.0
	var lim_z := ForestWorld.PLAYABLE_Z - 10.0
	var rows := int(ceil(2.0 * lim_z / STEP))
	var r0 := rows * band / BANDS
	var r1 := rows * (band + 1) / BANDS
	for r in range(r0, r1):
		if _abort:
			return
		var z := -lim_z + r * STEP
		var x := -lim_x
		while x < lim_x:
			var px := x + rng.randf() * STEP
			var pz := z + rng.randf() * STEP
			x += STEP
			var row: Array = REGION_TREES.get(world.region_at(px, pz), [&"pine", 0.0012])
			var forest := _mask(mask, px, pz)
			var biome_a := ForestWorld._biome(ForestWorld._biome_a, px, pz)
			var biome_b := ForestWorld._biome(ForestWorld._biome_b, px, pz)
			var g := grove_from_biomes(px, pz, biome_a, biome_b)
			# groves close into a canopy (crowns overlap), with a few lone trees in the meadows between them
			var jg := biome_a.g
			var tn := biome_b.r
			var dens := lerpf(float(row[1]), 0.009, jg) * (1.0 - 0.85 * tn)
			var p := dens * STEP * STEP * (0.3 + maxf(forest, jg)) * (0.12 + 7.0 * g * g)
			var hm := world.height_at(px, pz)
			p = maxf(p, 0.0045 * STEP * STEP * 2.2 * ForestWorld.montane_at(px, pz, hm))   # forest up the mountain flanks
			p = maxf(p, woodland_cover(px, pz, hm) * STEP * STEP / 59.0)
			if rng.randf() > p:
				continue
			if Vector2(px, pz).distance_to(ForestWorld.SPAWN) < SPAWN_CLEAR or world.water_distance(px, pz) < 10.0 \
					or world.in_cave_cut(px, pz, 6.0) or world.in_settlement(px, pz):
				continue
			var h := hm
			if h < 1.5 or h > ForestWorld.treeline(px, pz) or world.normal_at(px, pz).y < (0.58 if h > 35.0 else 0.72):
				continue
			var sp: StringName = row[0]
			var climate := 1.0
			if rng.randf() < jg:
				sp = &"palm" if rng.randf() < 0.4 else &"jungle"
			elif tn > 0.0:
				sp = &"spruce"
				climate = lerpf(1.0, 0.55, tn)
			elif jg < 0.05 and sp in [&"alder", &"pine"] and hm > 7.0 and g > 0.4:
				if sin(px * 0.061 + pz * 0.084) + g > 0.65:
					sp = &"spruce"
			var basis := Basis(Vector3.UP, rng.randf() * TAU)
			if tn > 0.45:
				basis = basis.rotated(basis.x, rng.randf_range(0.16, 0.4))
			var i := rng.randi() % (AssetLib.TREES[sp] as Array).size()
			var s := rng.randf_range(0.72, 1.62) * Vegetation.TREE_SCALE * climate
			var xf := Transform3D(basis.scaled(Vector3.ONE * s), Vector3(px, h - 0.3, pz))
			var key := Vector2i(floori(px / CHUNK), floori(pz / CHUNK))
			if not chunks.has(key):
				chunks[key] = {}
			var k := "%s:%d" % [sp, i]
			if not chunks[key].has(k):
				chunks[key][k] = []
			chunks[key][k].append(xf)
	_bands[band] = chunks


## A cheap hash of everything the placement depends on (terrain, regions, groves, tree variant counts):
## the cached placement is only used while it still matches.
func _terrain_fingerprint() -> int:
	var parts: Array = [VERSION, ForestWorld.bake_hash, STEP, ForestWorld.SEED, Vegetation.TREE_SCALE, SPAWN_CLEAR, str(REGION_TREES)]
	for species: StringName in SPECIES:
		parts.append(AssetLib.TREES[species].size())
	for i in 64:
		var x := -1900.0 + (i % 8) * 540.0
		var z := -1900.0 + (i / 8) * 540.0
		parts.append(snappedf(world.height_at(x, z), 0.01))
		parts.append(snappedf(world.water_distance(x, z), 0.1))
		parts.append(snappedf(grove_at(x, z), 0.001))
	return hash(parts)


func _load_placement() -> void:
	if not FileAccess.file_exists(PLACEMENT_CACHE):
		return
	var f := FileAccess.open(PLACEMENT_CACHE, FileAccess.READ)
	if f:
		var data: Variant = bytes_to_var(f.get_buffer(f.get_length()))
		if data is Dictionary and data.get("fingerprint") == _fingerprint and data.get("chunks") is Dictionary:
			_buffers = data.chunks


func _pack_placement() -> void:
	var chunks := {}
	for band: Dictionary in _bands:
		for key: Vector2i in band:
			if _abort:
				return
			var center := _chunk_center(key)
			if not chunks.has(key):
				chunks[key] = {}
			for k: String in band[key]:
				var xfs: Array = band[key][k]
				var flat := PackedFloat32Array()
				flat.resize(xfs.size() * 12)
				for i in xfs.size():
					var xf: Transform3D = xfs[i]
					# MultiMesh expects three rows with translation in the fourth column.
					for row in 3:
						var offset := i * 12 + row * 4
						flat[offset] = xf.basis.x[row]
						flat[offset + 1] = xf.basis.y[row]
						flat[offset + 2] = xf.basis.z[row]
						flat[offset + 3] = xf.origin[row] - center[row]
				if chunks[key].has(k):
					chunks[key][k].append_array(flat)
				else:
					chunks[key][k] = flat
	_bands.clear()
	var f := FileAccess.open(PLACEMENT_CACHE, FileAccess.WRITE)
	if f:
		f.store_buffer(var_to_bytes({"fingerprint": _fingerprint, "chunks": chunks}))
	_buffers = chunks


static func _chunk_center(key: Vector2i) -> Vector3:
	return Vector3((key.x + 0.5) * CHUNK, 0.0, (key.y + 0.5) * CHUNK)


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"far_forest", int(Time.get_ticks_usec() - t0))


func _process_work(_delta: float) -> void:
	if _io_task >= 0:
		if not WorkerThreadPool.is_task_completed(_io_task):
			return
		WorkerThreadPool.wait_for_task_completion(_io_task)
		_io_task = -1
		if _cache_read and _buffers.is_empty():
			_bands.resize(BANDS)
			# Leave workers free for the nearby terrain, its materials and the frame loop.
			_task = WorkerThreadPool.add_group_task(_compute_band.bind(_placement_mask), BANDS, 3, false, "FarForest")
		_cache_read = false
		_upload_keys = _buffers.keys()
		var cam := get_viewport().get_camera_3d()
		var focus := cam.global_position if cam else world.spawn_position()
		_upload_keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return _chunk_center(a).distance_squared_to(focus) > _chunk_center(b).distance_squared_to(focus))
	if _task >= 0:
		if WorkerThreadPool.is_group_task_completed(_task):
			WorkerThreadPool.wait_for_group_task_completion(_task)
			_task = -1
			_io_task = WorkerThreadPool.add_task(_pack_placement)
		return
	if _meshes.size() < SPECIES.size():
		return
	if not _upload_keys.is_empty():
		var key: Vector2i = _upload_keys.pop_back()
		_upload_chunk(key, _buffers[key])
		_buffers.erase(key)
	if _upload_keys.is_empty():
		set_process(false)


static var _groves: FastNoiseLite


## The grove field over the whole map as an image (for the terrain shader: forest floor under groves, and the
## canopy's shade on the ground beyond the impostors).
static func grove_image(size := 256) -> Image:
	var img := Image.create_empty(size, size, false, Image.FORMAT_L8)
	for iz in size:
		for ix in size:
			var x := (ix + 0.5) / size * ForestWorld.SIZE - ForestWorld.HALF
			var z := (iz + 0.5) / size * ForestWorld.SIZE - ForestWorld.HALF
			var g := grove_at(x, z)
			var woods := woodland_cover(x, z, ForestWorld.bake_height(x, z))
			g = maxf(g, woods * 0.94)
			img.set_pixel(ix, iz, Color(g, g, g))
	return img


## 0 open meadow … 1 inside a grove. Real forests grow in stands with clearings between them; FarForest and the
## near, fellable grove trees (Vegetation) share this field so the two meet seamlessly.
static func woodland_cover(x: float, z: float, h: float) -> float:
	# Sheltered valley floors and wooded spurs, with winding corridors of grass.
	if h < 0.55 or h > 160.0:
		return 0.0
	var local := Vector2(x, z) - ForestWorld.SPAWN
	if local.length_squared() < 125.0 * 125.0:
		var opening := smoothstep(10.0, 18.0, local.length())
		var trail := absf(local.y - sin(local.x * 0.09) * 2.5)
		var edge := lerpf(0.84, 0.18, smoothstep(20.0, 50.0, local.length()))
		return edge * opening * (smoothstep(3.0, 10.0, trail) if local.x > 0.0 else 1.0)
	var band := _groves.get_noise_2d(x * 1.65 + 537.0, z * 2.8 - 121.0)
	var stand := smoothstep(-0.1, 0.22, band + 0.13 * (1.0 - smoothstep(2.0, 16.0, h)))
	if stand <= 0.0:
		return 0.0
	var open := maxf(ForestWorld.steppe_at(x, z), maxf(ForestWorld.sand_at(x, z), ForestWorld.redrock_at(x, z)))
	open = maxf(open, ForestWorld.tundra_at(x, z))
	return stand * 0.62 * (1.0 - smoothstep(0.15, 0.78, open)) * (1.0 - smoothstep(90.0, 160.0, h))


static func grove_at(x: float, z: float) -> float:
	return grove_from_biomes(x, z, ForestWorld._biome(ForestWorld._biome_a, x, z),
			ForestWorld._biome(ForestWorld._biome_b, x, z))


## Share the two bilinear samples with callers placing plants at the same point.
static func grove_from_biomes(x: float, z: float, climate: Color, cover: Color) -> float:
	if _groves == null:
		_groves = FastNoiseLite.new()
		_groves.seed = ForestWorld.SEED + 77
		_groves.frequency = 0.006
		_groves.fractal_octaves = 3
	# none in the start valley (no trees grow within SPAWN_CLEAR of the spawn)
	var open_valley := smoothstep(135.0, 180.0, Vector2(x, z).distance_to(ForestWorld.SPAWN))
	var g := smoothstep(-0.05, 0.35, _groves.get_noise_2d(x, z))
	# the concept paints where the woods are: groves follow it, the noise breaks them into stands and clearings
	var pf := cover.a
	g = maxf(g * (0.3 + 0.7 * pf), pf * 0.8)
	g = maxf(g, climate.g * 0.9)  # jungle
	g *= 1.0 - 0.97 * smoothstep(0.0, 0.6, climate.b)  # steppe
	g *= 1.0 - 0.92 * climate.a  # bare red rock
	g *= 1.0 - cover.g  # sand
	g *= 1.0 - 0.85 * cover.r  # tundra
	g = maxf(g, climate.r * 0.75)  # taiga
	return g * open_valley


func _mask(mask: Image, x: float, z: float) -> float:
	if mask == null:
		return 0.5
	var u := clampi(int((x / ForestWorld.SIZE + 0.5) * mask.get_width()), 0, mask.get_width() - 1)
	var v := clampi(int((z / ForestWorld.SIZE + 0.5) * mask.get_height()), 0, mask.get_height() - 1)
	return mask.get_pixel(u, v).r


func _draw_end() -> float:
	return float(Settings.quality().far_end)


func _on_settings(section: String, key: String) -> void:
	if section != "video" or key not in ["quality", "view_dist"]:
		return
	var end := _draw_end()
	for child in get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi:
			mmi.visibility_range_end = end


func _upload_chunk(key: Vector2i, buffers: Dictionary) -> void:
	var end := _draw_end()
	var center := _chunk_center(key)
	for k: String in buffers:
		var parts := k.split(":")
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[StringName(parts[0])][int(parts[1])]
		var flat: PackedFloat32Array = buffers[k]
		mm.instance_count = flat.size() / 12
		mm.buffer = flat
		instances += mm.instance_count
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = center
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = end
		mmi.visibility_range_end_margin = END_FADE
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)


func _exit_tree() -> void:
	_abort = true
	if _task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
	if _io_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_io_task)
		_io_task = -1
