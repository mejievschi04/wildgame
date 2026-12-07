class_name CaveSystem
extends Node3D
## The underground: every baked cave (world/cave/defs/*.tres → UndergroundCave), and what the rest of the world
## asks of it. Built in ForestWorld._ready before the scatter (so trees keep off the openings); each cave streams
## its own meshes in when the camera comes near.
##
## Each frame it follows the camera and the player:
##  · `underground` (0 under the sky … 1 deep in), smoothed, which DayNight reads to darken the sky's ambient,
##    thin the fog and drop the sun where no sky can be seen, and the eye's slow adaptation to the dark;
##  · the room the camera is in (CaveAudio sets the reverb and the beds from it);
##  · the first time the player walks in: the journal, the map.
## Heavy outside scenery (far forest, birds) is hidden while the camera is deep, where no opening shows it.

const DEFS_DIR := "res://world/cave/defs"
## Outside scenery hidden while the camera is in a room with no opening in sight (a few big nodes: cheap to toggle).
const FAR_NODES: Array[StringName] = [&"FarForest", &"Backdrop", &"Birds", &"MeadowGrass", &"AtmosphereFX", &"Vegetation", &"Cliffs", &"Terrain"]

var world: ForestWorld
var caves: Array[UndergroundCave] = []
var audio: CaveAudio
## 0 under the open sky … 1 deep inside, smoothed (eyes and ears take a moment).
var underground := 0.0
## Eye adaptation: exposure multiplier the camera should use now.
var exposure := 1.0
var _target_ug := 0.0
var _cam_cave: UndergroundCave
var _player_cave: UndergroundCave
var _discovered: Dictionary = {}  # cave id -> true
var _gone: Dictionary = {}        # "cave:species" -> true: a resident that was killed
var _hole_cave: UndergroundCave
var _hidden_far := false
var _tick := 0.0
var _debug := OS.get_environment("WILD_CAVE_DEBUG") != ""


func build(w: ForestWorld) -> void:
	world = w
	name = "Caves"
	var dir := DirAccess.open(DEFS_DIR)
	if dir == null:
		return
	var files := Array(dir.get_files())
	files.sort()
	for f: String in files:
		f = f.trim_suffix(".remap")
		if not f.ends_with(".tres"):
			continue
		var def := load(DEFS_DIR.path_join(f)) as CaveDefinition
		if def == null:
			continue
		var cave := UndergroundCave.new()
		if not cave.setup(world, def):
			cave.free()
			continue
		add_child(cave)
		caves.append(cave)
		_mark_openings(cave)
	audio = CaveAudio.new()
	audio.name = "CaveAudio"
	audio.system = self
	add_child(audio)
	if not caves.is_empty():
		_set_terrain_hole(caves[0])


## Grass keeps off the openings (MeadowGrass reads the group "grass_bare"), and the scatter off a margin round them.
func _mark_openings(cave: UndergroundCave) -> void:
	var seen := PackedByteArray()
	seen.resize(cave.hole.size())
	for c in cave.hole.size():
		if cave.hole[c] == 0 or seen[c] != 0:
			continue
		# one opening: flood its cells, then a circle round them
		var stack: Array[int] = [c]
		seen[c] = 1
		var sum := Vector2.ZERO
		var cells: Array[Vector2] = []
		while not stack.is_empty():
			var i: int = stack.pop_back()
			var ix := i % cave.nx
			var iz := i / cave.nx
			var p := Vector2(cave.g_lo.x + ix * cave.vox, cave.g_lo.y + iz * cave.vox)
			sum += p
			cells.append(p)
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var jx := ix + d.x
				var jz := iz + d.y
				if jx < 0 or jz < 0 or jx >= cave.nx or jz >= cave.nz:
					continue
				var j := jz * cave.nx + jx
				if cave.hole[j] != 0 and seen[j] == 0:
					seen[j] = 1
					stack.append(j)
		var centre := sum / cells.size()
		var r := 0.0
		for p in cells:
			r = maxf(r, p.distance_to(centre))
		var marker := Node3D.new()
		marker.name = "Opening%d" % get_child_count()
		marker.add_to_group("grass_bare")
		marker.set_meta("bare_radius", r + 1.5)
		add_child(marker)
		marker.position = Vector3(centre.x, world.height_at(centre.x, centre.y), centre.y)
		cave.openings.append(Vector3(centre.x, r, centre.y))


## The terrain is not drawn over this cave's openings (the cave's own copy of the hillside is, cut open).
func _set_terrain_hole(cave: UndergroundCave) -> void:
	_hole_cave = cave
	var img := Image.create_from_data(cave.nx, cave.nz, false, Image.FORMAT_L8, cave.hole)
	var tex := ImageTexture.create_from_image(img)
	var x0 := cave.g_lo.x - cave.vox * 0.5
	var z0 := cave.g_lo.y - cave.vox * 0.5
	var rect := Vector4(x0, z0, x0 + cave.nx * cave.vox, z0 + cave.nz * cave.vox)
	for m: ShaderMaterial in [world._terrain_mat, world.terrain_lod.far_material if world.terrain_lod else null]:
		if m == null:
			continue
		m.set_shader_parameter("cave_hole_tex", tex)
		m.set_shader_parameter("cave_hole_rect", rect)


# ---------------------------------------------------------------- queries

## True near one of the openings (within margin of a cut cell): trees, rocks and cliffs keep off.
func near_opening(x: float, z: float, margin: float) -> bool:
	for cave in caves:
		for o: Vector3 in cave.openings:  # (read from the scatter's worker threads: plain data, no node calls)
			if Vector2(x - o.x, z - o.z).length() < o.y + margin:
				return true
	return false


## The cave whose air holds p (or whose opening it stands in), or null.
func cave_at(p: Vector3) -> UndergroundCave:
	for cave in caves:
		if cave.bounds.has_point(p) and cave.in_cave_air(p):
			return cave
	return null


## A body at p passes through the heightmap (inside a cave, or over its opening).
func terrain_ghost(p: Vector3) -> bool:
	for cave in caves:
		if cave.terrain_ghost(p):
			return true
	return false


## Cave floor under p (NAN when p is not in a cave).
func floor_at(p: Vector3) -> float:
	var cave := cave_at(p)
	return cave.floor_at(p) if cave else NAN


## Sight between two points inside the same cave: 1 when their rooms see each other (baked room visibility),
## 0 when the rock is between them, -1 when either is outside every cave (the caller's own test applies).
func line_of_sight(a: Vector3, b: Vector3) -> int:
	var ca := cave_at(a)
	var cb := cave_at(b)
	if ca == null and cb == null:
		return -1
	if ca != cb:
		# one inside, one out: only from the rooms open to the sky
		var inner := ca if ca else cb
		var p := a if ca else b
		return 1 if inner.sky_at(p) > 0.25 else 0
	var ra := ca.room_at(a)
	var rb := ca.room_at(b)
	if ra < 0 or rb < 0 or ra == rb:
		return 1
	return 1 if (ca.rooms[ra].pvs as Array).has(ca.rooms[rb].id) else 0


## Underwater depth at p in a cave's lake or stream (NAN when p is not over cave water).
func water_depth(p: Vector3) -> float:
	for cave in caves:
		if not cave.bounds.has_point(p):
			continue
		var lv := cave.water_at(p)
		if not is_nan(lv):
			return maxf(lv - p.y, 0.0)
	return NAN


func water_current(p: Vector3) -> Vector2:
	for cave in caves:
		if cave.bounds.has_point(p):
			var f := cave.water_flow_at(p)
			if f != Vector3.ZERO:
				return Vector2(f.x, f.y) * f.z
	return Vector2.ZERO


## Daylight reaching the air at p (1 outside every cave).
func sky_at(p: Vector3) -> float:
	var cave := cave_at(p)
	return cave.sky_at(p) if cave else 1.0


## Rock overhead at p: rain and snow do not reach it.
func roofed(p: Vector3) -> bool:
	var cave := cave_at(p)
	if cave == null:
		return false
	return cave.sky_at(p + Vector3.UP * 0.8) < 0.35


## Shelter (°C of insulation) the rock gives at p: none in the mouth, a lot deep in, where no wind gets.
func shelter_at(p: Vector3) -> float:
	var cave := cave_at(p)
	if cave == null:
		return 0.0
	return lerpf(10.0, 2.0, clampf(cave.sky_at(p) * 2.0, 0.0, 1.0))


## Air temperature in a cave at p given the weather's outside (NAN outside every cave).
func temperature_at(p: Vector3, outside: float) -> float:
	var cave := cave_at(p)
	return cave.temperature_at(p, outside) if cave else NAN


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var cam := get_viewport().get_camera_3d()
	if cam == null or caves.is_empty():
		return
	var at := cam.global_position
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.1
		_cam_cave = null
		_target_ug = 0.0
		for cave in caves:
			if cave.bounds.grow(1.0).has_point(at) and cave.is_loaded() and cave.in_cave_air(at):
				_cam_cave = cave
				_target_ug = clampf(1.0 - cave.sky_at(at) * 2.2, 0.0, 1.0)
				break
		_player_follow()
		_hide_far(_cam_cave != null and _cam_cave.camera_room() >= 0 and not _cam_room_outside())
	# eyes adjust over a few seconds; going back out into daylight is quicker (pupils close fast)
	var rate := 0.35 if _target_ug > underground else 0.9
	underground = move_toward(underground, _target_ug, rate * delta)
	var want_exp := lerpf(1.0, 2.3, smoothstep(0.2, 1.0, underground))
	exposure = move_toward(exposure, want_exp, (0.25 if want_exp > exposure else 1.2) * delta)
	if world.day_night:
		world.day_night.underground = underground
		world.day_night.cave_exposure = exposure
		world.day_night.cave_sees_sky = _cam_cave == null or _cam_room_outside()
	if _debug and _tick == 0.1:
		var dn := world.day_night
		print("CAVE_DBG at=%s cave=%s room=%s ug=%.2f target=%.2f exp=%.2f sees_sky=%s sun_vis=%s sun_e=%.2f amb=%.3f sky=%.3f" % [
			at.snappedf(0.1), _cam_cave.def.id if _cam_cave else "-", _cam_cave.camera_room() if _cam_cave else -1,
			underground, _target_ug, exposure, _cam_room_outside(), dn.sun.visible, dn.sun.light_energy,
			dn.environment.ambient_light_energy, _cam_cave.sky_at(at) if _cam_cave else 1.0])
	PerfMonitor.add_usec(&"cave", int(Time.get_ticks_usec() - t0))


func _cam_room_outside() -> bool:
	if _cam_cave == null:
		return true
	var r := _cam_cave.camera_room()
	if r < 0:
		return true
	return bool(_cam_cave.rooms[r].outside)


func camera_cave() -> UndergroundCave:
	return _cam_cave


## The heavy outside scenery has no way into a room with no opening in sight: skip drawing it.
func _hide_far(hide: bool) -> void:
	if hide == _hidden_far:
		return
	_hidden_far = hide
	for n: StringName in FAR_NODES:
		var node := world.get_node_or_null(NodePath(n)) as Node3D
		if node:
			node.visible = not hide


func _player_follow() -> void:
	var player := world.get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var p := player.global_position + Vector3.UP * 0.5
	var cave := cave_at(p)
	if cave != _player_cave:
		_player_cave = cave
		if cave and not _discovered.has(String(cave.def.id)) and cave.sky_at(p) < 0.5:
			_discovered[String(cave.def.id)] = true
			cave.entered.emit(cave)
			if cave.def.journal_key != "" and world.has_method("add_journal"):
				world.add_journal(cave.def.journal_key)
			Events.toast(Loc.t(cave.def.name_key), &"info")
			world.mark_day("cave")


func player_cave() -> UndergroundCave:
	return _player_cave


# ---------------------------------------------------------------- save

func save_state() -> Dictionary:
	return {"discovered": _discovered.keys(), "gone": _gone.keys()}


func load_state(d: Dictionary) -> void:
	_discovered.clear()
	for id: String in d.get("discovered", []):
		_discovered[id] = true
	_gone.clear()
	for k: String in d.get("gone", []):
		_gone[k] = true


func resident_gone(key: String) -> bool:
	return _gone.has(key)


func resident_died(key: String) -> void:
	_gone[key] = true


func is_discovered(id: String) -> bool:
	return _discovered.has(id)
