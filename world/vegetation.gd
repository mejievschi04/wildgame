class_name Vegetation
extends Node3D
## Streamed harvestable trees, plants and stones, with batched decorative ferns.

const CHUNK := 48.0
const BUILD_BUDGET_USEC := 2500
const TREE_BATCH_SIZE := 4
const LOAD_RADIUS := 2  # real (fellable) trees within ~100–170 m; FarForest impostors take over beyond
const FERN_DENSITY := 0.07
const FERN_RANGE := 75.0
const ROCK_RANGE := 160.0
const TREE_SCALE := 1.2  # wilderness trees grow a little taller than the starter valley's…


## …except in regions that are already dense (Tavren's tall spruce): bigger crowns there cost a lot of fill-rate.
## The species and size factor a tree takes in its climate band, or [] when it doesn't grow there (most of the
## tundra). Decided by the id's hash, so the chunk's shared RNG sequence (and save ids) doesn't change.
static func climate_tree(id: String, x: float, z: float, species: StringName) -> Array:
	var h := absi(hash(id + "climate")) % 1000 / 1000.0
	var j := ForestWorld.jungle_at(x, z)
	var t := ForestWorld.tundra_at(x, z)
	if h < j:
		# Two canopy shapes and a palm often enough that the stand is not one repeated crown.
		var sc := absi(hash(id + "jscale")) % 1000 / 1000.0
		return [&"palm" if absi(hash(id + "palm")) % 10 < 4 else &"jungle", lerpf(0.9, 1.18, sc)]
	if t > 0.0:
		if h < t * 0.85:
			return []
		var sc := absi(hash(id + "stunt")) % 1000 / 1000.0
		return [&"spruce", lerpf(1.0, lerpf(0.42, 0.68, sc), t)]  # full spruce at the edge, wind-stunted out on the tundra
	# the steppe's lone broadleaves; the swamp's alder carr
	if ForestWorld.steppe_at(x, z) > 0.4 or ForestWorld.swamp_at(x, z) > 0.4:
		return [&"alder", 0.9]
	if ForestWorld.taiga_at(x, z) > 0.5:
		return [&"pine" if absi(hash(id + "taiga")) % 10 < 2 else &"spruce", 1.0]  # snowy taiga: conifers only
	return [species, 1.0]


static func tree_kind(species: StringName) -> StringName:
	return &"tree_birch" if species in [&"alder", &"jungle", &"palm"] else &"tree_pine"


static func tree_scale(density: float) -> float:
	return lerpf(TREE_SCALE, 1.0, smoothstep(0.006, 0.01, density))

var world: ForestWorld
var _rng := RandomNumberGenerator.new()
var _grass_meshes: Array[Mesh] = []
var _fern_meshes: Array[Mesh] = []
var _broad_meshes: Array[Mesh] = []
var _ground_prop_meshes: Array[Mesh] = []
var _rock_meshes: Array[Mesh] = []
var _outcrop_meshes: Dictionary = {}  # "big" / "medium" / "small" -> Array[Mesh]
var _convex: Dictionary = {}  # Mesh -> ConvexPolygonShape3D (shared by every rock of that mesh)
var _bush_meshes: Array[Mesh] = []
var _stump_meshes: Array[Mesh] = []
var _sapling_meshes: Dictionary = {}  # species -> Array[Mesh]
var _log_mesh: Mesh
var _log_box := AABB()
var _active: Dictionary = {}
var _last_center := Vector2i(2147483647, 2147483647)
var _queue: Array = []  # Vector2i chunk keys waiting to be built (nearest first)
var _unload_queue: Array[Vector2i] = []
var _prefer_unload := false
var _build_steps: Array[Callable] = []


var trees_loaded := 0


func loaded_chunk_count() -> int:
	return _active.size()


func build(w: ForestWorld, forest_mask: Image) -> void:
	world = w
	_rng.seed = ForestWorld.SEED + 77
	for path: String in AssetLib.PLANTS[&"grass"]:
		_grass_meshes.append(AssetLib.mesh(path))
	for path: String in AssetLib.PLANTS[&"fern"]:
		_fern_meshes.append(AssetLib.mesh(path))
	for path: String in AssetLib.PLANTS[&"broadleaf"]:
		if ResourceLoader.exists(path):
			_broad_meshes.append(AssetLib.mesh(path))
	for path: String in AssetLib.PLANTS[&"shrub"]:
		_ground_prop_meshes.append(AssetLib.mesh(path))
	_stream_near(ForestWorld.SPAWN)
	_scatter_decor(forest_mask)


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"vegetation", int(Time.get_ticks_usec() - t0))


func _process_work(_delta: float) -> void:
	if not is_instance_valid(world) or not is_instance_valid(world.player):
		return
	if not _build_steps.is_empty():
		_run_build_steps(false)
		return
	_stream_near(Vector2(world.player.global_position.x, world.player.global_position.z), false)
	# Alternate removals with new chunks so crossing a boundary doesn't detach an entire row at once.
	if not _unload_queue.is_empty() and (_prefer_unload or _queue.is_empty()):
		_remove_chunk(_unload_queue.pop_back())
		_prefer_unload = false
	elif not _queue.is_empty():
		var key: Vector2i = _queue.pop_front()
		if not _active.has(key):
			_add_chunk(key, Vector2(key.x * CHUNK, key.y * CHUNK), false)
		_prefer_unload = true


## immediate = build every missing chunk now (start-up, teleports, tests); otherwise queue them for _process.
func _stream_near(pos: Vector2, immediate := true) -> void:
	if immediate:
		_run_build_steps(true)
	var center := Vector2i(floori(pos.x / CHUNK), floori(pos.y / CHUNK))
	if center == _last_center and (not immediate or (_queue.is_empty() and _unload_queue.is_empty())):
		return
	_last_center = center
	_queue.clear()
	_unload_queue.clear()
	var wanted := {}
	for dz in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for dx in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			var key := center + Vector2i(dx, dz)
			var origin := Vector2(key.x * CHUNK, key.y * CHUNK)
			if origin.x >= ForestWorld.PLAYABLE or origin.x + CHUNK <= -ForestWorld.PLAYABLE \
					or origin.y >= ForestWorld.PLAYABLE or origin.y + CHUNK <= -ForestWorld.PLAYABLE:
				continue
			wanted[key] = true
			if not _active.has(key):
				if immediate:
					_add_chunk(key, origin)
				else:
					_queue.append(key)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - center).length_squared() < (b - center).length_squared())
	for key: Vector2i in _active.keys():
		if not wanted.has(key):
			if immediate:
				_remove_chunk(key)
			else:
				_unload_queue.append(key)


func _remove_chunk(key: Vector2i) -> void:
	var root: Node3D = _active[key]
	world.unload_region_resources(root)
	for child in root.get_children():
		if child is TreeNode:
			trees_loaded = maxi(trees_loaded - 1, 0)
	remove_child(root)
	root.queue_free()
	_active.erase(key)


func _add_chunk(key: Vector2i, origin: Vector2, immediate := true) -> void:
	var root := Node3D.new()
	root.name = "Vegetation_%d_%d" % [key.x, key.y]
	add_child(root)
	_active[key] = root
	_rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 77)))
	_chunk(key, origin, _fern_meshes, world.forest_mask, root)
	_run_build_steps(immediate)


func _run_build_steps(immediate: bool) -> void:
	var deadline := Time.get_ticks_usec() + BUILD_BUDGET_USEC
	while not _build_steps.is_empty():
		var step: Callable = _build_steps.pop_front()
		step.call()
		if not immediate and Time.get_ticks_usec() >= deadline:
			break


func _mask_at(mask: Image, x: float, z: float) -> float:
	var u := clampi(int((x / ForestWorld.SIZE + 0.5) * mask.get_width()), 0, mask.get_width() - 1)
	var v := clampi(int((z / ForestWorld.SIZE + 0.5) * mask.get_height()), 0, mask.get_height() - 1)
	return mask.get_pixel(u, v).r


func _ok_ground(x: float, z: float) -> bool:
	var h := world.height_at(x, z)
	return h > 0.55 and h < 125.0 and world.normal_at(x, z).y > 0.86 \
		and absf(x) < ForestWorld.PLAYABLE and absf(z) < ForestWorld.PLAYABLE and world.creek_distance(x, z) > 4.5 and not world.in_cave_cut(x, z, 2.0)


func _chunk(key: Vector2i, origin: Vector2, ferns: Array[Mesh], mask: Image, root: Node3D) -> void:
	var region := world.region_at(origin.x + CHUNK * 0.5, origin.y + CHUNK * 0.5)
	var species: StringName = &"pine"
	var tree_density := 0.0012
	match region:
		&"tavren":
			species = &"spruce"
			tree_density = 0.011
		&"meyra":
			species = &"alder"
			tree_density = 0.0052
		&"kharum":
			species = &"spruce"
			tree_density = 0.0042
		&"varkai":  # the jungle (climate_tree turns most of them into jungle trees and palms)
			tree_density = 0.0060
		&"ossara":
			tree_density = 0.0011
		&"tundra":
			tree_density = 0.00065
		&"sakhal":  # the snowy plateau: spruce in its sheltered hollows
			species = &"spruce"
			tree_density = 0.004
		&"ilmar":   # the dry badlands: a pine here and there
			tree_density = 0.0006
		&"aruun":   # the ruins' sandy basin: a few alders by the river
			species = &"alder"
			tree_density = 0.0012
		&"steppe":  # open grassland, a lone broadleaf
			species = &"alder"
			tree_density = 0.0007
		&"canyon":
			tree_density = 0.0012
		&"swamp":   # alder carr round the pools
			species = &"alder"
			tree_density = 0.006
	var cx := origin.x + CHUNK * 0.5
	var cz := origin.y + CHUNK * 0.5
	var tree_count := int(CHUNK * CHUNK * tree_density * (0.3 + _mask_at(mask, cx, cz)))
	# the mountains' wooded flanks (FarForest places the same montane forest far off)
	var mont := ForestWorld.montane_at(cx, cz, world.height_at(cx, cz))
	if mont > 0.0:
		tree_count = maxi(tree_count, int(CHUNK * CHUNK * 0.0045 * 2.2 * mont))
		if species not in [&"spruce", &"pine"]:
			species = &"spruce"
	var occupied: Array[Vector2] = []
	for start in range(0, tree_count, TREE_BATCH_SIZE):
		var end := mini(start + TREE_BATCH_SIZE, tree_count)
		_build_steps.append(_place_tree_batch.bind(key, origin, root, occupied, species, tree_density, start, end))
	_build_steps.append(_place_ground_cover.bind(key, origin, root, occupied, region, ferns, mask))
	_build_steps.append(_place_groves.bind(key, origin, region, species, tree_density, root, occupied))
	_build_steps.append(_place_outcrops.bind(key, origin, root, occupied))
	_build_steps.append(_place_understory.bind(key, origin, species, root, occupied))
	_build_steps.append(_place_deadwood.bind(key, origin, region, root, occupied))
	_build_steps.append(_place_forest_floor.bind(key, origin, root, occupied))


func _place_tree_batch(key: Vector2i, origin: Vector2, root: Node3D, occupied: Array[Vector2],
		species: StringName, tree_density: float, start: int, end: int) -> void:
	for i in range(start, end):
		var x := origin.x + _rng.randf() * CHUNK
		var z := origin.y + _rng.randf() * CHUNK
		if Vector2(x, z).distance_to(ForestWorld.SPAWN) < 135.0 or world.water_distance(x, z) < 20.0:
			continue
		if not _ok_tree_ground(x, z):
			continue
		if not world.is_scatter_site_free(x, z, 1.0) or _within_clearance(x, z, occupied):
			continue
		var id := "region_%d_%d_tree_%d" % [key.x, key.y, i]
		# old giants, mature trees and young ones side by side (a forest is never one even-aged plantation);
		# the same single draw from the RNG as before, so the chunk's later ids don't shift
		var r := _rng.randf()
		var size := lerpf(0.55, 1.5, pow(r, 1.15)) * tree_scale(tree_density)
		var yaw := _rng.randf() * TAU
		var climate := climate_tree(id, x, z, species)
		if climate.is_empty():
			continue  # the tundra is open: most trees just don't grow there
		occupied.append(Vector2(x, z))
		var sp: StringName = climate[0]
		if world.spawn_region_resource(root, id, tree_kind(sp), Vector2(x, z), size * float(climate[1]), yaw, sp):
			trees_loaded += 1


func _place_ground_cover(key: Vector2i, origin: Vector2, root: Node3D, occupied: Array[Vector2],
		region: StringName, ferns: Array[Mesh], mask: Image) -> void:
	var f_xf: Array = []
	for i in ferns.size():
		f_xf.append([])
	for kind: StringName in [&"sticks", &"stones"]:
		for i in 2:
			var at := origin + Vector2(_rng.randf_range(2.0, CHUNK - 2.0), _rng.randf_range(2.0, CHUNK - 2.0))
			if absf(at.x) >= ForestWorld.PLAYABLE or absf(at.y) >= ForestWorld.PLAYABLE or at.distance_to(ForestWorld.SPAWN) < 10.0:
				continue
			if world.height_at(at.x, at.y) <= 0.55 or world.normal_at(at.x, at.y).y < 0.86:
				continue
			if not world.is_scatter_site_free(at.x, at.y, 1.0) or _within_clearance(at.x, at.y, occupied):
				continue
			occupied.append(at)
			var id := "region_%d_%d_%s_%d" % [key.x, key.y, kind, i]
			world.spawn_region_resource(root, id, kind, at, 1.0, _rng.randf() * TAU)
	var flint_at := _place_flint(key, origin, region, root, occupied)
	flint_at.append_array(_place_plants(key, origin, region, root, occupied))
	var pile_positions: Array[Vector2] = flint_at
	var bounds := Rect2(origin, Vector2(CHUNK, CHUNK)).grow(2.0)
	for pile: Node3D in get_tree().get_nodes_in_group("gather_pile"):
		var at := Vector2(pile.global_position.x, pile.global_position.z)
		if bounds.has_point(at):
			pile_positions.append(at)
	var prop_density := 0.0011 if region == &"meyra" else (0.0014 if region == &"kharum" else 0.0006)
	var prop_count := int(CHUNK * CHUNK * prop_density)
	for i in prop_count:
		var x := origin.x + _rng.randf() * CHUNK
		var z := origin.y + _rng.randf() * CHUNK
		if world.water_distance(x, z) < 11.0 or not _ok_ground(x, z) or _within_clearance(x, z, pile_positions) \
				or ForestWorld.jungle_at(x, z) > 0.5:
			continue
		var index := _rng.randi_range(0, _ground_prop_meshes.size() - 1)
		var scale := _rng.randf_range(0.8, 1.5)
		var prop_xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * scale),
			world.ground_point(x, z) - Vector3(0.0, 0.02, 0.0))
		var id := "region_%d_%d_shrub_%d" % [key.x, key.y, i]
		world.spawn_scattered_resource(root, id, &"bush", _ground_prop_meshes[index], prop_xf)
	var n_fern := int(CHUNK * CHUNK * FERN_DENSITY)
	var chunk_j := ForestWorld.jungle_at(origin.x + CHUNK * 0.5, origin.y + CHUNK * 0.5)
	if region == &"meyra":
		n_fern = int(CHUNK * CHUNK * 0.08)
	if chunk_j > 0.45:
		n_fern = int(CHUNK * CHUNK * 0.05)
	var b_xf: Array = []
	for i in _broad_meshes.size():
		b_xf.append([])
	for i in n_fern:
		var x := origin.x + _rng.randf() * CHUNK
		var z := origin.y + _rng.randf() * CHUNK
		var jg := ForestWorld.jungle_at(x, z)
		# under the trees and along forest edges; a few out in the meadow; none under the snow of the north
		var cover := clampf(_mask_at(mask, x, z) * 1.3 + jg * 0.9 + 0.08, 0.0, 1.0)
		if _rng.randf() > cover or not _ok_ground(x, z) \
				or ForestWorld.taiga_at(x, z) > 0.4 \
				or _within_clearance(x, z, pile_positions):
			continue
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(1.3, 2.4) * lerpf(1.0, 1.5, jg)),
			world.ground_point(x, z) + Vector3(0, -0.05, 0))
		if jg > 0.45 and not _broad_meshes.is_empty():
			b_xf[_rng.randi() % _broad_meshes.size()].append(xf)
		else:
			f_xf[_rng.randi() % ferns.size()].append(xf)
	var center := Vector3(origin.x + CHUNK * 0.5, 0, origin.y + CHUNK * 0.5)
	# These resource placements precede grove generation and share its clearance data.
	_build_steps.push_front(_place_wild_grass.bind(key, origin, mask, root, pile_positions))
	_build_steps.push_front(_place_rocks.bind(key, origin, root, pile_positions))
	for i in ferns.size():
		_multimesh(ferns[i], f_xf[i], center, FERN_RANGE, root)
	for i in _broad_meshes.size():
		_multimesh(_broad_meshes[i], b_xf[i], center, FERN_RANGE, root)


## Rock on the slopes (as the Carpathian hills of Far Cry Primal, where no hillside is bare earth): mossy outcrops
## breaking out of slopes of ~18–45°, each a big rock bedded deep into the hill and leaning with it, a few smaller
## rocks beside it and scree spilled downhill; the steeper the slope, the bigger and more frequent the slabs.
## Decorative: a MultiMesh per rock mesh and one static body of shared convex shapes per chunk (scree has none). Own
## RNG, so the chunk's resources keep their places and saved states.
const OUTCROP_TRIES := 40
const OUTCROP_RANGE := 260.0
## Collision hull points per rock. The full mesh hull has hundreds, and every creature brushing a rock tests it
## several times per physics step: a walking herd among the outcrops dropped the game to a few FPS.
const HULL_POINTS := 32


## The rock's hull from its extreme points in HULL_POINTS directions spread over the sphere.
static func _simple_hull(mesh: Mesh) -> ConvexPolygonShape3D:
	var full := mesh.create_convex_shape(true, false)
	var src := full.points
	if src.size() <= HULL_POINTS:
		return full
	var picked := {}
	for i in HULL_POINTS:
		var y := 1.0 - 2.0 * (i + 0.5) / HULL_POINTS
		var r := sqrt(1.0 - y * y)
		var a := i * 2.39996323  # golden angle
		var dir := Vector3(cos(a) * r, y, sin(a) * r)
		var best := 0
		var best_d := -INF
		for k in src.size():
			var d := src[k].dot(dir)
			if d > best_d:
				best_d = d
				best = k
		picked[best] = true
	var pts := PackedVector3Array()
	for k: int in picked:
		pts.append(src[k])
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	return hull


func _place_outcrops(key: Vector2i, origin: Vector2, root: Node3D, occupied: Array[Vector2]) -> void:
	if _outcrop_meshes.is_empty():
		for size: StringName in [&"big", &"medium", &"small"]:
			var list: Array[Mesh] = []
			for path: String in AssetLib.ROCKS[size]:
				if not path.contains("Boulder"):  # the sandstone boulder's warm orange clashes with the grey outcrops
					list.append(AssetLib.mesh(path))
			_outcrop_meshes[size] = list
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 6151)))
	var xfs: Dictionary = {}  # Mesh -> Array of Transform3D
	var body := StaticBody3D.new()
	body.name = "Outcrops"
	body.collision_layer = 1
	body.collision_mask = 0
	var put := func(mesh: Mesh, x: float, z: float, n: Vector3, sc: float, sink: float, tilt: float, solid: bool) -> void:
		var up := Vector3.UP.lerp(n, tilt).normalized()
		var b := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, rng.randf() * TAU) \
			* Basis(Vector3.RIGHT, rng.randf_range(-0.12, 0.12))
		var h := mesh.get_aabb().size.y * sc
		var xf := Transform3D(b.scaled(Vector3.ONE * sc), world.ground_point(x, z) - up * h * sink)
		if not xfs.has(mesh):
			xfs[mesh] = []
		xfs[mesh].append(xf)
		if solid:
			if not _convex.has(mesh):
				_convex[mesh] = _simple_hull(mesh)
			var cs := CollisionShape3D.new()
			cs.shape = _convex[mesh]
			cs.transform = Transform3D(b.scaled(Vector3.ONE * sc), xf.origin - body.position)
			body.add_child(cs)
	# a few rock shapes per chunk (each mesh is its own MultiMesh draw): neighbouring chunks pick other ones
	var pick := func(all: Array, n: int) -> Array:
		var list := all.duplicate()
		for k in list.size():
			var j := rng.randi_range(k, list.size() - 1)
			var t: Variant = list[k]
			list[k] = list[j]
			list[j] = t
		return list.slice(0, mini(n, list.size()))
	var bigs: Array = pick.call(_outcrop_meshes[&"big"], 3)
	var meds: Array = pick.call(_outcrop_meshes[&"medium"], 3)
	var smalls: Array = pick.call(_outcrop_meshes[&"small"], 2)
	for i in OUTCROP_TRIES:
		var x := origin.x + rng.randf_range(3.0, CHUNK - 3.0)
		var z := origin.y + rng.randf_range(3.0, CHUNK - 3.0)
		if absf(x) > ForestWorld.PLAYABLE - 4.0 or absf(z) > ForestWorld.PLAYABLE - 4.0:
			continue
		var n := world.normal_at(x, z)
		var slope := 1.0 - n.y  # 0.05 ≈ 18°, 0.29 ≈ 45°
		if slope < 0.05 or rng.randf() > smoothstep(0.05, 0.2, slope):
			continue
		if world.height_at(x, z) < 1.5 or world.water_distance(x, z) < 6.0 or world.creek_distance(x, z) < 5.0 \
				or world.in_cave_cut(x, z, 6.0) or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 30.0:
			continue
		if not world.is_scatter_site_free(x, z, 2.5) or _within_clearance(x, z, occupied):
			continue
		occupied.append(Vector2(x, z))
		var down := Vector3(n.x, 0.0, n.z).normalized()
		var side := down.cross(Vector3.UP)
		var steep := smoothstep(0.15, 0.35, slope)
		# the outcrop: bedded a third to a half into the hill, leaning with it
		var big_sc := rng.randf_range(0.9, 1.6) * lerpf(1.0, 1.9, steep)
		put.call(bigs[rng.randi() % bigs.size()], x, z, n, big_sc, rng.randf_range(0.3, 0.5), 0.7, true)
		# companions beside and just below it
		for k in rng.randi_range(1, 3):
			var off := side * rng.randf_range(-3.0, 3.0) * big_sc * 0.7 + down * rng.randf_range(0.5, 2.5) * big_sc
			var px := x + off.x
			var pz := z + off.z
			put.call(meds[rng.randi() % meds.size()], px, pz, world.normal_at(px, pz),
				rng.randf_range(0.45, 1.1) * lerpf(1.0, 1.4, steep), rng.randf_range(0.2, 0.4), 0.6, true)
		# scree spilled downhill, fanning out
		for k in rng.randi_range(5, 11):
			var dist := rng.randf_range(2.0, 8.0) * lerpf(0.8, 1.4, steep)
			var off := down * dist + side * rng.randf_range(-0.5, 0.5) * dist
			var px := x + off.x
			var pz := z + off.z
			if world.height_at(px, pz) < 0.8:
				continue
			if rng.randf() < 0.2:
				put.call(meds[rng.randi() % meds.size()], px, pz, world.normal_at(px, pz),
					rng.randf_range(0.22, 0.4), 0.25, 0.85, false)
			else:
				put.call(smalls[rng.randi() % smalls.size()], px, pz, world.normal_at(px, pz),
					rng.randf_range(2.5, 6.0), 0.3, 0.9, false)
	var center := Vector3(origin.x + CHUNK * 0.5, 0, origin.y + CHUNK * 0.5)
	for mesh: Mesh in xfs.keys():
		var list: Array = xfs[mesh]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for j in list.size():
			var t: Transform3D = list[j]
			mm.set_instance_transform(j, Transform3D(t.basis, t.origin - center))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = center
		var scree := mesh in (_outcrop_meshes[&"small"] as Array)
		if ForestWorld.cold_at(center.x, center.z) > 0.05:
			mmi.material_overlay = snow_overlay()
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if scree else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.visibility_range_end = ROCK_RANGE * 0.5 if scree else OUTCROP_RANGE
		mmi.visibility_range_end_margin = 10.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(mmi)
	if body.get_child_count() > 0:
		root.add_child(body)
	else:
		body.free()


## The forest's middle layer (Far Cry Primal never shows a wood as trunks standing on bare ground): leafy bushes,
## young trees and deadfall, thickest along the forest edge where light reaches the floor, thinner deep inside, and
## a lone bush now and then out in the meadow. Decorative (MultiMesh); saplings, logs and stumps block like the real
## thing (one static body per chunk). Own RNG, so the chunk's resources keep their places and saved states.
const UNDERSTORY_TRIES := 42
const SAPLING_RANGE := 110.0


func _place_understory(key: Vector2i, origin: Vector2, species: StringName, root: Node3D,
		occupied: Array[Vector2]) -> void:
	if _bush_meshes.is_empty():
		_build_bush_meshes()
	if _log_mesh == null:
		_log_mesh = AssetLib.mesh(AssetLib.TREES[&"dead_trunk"][0])
		var probe := AssetLib.instance(AssetLib.TREES[&"dead_trunk"][0])
		_log_box = AssetLib.aabb(probe)
		probe.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 9091)))
	var xfs: Dictionary = {}  # Mesh -> Array of Transform3D
	var body := StaticBody3D.new()
	body.name = "Understory"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta(&"wood", true)  # arrows and spears bite into saplings, logs and stumps (ThrownSpear)
	var add := func(mesh: Mesh, xf: Transform3D) -> void:
		if not xfs.has(mesh):
			xfs[mesh] = []
		xfs[mesh].append(xf)
	if _stump_meshes.is_empty():
		for path: String in AssetLib.TREES[&"stump"]:
			_stump_meshes.append(AssetLib.mesh(path))
	var stump: Mesh = _stump_meshes[rng.randi() % _stump_meshes.size()]
	var bush_pick: Array = [_bush_meshes[rng.randi() % _bush_meshes.size()], _bush_meshes[rng.randi() % _bush_meshes.size()]]
	var sapling_pick := {}  # species -> the one model this chunk uses (each model is its own draw call)
	for i in UNDERSTORY_TRIES:
		var x := origin.x + rng.randf() * CHUNK
		var z := origin.y + rng.randf() * CHUNK
		if not _ok_tree_ground(x, z) or world.water_distance(x, z) < 8.0 \
				or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 25.0:
			continue
		var tn := ForestWorld.tundra_at(x, z)
		var f := maxf(_mask_at(world.forest_mask, x, z), smoothstep(0.35, 0.8, FarForest.grove_at(x, z)))
		var edge := smoothstep(0.08, 0.35, f) * (1.0 - smoothstep(0.6, 0.95, f))  # the light-filled margin
		var inside := smoothstep(0.5, 0.9, f)
		var roll := rng.randf()
		var what := &""
		if roll < 0.02 + edge * 0.28 + inside * 0.12:
			what = &"bush"
		elif roll < 0.04 + edge * 0.53 + inside * 0.25:
			what = &"sapling"
		elif roll < 0.04 + edge * 0.59 + inside * 0.37:
			what = &"log" if rng.randf() < 0.6 else &"stump"
		if what == &"" or (tn > 0.6 and what != &"bush"):
			continue
		var r := 1.6 if what == &"log" else 0.7
		if not world.is_scatter_site_free(x, z, r) or _within_clearance(x, z, occupied):
			continue
		var yaw := rng.randf() * TAU
		var ground := world.ground_point(x, z)
		match what:
			&"bush":
				var sc := rng.randf_range(0.75, 1.35) * lerpf(1.0, 0.42, maxf(tn, ForestWorld.taiga_at(x, z)))  # dwarf shrubs where the wind crops them
				var id := "region_%d_%d_underbush_%d" % [key.x, key.y, i]
				world.spawn_scattered_resource(root, id, &"bush", bush_pick[rng.randi() % 2],
					Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), ground - Vector3(0, 0.05, 0)))
			&"sapling":
				var sp := species if rng.randf() < 0.6 else &"spruce"
				if ForestWorld.jungle_at(x, z) > 0.45:
					sp = &"jungle"
				var climate := climate_tree("u%d_%d_%d" % [key.x, key.y, i], x, z, sp)
				if climate.is_empty():
					continue
				if not _sapling_meshes.has(climate[0]):
					var list: Array[Mesh] = []
					for path: String in AssetLib.TREES[climate[0]]:
						var lp := AssetLib.lod_path(path)  # young trees are small: the far LOD is detail enough
						list.append(AssetLib.mesh(lp if lp != "" else path))
					_sapling_meshes[climate[0]] = list
				var meshes: Array = _sapling_meshes[climate[0]]
				if not sapling_pick.has(climate[0]):
					sapling_pick[climate[0]] = meshes[rng.randi() % meshes.size()]
				var sc := rng.randf_range(0.14, 0.3) * AssetLib.TREE_MODEL_SCALE  # 2.5–6 m: young trees
				add.call(sapling_pick[climate[0]],
					Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), ground - Vector3(0, 0.05, 0)))
				var cs := CollisionShape3D.new()
				cs.shape = Graybox.cyl_shape(0.09, 1.6)
				cs.position = ground + Vector3(0, 0.8, 0)
				body.add_child(cs)
			&"log":
				var sc := rng.randf_range(0.7, 1.2)
				var b := Basis(Vector3.UP, yaw)
				add.call(_log_mesh, Transform3D(b.scaled(Vector3.ONE * sc), ground - Vector3(0, 0.1, 0)))
				var cs := CollisionShape3D.new()
				cs.shape = Graybox.box_shape(_log_box.size * sc * 0.8)
				cs.transform = Transform3D(b, ground - Vector3(0, 0.1, 0) + b * ((_log_box.position + _log_box.size * 0.5) * sc))
				body.add_child(cs)
			&"stump":
				var sc := rng.randf_range(0.4, 0.7)
				add.call(stump, Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), ground - Vector3(0, 0.05, 0)))
				var cs := CollisionShape3D.new()
				cs.shape = Graybox.cyl_shape(0.45 * sc, 0.5 * sc)
				cs.position = ground + Vector3(0, 0.2 * sc, 0)
				body.add_child(cs)
		occupied.append(Vector2(x, z))
	var center := Vector3(origin.x + CHUNK * 0.5, 0, origin.y + CHUNK * 0.5)
	for mesh: Mesh in xfs.keys():
		var list: Array = xfs[mesh]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for j in list.size():
			var t: Transform3D = list[j]
			mm.set_instance_transform(j, Transform3D(t.basis, t.origin - center))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = center
		if ForestWorld.cold_at(center.x, center.z) > 0.05:
			mmi.material_overlay = snow_overlay()
		# only logs and stumps cast shadows: leaf cards in the shadow pass cost as much again as drawing them
		var leafy := not (mesh == _log_mesh or mesh in _stump_meshes)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if leafy else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.visibility_range_end = SAPLING_RANGE
		mmi.visibility_range_end_margin = 10.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(mmi)
	if body.get_child_count() > 0:
		root.add_child(body)
	else:
		body.free()


## Leafy bushes from the trees' own foliage: each crown's leaf cards squeezed into a low, rounded mass (1.1–1.7 m),
## three or four of them turned and offset into one clump — real leaves at a bush's scale, not a mini tree.
func _build_bush_meshes() -> void:
	var sources := [[&"alder", 0], [&"alder", 1], [&"spruce", 0], [&"alder", 0]]
	for v in sources.size():
		var tpath: String = AssetLib.TREES[sources[v][0]][sources[v][1]]
		var src := AssetLib.mesh(AssetLib.lod_path(tpath) if AssetLib.lod_path(tpath) != "" else tpath)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5011 + v * 97
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var mat: Material = null
		for s in src.get_surface_count():
			var m := src.surface_get_material(s)
			if not m is ShaderMaterial:
				continue  # the trunk and branches; leaves only
			mat = m
			var verts: PackedVector3Array = src.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			var box := AABB(verts[0], Vector3.ZERO)
			for p in verts:
				box = box.expand(p)
			for k in 2:
				var h := rng.randf_range(1.1, 1.7)
				var w := rng.randf_range(1.2, 1.9)
				var sc := Vector3(w / maxf(box.size.x, box.size.z), h / box.size.y, w / maxf(box.size.x, box.size.z))
				var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(sc)
				var foot := Vector3(box.get_center().x, box.position.y, box.get_center().z)
				var off := Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.25, 0.0), rng.randf_range(-0.4, 0.4))
				st.append_from(src, s, Transform3D(b, off - b * foot))
		if mat == null:
			continue
		var mesh := st.commit()
		mesh.surface_set_material(0, mat)
		_bush_meshes.append(mesh)


static var _snow_overlay: ShaderMaterial


## Snow on top of rocks, logs and landmarks in the cold north (material_overlay).
static func snow_overlay() -> ShaderMaterial:
	if _snow_overlay == null:
		_snow_overlay = ShaderMaterial.new()
		_snow_overlay.shader = preload("res://world/shaders/snow_overlay.gdshader")
	return _snow_overlay


## Dry twig bushes to break sticks off (TwigBush): a few per chunk, more under trees than out on the steppe, none
## in the tundra. Own RNG and "_deadwood_" ids, so the chunk's other resources keep their places and saved states.
func _place_deadwood(key: Vector2i, origin: Vector2, region: StringName, root: Node3D, occupied: Array[Vector2]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 4111)))
	var tries := 7 if region in [&"tavren", &"meyra", &"kharum"] else 4
	var placed := 0
	for i in tries:
		var at := origin + Vector2(rng.randf_range(2.0, CHUNK - 2.0), rng.randf_range(2.0, CHUNK - 2.0))
		if absf(at.x) >= ForestWorld.PLAYABLE or absf(at.y) >= ForestWorld.PLAYABLE:
			continue
		if world.water_distance(at.x, at.y) < 8.0 or not _ok_ground(at.x, at.y) \
				or ForestWorld.tundra_at(at.x, at.y) > 0.5:
			continue
		if not world.is_scatter_site_free(at.x, at.y, 1.2) or _within_clearance(at.x, at.y, occupied):
			continue
		occupied.append(at)
		var id := "region_%d_%d_deadwood_%d" % [key.x, key.y, placed]
		world.spawn_region_resource(root, id, &"deadwood", at, rng.randf_range(0.85, 1.2), rng.randf() * TAU)
		placed += 1


## Dense stands where the grove field (FarForest.grove_at) is high: extra fellable trees, a third of them spruce
## among broadleaf species, saplings at the edges, and fallen trunks on the floor. Own RNG and "_grove_" ids, so
## the chunk's original trees keep their ids and saved states.
func _place_groves(key: Vector2i, origin: Vector2, region: StringName, species: StringName, density: float,
		root: Node3D, occupied: Array[Vector2]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 2727)))
	# top dense regions up to ~0.012 trees/m² inside a grove; regions already that dense (Tavren) get none
	var tries := int(CHUNK * CHUNK * clampf(0.0125 - density, 0.0, 0.009))
	var cj := ForestWorld.jungle_at(origin.x + CHUNK * 0.5, origin.y + CHUNK * 0.5)
	tries = int(lerpf(tries, CHUNK * CHUNK * 0.011, cj))  # the jungle is one continuous stand
	var logs: Array = []
	for i in tries:
		var x := origin.x + rng.randf() * CHUNK
		var z := origin.y + rng.randf() * CHUNK
		var g := FarForest.grove_at(x, z)
		if rng.randf() > g * g or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 135.0 or world.water_distance(x, z) < 20.0:
			continue
		if not _ok_tree_ground(x, z) or not world.is_scatter_site_free(x, z, 1.0):
			continue
		var clear := false
		for at in occupied:
			if at.distance_squared_to(Vector2(x, z)) < 3.2 * 3.2:
				clear = true
				break
		if clear:
			continue
		var sp := species
		if cj < 0.4 and species != &"spruce" and rng.randf() < 0.35:
			sp = &"spruce"
		var sc := rng.randf_range(0.7, 1.3) * lerpf(0.75, 1.0, g) * tree_scale(density)  # younger, smaller at the edge
		var yaw := rng.randf() * TAU
		var gid := "region_%d_%d_grove_%d" % [key.x, key.y, i]
		var climate := climate_tree(gid, x, z, sp)
		if climate.is_empty():
			continue
		occupied.append(Vector2(x, z))
		sp = climate[0]
		if world.spawn_region_resource(root, gid, tree_kind(sp), Vector2(x, z), sc * float(climate[1]), yaw, sp):
			trees_loaded += 1
		if g > 0.7 and rng.randf() < 0.06:
			logs.append(Vector2(x + rng.randf_range(-4, 4), z + rng.randf_range(-4, 4)))
	# fallen trunks on the forest floor
	if logs.is_empty():
		return
	if _log_mesh == null:
		_log_mesh = AssetLib.mesh(AssetLib.TREES[&"dead_trunk"][0])
		var probe := AssetLib.instance(AssetLib.TREES[&"dead_trunk"][0])
		_log_box = AssetLib.aabb(probe)
		probe.free()
	var xfs: Array = []
	for at: Vector2 in logs:
		if not _ok_ground(at.x, at.y) or not world.is_scatter_site_free(at.x, at.y, 1.5):
			continue
		var yaw := rng.randf() * TAU
		var p := world.ground_point(at.x, at.y) - Vector3(0, 0.1, 0)
		var sc := rng.randf_range(0.8, 1.3)
		xfs.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), p))
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta(&"wood", true)  # arrows and spears bite into it (ThrownSpear)
		body.position = p
		body.rotation.y = yaw
		Graybox.add_shape(body, Graybox.box_shape(_log_box.size * sc * 0.8), (_log_box.position + _log_box.size * 0.5) * sc)
		root.add_child(body)
	_multimesh(_log_mesh, xfs, Vector3(origin.x + CHUNK * 0.5, 0, origin.y + CHUNK * 0.5), ROCK_RANGE, root)


## Mossy boulders and loose river stones. Preserve the scatter RNG and use stable IDs for depletion.
func _place_rocks(key: Vector2i, origin: Vector2, root: Node3D, avoid: Array[Vector2]) -> void:
	if _rock_meshes.is_empty():
		for path: String in AssetLib.ROCKS[&"medium"] + AssetLib.ROCKS[&"big"]:
			_rock_meshes.append(AssetLib.mesh(path))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 1313)))
	var add := func(id: String, x: float, z: float, sc: float, sink: float, solid: bool) -> void:
		if _within_clearance(x, z, avoid) or not world.is_scatter_site_free(x, z, 0.8):
			return
		var k := rng.randi() % _rock_meshes.size()
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.15, 0.15))
		var at := world.ground_point(x, z) - Vector3(0, sink * sc, 0)
		var kind := &"rock" if solid else &"loose_stone"
		world.spawn_scattered_resource(root, id, kind, _rock_meshes[k], Transform3D(basis.scaled(Vector3.ONE * sc), at))
	# groups of boulders
	for g in rng.randi_range(1, 3):
		var cx := origin.x + rng.randf_range(4.0, CHUNK - 4.0)
		var cz := origin.y + rng.randf_range(4.0, CHUNK - 4.0)
		if Vector2(cx, cz).distance_to(ForestWorld.SPAWN) < 12.0 or not _ok_tree_ground(cx, cz):
			continue
		for r in rng.randi_range(2, 6):
			var a := rng.randf() * TAU
			var d := rng.randf_range(0.0, 3.5)
			var sc := rng.randf_range(0.35, 1.0) if r > 0 else rng.randf_range(0.9, 1.6)
			var id := "region_%d_%d_boulder_%d_%d" % [key.x, key.y, g, r]
			add.call(id, cx + cos(a) * d, cz + sin(a) * d, sc, 0.15, sc > 0.8)
	# the river: stones on the banks and in the shallows
	for i in 160:
		var x := origin.x + rng.randf() * CHUNK
		var z := origin.y + rng.randf() * CHUNK
		var h := world.height_at(x, z)
		if h < -0.9 or h > 1.0 or absf(x) > ForestWorld.PLAYABLE or absf(z) > ForestWorld.PLAYABLE:
			continue
		var id := "region_%d_%d_river_stone_%d" % [key.x, key.y, i]
		add.call(id, x, z, rng.randf_range(0.25, 0.9), 0.25, false)


## Discrete tufts yield fibre. MeadowGrass still draws the decorative field.
func _place_wild_grass(key: Vector2i, origin: Vector2, mask: Image, root: Node3D, avoid: Array[Vector2]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 5819)))
	for i in 18:
		var x := origin.x + rng.randf() * CHUNK
		var z := origin.y + rng.randf() * CHUNK
		if not _ok_ground(x, z) or ForestWorld.cold_at(x, z) > 0.6 \
				or rng.randf() < _mask_at(mask, x, z) * 0.8 \
				or not world.is_scatter_site_free(x, z, 0.65) or _within_clearance(x, z, avoid):
			continue
		var mesh := _grass_meshes[rng.randi() % _grass_meshes.size()]
		var size := rng.randf_range(2.8, 3.6)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size)
		var id := "region_%d_%d_wild_grass_%d" % [key.x, key.y, i]
		world.spawn_scattered_resource(root, id, &"wild_grass", mesh, Transform3D(basis, world.ground_point(x, z)))


## Flint outcrops beyond the start valley (which has its own hand-placed flint): river banks everywhere, and the
## Stone Spine (region kharum) is rich in it. Uses its own RNG so the chunk's tree/pile/grass sequence (and save ids) don't
## shift. Returns the positions so grass and props keep clear of them.
const FLINT_RIVER_CHANCE := 0.5
const FLINT_KHARUM_CHANCES := [0.65, 0.3]
const FLINT_MIN_FROM_SPAWN := 260.0


func _place_flint(key: Vector2i, origin: Vector2, region: StringName, root: Node3D, occupied: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var center := origin + Vector2(CHUNK, CHUNK) * 0.5
	if center.distance_to(ForestWorld.SPAWN) < FLINT_MIN_FROM_SPAWN:
		return out
	var r := RandomNumberGenerator.new()
	r.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 4111)))
	var wants: Array[String] = []  # one entry per node we try to place: "river" | "rock"
	if r.randf() < FLINT_RIVER_CHANCE:
		wants.append("river")
	if region == &"kharum":
		for c: float in FLINT_KHARUM_CHANCES:
			if r.randf() < c:
				wants.append("rock")
	for want in wants:
		for attempt in 10:
			var at := origin + Vector2(r.randf_range(2.0, CHUNK - 2.0), r.randf_range(2.0, CHUNK - 2.0))
			if absf(at.x) >= ForestWorld.PLAYABLE or absf(at.y) >= ForestWorld.PLAYABLE:
				continue
			var rd := world.water_distance(at.x, at.y)
			if want == "river" and (rd < 6.0 or rd > 24.0):
				continue
			if world.height_at(at.x, at.y) <= 0.6 or world.normal_at(at.x, at.y).y < (0.86 if want == "river" else 0.78):
				continue
			if not world.is_scatter_site_free(at.x, at.y, 2.0) or _within_clearance(at.x, at.y, occupied):
				continue
			occupied.append(at)
			out.append(at)
			var id := "region_%d_%d_flint_%d" % [key.x, key.y, out.size() - 1]
			world.spawn_region_resource(root, id, &"flint", at, r.randf_range(0.85, 1.2), r.randf() * TAU)
			break
	return out


## Wild food / fibre plants per region (chance per chunk), plus reeds and clay on river banks anywhere.
## Own RNG, like _place_flint, so the rest of the chunk's sequence and save ids are untouched.
const PLANTS_BY_REGION := {
	&"aruun": {&"wild_grain": 0.35, &"wild_carrot": 0.3, &"herbs": 0.4, &"hazel": 0.3, &"flax": 0.2},
	&"tavren": {&"herbs": 0.45, &"hazel": 0.45, &"wild_carrot": 0.15},
	&"meyra": {&"herbs": 0.5, &"flax": 0.4, &"wild_carrot": 0.25},
	&"ossara": {&"wild_grain": 0.6, &"flax": 0.35, &"wild_carrot": 0.3},
	&"kharum": {&"herbs": 0.35, &"hazel": 0.2},
	&"varkai": {&"wild_grain": 0.3, &"herbs": 0.2},
	&"tundra": {&"herbs": 0.15},
	&"sakhal": {&"herbs": 0.1},
	&"steppe": {&"wild_grain": 0.55, &"wild_carrot": 0.2, &"flax": 0.25},
	&"swamp": {&"herbs": 0.5, &"flax": 0.3},
	&"canyon": {&"herbs": 0.15},
	&"ilmar": {&"herbs": 0.1},
}


func _place_plants(key: Vector2i, origin: Vector2, region: StringName, root: Node3D, occupied: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if (origin + Vector2(CHUNK, CHUNK) * 0.5).distance_to(ForestWorld.SPAWN) < 260.0:
		return out
	var r := RandomNumberGenerator.new()
	r.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 8233)))
	var wants: Array[StringName] = []
	var table: Dictionary = PLANTS_BY_REGION.get(region, {})
	for k: StringName in table:
		if r.randf() < float(table[k]):
			wants.append(k)
	for k: StringName in [&"reeds", &"clay"]:
		if r.randf() < (0.22 if k == &"reeds" else 0.3):
			wants.append(k)
	var n := 0
	for want in wants:
		for attempt in 8:
			var at := origin + Vector2(r.randf_range(2.0, CHUNK - 2.0), r.randf_range(2.0, CHUNK - 2.0))
			if absf(at.x) >= ForestWorld.PLAYABLE or absf(at.y) >= ForestWorld.PLAYABLE:
				continue
			var rd := world.water_distance(at.x, at.y)
			var bank := want in [&"reeds", &"clay"]
			if (bank and (rd < 9.0 or rd > 22.0)) or (not bank and rd < 20.0):
				continue
			if world.height_at(at.x, at.y) <= 0.6 or world.normal_at(at.x, at.y).y < 0.86:
				continue
			if not world.is_scatter_site_free(at.x, at.y, 1.2) or _within_clearance(at.x, at.y, occupied):
				continue
			occupied.append(at)
			out.append(at)
			world.spawn_region_resource(root, "region_%d_%d_%s_%d" % [key.x, key.y, want, n], want, at, r.randf_range(0.85, 1.15), r.randf() * TAU)
			n += 1
			break
	return out


func _within_clearance(x: float, z: float, positions: Array[Vector2]) -> bool:
	for at in positions:
		if at.distance_squared_to(Vector2(x, z)) < 1.5 * 1.5:
			return true
	return false


func _ok_tree_ground(x: float, z: float) -> bool:
	var h := world.height_at(x, z)
	# conifers cling to steep mountainsides (up to ~54°); in the valleys trees want gentler ground
	return h > 1.5 and h < ForestWorld.treeline(x, z) \
		and world.normal_at(x, z).y > (0.58 if h > 35.0 else 0.72) \
		and absf(x) < ForestWorld.PLAYABLE and absf(z) < ForestWorld.PLAYABLE and world.creek_distance(x, z) > 5.5 and not world.in_cave_cut(x, z, 4.0)


## The forest's lower storey, as in The Forest, Far Cry Primal and RDR2, where the eye never sees far between the
## trunks: bushes, nettles and weeds, patches of flowering ground cover, saplings and roots, thickest at the forest's
## edge and in its clearings, sparser in the deep shade. Decorative MultiMeshes (CC0 Poly Haven models, AssetLib.PLANTS);
## own RNG, so the chunk's resources and save ids stay where they were.
const FLOOR_TRIES := 420
static var _floor_meshes: Dictionary = {}   # kind -> Array[Mesh]


func _place_forest_floor(key: Vector2i, origin: Vector2, root: Node3D, occupied: Array[Vector2]) -> void:
	if _floor_meshes.is_empty():
		for kind: StringName in [&"bush", &"nettle", &"flowers", &"weed", &"sapling"]:
			var list: Array[Mesh] = []
			for path: String in AssetLib.PLANTS[kind]:
				if ResourceLoader.exists(path):
					list.append(AssetLib.mesh(path))
			_floor_meshes[kind] = list
		var ferns: Array[Mesh] = []
		ferns.assign(_fern_meshes)
		_floor_meshes[&"fern"] = ferns
		_floor_meshes[&"broadleaf"] = _broad_meshes
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 7717)))
	var xfs: Dictionary = {}   # Mesh -> Array[Transform3D]
	for i in FLOOR_TRIES:
		var x := origin.x + rng.randf() * CHUNK
		var z := origin.y + rng.randf() * CHUNK
		var f := maxf(_mask_at(world.forest_mask, x, z), smoothstep(0.35, 0.8, FarForest.grove_at(x, z)))
		var edge := smoothstep(0.05, 0.3, f) * (1.0 - 0.45 * smoothstep(0.6, 0.95, f))
		if rng.randf() > edge or not _ok_ground(x, z) or world.water_distance(x, z) < 6.0 \
				or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 30.0 or ForestWorld.taiga_at(x, z) > 0.4 \
				or ForestWorld.redrock_at(x, z) > 0.5 or ForestWorld.sand_at(x, z) > 0.5 or ForestWorld.steppe_at(x, z) > 0.3 \
				or _within_clearance(x, z, occupied) or world.in_settlement(x, z):
			continue
		var roll := rng.randf()
		var kind: StringName
		var sc: float
		var jg := ForestWorld.jungle_at(x, z)
		if jg > 0.45:
			# Scanned tropical herbs. The temperate floor (bushes, nettles, meadow flowers) does not belong here.
			if roll < 0.82 and not _broad_meshes.is_empty():
				kind = &"broadleaf"; sc = rng.randf_range(1.35, 2.5)
			else:
				kind = &"fern"; sc = rng.randf_range(1.4, 2.2)
		elif roll < 0.38:
			kind = &"bush"; sc = rng.randf_range(1.2, 2.2)          # waist- to head-high thickets
		elif roll < 0.58:
			kind = &"nettle"; sc = rng.randf_range(6.5, 9.5)       # the scans are a few cm: grown to knee height
		elif roll < 0.72:
			kind = &"weed"; sc = rng.randf_range(4.5, 7.0)
		elif roll < 0.88:
			kind = &"flowers"; sc = rng.randf_range(2.2, 3.4)
		else:
			kind = &"sapling"; sc = rng.randf_range(0.35, 0.7)     # 2–6 m young firs and pines
		var list: Array = _floor_meshes[kind]
		if list.is_empty():
			continue
		# a clump: flowers and weeds grow in patches, bushes and saplings alone
		var count := 1
		if kind in [&"flowers", &"weed", &"nettle"]:
			count = rng.randi_range(4, 9)
		elif kind == &"broadleaf":
			count = rng.randi_range(1, 2)
		elif kind in [&"bush", &"fern"]:
			count = rng.randi_range(2, 4)
		var mesh: Mesh = list[rng.randi() % list.size()]
		for c in count:
			var spread := 2.2 if kind == &"bush" else 1.6
			var px := x + (rng.randf_range(-spread, spread) if count > 1 else 0.0)
			var pz := z + (rng.randf_range(-spread, spread) if count > 1 else 0.0)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc * rng.randf_range(0.8, 1.2)),
				world.ground_point(px, pz) - Vector3(0, 0.04, 0))
			if kind == &"bush":
				var id := "region_%d_%d_floorbush_%d_%d" % [key.x, key.y, i, c]
				world.spawn_scattered_resource(root, id, kind, mesh, xf)
				continue
			if not xfs.has(mesh):
				xfs[mesh] = []
			xfs[mesh].append(xf)
	var center := Vector3(origin.x + CHUNK * 0.5, 0, origin.y + CHUNK * 0.5)
	for mesh: Mesh in xfs:
		_multimesh(mesh, xfs[mesh], center, FERN_RANGE, root)


func _multimesh(mesh: Mesh, xfs: Array, center: Vector3, vis_range: float, root: Node3D) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		var xf: Transform3D = xfs[i]
		mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - center))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = center
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if vis_range == ROCK_RANGE \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var q := Settings.quality()
	mmi.visibility_range_end = ROCK_RANGE if vis_range == ROCK_RANGE else q.fern_range
	mmi.visibility_range_end_margin = 8.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(mmi)


func _scatter_decor(mask: Image) -> void:
	var sets := [
		[AssetLib.TREES[&"dead_trunk"], 45, 0.6, 1.4, true],
		[AssetLib.TREES[&"stump"], 35, 0.45, 0.7, true],
		[AssetLib.ROCKS[&"medium"], 80, 0.5, 1.2, true],
		[AssetLib.PLANTS[&"shrub"], 60, 2.0, 3.0, false],
	]
	var rock_paths: Array = AssetLib.ROCKS[&"medium"]
	var rock_meshes: Dictionary = {}
	for set: Array in sets:
		var placed := 0
		var tries := 0
		while placed < int(set[1]) and tries < int(set[1]) * 10:
			tries += 1
			var x := _rng.randf_range(ForestWorld.SPAWN.x - 360.0, ForestWorld.SPAWN.x + 360.0)
			var z := _rng.randf_range(ForestWorld.SPAWN.y - 360.0, ForestWorld.SPAWN.y + 360.0)
			if not _ok_ground(x, z) or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 9.0:
				continue
			if _rng.randf() > 0.25 + _mask_at(mask, x, z):
				continue
			var path: String = (set[0] as Array)[_rng.randi() % (set[0] as Array).size()]
			var sc := _rng.randf_range(set[2], set[3])
			var yaw := _rng.randf() * TAU
			var at := world.ground_point(x, z) + Vector3(0, -0.06, 0)
			if path in AssetLib.PLANTS[&"shrub"]:
				var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), at)
				world.spawn_scattered_resource(self, "scatter_bush_%03d" % placed, &"bush", AssetLib.mesh(path), xf)
				placed += 1
				continue
			if path in rock_paths:
				if not rock_meshes.has(path):
					rock_meshes[path] = AssetLib.mesh(path)
				var id := "scatter_rock_%03d" % placed
				var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), at)
				world.spawn_scattered_resource(self, id, &"rock", rock_meshes[path], xf)
				placed += 1
				continue
			var node := AssetLib.instance(path)
			node.scale = Vector3.ONE * sc
			node.rotation.y = yaw
			node.position = at
			if bool(set[4]):
				var body := StaticBody3D.new()
				body.collision_layer = 1
				body.collision_mask = 0
				if set[0] == AssetLib.TREES[&"dead_trunk"] or set[0] == AssetLib.TREES[&"stump"]:
					body.set_meta(&"wood", true)  # arrows and spears bite into it (ThrownSpear)
				body.position = node.position
				body.rotation = node.rotation
				node.position = Vector3.ZERO
				node.rotation = Vector3.ZERO
				body.add_child(node)
				var box := AssetLib.aabb(node)
				Graybox.add_shape(body, Graybox.box_shape(box.size * sc * 0.85), (box.position + box.size * 0.5) * sc)
				add_child(body)
			else:
				add_child(node)
			placed += 1
