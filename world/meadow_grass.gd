class_name MeadowGrass
extends Node3D
## Meadow grass around the camera: one MultiMesh of 3-card clusters textured with painted clumps (lush, tall with
## seed heads, dry, flowering — tools/blender/gen_grass_atlas.py), whose instances wrap around the camera in the
## vertex shader (grass_cards.gdshader). 6 triangles per clump; nothing is rebuilt while walking — only the list
## of bare spots (fires, buildings) is refreshed every second.

const SPACING := {0: 0.62, 1: 0.52, 2: 0.44, 3: 0.4}   # clump grid spacing by Settings veg_q (low .. ultra)
const RADIUS := {0: 15.0, 1: 20.0, 2: 26.0, 3: 32.0}
const BARE_SLOTS := 32
const MOVER_SLOTS := 8
const NEAR_N := 48   # bake samples a side: the ground as it is now, where it was dug or levelled
## Grass masks sample every 4th bake sample (~8 m); they are filtered linearly in the shader.
const MASK_STRIDE := 4
const MASK_N := (ForestWorld.BAKE_N - 1) / MASK_STRIDE + 1
const MASK_CELL := ForestWorld.BAKE_CELL * MASK_STRIDE

var world: ForestWorld
var _grass: MultiMeshInstance3D
var _floor: MultiMeshInstance3D
var _material: ShaderMaterial
var _floor_material: ShaderMaterial
var _bare_t := 0.0
var _near_at := Vector2i(-100000, -100000)
var _near_tex: ImageTexture
var _quality := -1
var _walkers: Array[Node3D] = []
var _movers := PackedVector4Array()
var _mover_sent := PackedVector4Array()


func build(w: ForestWorld, heights: PackedFloat32Array, forest_mask: Image, macro_tex: Texture2D) -> void:
	world = w
	var row := ForestWorld.BAKE_N
	var img := Image.create_from_data(row, row, false, Image.FORMAT_RF, heights.to_byte_array())
	_material = ShaderMaterial.new()
	_material.shader = preload("res://world/shaders/grass_cards.gdshader")
	_material.set_shader_parameter("atlas", preload("res://assets/textures/vegetation/T_GrassCards_D.png"))
	_material.set_shader_parameter("atlas_jungle", preload("res://assets/textures/vegetation/T_JungleCards_D.png"))
	_material.set_shader_parameter("height_tex", ImageTexture.create_from_image(img))
	var masks := _masks(heights, forest_mask, _ground_cover(w))
	_material.set_shader_parameter("grass_mask", ImageTexture.create_from_image(masks[0]))
	_material.set_shader_parameter("macro_noise", macro_tex)
	_material.set_shader_parameter("half_size", ForestWorld.HALF)
	_material.set_shader_parameter("cell", ForestWorld.BAKE_CELL)
	_material.set_shader_parameter("grid", ForestWorld.BAKE_N - 1)
	_material.set_shader_parameter("map_size", ForestWorld.SIZE)
	_material.set_shader_parameter("water_level", ForestWorld.WATER_LEVEL)
	if ResourceLoader.exists(ForestWorld.TERRAIN_MASKS):
		_material.set_shader_parameter("terrain_masks", load(ForestWorld.TERRAIN_MASKS))
	# Forest floor: same field, its own atlas, where the trees stand (forest mask or a grove).
	_floor_material = _material.duplicate() as ShaderMaterial
	_floor_material.set_shader_parameter("atlas", preload("res://assets/textures/vegetation/T_ForestCards_D.png"))
	_floor_material.set_shader_parameter("grass_mask", ImageTexture.create_from_image(masks[1]))
	_floor_material.set_shader_parameter("forest_floor", true)
	_floor_material.set_shader_parameter("atlas_jungle", preload("res://assets/textures/vegetation/T_JungleCards_D.png"))
	_rebuild()
	Settings.changed.connect(func(_s: String, _k: String) -> void: _rebuild())


## Raise when _grass_mask changes. Everything it reads is in the cache's key.
const CACHE_VERSION := 1


## The meadow's and the forest floor's masks. A million texels each took 12 s of every load, always to the same
## result, so they are kept on disk until the ground, the climate or the woods change.
static func _masks(heights: PackedFloat32Array, forest: Image, dry: PackedFloat32Array) -> Array[Image]:
	var groves := PackedFloat32Array()
	for i in 1024:
		var at := Vector2.from_angle(i * 2.4) * ForestWorld.HALF * sqrt(i / 1024.0)
		groves.append(FarForest.grove_at(at.x, at.y))
	var inputs: Array = [CACHE_VERSION, MASK_STRIDE, ForestWorld.WATER_LEVEL, hash(heights), hash(dry), hash(groves),
			hash(forest.get_data()) if forest else 0, hash(ForestWorld._biome_a.get_data()), hash(ForestWorld._biome_b.get_data())]
	var key := hash(inputs)
	var path := "user://realm_grass.bin"
	var size := MASK_N * MASK_N
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null and f.get_length() == 8 + size * 2 and f.get_64() == key:
		return [Image.create_from_data(MASK_N, MASK_N, false, Image.FORMAT_L8, f.get_buffer(size)),
				Image.create_from_data(MASK_N, MASK_N, false, Image.FORMAT_L8, f.get_buffer(size))]
	f = null
	var out: Array[Image] = [_grass_mask(heights, forest, 1.15, false, dry), _grass_mask(heights, forest, 1.0, true, dry)]
	f = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_64(key)
		f.store_buffer(out[0].get_data())
		f.store_buffer(out[1].get_data())
	return out


## Per terrain vertex: 0 in a creek bed, rising to 1 on its banks (creeks run above the river's 0 m level, so the
## height test below does not see them).
static func _ground_cover(w: ForestWorld) -> PackedFloat32Array:
	var row := MASK_N
	var cell := MASK_CELL
	var dry := PackedFloat32Array()
	dry.resize(row * row)
	dry.fill(1.0)
	if w == null:
		return dry
	for pts: PackedVector3Array in w.creeks:
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var lo := ((a.min(b) - Vector2.ONE * 8.0) + Vector2.ONE * ForestWorld.HALF) / cell
			var hi := ((a.max(b) + Vector2.ONE * 8.0) + Vector2.ONE * ForestWorld.HALF) / cell
			for iz in range(maxi(floori(lo.y), 0), mini(ceili(hi.y), row - 1) + 1):
				for ix in range(maxi(floori(lo.x), 0), mini(ceili(hi.x), row - 1) + 1):
					var p := Vector2(-ForestWorld.HALF + ix * cell, -ForestWorld.HALF + iz * cell)
					var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					dry[iz * row + ix] = minf(dry[iz * row + ix], smoothstep(3.0, 8.0, d))
	var towns := Camps.settlements()
	for id: String in towns:
		var center := Camps.site(towns[id]) + Camps.Layout.clearing_offset(id)
		var radius := Camps.Layout.clearing_radius(id)
		var lo := (center + Vector2.ONE * (ForestWorld.HALF - radius)) / cell
		var hi := (center + Vector2.ONE * (ForestWorld.HALF + radius)) / cell
		for iz in range(maxi(floori(lo.y), 0), mini(ceili(hi.y), row - 1) + 1):
			for ix in range(maxi(floori(lo.x), 0), mini(ceili(hi.x), row - 1) + 1):
				var p := Vector2(ix, iz) * cell - Vector2.ONE * ForestWorld.HALF
				var cover := lerpf(0.04, 1.0, smoothstep(radius - 8.0, radius, center.distance_to(p)))
				dry[iz * row + ix] = minf(dry[iz * row + ix], cover)
	return dry


## Per mask texel (every MASK_STRIDE-th bake sample, ~4 m): 1 on dry, gentle ground, 0 in water and on steep rock,
## thinned by the forest mask.
static func _grass_mask(heights: PackedFloat32Array, forest: Image, thin: float, under_trees := false,
		dry := PackedFloat32Array()) -> Image:
	var row := MASK_N
	var img := Image.create_empty(row, row, false, Image.FORMAT_L8)
	var cell := MASK_CELL
	var bn := ForestWorld.BAKE_N
	for iz in row:
		for ix in row:
			var b := iz * MASK_STRIDE * bn + ix * MASK_STRIDE
			var h := heights[b]
			var hx := heights[b + MASK_STRIDE] if ix < row - 1 else h
			var hz := heights[b + MASK_STRIDE * bn] if iz < row - 1 else h
			var slope := Vector2(hx - h, hz - h).length() / cell
			var f := 0.0
			if forest:
				var fx := clampi(int(float(ix) / row * forest.get_width()), 0, forest.get_width() - 1)
				var fz := clampi(int(float(iz) / row * forest.get_height()), 0, forest.get_height() - 1)
				f = forest.get_pixel(fx, fz).r
			var gx := -ForestWorld.HALF + ix * cell
			var gz := -ForestWorld.HALF + iz * cell
			var trees := maxf(smoothstep(0.2, 0.65, f), smoothstep(0.35, 0.8, FarForest.grove_at(gx, gz)))
			var cover := trees if under_trees else clampf(1.0 - maxf(f * thin, trees * 0.9), 0.0, 1.0)
			var v := cover * clampf((h - ForestWorld.WATER_LEVEL - 0.05) * 3.0, 0.0, 1.0) \
				* (1.0 - smoothstep(0.55, 0.8, slope))
			if not dry.is_empty():
				v *= dry[iz * row + ix]
			img.set_pixel(ix, iz, Color(v, v, v))
	return img


func _rebuild() -> void:
	var q := clampi(int(Settings.quality().grass_level), 0, 3)
	if q == _quality:
		return
	_quality = q
	for n in [_grass, _floor]:
		if is_instance_valid(n):
			n.queue_free()
	var radius: float = RADIUS[q]
	RenderingServer.global_shader_parameter_set(&"grass_radius", radius)
	_material.set_shader_parameter("radius", radius)
	_floor_material.set_shader_parameter("radius", radius)
	_material.set_shader_parameter("spacing", float(SPACING[q]))
	_floor_material.set_shader_parameter("spacing", float(SPACING[q]) * 1.25)
	_grass = _field(_cluster_mesh(), float(SPACING[q]), radius, _material)
	_floor = _field(_cluster_mesh(), float(SPACING[q]) * 1.25, radius, _floor_material)


func _field(mesh: Mesh, spacing: float, radius: float, material: ShaderMaterial) -> MultiMeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = ForestWorld.SEED + 409 + int(spacing * 1000.0)
	var n := int(ceil(radius * 2.0 / spacing))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = n * n
	for iz in n:
		for ix in n:
			var p := Vector3(-radius + (ix + rng.randf()) * spacing, 0.0, -radius + (iz + rng.randf()) * spacing)
			mm.set_instance_transform(iz * n + ix, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Positions are made in the shader around the camera: never frustum-cull the field as a whole.
	mmi.custom_aabb = AABB(Vector3(-ForestWorld.HALF, -200.0, -ForestWorld.HALF), Vector3(ForestWorld.SIZE, 600.0, ForestWorld.SIZE))
	add_child(mmi)
	return mmi


const LEAN := 0.24   # m, how far the top of a grass card falls outwards


## 3 cards crossed at 60°, 0.8 m wide and 0.5 m tall, roots at y = 0, each falling open away from the middle: upright
## cards seen from standing height were three lines, a star on the ground, and leaning ones show their blades. UV.y = 1 at the root (atlas
## orientation), COLOR.g = card id (0, 0.5, 1) for the distance LOD.
static func _cluster_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 0.4
	var hgt := 0.5
	for k in 3:
		var a := TAU * k / 3.0
		var d := Vector3(cos(a), 0, sin(a))
		var out := Vector3(-sin(a), 0, cos(a))
		# a little narrower at the foot, one tussock, fanning out above
		var quad := [[-w * 0.56, 0.0, 0.0, 1.0], [w * 0.56, 0.0, 1.0, 1.0], [w * 1.05, hgt, 1.0, 0.0], [-w * 1.05, hgt, 0.0, 0.0]]
		for i: int in [0, 1, 2, 0, 2, 3]:
			var q: Array = quad[i]
			st.set_color(Color(0, k * 0.5, 0))
			st.set_uv(Vector2(q[2], q[3]))
			st.add_vertex(d * float(q[0]) + Vector3(0, q[1], 0) + out * (-0.02 + LEAN * float(q[1]) / hgt))
	st.index()
	st.generate_normals()
	return st.commit()


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"grass", int(Time.get_ticks_usec() - t0))


## The heights the grass stands on were taken when the world was made. Round the camera they are taken again, so that it
## goes down with a hole and up with a levelled floor.
func reground() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or _material == null:
		return
	_bare_t = 0.0
	var c := GroundDig.cell_of(cam.global_position.x, cam.global_position.z)
	var n := ForestWorld.BAKE_N
	_near_at = Vector2i(clampi(c.x - NEAR_N / 2, 0, n - NEAR_N), clampi(c.y - NEAR_N / 2, 0, n - NEAR_N))
	var data := PackedFloat32Array()
	for iz in NEAR_N:
		var a := (_near_at.y + iz) * n + _near_at.x
		data.append_array(ForestWorld._bake.slice(a, a + NEAR_N))
	var img := Image.create_from_data(NEAR_N, NEAR_N, false, Image.FORMAT_RF, data.to_byte_array())
	if _near_tex == null:
		_near_tex = ImageTexture.create_from_image(img)
	else:
		_near_tex.update(img)
	for m: ShaderMaterial in [_material, _floor_material]:
		m.set_shader_parameter("near_tex", _near_tex)
		m.set_shader_parameter("near_at", _near_at)
		m.set_shader_parameter("near_n", NEAR_N)


func _process_work(delta: float) -> void:
	if world == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := cam.global_position
	_part_grass()
	_bare_t -= delta
	if _bare_t > 0.0:
		return
	if world.ground_changed():
		var c := GroundDig.cell_of(at.x, at.z)
		if (c - _near_at - Vector2i.ONE * (NEAR_N / 2)).length_squared() > 36:
			reground()
	_bare_t = 1.0
	_collect_walkers(at)
	# Floors share one circle, so a house of many planks does not push its own floor out of the
	# bare list and let the meadow grow back through it. Walls fill whatever slots are left.
	var floors: Array = []
	var rest: Array = []
	for n: Node3D in get_tree().get_nodes_in_group("roofed"):
		var half: Vector2 = n.get_meta("flora_half", Vector2.ZERO)
		if half != Vector2.ZERO:
			_absorb_bare(floors, n.global_position, half.length() + 0.6)
	for n: Node3D in get_tree().get_nodes_in_group("campfire"):
		rest.append([n.global_position, 1.4])
	for n: Node3D in get_tree().get_nodes_in_group("grass_bare"):  # cave openings
		_absorb_bare(floors, n.global_position, float(n.get_meta("bare_radius", 2.0)))
	for h in GroundDig.holes:
		rest.append([Vector3(h.x, at.y, h.y), h.z * 1.18])
	for n: BuildingPiece in get_tree().get_nodes_in_group("building"):
		if not n.built:
			continue
		if n.piece_id in [&"hut", &"house", &"longhouse", &"canopy", &"lookout"]:
			var fp: Array = n.def.get("footprint", [4.0, 1.0, 4.0])
			_absorb_bare(floors, n.global_position, Vector2(float(fp[0]), float(fp[2])).length() * 0.5 + 0.6)
		elif n.piece_class() == "roof":
			_absorb_bare(floors, n.global_position, BuildingVisuals.ROOF_HALF + 0.5)
		elif n.piece_id == &"foundation":
			_absorb_bare(floors, n.global_position, BuildingPiece.GRID * 0.85)
		elif n.piece_id == &"platform":
			var deck_y := n.global_position.y + BuildingVisuals.STORY_DECK
			if deck_y - world.height_at(n.global_position.x, n.global_position.z) <= 2.8:
				_absorb_bare(floors, n.global_position, BuildingPiece.GRID * 0.85)
		else:
			rest.append([n.global_position, 1.8])
	var reach := RADIUS[2] + 6.0
	var near := func(s: Array) -> bool: return (s[0] as Vector3).distance_to(at) < reach
	floors = floors.filter(near)
	rest = rest.filter(near)
	var by_cam := func(a: Array, b: Array) -> bool: return (a[0] as Vector3).distance_to(at) < (b[0] as Vector3).distance_to(at)
	floors.sort_custom(by_cam)
	rest.sort_custom(by_cam)
	var chosen: Array = []
	for s in floors:
		if chosen.size() >= BARE_SLOTS:
			break
		chosen.append(s)
	for s in rest:
		if chosen.size() >= BARE_SLOTS:
			break
		if _inside_bare(chosen, s[0]):
			continue
		chosen.append(s)
	var arr := PackedVector4Array()
	arr.resize(BARE_SLOTS)
	for i in chosen.size():
		var p: Vector3 = chosen[i][0]
		arr[i] = Vector4(p.x, p.z, chosen[i][1], 0.0)
	_material.set_shader_parameter("bare", arr)
	_floor_material.set_shader_parameter("bare", arr)
	if world.weather:
		var wd: Vector2 = world.weather.wind_dir
		for m: ShaderMaterial in [_material, _floor_material]:
			m.set_shader_parameter("wind_dir", wd.normalized())
			m.set_shader_parameter("wind_strength", clampf(world.weather.wind, 0.0, 1.0))


## Grow an existing bare circle so it covers this floor as well. Adjacent planks become one spot.
func _absorb_bare(spots: Array, pos: Vector3, radius: float) -> void:
	var p2 := Vector2(pos.x, pos.z)
	var best := -1
	var best_d := INF
	for i in spots.size():
		var spot: Array = spots[i]
		var c := spot[0] as Vector3
		var r := float(spot[1])
		var d := Vector2(c.x, c.z).distance_to(p2)
		if d <= r + radius and d < best_d:
			best = i
			best_d = d
	if best < 0:
		spots.append([pos, radius])
		return
	var kept: Array = spots[best]
	var c := kept[0] as Vector3
	var r := float(kept[1])
	if best_d + radius <= r + 0.05:
		return
	if best_d + r <= radius + 0.05:
		spots[best] = [pos, radius]
		return
	var c2 := Vector2(c.x, c.z)
	var dir := (p2 - c2) / best_d if best_d > 0.001 else Vector2.ZERO
	var new_r := (r + best_d + radius) * 0.5
	var new_c := c2 + dir * (new_r - r)
	spots[best] = [Vector3(new_c.x, pos.y, new_c.y), new_r]


func _inside_bare(spots: Array, pos: Vector3) -> bool:
	var p2 := Vector2(pos.x, pos.z)
	for s in spots:
		var spot: Array = s
		var c := spot[0] as Vector3
		if Vector2(c.x, c.z).distance_to(p2) <= float(spot[1]):
			return true
	return false


## The player and the visible creatures closest to the camera (refreshed every second).
func _collect_walkers(at: Vector3) -> void:
	var near: Array[Node3D] = []
	for g: String in ["player", "npc", "animal"]:
		for n: Node3D in get_tree().get_nodes_in_group(g):
			if n.visible and n.is_inside_tree() and n.global_position.distance_squared_to(at) < RADIUS[2] * RADIUS[2]:
				near.append(n)
	near.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	_walkers = near.slice(0, MOVER_SLOTS)


## Every frame: where the walkers stand bends the grass away; walking also makes it rustle.
func _part_grass() -> void:
	if _movers.size() != MOVER_SLOTS:
		_movers.resize(MOVER_SLOTS)
		_mover_sent.resize(MOVER_SLOTS)
		_mover_sent.fill(Vector4(INF, INF, 0, 0))
	for i in MOVER_SLOTS:
		_movers[i] = Vector4.ZERO
	var i := 0
	for n in _walkers:
		if i >= MOVER_SLOTS or not is_instance_valid(n) or not n.visible:
			continue
		var p := n.global_position
		var speed := 0.0
		if n is CharacterBody3D:
			var v := (n as CharacterBody3D).velocity
			speed = Vector2(v.x, v.z).length()
		var r := 0.9 if n.is_in_group("animal") else 0.75
		_movers[i] = Vector4(p.x, p.z, r, clampf(speed / 3.0, 0.0, 1.0))
		i += 1
	for j in MOVER_SLOTS:
		var a := _movers[j]
		var b := _mover_sent[j]
		if absf(a.x - b.x) > 0.02 or absf(a.y - b.y) > 0.02 or absf(a.z - b.z) > 0.01 or absf(a.w - b.w) > 0.02:
			_mover_sent = _movers.duplicate()
			_material.set_shader_parameter("movers", _movers)
			_floor_material.set_shader_parameter("movers", _movers)
			return
