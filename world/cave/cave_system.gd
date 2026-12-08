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
## The player's own marks in ochre on the rock (way-finding): [pos, normal, dir] each, kept in the save.
var marks: Array = []
## Marks left in the lump of ochre in use (one lump draws MARKS_PER_OCHRE).
var mark_charges := 0
const MARKS_PER_OCHRE := 4
const MARK_TEXTURE := "res://assets/textures/cave/paintings/T_Painting_dots.png"
var _marks_node: Node3D
var _gone: Dictionary = {}        # "cave:species" -> true: a resident that was killed
var _hidden_far := false
var _tick := 0.0
var _flame_near := 0.0  # 0..1: how much a flame near the eye has the eyes adapted to it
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
	_set_terrain_holes()
	if world.day_night:
		for l: Light3D in [world.day_night.sun, world.day_night.moon]:
			if l:
				l.light_cull_mask &= ~CaveDressing.SUNLESS_LAYER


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
const MAX_HOLES := 4  # terrain.gdshader CAVE_HOLES


func _set_terrain_holes() -> void:
	var texs: Array[Texture2D] = []
	var rects := PackedVector4Array()
	for cave in caves:
		if texs.size() == MAX_HOLES:
			push_warning("CaveSystem: more caves than terrain hole slots; %s keeps the hillside" % cave.def.id)
			break
		var hole := _hole_texture(cave)
		texs.append(hole[0])
		rects.append(hole[1])
	while texs.size() < MAX_HOLES:
		texs.append(null)
		rects.append(Vector4.ZERO)
	for m: ShaderMaterial in [world._terrain_mat, world.terrain_lod.far_material if world.terrain_lod else null]:
		if m == null:
			continue
		m.set_shader_parameter("cave_hole_tex", texs)
		m.set_shader_parameter("cave_hole_rect", rects)


## [mask texture, rect] of the heightmap cells a cave opens.
func _hole_texture(cave: UndergroundCave) -> Array:
	# the bake keeps 0 / 1 per cell; as an L8 texture that 1 would read 1/255 and the shader's test (> 0.5) would
	# never cut the heightmap: the hillside would stand across both mouths and over the chimney
	# Two cells wider than the bake's hole: where the hillside only grazes the air of a mouth the heightmap would
	# show green slivers through the tunnel's walls. The cave's own hillside copy is kept six cells round the hole
	# (tools/gen_cave.py), so the ground stays covered.
	var mask := PackedByteArray()
	mask.resize(cave.hole.size())
	const GROW := 2
	for i in cave.hole.size():
		if cave.hole[i] == 0:
			continue
		var ix := i % cave.nx
		var iz := i / cave.nx
		for dz in range(-GROW, GROW + 1):
			for dx in range(-GROW, GROW + 1):
				var jx := ix + dx
				var jz := iz + dz
				if jx >= 0 and jz >= 0 and jx < cave.nx and jz < cave.nz:
					mask[jz * cave.nx + jx] = 255
	var img := Image.create_from_data(cave.nx, cave.nz, false, Image.FORMAT_L8, mask)
	var tex := ImageTexture.create_from_image(img)
	var x0 := cave.g_lo.x - cave.vox * 0.5
	var z0 := cave.g_lo.y - cave.vox * 0.5
	return [tex, Vector4(x0, z0, x0 + cave.nx * cave.vox, z0 + cave.nz * cave.vox)]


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


## How wet the cave rock is at p (0 outside every cave).
func wet_at(p: Vector3) -> float:
	var cave := cave_at(p)
	return cave.wet_at(p) if cave else 0.0


## Air temperature in a cave at p given the weather's outside (NAN outside every cave).
func temperature_at(p: Vector3, outside: float) -> float:
	var cave := cave_at(p)
	return cave.temperature_at(p, outside) if cave else NAN


# ---------------------------------------------------------------- building

## Why a piece of footprint size (x, height, z) cannot stand at xf in a cave: a localisation key, or "" when the
## cave has nothing against it (or xf is not in a cave). grounded: the piece rests on the cave floor itself (not on a
## foundation), so its corners must all find that floor at its own height. A fire needs head room for its smoke.
func build_problem(xf: Transform3D, size: Vector3, grounded: bool, fire := false) -> String:
	var o := xf.origin
	var cave: UndergroundCave = null
	var pts: Array[Vector3] = [o]
	for sx: float in [-0.5, 0.5]:
		for sz: float in [-0.5, 0.5]:
			pts.append(o + xf.basis * Vector3(size.x * sx * 0.95, 0.0, size.z * sz * 0.95))
	for p in pts:
		cave = cave_at(p + Vector3.UP * 0.3)
		if cave:
			break
	if cave == null:
		return ""
	if cave.sky_at(o + Vector3.UP * 0.5) > 0.7 and not cave.roofed_at(o):
		return ""  # out in a mouth under the open sky: the outside's rules
	var need := size.y + (1.6 if fire else 0.1)
	for p in pts:
		var up := p + Vector3.UP * 0.3
		if not cave.in_cave_air(up):
			return "BUILD_INVALID_BLOCKED"  # a corner in the rock
		var wl := cave.water_at(up)
		var f := cave.floor_at(up)
		if not is_nan(wl) and wl > (f if not is_nan(f) else p.y) + 0.05:
			return "BUILD_INVALID_WATER"
		if is_nan(f):
			return "BUILD_INVALID_GROUND"
		if grounded and absf(f - o.y) > 0.35:
			return "BUILD_INVALID_GROUND"  # a ledge, a step or a hollow under one corner
		var ceiling := f + cave.clearance_at(up)
		if ceiling - maxf(o.y, f) < need:
			return "BUILD_INVALID_CEILING"
	return ""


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
		_flame_near = _flame_light(at) if _cam_cave else 0.0
		_hide_far(_cam_cave != null and _cam_cave.camera_room() >= 0 and not _cam_room_outside())
	# eyes adjust over a few seconds; going back out into daylight is quicker (pupils close fast)
	var rate := 0.35 if _target_ug > underground else 0.9
	underground = move_toward(underground, _target_ug, rate * delta)
	# the eyes open to the dark only as far as they had closed to the day: at night they are open already outside,
	# and a cave boost would light the night seen from a mouth like noon
	var day := DayNight.daylight
	var want_exp := lerpf(1.0, lerpf(1.0, 2.3, day), smoothstep(0.2, 1.0, underground))
	# a flame close by is what the eyes open to: with a torch in hand or a fire near, they close back down, so the lit
	# rock reads as lit and is not burned out (the dark beyond the flame's reach stays dark)
	want_exp = lerpf(want_exp, 1.0, _flame_near)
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


## How strongly a flame near the eye lights what it sees: the torch in the hand fully, a lit fire by its distance.
func _flame_light(at: Vector3) -> float:
	var player := _player()
	if player:
		var torch := player.get("_torch_light") as Light3D
		if torch and torch.is_visible_in_tree():
			return 1.0
	var best := 0.0
	for f: Node in world.get_tree().get_nodes_in_group("campfire"):
		if f is Node3D and f.has_method("is_lit") and f.is_lit():
			var d := (f as Node3D).global_position.distance_to(at)
			best = maxf(best, 1.0 - smoothstep(3.0, 9.0, d))
	return best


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


## This world's player (not the first one in the group: a world being freed may still hold its own for a frame).
func _player() -> Node3D:
	if world.player is Node3D and is_instance_valid(world.player):
		return world.player
	return world.get_tree().get_first_node_in_group("player") as Node3D


func _player_follow() -> void:
	var player := _player()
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
	var m: Array = []
	for k: Array in marks:
		var p: Vector3 = k[0]
		var n: Vector3 = k[1]
		var d: Vector3 = k[2]
		m.append([p.x, p.y, p.z, n.x, n.y, n.z, d.x, d.y, d.z])
	return {"discovered": _discovered.keys(), "gone": _gone.keys(), "marks": m, "mark_charges": mark_charges}


func load_state(d: Dictionary) -> void:
	_discovered.clear()
	for id: String in d.get("discovered", []):
		_discovered[id] = true
	_gone.clear()
	for k: String in d.get("gone", []):
		_gone[k] = true
	marks.clear()
	if _marks_node:
		for c in _marks_node.get_children():
			c.queue_free()
	for a: Array in d.get("marks", []):
		if a.size() == 9:
			_add_mark(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8]))
	mark_charges = int(d.get("mark_charges", 0))


## Draws an ochre mark on the cave rock at pos (wall normal, arrow along dir). False if pos is not on a cave's rock.
## The ochre it costs is the caller's (see Player._mark_wall).
func mark(pos: Vector3, normal: Vector3, dir: Vector3) -> bool:
	if cave_at(pos + normal * 0.4) == null:
		return false
	_add_mark(pos, normal, dir)
	return true


func _add_mark(pos: Vector3, normal: Vector3, dir: Vector3) -> void:
	marks.append([pos, normal, dir])
	if _marks_node == null:
		_marks_node = Node3D.new()
		_marks_node.name = "Marks"
		add_child(_marks_node)
	var nrm := normal.normalized()
	var x := dir - nrm * dir.dot(nrm)
	if x.length() < 0.25:
		x = Vector3.UP - nrm * nrm.y  # looked square at the wall: the arrow points up
		if x.length() < 0.1:
			x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(nrm).normalized()
	var dcl := Decal.new()
	dcl.texture_albedo = load(MARK_TEXTURE)
	dcl.size = Vector3(0.55, 0.5, 0.3)
	dcl.transform = Transform3D(Basis(x, nrm, -z), pos)
	dcl.normal_fade = 0.4
	dcl.upper_fade = 0.2
	dcl.lower_fade = 0.2
	dcl.distance_fade_enabled = true
	dcl.distance_fade_begin = 30.0
	dcl.distance_fade_length = 8.0
	dcl.cull_mask = 1
	_marks_node.add_child(dcl)


func resident_gone(key: String) -> bool:
	return _gone.has(key)


func resident_died(key: String) -> void:
	_gone[key] = true


func is_discovered(id: String) -> bool:
	return _discovered.has(id)
