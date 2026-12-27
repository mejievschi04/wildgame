class_name Vegetation
extends Node3D
## Streamed harvestable trees, plants and stones, with batched decorative ferns.

const CHUNK := 48.0
const BUILD_BUDGET_USEC := 2500
const TREE_BATCH_SIZE := 4
const LOAD_RADIUS := 2  # real (fellable) trees within ~100–170 m; FarForest impostors take over beyond
const FERN_DENSITY := 0.015
const FERN_RANGE := 75.0
const ROCK_RANGE := 160.0
## Floor bushes stay gatherable. Only the ones within BUSH_NEAR are real bodies; the rest are one
## MultiMesh per mesh, the same models. BUSH_FAR is wider so a bush does not flicker on the edge.
const BUSH_NEAR := 14.0
const BUSH_FAR := 20.0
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
var _bush_t := 0.0
const BERRY_CLUSTERS := 11   # on one fruiting bush, near (ResourceNode) and far
var _berry_mesh: Mesh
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
var _sapling_full: Dictionary = {}  # a sapling's LOD mesh -> the detailed model, drawn for SAPLING_NEAR
const SAPLING_NEAR := 22.0
var _log_mesh: Mesh
var _log_box := AABB()
var _active: Dictionary = {}
var _last_center := Vector2i(2147483647, 2147483647)
var _last_ahead := Vector2i(2147483647, 2147483647)
## Streaming looks this far ahead of the player's motion (s): the chunks it is walking into are queued (nearest to
## where it will be first) before it gets there. Never more than one chunk ahead.
const LOOKAHEAD := 1.5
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


func _process_work(delta: float) -> void:
	if not is_instance_valid(world) or not is_instance_valid(world.player):
		return
	_bush_t += delta
	if _bush_t >= 0.4:
		_bush_t = 0.0
		_refresh_floor_bushes()
	if not _build_steps.is_empty():
		_run_build_steps(false)
		return
	var v: Vector3 = world.player.velocity
	var lead := Vector2(v.x, v.z) * LOOKAHEAD
	_stream_near(Vector2(world.player.global_position.x, world.player.global_position.z), false, lead.limit_length(CHUNK))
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
## Streaming (not immediate): the window around where the player will be in LOOKAHEAD s is wanted too, queued from
## there outward; a chunk is let go only once it is a whole chunk outside the window (hysteresis: walking back and
## forth over a chunk border does not build and free the same row again and again).
func _stream_near(pos: Vector2, immediate := true, lead := Vector2.ZERO) -> void:
	if immediate:
		_run_build_steps(true)
		lead = Vector2.ZERO
	var center := Vector2i(floori(pos.x / CHUNK), floori(pos.y / CHUNK))
	var ahead := Vector2i(floori((pos.x + lead.x) / CHUNK), floori((pos.y + lead.y) / CHUNK))
	if center == _last_center and ahead == _last_ahead and (not immediate or (_queue.is_empty() and _unload_queue.is_empty())):
		return
	_last_center = center
	_last_ahead = ahead
	_queue.clear()
	_unload_queue.clear()
	var wanted := {}
	var keys: Array[Vector2i] = []
	for dz in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for dx in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			keys.append(center + Vector2i(dx, dz))
			if ahead != center:
				keys.append(ahead + Vector2i(dx, dz))
	for key: Vector2i in keys:
		if wanted.has(key):
			continue
		var origin := Vector2(key.x * CHUNK, key.y * CHUNK)
		if origin.x >= ForestWorld.PLAYABLE_X or origin.x + CHUNK <= -ForestWorld.PLAYABLE_X \
				or origin.y >= ForestWorld.PLAYABLE_Z or origin.y + CHUNK <= -ForestWorld.PLAYABLE_Z:
			continue
		wanted[key] = true
		if not _active.has(key):
			if immediate:
				_add_chunk(key, origin)
			else:
				_queue.append(key)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - ahead).length_squared() < (b - ahead).length_squared())
	for key: Vector2i in _active.keys():
		var off := key - center
		var keep := not immediate and maxi(absi(off.x), absi(off.y)) <= LOAD_RADIUS + 1
		if not wanted.has(key) and not keep:
			if immediate:
				_remove_chunk(key)
			else:
				_unload_queue.append(key)


func _remove_chunk(key: Vector2i) -> void:
	var root: Node3D = _active[key]
	var rocks := root.get_node_or_null("Outcrops") as OutcropRocks
	if rocks != null:
		world.shelve_streamed(rocks)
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


## While streaming (not an immediate build), each MultiMesh a step makes is its own later step: filling a
## MultiMesh of hundreds of plants is the slow part of a placement step, and as one piece it overran the frame budget.
var _streaming := false


func _run_build_steps(immediate: bool) -> void:
	var deadline := Time.get_ticks_usec() + BUILD_BUDGET_USEC
	_streaming = not immediate
	while not _build_steps.is_empty():
		var step: Callable = _build_steps.pop_front()
		var t_step := Time.get_ticks_usec()
		step.call()
		PerfMonitor.add_max(&"veg_step", Time.get_ticks_usec() - t_step, step.get_method())
		if not immediate and Time.get_ticks_usec() >= deadline:
			break
	_streaming = false


func _mask_at(mask: Image, x: float, z: float) -> float:
	var u := clampi(int((x / ForestWorld.SIZE + 0.5) * mask.get_width()), 0, mask.get_width() - 1)
	var v := clampi(int((z / ForestWorld.SIZE + 0.5) * mask.get_height()), 0, mask.get_height() - 1)
	return mask.get_pixel(u, v).r


## Placement only compares water distances up to 24 m. Cache the candidate
## rivers for the last square, including points generated over a tile edge.
const WATER_SEARCH := 25.0
var _water_key := Vector2i(2147483647, 2147483647)
var _water_rivers: Array = []


func _placement_water_distance(x: float, z: float, include_creeks := true) -> float:
	var key := Vector2i(floori(x / CHUNK), floori(z / CHUNK))
	if key != _water_key:
		_water_key = key
		var center := (Vector2(key) + Vector2.ONE * 0.5) * CHUNK
		_water_rivers = world.rivers_near_square(center, CHUNK * 0.5, WATER_SEARCH)
	var d := minf(WATER_SEARCH, world.distance_to_rivers(x, z, _water_rivers))
	return minf(d, world.creek_distance(x, z) + 7.0) if include_creeks else d


func _ok_ground(x: float, z: float) -> bool:
	var h := world.height_at(x, z)
	return h > 0.55 and h < 125.0 and world.normal_at(x, z).y > 0.86 \
		and ForestWorld.in_playable(x, z) and world.creek_distance(x, z) > 4.5 and not world.in_cave_cut(x, z, 2.0)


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
	_build_steps.append(_place_minerals.bind(key, origin, region, root, occupied))
	for strip in 4:
		_build_steps.append(_reed_beds.bind(key, origin, root, strip))
	if world.river_distance(cx, cz) < CHUNK * 1.65:
		_build_steps.append(_river_margin.bind(key, origin, root))
	var understory: Array[Vector2] = []
	for row in 6:
		_build_steps.append(_woodland_row.bind(key, origin, root, occupied, row, understory))
	_build_steps.append(_woodland_ferns.bind(key, origin, root, understory))


## Follow the actual shoreline. Use a separate seed so gathering and tree IDs stay stable.
func _river_margin(key: Vector2i, origin: Vector2, root: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, 7141))
	var reeds := []
	var grasses := []
	var shrubs := []
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		var points: Array = river.points
		if origin.y + CHUNK < points[0][0] or origin.y > points[-1][0]:
			continue
		var middle := ForestWorld.Layout.river_x(river, origin.y + CHUNK * 0.5)
		if absf(middle - origin.x - CHUNK * 0.5) > CHUNK * 2.0:
			continue
		for side: float in [-1.0, 1.0]:
			for patch in 6:
				var z := origin.y + (patch + rng.randf_range(0.1, 0.9)) * CHUNK / 6.0
				if z < points[0][0] or z > points[-1][0] or sin(z * 0.11 + side * 2.0) + rng.randf() < 0.12:
					continue
				var cx := ForestWorld.Layout.river_x(river, z)
				var x := cx + side * 4.0
				while absf(x - cx) < 38.0 and world.height_at(x, z) < 0.0:
					x += side * 1.25
				if x < origin.x or x >= origin.x + CHUNK or absf(x - cx) >= 38.0:
					continue
				if ForestWorld.cold_at(x, z) > 0.45 or world.in_settlement(x, z) or world.in_cave_cut(x, z, 12.0):
					continue
				var normal := world.normal_at(x, z)
				var along := Vector2(-normal.z, normal.x).normalized()
				for j in 17:
					var q := Vector2(x, z) + along * rng.randfn(0, 2.3)
					q.x += side * rng.randf_range(-1.8, 6.5)
					var p := world.ground_point(q.x, q.y)
					if p.y < -0.29 or p.y > 2.3 or world.normal_at(q.x, q.y).y < 0.82 or world.blocks_flora(q.x, q.y):
						continue
					var scale_factor := rng.randf_range(0.67, 1.35)
					var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale_factor), p - Vector3.UP * 0.055)
					if p.y < 0.14:
						reeds.append(xf)
					elif p.y > 0.5 and j % 4 == 0:
						shrubs.append(xf)
					else:
						grasses.append(xf)
	var center := Vector3(origin.x + CHUNK * 0.5, 0, origin.y + CHUNK * 0.5)
	_multimesh(_rushes(), reeds, center, FERN_RANGE, root)
	_multimesh(_grass_meshes[rng.randi() % _grass_meshes.size()], grasses, center, FERN_RANGE, root)
	_multimesh(_ground_prop_meshes[rng.randi() % _ground_prop_meshes.size()], shrubs, center, FERN_RANGE, root)


static var _reed_mesh: Mesh


# Bent, tapered leaves and russet seed heads. One shared tuft for every shoreline.
static func _rushes() -> Mesh:
	if _reed_mesh:
		return _reed_mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = 775
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true  # read as linear, the russet heads came out salmon pink
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.86
	st.set_material(mat)
	for i in 44:
		var dir := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		var foot := dir * rng.randf_range(0.02, 0.48)
		var side := dir.cross(Vector3.UP)
		var stalk := i % 16 == 0
		var h := rng.randf_range(1.1, 1.65) if stalk else rng.randf_range(0.42, 1.24)
		var bend := dir * (0.13 if stalk else rng.randf_range(0.2, 0.66))
		var color := Color("4c5c2a").lerp(Color("94803c"), rng.randf())
		var last := foot
		var width := 0.006 if stalk else 0.016
		for j in range(1, 5):
			var t := j * 0.25
			var tip := foot + Vector3.UP * h * t + bend * t * t
			var head := stalk and j == 4
			var w := 0.014 if head else width
			var end := w if stalk else 0.016 * (1.0 - t * t)
			for k in [0, 1, 2, 2, 1, 3]:
				var upper: bool = k >= 2
				var shade := 0.35 + 0.65 * (t if upper else t - 0.25)
				st.set_color(Color("55351f") if head else color.darkened(1.0 - shade))
				st.set_normal((dir + Vector3.UP * 0.65).normalized())
				st.add_vertex((tip if upper else last) + side * (end if upper else w) * (1.0 if k % 2 else -1.0))
			width = end
			last = tip
	_reed_mesh = st.commit()
	return _reed_mesh


func _reed_beds(key: Vector2i, origin: Vector2, root: Node3D, strip: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, 2844 + strip))
	var reeds := []
	for i in 28:
		var p := origin + Vector2(rng.randf(), (strip + rng.randf()) * 0.25) * CHUNK
		var h := world.height_at(p.x, p.y)
		if h < -0.35 or h > 0.36 or ForestWorld.cold_at(p.x, p.y) > 0.45:
			continue
		var normal := world.normal_at(p.x, p.y)
		var along := Vector2(-normal.z, normal.x).normalized()
		for j in range(-4, 5):
			var q := p + along * (j * 0.52) + Vector2(rng.randf(), rng.randf()) * 0.6
			var at := world.ground_point(q.x, q.y)
			if at.y < -0.48 or at.y > 0.48 or world.blocks_flora(q.x, q.y):
				continue
			var size := rng.randf_range(0.42, 0.97)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * size)
			reeds.append(Transform3D(basis, at - Vector3.UP * 0.08))
	if not reeds.is_empty():
		_multimesh(_rushes(), reeds, Vector3(origin.x, 0, origin.y), FERN_RANGE, root)


func _woodland_row(key: Vector2i, origin: Vector2, root: Node3D, occupied: Array[Vector2], row: int, understory: Array[Vector2]) -> void:
	if not is_instance_valid(root) or not root.is_inside_tree():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, ForestWorld.SEED + 8580 + row))
	for col in 6:
		var p := origin + Vector2(col + rng.randf_range(0.12, 0.88), row + rng.randf_range(0.12, 0.88)) * 8.0
		var h := world.height_at(p.x, p.y)
		var chance := FarForest.woodland_cover(p.x, p.y, h)
		var roll := rng.randf()
		var size := rng.randf_range(0.68, 1.42)
		var yaw := rng.randf() * TAU
		if roll >= chance or h > ForestWorld.treeline(p.x, p.y) or not ForestWorld.in_playable(p.x, p.y):
			continue
		if world.normal_at(p.x, p.y).y < 0.8 or world.in_settlement(p.x, p.y) or world.in_cave_cut(p.x, p.y, 6.0):
			continue
		if not world.is_scatter_site_free(p.x, p.y, 2.0) or _within_clearance(p.x, p.y, occupied):
			continue
		var id := "region_%d_%d_wood_%d" % [key.x, key.y, row * 6 + col]
		# Mixed waterside groves. Willow-sized trees at the gravel bars,
		# occasional emergent conifers and younger stands between them.
		var stand := 0.5 + 0.25 * sin(p.x * 0.097 + p.y * 0.13) + 0.25 * cos(p.y * 0.086)
		var sp := &"alder" if h < 1.8 or roll < 0.12 + 0.43 * stand else &"spruce"
		size *= lerpf(0.65, 1.14, stand)
		if h < 9.0:
			size *= lerpf(0.48, 1.0, smoothstep(1.0, 8.0, h))
		if roll < 0.055 and h > 3.5:
			size *= 1.42
		var climate := climate_tree(id, p.x, p.y, sp)
		if climate.is_empty():
			continue
		sp = climate[0]
		if world.spawn_region_resource(root, id, tree_kind(sp), p, size * float(climate[1]), yaw, sp):
			trees_loaded += 1
		occupied.append(p)
		if sp in [&"alder", &"spruce"] and h < 80.0 and ForestWorld.cold_at(p.x, p.y) < 0.35:
			understory.append(p)


# Shade plants around the new stands. Reuse two meshes per chunk to keep draw calls low.
func _woodland_ferns(key: Vector2i, origin: Vector2, root: Node3D, trees: Array[Vector2]) -> void:
	if trees.is_empty() or not is_instance_valid(root):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, 4775))
	var ferns := []
	var shrubs := []
	for tree in trees:
		var arc := rng.randf() * TAU
		for i in 6:
			var dir := Vector2.RIGHT.rotated(arc + rng.randf_range(-1.4, 1.4))
			var at := tree + dir * rng.randf_range(0.8, 3.5)
			var ground := world.ground_point(at.x, at.y)
			if ground.y < 0.38 or world.blocks_flora(at.x, at.y):
				continue
			var shrub := i == 0 or i == 4
			var sc := rng.randf_range(0.85, 1.55) if shrub else rng.randf_range(1.05, 1.85)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), ground - Vector3.UP * 0.05)
			if shrub:
				shrubs.append(xf)
			else:
				ferns.append(xf)
	var center := Vector3(origin.x + CHUNK * 0.5, 0.0, origin.y + CHUNK * 0.5)
	_multimesh(_fern_meshes[rng.randi() % _fern_meshes.size()], ferns, center, FERN_RANGE, root)
	_multimesh(_ground_prop_meshes[rng.randi() % _ground_prop_meshes.size()], shrubs, center, FERN_RANGE, root)


func _place_tree_batch(key: Vector2i, origin: Vector2, root: Node3D, occupied: Array[Vector2],
		species: StringName, tree_density: float, start: int, end: int) -> void:
	for i in range(start, end):
		var x := origin.x + _rng.randf() * CHUNK
		var z := origin.y + _rng.randf() * CHUNK
		if Vector2(x, z).distance_to(ForestWorld.SPAWN) < 135.0 or _placement_water_distance(x, z) < 20.0:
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
			if not ForestWorld.in_playable(at.x, at.y) or at.distance_to(ForestWorld.SPAWN) < 10.0:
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
	var prop_density := 0.0003 if region == &"meyra" else (0.0004 if region == &"kharum" else 0.00015)
	var prop_count := int(CHUNK * CHUNK * prop_density)
	for i in prop_count:
		var x := origin.x + _rng.randf() * CHUNK
		var z := origin.y + _rng.randf() * CHUNK
		if _placement_water_distance(x, z) < 11.0 or not _ok_ground(x, z) or _within_clearance(x, z, pile_positions) \
				or ForestWorld.jungle_at(x, z) > 0.5 or world.blocks_flora(x, z):
			continue
		var index := _rng.randi_range(0, _ground_prop_meshes.size() - 1)
		var scale := _rng.randf_range(0.7, 1.05)
		var prop_xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * scale),
			world.ground_point(x, z) - Vector3(0.0, 0.02, 0.0))
		var id := "region_%d_%d_shrub_%d" % [key.x, key.y, i]
		world.spawn_scattered_resource(root, id, &"shrub", _ground_prop_meshes[index], prop_xf)
	var n_fern := int(CHUNK * CHUNK * FERN_DENSITY)
	var chunk_j := ForestWorld.jungle_at(origin.x + CHUNK * 0.5, origin.y + CHUNK * 0.5)
	if region == &"meyra":
		n_fern = int(CHUNK * CHUNK * 0.018)
	if chunk_j > 0.45:
		n_fern = int(CHUNK * CHUNK * 0.012)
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
				or _within_clearance(x, z, pile_positions) or world.blocks_flora(x, z):
			continue
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.8, 1.3) * lerpf(1.0, 1.3, jg)),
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
## A MultiMesh per rock mesh and one static body of shared convex shapes per chunk (scree has none): a pick breaks the
## solid ones one at a time (OutcropRocks). Own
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
	var body := OutcropRocks.new()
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
		if not solid and world.blocks_flora(x, z):
			xf.basis = Basis.from_scale(Vector3.ZERO)
		xfs[mesh].append(xf)
		if solid:
			if not _convex.has(mesh):
				_convex[mesh] = _simple_hull(mesh)
			var hull := _convex[mesh] as ConvexPolygonShape3D
			if hull.points.size() < 4:
				hull = mesh.create_convex_shape(true, false)
				_convex[mesh] = hull
			var cs := CollisionShape3D.new()
			cs.shape = hull
			cs.transform = Transform3D(b.scaled(Vector3.ONE * sc), xf.origin - body.position)
			body.add_child(cs)
			body.add_rock(mesh, (xfs[mesh] as Array).size() - 1, xf)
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
		if not ForestWorld.in_playable(x, z, 4.0):
			continue
		var n := world.normal_at(x, z)
		var slope := 1.0 - n.y  # 0.05 ≈ 18°, 0.29 ≈ 45°
		if slope < 0.05 or rng.randf() > smoothstep(0.05, 0.2, slope):
			continue
		if world.height_at(x, z) < 1.5 or _placement_water_distance(x, z) < 6.0 or world.creek_distance(x, z) < 5.0 \
				or world.in_cave_cut(x, z, 6.0) or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 30.0:
			continue
		if not world.is_scatter_site_free(x, z, 2.5, false) or _within_clearance(x, z, occupied):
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
	# Broken shelves along the water and isolated weathered crags on gentle slopes.
	# Separate seed keeps the original outcrops and resource ids fixed.
	rng.seed = hash(Vector3i(key.x, key.y, ForestWorld.SEED + 8021))
	var crags := 0
	var shelves := 0
	for attempt in 54:
		var p := origin + Vector2(rng.randf(), rng.randf()) * CHUNK
		var h := world.height_at(p.x, p.y)
		var shore := h > -0.75 and h < 0.85
		if shore:
			if shelves >= 5:
				continue
		elif crags >= 1 or h < 1.0 or h > 180.0 or attempt > 7:
			continue
		var local := p - ForestWorld.SPAWN
		if local.length() < 13.0 or (local.x > 0.0 and local.x < 50.0 and absf(local.y) < 5.0):
			continue
		if not ForestWorld.in_playable(p.x, p.y, 6.0) or world.in_cave_cut(p.x, p.y, 8.0) or world.in_settlement(p.x, p.y):
			continue
		var n := world.normal_at(p.x, p.y)
		if n.y < 0.72 or not world.is_scatter_site_free(p.x, p.y, 3.5, false) or _within_clearance(p.x, p.y, occupied):
			continue
		if shore:
			shelves += 1
		else:
			crags += 1
		var axis := Vector2(-n.z, n.x).normalized()
		var span := rng.randf_range(1.5, 3.5) if shore else rng.randf_range(3.0, 6.0)
		for j in range(-2, 3):
			var q := p + axis * (span * 0.43 * j) + Vector2(rng.randf(), rng.randf()) * 0.7
			if not world.is_scatter_site_free(q.x, q.y, 1.5, false) or _within_clearance(q.x, q.y, occupied):
				continue
			var m: Mesh = bigs[rng.randi() % bigs.size()]
			var sc := span * (1.0 - 0.34 * absf(j)) / maxf(m.get_aabb().size.x, 0.1)
			put.call(m, q.x, q.y, n, sc, rng.randf_range(0.22, 0.45), 0.65, true)
		occupied.append(p)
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
		body.drawn[mesh] = mm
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
		body.settle(world, "region_%d_%d_outcrops" % [key.x, key.y])
	else:
		body.free()


## The solid rocks of one chunk's outcrops. Each child shape is one rock; the arrays run in the same order and say
## which MultiMesh instance draws it and how many blows it still takes. Only struck rocks are saved, by their place.
class OutcropRocks extends StaticBody3D:
	const MOST_BLOWS := 12
	const BROKEN := 0

	var save_id := ""
	var drawn: Dictionary = {}  # Mesh -> MultiMesh
	var _world: ForestWorld
	var _meshes: Array[Mesh] = []
	var _instances := PackedInt32Array()
	var _left := PackedByteArray()
	var _struck: Dictionary = {}  # rock index -> true

	func add_rock(mesh: Mesh, instance: int, xf: Transform3D) -> void:
		_meshes.append(mesh)
		_instances.append(instance)
		_left.append(RockBreak.blows(mesh.get_aabb().size * xf.basis.get_scale(), MOST_BLOWS))

	func settle(w: ForestWorld, id: String) -> void:
		_world = w
		save_id = id
		add_to_group("interactable")
		add_to_group("persistent")
		w.register_streamed(self)

	func rock_count() -> int:
		return _meshes.size()

	func blows_left(rock: int) -> int:
		return _left[rock]

	## The rock the player's ray is on, or -1.
	func aimed(player: Node) -> int:
		var ray := player.get("ray") as RayCast3D
		if ray == null or not ray.is_colliding() or ray.get_collider() != self:
			return -1
		return _rock_of(ray.get_collider_shape())

	func _rock_of(shape: int) -> int:
		var part := shape_owner_get_owner(shape_find_owner(shape)) as Node
		return part.get_index() if part != null else -1

	func get_display_name() -> String:
		return Loc.t("NODE_ROCK")

	func get_interactions(player: Node) -> Array:
		var rock := aimed(player)
		if rock < 0 or _left[rock] == BROKEN:
			return []
		var hand: ItemStack = player.inventory.hand
		var ok := hand != null and hand.get_data().has_tag(RockBreak.TOOL)
		return [{"action": &"primary_action", "text": Loc.t("ACT_HIT_ROCK") if ok else Loc.t("NEED_TOOL_PICK"),
			"hold": 0.0, "enabled": ok, "swing": true}]

	func perform_interaction(_player: Node, _action: StringName) -> void:
		pass

	func on_hit(player: Node, item: ItemData) -> bool:
		var shape: Variant = player.get("blow_shape")
		return hit_rock(_rock_of(int(shape)) if shape is int and int(shape) >= 0 else aimed(player), player, item)

	func hit_rock(rock: int, player: Node, item: ItemData) -> bool:
		if rock < 0 or rock >= _left.size() or _left[rock] == BROKEN:
			return false
		if item == null or not item.has_tag(RockBreak.TOOL):
			Events.toast(Loc.t("NEED_TOOL_PICK"), &"warn")
			return false
		var blows := mini(RockBreak.force(item), _left[rock])
		_left[rock] -= blows
		_struck[rock] = true
		RockBreak.pay(player, blows, _left[rock] == BROKEN)
		var shape := get_child(rock) as CollisionShape3D
		var box := _meshes[rock].get_aabb()
		var middle := shape.global_transform * box.get_center()
		if _left[rock] == BROKEN:
			_remove_rock(rock)
			RockBreak.shatter(self, middle, box.size * shape.global_basis.get_scale())
		else:
			RockBreak.strike(self, RockBreak.contact(player, self, middle), player)
		return true

	func _remove_rock(rock: int) -> void:
		(drawn[_meshes[rock]] as MultiMesh).set_instance_transform(_instances[rock], Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		(get_child(rock) as CollisionShape3D).set_deferred("disabled", true)

	func _place_key(rock: int) -> String:
		var at := (get_child(rock) as CollisionShape3D).position
		return "%d_%d" % [roundi(at.x * 10.0), roundi(at.z * 10.0)]

	func get_save_id() -> String:
		return save_id

	func is_modified() -> bool:
		return not _struck.is_empty()

	func save_state() -> Dictionary:
		var rocks := {}
		for rock: int in _struck:
			rocks[_place_key(rock)] = _left[rock]
		return {"rocks": rocks}

	func load_state(d: Dictionary) -> void:
		var rocks: Dictionary = d.get("rocks", {})
		if rocks.is_empty():
			return
		for rock in _left.size():
			var key := _place_key(rock)
			if rocks.has(key):
				_left[rock] = clampi(int(rocks[key]), BROKEN, _left[rock])
				_struck[rock] = true
				if _left[rock] == BROKEN:
					_remove_rock(rock)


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
		if not _ok_tree_ground(x, z) or _placement_water_distance(x, z) < 8.0 \
				or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 25.0:
			continue
		var tn := ForestWorld.tundra_at(x, z)
		var f := maxf(_mask_at(world.forest_mask, x, z), smoothstep(0.35, 0.8, FarForest.grove_at(x, z)))
		var edge := smoothstep(0.08, 0.35, f) * (1.0 - smoothstep(0.6, 0.95, f))  # the light-filled margin
		var inside := smoothstep(0.5, 0.9, f)
		var roll := rng.randf()
		var what := &""
		var bush_t := 0.02 + edge * 0.28 + inside * 0.12
		if roll < bush_t * 0.2:
			what = &"bush"
		elif roll < bush_t:
			continue  # a bush here and there: more and the forest floor reads as one hedge you can't see or walk through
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
				var sc := rng.randf_range(0.6, 0.95) * lerpf(1.0, 0.42, maxf(tn, ForestWorld.taiga_at(x, z)))  # dwarf shrubs where the wind crops them
				var id := "region_%d_%d_underbush_%d" % [key.x, key.y, i]
				var bxf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), ground - Vector3(0, 0.05, 0))
				var bmesh: Mesh = bush_pick[rng.randi() % 2]
				# One in four can be picked by hand (fibre, berries); the rest are undergrowth you can only cut with a
				# blade, so not every bush asks to be gathered.
				world.spawn_scattered_resource(root, id, &"bush" if hash(id) % 4 == 0 else &"shrub", bmesh, bxf)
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
						var lp := AssetLib.lod_path(path)  # young trees are small: the far LOD is detail enough past a few strides
						var m := AssetLib.mesh(lp if lp != "" else path)
						if lp != "":
							_sapling_full[m] = AssetLib.mesh(path)  # ...but its big cards are blotches up close
						list.append(m)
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
	var by_cell := {}  # [mesh, DRAW_CELL] -> transforms (see _multimesh: per-cell culling and LOD)
	for mesh: Mesh in xfs.keys():
		for t: Transform3D in xfs[mesh]:
			var ck := [mesh, _draw_cell(t.origin)]
			if not by_cell.has(ck):
				by_cell[ck] = []
			(by_cell[ck] as Array).append(t)
	for ck: Array in by_cell:
		var mesh: Mesh = ck[0]
		var list: Array = by_cell[ck]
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
		# Sapling cards used to draw out to 110 m. Past the ferns they were a second forest of triangles
		# (the spruce stand); the real trunks carry the wood further, and a young tree is lost in them.
		var leaf_far := maxf(float(Settings.quality().fern_range), SAPLING_NEAR + 8.0)
		mmi.visibility_range_end = leaf_far if leafy else SAPLING_RANGE
		mmi.visibility_range_end_margin = 10.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(mmi)
		if _sapling_full.has(mesh):
			# the same saplings near by, in the detailed model; the LOD copy takes over past SAPLING_NEAR
			mmi.visibility_range_begin = SAPLING_NEAR
			mmi.visibility_range_begin_margin = 4.0
			var near := MultiMeshInstance3D.new()
			var nmm := MultiMesh.new()
			nmm.transform_format = MultiMesh.TRANSFORM_3D
			nmm.mesh = _sapling_full[mesh]
			nmm.instance_count = mm.instance_count
			for j in mm.instance_count:
				nmm.set_instance_transform(j, mm.get_instance_transform(j))
			near.multimesh = nmm
			near.position = center
			near.material_overlay = mmi.material_overlay
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			near.visibility_range_end = SAPLING_NEAR
			near.visibility_range_end_margin = 4.0
			near.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			root.add_child(near)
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
		if not ForestWorld.in_playable(at.x, at.y):
			continue
		if _placement_water_distance(at.x, at.y) < 8.0 or not _ok_ground(at.x, at.y) \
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
		if rng.randf() > g * g or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 135.0 or _placement_water_distance(x, z) < 20.0:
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
		var mesh: Mesh = _rock_meshes[k]
		var sz := mesh.get_aabb().size * sc
		var boulder := solid or maxf(sz.x, sz.z) >= 1.05
		var kind := &"rock" if boulder else &"loose_stone"
		world.spawn_scattered_resource(root, id, kind, mesh, Transform3D(basis.scaled(Vector3.ONE * sc), at))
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
		if h < -0.9 or h > 1.0 or not ForestWorld.in_playable(x, z):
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
			if not ForestWorld.in_playable(at.x, at.y):
				continue
			var rd := _placement_water_distance(at.x, at.y)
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


## Coal, native copper, silver, placer gold and the odd crystal, lying in gravel. Own RNG, and it runs after the
## chunk's other steps, so tree, flint and plant ids stay where they were. Nothing here is broken out of bedrock.
const MINERAL_MIN_FROM_SPAWN := 260.0
const MINERAL_RIVER := {
	&"coal_seam": 0.42, &"copper_nugget": 0.16, &"gold_nugget": 0.22, &"diamond_crystal": 0.03,
}
const MINERAL_REGION := {
	&"kharum": {&"coal_seam": 0.28, &"copper_nugget": 0.45, &"silver_flake": 0.14, &"diamond_crystal": 0.05},
	&"canyon": {&"coal_seam": 0.35, &"copper_nugget": 0.3, &"silver_flake": 0.08, &"diamond_crystal": 0.06},
	&"sakhal": {&"silver_flake": 0.22, &"copper_nugget": 0.12, &"diamond_crystal": 0.04, &"coal_seam": 0.1},
	&"tundra": {&"silver_flake": 0.12, &"copper_nugget": 0.1, &"coal_seam": 0.12},
	&"ilmar": {&"coal_seam": 0.22, &"copper_nugget": 0.1},
	&"steppe": {&"gold_nugget": 0.1, &"copper_nugget": 0.06},
	&"aruun": {&"gold_nugget": 0.1, &"copper_nugget": 0.08},
	&"swamp": {&"coal_seam": 0.2},
}


func _place_minerals(key: Vector2i, origin: Vector2, region: StringName, root: Node3D, occupied: Array[Vector2]) -> void:
	var center := origin + Vector2(CHUNK, CHUNK) * 0.5
	if center.distance_to(ForestWorld.SPAWN) < MINERAL_MIN_FROM_SPAWN:
		return
	var r := RandomNumberGenerator.new()
	r.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 5903)))
	var wants: Array[Dictionary] = []
	for kind: StringName in MINERAL_RIVER:
		if r.randf() < float(MINERAL_RIVER[kind]):
			wants.append({"kind": kind, "river": true})
	var table: Dictionary = MINERAL_REGION.get(region, {})
	for kind: StringName in table:
		if r.randf() < float(table[kind]):
			wants.append({"kind": kind, "river": false})
	var n := 0
	for want: Dictionary in wants:
		var kind := StringName(want.kind)
		var river := bool(want.river)
		for _attempt in 12:
			var at := origin + Vector2(r.randf_range(2.0, CHUNK - 2.0), r.randf_range(2.0, CHUNK - 2.0))
			if not ForestWorld.in_playable(at.x, at.y) or world.in_cave_cut(at.x, at.y, 3.0):
				continue
			var h := world.height_at(at.x, at.y)
			if h <= 0.55:
				continue
			var slope := world.normal_at(at.x, at.y).y
			var wd := _placement_water_distance(at.x, at.y)
			if river:
				if wd < 6.0 or wd > 22.0 or slope < 0.82:
					continue
			elif wd < 8.0 or slope < 0.7 or h < 2.0:
				continue
			if not world.is_scatter_site_free(at.x, at.y, 1.6) or _within_clearance(at.x, at.y, occupied):
				continue
			occupied.append(at)
			world.spawn_region_resource(root, "region_%d_%d_%s_%d" % [key.x, key.y, kind, n], kind, at,
				r.randf_range(0.85, 1.15), r.randf() * TAU)
			n += 1
			break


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
			if not ForestWorld.in_playable(at.x, at.y):
				continue
			var rd := _placement_water_distance(at.x, at.y)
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
		and ForestWorld.in_playable(x, z) and world.creek_distance(x, z) > 5.5 and not world.in_cave_cut(x, z, 4.0)


## The forest's lower storey, as in The Forest, Far Cry Primal and RDR2, where the eye never sees far between the
## trunks: bushes, nettles and weeds, patches of flowering ground cover, saplings and roots, thickest at the forest's
## edge and in its clearings, sparser in the deep shade. Decorative MultiMeshes (CC0 Poly Haven models, AssetLib.PLANTS);
## own RNG, so the chunk's resources and save ids stay where they were.
const FLOOR_TRIES := 420
static var _floor_meshes: Dictionary = {}   # kind -> Array[Mesh]


## While streaming this step is resumable: it works for at most FLOOR_SLICE_USEC, then queues its own continuation
## (same RNG, same tries, so the same plants and ids as one uninterrupted run). Measured whole, it took 140–150 ms
## a chunk: one dropped frame of that length every chunk crossed in the woods.
const FLOOR_SLICE_USEC := 2000


func _place_forest_floor(key: Vector2i, origin: Vector2, root: Node3D, occupied: Array[Vector2], st := {}) -> void:
	if not is_instance_valid(root) or not root.is_inside_tree():
		return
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
	if st.is_empty():
		var seeded := RandomNumberGenerator.new()
		seeded.seed = int(hash(Vector3i(key.x, key.y, ForestWorld.SEED + 7717)))
		st.rng = seeded
		st.xfs = {}   # Mesh -> Array[Transform3D]
		st.bushes = []
		st.i = 0
	var rng: RandomNumberGenerator = st.rng
	var xfs: Dictionary = st.xfs
	var bushes: Array = st.bushes
	var t0 := Time.get_ticks_usec()
	while st.i < FLOOR_TRIES:
		if _streaming and Time.get_ticks_usec() - t0 > FLOOR_SLICE_USEC:
			_build_steps.push_front(_place_forest_floor.bind(key, origin, root, occupied, st))
			return
		var i: int = st.i
		st.i += 1
		var x := origin.x + rng.randf() * CHUNK
		var z := origin.y + rng.randf() * CHUNK
		# Draw before filtering to preserve resource IDs in every climate.
		var chance := rng.randf()
		var climate := ForestWorld._biome(ForestWorld._biome_a, x, z)
		if climate.r > 0.4 or climate.a > 0.5 or climate.b > 0.3:
			continue
		var cover := ForestWorld._biome(ForestWorld._biome_b, x, z)
		if cover.g > 0.5:
			continue
		var f := maxf(_mask_at(world.forest_mask, x, z), smoothstep(0.35, 0.8, FarForest.grove_from_biomes(x, z, climate, cover)))
		var edge := smoothstep(0.05, 0.3, f) * (1.0 - 0.45 * smoothstep(0.6, 0.95, f))
		# Creek distance has a +7 m
		# offset in water_distance, so only the rivers can be within 6 m.
		if chance > edge \
				or Vector2(x, z).distance_to(ForestWorld.SPAWN) < 30.0 or not _ok_ground(x, z) \
				or _within_clearance(x, z, occupied) or world.in_settlement(x, z) or world.in_glade(x, z, 0.8) or _placement_water_distance(x, z, false) < 6.0:
			continue
		var roll := rng.randf()
		var kind: StringName
		var sc: float
		var jg := climate.g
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
			if world.blocks_flora(px, pz):
				continue
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc * rng.randf_range(0.8, 1.2)),
				world.ground_point(px, pz) - Vector3(0, 0.04, 0))
			if kind == &"bush":
				# Same plant as before, but not a StaticBody until the player is close enough to pick it.
				# A few thousand of those bodies were most of the scene tree at spawn.
				var id := "region_%d_%d_floorbush_%d_%d" % [key.x, key.y, i, c]
				bushes.append({
					"id": id, "mesh": mesh, "xf": xf,
					"fruit": absi(hash(id + "fruit")) % 4 == 0,
					"suppressed": false, "mode": -1,
				})
				continue
			if not xfs.has(mesh):
				xfs[mesh] = []
			xfs[mesh].append(xf)
	var center := Vector3(origin.x + CHUNK * 0.5, 0, origin.y + CHUNK * 0.5)
	var small: Array = _floor_meshes[&"nettle"] + _floor_meshes[&"weed"] + _floor_meshes[&"flowers"]
	for mesh: Mesh in xfs:
		_multimesh(mesh, xfs[mesh], center, SMALL_RANGE if mesh in small else FERN_RANGE, root)
	_commit_floor_bushes(root, bushes, center)
	_refresh_chunk_bushes(root)


## One MultiMesh per bush model, plus one for the berries on the fruiting quarter. The gather body is created later.
func _commit_floor_bushes(root: Node3D, bushes: Array, center: Vector3) -> void:
	if bushes.is_empty():
		return
	var by_mesh := {}   # [mesh, cell] -> records: one MultiMesh per model per DRAW_CELL (see _multimesh)
	for rec: Dictionary in bushes:
		var k := [rec.mesh, _draw_cell((rec.xf as Transform3D).origin)]
		if not by_mesh.has(k):
			by_mesh[k] = []
		(by_mesh[k] as Array).append(rec)
	var draw := float(Settings.quality().fern_range) + 10.0
	for k: Array in by_mesh:
		var mesh: Mesh = k[0]
		var list: Array = by_mesh[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			var rec: Dictionary = list[i]
			var xf: Transform3D = rec.xf
			var local := Transform3D(xf.basis, xf.origin - center)
			mm.set_instance_transform(i, local)
			rec.local = local
			rec.i = i
			rec.mm = mm
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = center
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = draw
		mmi.visibility_range_end_margin = 8.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.set_meta(&"floor_bush", true)
		root.add_child(mmi)
	var berries := _load_berry_mesh()
	var fruiting: Array = []
	for rec: Dictionary in bushes:
		if rec.fruit:
			fruiting.append(rec)
	if berries != null and not fruiting.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = berries
		mm.instance_count = fruiting.size() * BERRY_CLUSTERS
		var n := 0
		for rec: Dictionary in fruiting:
			var locals: Array[Transform3D] = []
			var xf: Transform3D = rec.xf
			var s := xf.basis.get_scale().x
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(str(rec.id) + "berries")
			for _i in BERRY_CLUSTERS:
				var a := rng.randf() * TAU
				var rad := rng.randf_range(0.12, 0.58) * s
				var at := Vector3(cos(a) * rad, rng.randf_range(0.2, 0.62) * s, sin(a) * rad)
				# drawn in the order ResourceNode._add_berries draws them: walking up must not move a berry
				var tilt := Vector3(rng.randf_range(-0.35, 0.35), 0.0, 0.0)
				var yaw := rng.randf() * TAU
				tilt.z = rng.randf_range(-0.45, 0.45)
				var scl := rng.randf_range(1.0, 1.4) * s
				var local := Transform3D(Basis.from_euler(Vector3(tilt.x, yaw, tilt.z)).scaled(Vector3.ONE * scl), xf.origin + at - center)
				mm.set_instance_transform(n, local)
				locals.append(local)
				n += 1
			rec.berry_mm = mm
			rec.berry_i = n - BERRY_CLUSTERS
			rec.berry_locals = locals
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = center
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = minf(draw, 35.0)  # specks of red past that
		mmi.visibility_range_end_margin = 8.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.set_meta(&"floor_bush", true)
		root.add_child(mmi)
	root.set_meta(&"floor_bushes", bushes)


func _load_berry_mesh() -> Mesh:
	if _berry_mesh != null:
		return _berry_mesh
	var path := AssetLib.item_model_path(&"berries")
	if path == "":
		return null
	_berry_mesh = AssetLib.coarse_mesh(path, 240)  # a berry is a few centimetres: its 2000-triangle scan is wasted
	return _berry_mesh


func _refresh_floor_bushes() -> void:
	for chunk in get_children():
		if chunk is Node3D:
			_refresh_chunk_bushes(chunk)


func _refresh_chunk_bushes(chunk: Node3D) -> void:
	if not is_instance_valid(world) or not is_instance_valid(world.player):
		return
	if not chunk.has_meta(&"floor_bushes"):
		return
	var at := (world.player as Node3D).global_position
	var bushes: Array = chunk.get_meta(&"floor_bushes")
	for rec: Dictionary in bushes:
		_sync_floor_bush(chunk, rec, at)


func _sync_floor_bush(chunk: Node3D, rec: Dictionary, at: Vector3) -> void:
	var xf: Transform3D = rec.xf
	var dist := Vector2(at.x, at.z).distance_to(Vector2(xf.origin.x, xf.origin.z))
	var id := str(rec.id)
	var node := world.resource_by_id(id)
	var near := dist <= BUSH_NEAR or (node != null and dist <= BUSH_FAR)
	# Far bushes already on screen, and not waiting to regrow, do not need another pass.
	# A floor placed on them sets "suppressed" directly; regrowth clears the saved state.
	if not near and not bool(rec.suppressed) and node == null \
			and int(rec.mode) >= 1 and int(rec.mode) <= 2 and world.scattered_state(id).is_empty():
		return
	if near and node == null and not bool(rec.suppressed) and not world.blocks_flora(xf.origin.x, xf.origin.z):
		world.spawn_scattered_resource(chunk, id, &"bush", rec.mesh, xf)
		node = world.resource_by_id(id)
	elif node != null and not near:
		world.shelve_scattered(node)
		node = null
	var state := world.scattered_state(id)
	var show_bush := not bool(rec.suppressed) and node == null and not bool(state.get("cut", false))
	var show_berries := show_bush and bool(rec.fruit) and int(state.get("r", 1)) > 0
	var mode := 3 if node != null else (2 if show_berries else (1 if show_bush else 0))
	if int(rec.mode) == mode:
		return
	rec.mode = mode
	var mm: MultiMesh = rec.mm
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), (rec.local as Transform3D).origin)
	mm.set_instance_transform(int(rec.i), rec.local if show_bush else hidden)
	if rec.has("berry_mm") and rec.berry_mm != null:
		var bmm: MultiMesh = rec.berry_mm
		var locals: Array = rec.berry_locals
		for k in locals.size():
			var local: Transform3D = locals[k]
			bmm.set_instance_transform(int(rec.berry_i) + k, local if show_berries else Transform3D(Basis.from_scale(Vector3.ZERO), local.origin))


func _suppress_floor_bushes(chunk: Node, xform: Transform3D, half: Vector2, min_y: float, max_y: float) -> void:
	var bushes: Array = chunk.get_meta(&"floor_bushes")
	for rec: Dictionary in bushes:
		var xf: Transform3D = rec.xf
		if _on_pad(xform, half, xf.origin, min_y, max_y):
			rec.suppressed = true
			rec.mode = -1
	if is_instance_valid(world) and is_instance_valid(world.player):
		var at := (world.player as Node3D).global_position
		for rec: Dictionary in bushes:
			if rec.suppressed:
				_sync_floor_bush(chunk as Node3D, rec, at)


## Ground plants are drawn per DRAW_CELL, not per 48 m chunk. Godot culls a MultiMesh and picks its mesh LOD as one
## piece, by its nearest point: a chunk with one corner at the player drew a few hundred head-high bushes and ferns
## at full detail out past 100 m (most of the GPU time in the forest). Cells let each patch take its own LOD.
const DRAW_CELL := 16.0
## Knee-high plants (nettles, weeds, flowers) are lost in the grass and the trunks past ~60 % of the fern range.
const SMALL_RANGE := -1.0


static func _draw_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / DRAW_CELL), floori(p.z / DRAW_CELL))


func _multimesh(mesh: Mesh, xfs: Array, center: Vector3, vis_range: float, root: Node3D) -> void:
	if xfs.is_empty():
		return
	var cells := {}
	for xf: Transform3D in xfs:
		var c := _draw_cell(xf.origin)
		if not cells.has(c):
			cells[c] = []
		(cells[c] as Array).append(xf)
	for c: Vector2i in cells:
		if _streaming:
			# (no RNG in there: deferring it leaves every later placement and id where it was)
			_build_steps.push_front(func() -> void:
				if is_instance_valid(root) and root.is_inside_tree():
					_multimesh_cell(mesh, cells[c], center, vis_range, root))
		else:
			_multimesh_cell(mesh, cells[c], center, vis_range, root)


func _multimesh_cell(mesh: Mesh, xfs: Array, center: Vector3, vis_range: float, root: Node3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		var xf: Transform3D = xfs[i]
		if vis_range != ROCK_RANGE and GroundDig.in_hole(xf.origin.x, xf.origin.z, 1.15):
			xf.basis = Basis.from_scale(Vector3.ZERO)
		mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - center))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = center
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if vis_range == ROCK_RANGE \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var q := Settings.quality()
	mmi.visibility_range_end = ROCK_RANGE if vis_range == ROCK_RANGE else 		(float(q.fern_range) * 0.6 if vis_range == SMALL_RANGE else float(q.fern_range))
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
				world.spawn_scattered_resource(self, "scatter_bush_%03d" % placed, &"shrub", AssetLib.mesh(path), xf)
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


## Drop decorative meshes and loose collision (logs, rocks) sitting on a building pad.
## Harvestable nodes are removed by ForestWorld.clear_life; they are not touched here.
func cull_pad(xform: Transform3D, half: Vector2, min_y: float = -1.0e8, max_y: float = 1.0e8) -> void:
	var gone: Array[Node] = []
	for chunk in get_children():
		if not chunk is Node3D:
			continue
		# Loose props parented on the vegetation root (stumps, dead trunks), not whole chunks.
		if (chunk is StaticBody3D or chunk is MeshInstance3D) and _on_pad(xform, half, (chunk as Node3D).global_position, min_y, max_y):
			gone.append(chunk)
			continue
		if chunk is MultiMeshInstance3D:
			_cull_multimesh(chunk as MultiMeshInstance3D, xform, half, min_y, max_y)
			continue
		if (chunk as Node).has_meta(&"floor_bushes"):
			_suppress_floor_bushes(chunk, xform, half, min_y, max_y)
		for child in (chunk as Node).get_children():
			if child is ResourceNode:
				continue
			if child is MultiMeshInstance3D:
				if (child as Node).has_meta(&"floor_bush"):
					continue
				_cull_multimesh(child as MultiMeshInstance3D, xform, half, min_y, max_y)
				continue
			if child is Node3D and _on_pad(xform, half, (child as Node3D).global_position, min_y, max_y):
				gone.append(child)
	for n in gone:
		n.queue_free()


## The ground round `spots` was dug: the small plants there go down with it by moved(x, z), those in a hole are gone.
func settle(spots: Array[Vector2], reach: float, moved: Callable) -> void:
	var player_at: Vector3 = (world.player as Node3D).global_position if is_instance_valid(world.player) else Vector3.ZERO
	for chunk in get_children():
		if chunk.has_meta(&"floor_bushes"):
			for rec: Dictionary in chunk.get_meta(&"floor_bushes"):
				var o: Vector3 = (rec.xf as Transform3D).origin
				var flat := Vector2(o.x, o.z)
				if not spots.any(func(s: Vector2) -> bool: return s.distance_to(flat) < reach):
					continue
				var down := Vector3(0.0, float(moved.call(o.x, o.z)), 0.0)
				rec.xf = Transform3D((rec.xf as Transform3D).basis, o + down)
				rec.local = Transform3D((rec.local as Transform3D).basis, (rec.local as Transform3D).origin + down)
				if rec.has("berry_locals"):
					var berries: Array = rec.berry_locals
					for i in berries.size():
						berries[i] = Transform3D((berries[i] as Transform3D).basis, (berries[i] as Transform3D).origin + down)
				if GroundDig.in_hole(o.x, o.z, 1.3):
					rec.suppressed = true
				rec.mode = -1   # drawn again where it stands now
				_sync_floor_bush(chunk as Node3D, rec, player_at)
		for mmi: Node in [chunk] + chunk.get_children():
			if not mmi is MultiMeshInstance3D or mmi.has_meta(&"floor_bush") or (mmi as MultiMeshInstance3D).multimesh == null \
					or (mmi as MultiMeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				continue   # what casts a shadow is a rock or a log: it lies where it is, with its collision
			var mi := mmi as MultiMeshInstance3D
			var box := mi.global_transform * mi.get_aabb()
			var over := Rect2(box.position.x, box.position.z, box.size.x, box.size.z).grow(reach)
			var near := spots.filter(func(s: Vector2) -> bool: return over.has_point(s))
			if near.is_empty():
				continue
			for i in mi.multimesh.instance_count:
				var xf := mi.multimesh.get_instance_transform(i)
				var p := mi.global_transform * xf.origin
				var close := false
				for s: Vector2 in near:
					if absf(p.x - s.x) < reach and absf(p.z - s.y) < reach:
						close = true
						break
				if not close:
					continue
				if GroundDig.in_hole(p.x, p.z, 1.15):
					xf.basis = Basis.from_scale(Vector3.ZERO)
				xf.origin.y += float(moved.call(p.x, p.z))
				mi.multimesh.set_instance_transform(i, xf)


## People have been about here for a while: the undergrowth is trodden down until this ground is planted afresh.
func tread(at: Vector3, r: float) -> void:
	for chunk in get_children():
		if chunk.has_meta(&"floor_bushes"):
			_suppress_floor_bushes(chunk, Transform3D(Basis(), at), Vector2(r, r), -1.0e8, 1.0e8)


func _on_pad(xform: Transform3D, half: Vector2, p: Vector3, min_y: float, max_y: float) -> bool:
	if p.y < min_y or p.y > max_y:
		return false
	var local := xform.affine_inverse() * p
	return absf(local.x) <= half.x + 0.45 and absf(local.z) <= half.y + 0.45


func _cull_multimesh(mmi: MultiMeshInstance3D, xform: Transform3D, half: Vector2, min_y: float, max_y: float) -> void:
	var mm := mmi.multimesh
	if mm == null or mm.instance_count == 0:
		return
	var keep: Array[Transform3D] = []
	var dropped := false
	for i in mm.instance_count:
		var xf := mm.get_instance_transform(i)
		if _on_pad(xform, half, mmi.global_transform * xf.origin, min_y, max_y):
			dropped = true
		else:
			keep.append(xf)
	if not dropped:
		return
	var next := MultiMesh.new()
	next.transform_format = MultiMesh.TRANSFORM_3D
	next.mesh = mm.mesh
	next.instance_count = keep.size()
	for i in keep.size():
		next.set_instance_transform(i, keep[i])
	mmi.multimesh = next
