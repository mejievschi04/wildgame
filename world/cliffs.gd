class_name Cliffs
extends Node3D
## Rock walls on the ranges. A heightmap can only round a mountain off: its steep flanks come out as smooth banks
## of earth with rock painted on (the user: "barriers of earth and rock"). Real-looking ranges in games are the
## heightmap plus photoscanned cliff meshes set into the steep ground (Star Wars Battlefront, Far Cry), so here: CC0
## Poly Haven scans (mountainside, namaqualand_cliff_01/02, coastal_cliff_04, rock_face_01/02, processed by
## tools/blender/process_props.py "cliffs", the scanned face turned to +Z) placed over the whole map on the slopes
## steeper than ~40° above the valley floors, each facing downhill, leaning back into the hill and bedded deep
## enough that the open back of the scan stays inside it.
##
## Placement is computed once on a worker thread (deterministic, own seed), then drawn as one MultiMesh per mesh
## per CELL (Godot picks each MultiMesh's LOD by distance), visible ~2 km out. Collision only near the player:
## simplified convex hulls per rock, rebuilt as the player moves.

const CELL := 256.0
const STEP := 23.0             # sampling grid (jittered)
const MIN_SLOPE := 0.285       # ~46 degrees. Leave gentle slopes and passes clear.
const FULL_SLOPE := 0.50
const MIN_HEIGHT := 28.0       # above the valley floors
## Near only: at a distance the eroded relief and the terrain's rock carry the range, and a scan seen from a
## kilometre reads as a dark patch stuck on the slope
const VIS_RANGE := 1250.0
const COLLIDE_RANGE := 180.0
const KEEP_CLEAR := 90.0       # from the named places (passes, cave mouths) beyond the settlements' own radius

## path, [min scale, max scale]: the scans are 3–87 m across; scaled so their 2k textures still hold up
const GREY := [
	["res://assets/models/cliffs/SM_Cliff_Mountainside.gltf", 1.3, 3.2],
	["res://assets/models/cliffs/SM_Cliff_Namaqua02.gltf", 0.9, 2.2],
	["res://assets/models/cliffs/SM_Cliff_Coastal04.gltf", 0.35, 0.75],
	["res://assets/models/cliffs/SM_Cliff_Namaqua01.gltf", 1.3, 2.8],
]
## the red badlands and the canyon: layered, warm faces
const WARM := [
	["res://assets/models/cliffs/SM_Cliff_RockFace01.gltf", 1.8, 4.0],
	["res://assets/models/cliffs/SM_Cliff_Namaqua01.gltf", 1.3, 2.8],
	["res://assets/models/cliffs/SM_Cliff_Namaqua02.gltf", 0.9, 2.0],
	["res://assets/models/cliffs/SM_Cliff_RockFace02.gltf", 2.5, 5.0],
]

var world: ForestWorld
var _meshes: Dictionary = {}       # path -> Mesh
var _mats: Dictionary = {}         # path -> its material, toned to the terrain's rock
var _hulls: Dictionary = {}        # path -> ConvexPolygonShape3D
var _task := -1
var _placed: Array = []            # [path, Transform3D, cell Vector2i] from the worker
var _cells: Dictionary = {}        # Vector2i -> Array of [path, Transform3D]
var _upload: Array = []            # cells still to build, nearest last
var _body: StaticBody3D
var _body_at := Vector2(INF, INF)


func build(w: ForestWorld) -> void:
	world = w
	if DisplayServer.get_name() == "headless" or OS.get_environment("CLIFFS" + "_OFF") != "":   # dev: A/B shots
		return
	for list: Array in [GREY, WARM]:
		for e: Array in list:
			if not _meshes.has(e[0]):
				_meshes[e[0]] = AssetLib.mesh(e[0])
	_body = StaticBody3D.new()
	_body.name = "CliffBody"
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	_task = WorkerThreadPool.add_task(_compute, false, "Cliffs")


## Rock walls for the whole map (worker thread: reads only the baked relief and the static climate maps).
func _compute() -> void:
	var sizes := {}
	for path: String in _meshes:
		sizes[path] = (_meshes[path] as Mesh).get_aabb().size
	var rng := RandomNumberGenerator.new()
	rng.seed = ForestWorld.SEED + 9091
	var taken := {}  # coarse grid cell -> Array of Vector3(x, z, radius)
	var places: Array[Vector2] = []
	var named: Dictionary = ForestWorld.Layout.data.get("places", {})
	for id: String in named:
		var v: Array = named[id]
		places.append(Vector2(float(v[0]), float(v[1])))
	var nx := int(ForestWorld.PLAYABLE_X * 2.0 / STEP)
	var nz := int(ForestWorld.PLAYABLE_Z * 2.0 / STEP)
	for iz in nz:
		for ix in nx:
			var x := -ForestWorld.PLAYABLE_X + (ix + rng.randf()) * STEP
			var z := -ForestWorld.PLAYABLE_Z + (iz + rng.randf()) * STEP
			var r1 := rng.randf()
			var r2 := rng.randf()
			var h := world.height_at(x, z)
			if h < MIN_HEIGHT:
				continue
			var nrm := world.normal_at(x, z)
			var slope := 1.0 - nrm.y
			if slope < MIN_SLOPE or r1 > smoothstep(MIN_SLOPE, FULL_SLOPE, slope):
				continue
			if world.in_settlement(x, z) or world.in_cave_cut(x, z, 25.0):
				continue
			var near_place := false
			for p in places:
				if p.distance_squared_to(Vector2(x, z)) < KEEP_CLEAR * KEEP_CLEAR:
					near_place = true
					break
			if near_place:
				continue
			var warm := ForestWorld.redrock_at(x, z) > 0.35
			var pool: Array = WARM if warm else GREY
			var e: Array = pool[int(r2 * pool.size()) % pool.size()]
			var size: Vector3 = sizes[e[0]]
			var steep := smoothstep(MIN_SLOPE, FULL_SLOPE + 0.1, slope)
			var sc := lerpf(float(e[1]), float(e[2]), clampf(steep * 0.7 + rng.randf() * 0.5, 0.0, 1.0))
			# Keep walls low on the shoulders so their open backs remain buried.
			sc *= lerpf(0.7, 1.0, smoothstep(0.29, 0.44, slope))
			var radius := maxf(size.x, size.z) * sc * 0.42
			if _crowded(taken, x, z, radius):
				continue
			# facing downhill (+Z of the model), turned a little either way; leaning back into the hill
			var down := Vector3(nrm.x, 0.0, nrm.z).normalized()
			var yaw := atan2(down.x, down.z) + rng.randf_range(-0.35, 0.35)
			var face := Vector3(sin(yaw), 0.0, cos(yaw))
			var lean := rng.randf_range(0.05, 0.3) * minf(acos(nrm.y), 0.9)
			var b := Basis(face.cross(Vector3.UP).normalized(), -lean) * Basis(Vector3.UP, yaw)
			b = b.scaled(Vector3.ONE * sc)
			# bedded: the base below the ground in front of it, the back (open in a scan) inside the hill
			var front := Vector2(x, z) + Vector2(face.x, face.z) * size.z * sc * 0.5
			var base := minf(h, world.height_at(front.x, front.y)) - size.y * sc * rng.randf_range(0.12, 0.25)
			var rear := Vector2(x, z) - Vector2(face.x, face.z) * size.z * sc * 0.45
			if slope < 0.42:
				base = minf(base, world.height_at(rear.x, rear.y) - size.y * sc * 0.92)
				if base + size.y * sc < h + 0.8:
					continue
			_take(taken, x, z, radius)
			var xf := Transform3D(b, Vector3(x, base, z))
			_placed.append([e[0], xf, Vector2i(floori(x / CELL), floori(z / CELL))])


static func _crowded(taken: Dictionary, x: float, z: float, r: float) -> bool:
	var c := Vector2i(floori(x / 64.0), floori(z / 64.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for o: Vector3 in taken.get(c + Vector2i(dx, dz), []):
				var d := Vector2(x - o.x, z - o.y).length()
				if d < (r + o.z) * 0.8:   # walls may overlap a little: they read as one broken face
					return true
	return false


static func _take(taken: Dictionary, x: float, z: float, r: float) -> void:
	var c := Vector2i(floori(x / 64.0), floori(z / 64.0))
	if not taken.has(c):
		taken[c] = []
	(taken[c] as Array).append(Vector3(x, z, r))


func _process(_delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		for p: Array in _placed:
			var key: Vector2i = p[2]
			if not _cells.has(key):
				_cells[key] = []
			(_cells[key] as Array).append([p[0], p[1]])
		print("Cliffs: %d rock walls in %d cells" % [_placed.size(), _cells.size()])
		if OS.get_environment("CLIFF" + "_SAMPLES") != "":   # dev: a few walls' positions, for screenshots
			for k in range(0, _placed.size(), maxi(_placed.size() / 12, 1)):
				var o: Vector3 = (_placed[k][1] as Transform3D).origin
				print("CLIFF_AT %d,%d h=%d %s" % [o.x, o.z, o.y, (_placed[k][0] as String).get_file()])
		_placed.clear()
		_upload = _cells.keys()
		var focus := _focus()
		_upload.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return _cell_center(a).distance_squared_to(focus) > _cell_center(b).distance_squared_to(focus))
	if world == null or _cells.is_empty():
		return
	# a few cells per frame, nearest first
	for i in 3:
		if _upload.is_empty():
			break
		_build_cell(_upload.pop_back())
	var f := _focus()
	if f.distance_to(_body_at) > COLLIDE_RANGE * 0.3:
		_rebuild_collision(f)


func _focus() -> Vector2:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var p := cam.global_position if cam else world.spawn_position()
	return Vector2(p.x, p.z)


static func _cell_center(key: Vector2i) -> Vector2:
	return (Vector2(key) + Vector2(0.5, 0.5)) * CELL


func _build_cell(key: Vector2i) -> void:
	var by_mesh := {}
	for e: Array in _cells[key]:
		if not by_mesh.has(e[0]):
			by_mesh[e[0]] = []
		(by_mesh[e[0]] as Array).append(e[1])
	var c2 := _cell_center(key)
	var center := Vector3(c2.x, world.height_at(c2.x, c2.y), c2.y)
	var snowy := ForestWorld.taiga_at(c2.x, c2.y) > 0.05
	for path: String in by_mesh:
		var list: Array = by_mesh[path]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[path]
		mm.instance_count = list.size()
		for j in list.size():
			var t: Transform3D = list[j]
			mm.set_instance_transform(j, Transform3D(t.basis, t.origin - center))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = center
		if snowy:
			mmi.material_overlay = Vegetation.snow_overlay()
		mmi.visibility_range_end = VIS_RANGE
		mmi.visibility_range_end_margin = 200.0
		# The north crest already has fractured rock in the height field.
		# Keep scanned outcrops near the player, below the distant skyline.
		if ForestWorld.NorthernRange.inside(c2.x, c2.y):
			mmi.visibility_range_end = 640.0
			mmi.visibility_range_end_margin = 140.0
			mmi.lod_bias = 0.55
		mmi.material_override = _toned(path)
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)


## The scan's material lifted toward the terrain's rock layer (the scans are darker and browner than the lifted,
## greyed rock the terrain shader paints round them): lighter, and a little cooler than the scan's brown.
func _toned(path: String) -> Material:
	if _mats.has(path):
		return _mats[path]
	var src := (_meshes[path] as Mesh).surface_get_material(0)
	var m: Material = src
	if src is StandardMaterial3D:
		var d := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
		var warm := path.contains("RockFace") or path.contains("Namaqua01")
		d.albedo_color = Color(1.32, 1.27, 1.2) if warm else Color(1.18, 1.24, 1.3)
		m = d
	_mats[path] = m
	return m


## Convex hulls of the walls near the player (a scan is a shell; its hull is the rock's mass, mostly in the hill).
func _rebuild_collision(f: Vector2) -> void:
	_body_at = f
	for c in _body.get_children():
		c.queue_free()
	var r := int(ceil(COLLIDE_RANGE / CELL)) + 1
	var fc := Vector2i(floori(f.x / CELL), floori(f.y / CELL))
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			for e: Array in _cells.get(fc + Vector2i(dx, dz), []):
				var xf: Transform3D = e[1]
				if Vector2(xf.origin.x, xf.origin.z).distance_to(f) > COLLIDE_RANGE:
					continue
				if not _hulls.has(e[0]):
					_hulls[e[0]] = Vegetation._simple_hull(_meshes[e[0]])
				var cs := CollisionShape3D.new()
				cs.shape = _hulls[e[0]]
				cs.transform = xf
				_body.add_child(cs)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
