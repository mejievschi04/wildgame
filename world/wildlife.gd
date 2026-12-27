class_name Wildlife
extends Node3D
## Ecology director (GDD §6 "spawn controlat, populații abstractizate"). Prey still fills in around the
## player. Dangerous species do not: each one keeps the grounds listed in data/animal_ranges.json, and the
## group is there when you walk onto that ground. Rules:
##   1. Grounds   — predators and defensive herds spawn only inside their marked ranges.
##   2. Prey      — a species with no ranges uses region, climate and `min_wild` from animals.json.
##   3. Safe camp — nothing dangerous spawns on top of a fire or a building.
##   4. Budget    — at most PREDATOR_GROUPS (more at night) and DEFENSIVE_GROUPS dangerous groups at once.
##   5. Respawn   — killing a group empties that species for `respawn_h` in-game hours. Walking away only
##                  unloads them; they are back on the same ground when you return.
##   6. From day 3 a predator that belongs in the current region also comes to the player, outside the
##      camp itself. Days 1 and 2 stay on the marked grounds only.
## Persists carcasses plus the respawn timers.

const BALANCE_INTERVAL := 3.0
const DESPAWN_DISTANCE := 165.0
## Hard cap on live animals (performance: each carries a skinned body + fur cards). Species flagged
## "common" (the core hunting prey) are topped up first; the rest compete in random order.
const MAX_TOTAL := 24
const PREDATOR_GROUPS_DAY := 1
const PREDATOR_GROUPS_NIGHT := 2
const DEFENSIVE_GROUPS := 2
## How far outside a marked ground the player can be and still meet (and keep) the animals that live there.
const HOME_MEET := 45.0
const HOME_KEEP := 120.0
## No predator / defensive spawns this close to a player fire or building.
const CAMP_SAFE_RADIUS := 90.0
## From this in-game day, a predator of the region comes to wherever the player is.
const DANGER_FROM_DAY := 3
## The visit lands outside the camp, close enough to be met, not inside the fire.
const VISIT_MIN := 38.0
const VISIT_MAX := 72.0
const VISIT_CLEAR := 26.0
## A species whose group merely wandered off (despawned) comes back sooner than one that was killed.
const DESPAWN_RESPAWN_FRACTION := 0.25
## Spawns are pushed out of the camera's view cone (half-angle, degrees).
const VIEW_HALF_ANGLE := 60.0
## A territory has a small, stable chance of an active wolf pack during each in-game day.
const WOLF_DAY_PERCENT := 8
const WOLF_DAY_RETIRE_DISTANCE := 110.0

var world: ForestWorld
var enabled := true
var _t := 0.0
var _seq := 0
var _rng := RandomNumberGenerator.new()
var _next_ok: Dictionary = {}  # species -> in-game hour (absolute) before which it can't spawn again
static var _range_table: Dictionary = {}


func _ready() -> void:
	_rng.seed = ForestWorld.SEED + 999


func _process(delta: float) -> void:
	if world == null or world.menu_mode or not enabled:
		return
	_t += delta
	if _t >= BALANCE_INTERVAL:
		_t = 0.0
		balance()


func living(species: StringName = &"") -> Array[Animal]:
	var out: Array[Animal] = []
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if not a.is_dead() and not a.is_queued_for_deletion() and (species == &"" or a.species == species):
			out.append(a)
	return out


## Absolute in-game clock in hours (day 1 00:00 = 24). Sleeping advances it, so it also clears cooldowns.
func clock_hours() -> float:
	if world == null or world.day_night == null:
		return 0.0
	return world.day_night.day * 24.0 + world.day_night.time_hours


func _pressure_day() -> int:
	return world.day_night.day if world != null and world.day_night != null else 1


static func is_dangerous(def: Dictionary) -> bool:
	return str(def.get("diet", "prey")) != "prey"


## One draw per territory and in-game day, not one draw per balance tick.
static func wolf_roams(day: int, night: bool, home_id: String) -> bool:
	if night:
		return true
	return int(("wolf:%s:%d" % [home_id, day]).hash()) % 100 < WOLF_DAY_PERCENT


func can_respawn(species: StringName) -> bool:
	return clock_hours() >= float(_next_ok.get(species, -INF))


func _set_cooldown(species: StringName, hours: float) -> void:
	_next_ok[species] = maxf(float(_next_ok.get(species, -INF)), clock_hours() + hours)


func balance() -> void:
	var p := world.player as Node3D
	if p == null:
		return
	for a in living():
		if a.state in [Animal.State.CHASE, Animal.State.ATTACK]:
			continue
		if a.has_meta("cave_den"):  # a den's owner comes and goes with its cave (CaveDressing), not with the grounds
			continue
		if _wolf_retires_by_day(a, p.global_position):
			a.queue_free()
			continue
		if not _out_of_range(a, p.global_position):
			continue
		var def := ItemDB.get_animal(a.species)
		# A ranged species lives on its ground. Leaving only unloads it; a kill is what keeps it away.
		if bool(a.get_meta("roaming", false)) and living(a.species).size() <= 1:
			_set_cooldown(a.species, float(def.get("respawn_h", 4)) * DESPAWN_RESPAWN_FRACTION)
		elif is_dangerous(def) and _homes(a.species).is_empty() and living(a.species).size() <= 1:
			_set_cooldown(a.species, float(def.get("respawn_h", 4)) * DESPAWN_RESPAWN_FRACTION)
		a.queue_free()
	var common: Array[StringName] = []
	var rest: Array[StringName] = []
	for species: StringName in ItemDB.animals.keys():
		(common if bool(ItemDB.get_animal(species).get("common", false)) else rest).append(species)
	for i in range(rest.size() - 1, 0, -1):  # deterministic shuffle (seeded rng)
		var j := _rng.randi_range(0, i)
		var tmp := rest[i]
		rest[i] = rest[j]
		rest[j] = tmp
	var night: bool = world.day_night.is_night() if world.day_night else false
	var day := _pressure_day()
	var cap := DayPressure.animal_cap(day)
	var budget := {
		"predator": DayPressure.predator_groups(day, night) - _active_groups("predator"),
		"defensive": DayPressure.defensive_groups(day) - _active_groups("defensive"),
	}
	var camp := _camp_points()
	var danger_spawned := false
	var total := living().size()
	for species: StringName in common + rest:
		if total >= cap:
			break
		var def := ItemDB.get_animal(species)
		if not can_respawn(species):
			continue
		var have := living(species).size()
		var diet := str(def.get("diet", "prey"))
		var dangerous := is_dangerous(def)
		if dangerous:
			# One group per species, on its own ground, only while the player is there.
			if have > 0 or danger_spawned or int(budget[diet]) <= 0:
				continue
			var home := _home_near(species, p.global_position, HOME_MEET)
			if home.is_empty():
				continue
			if species == &"wolf" and world.day_night and not wolf_roams(world.day_night.day, night, str(home.get("id", ""))):
				continue
		elif have >= DayPressure.prey_room(day, int(def.get("max", 4))):
			continue
		var group: Array = def.get("group", [1, 2])
		var n := _rng.randi_range(int(group[0]), int(group[1]))
		if dangerous:
			if diet == "predator":
				n += DayPressure.pack_extra(day)
		else:
			n += DayPressure.prey_extra(day)
			n = mini(n, DayPressure.prey_room(day, int(def.get("max", 4))) - have)
		n = mini(n, cap - total)
		if n <= 0:
			continue
		var spawned: Array[Animal] = []
		if dangerous:
			spawned = spawn_home(species, n, p.global_position, camp)
		elif have > 0:
			# Late arrivals join the herd already on the ground, instead of forming a pair off to the side.
			spawned = _place_herd(species, n, living(species)[0].global_position)
			var all := living(species)
			for mate in all:
				mate.herd = all.duplicate()
		else:
			spawned = spawn_group(species, n, p.global_position, camp)
		total += spawned.size()
		if dangerous and not spawned.is_empty():
			danger_spawned = true
			budget[diet] = int(budget[diet]) - 1
	_visit_danger(p.global_position, camp)


func _active_groups(diet: String) -> int:
	var seen: Dictionary = {}
	for a in living():
		if str(a.def.get("diet", "prey")) == diet:
			seen[a.species] = true
	return seen.size()


## Player-made fires and buildings: dangerous animals keep away from these when spawning.
func _camp_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for s: Node3D in get_tree().get_nodes_in_group("structure"):
		if s.is_queued_for_deletion():
			continue
		var close := false
		for q in out:  # thin out wall pieces: one point per ~20 m is plenty
			if q.distance_to(s.global_position) < 20.0:
				close = true
				break
		if not close:
			out.append(s.global_position)
	return out


func spawn_group(species: StringName, n: int, around: Vector3, camp: Array[Vector3] = []) -> Array[Animal]:
	var def := ItemDB.get_animal(species)
	var out: Array[Animal] = []
	var dangerous := is_dangerous(def)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	for attempt in 24:
		var a := _rng.randf() * TAU
		var d := _rng.randf_range(float(def.get("spawn_min", 60)), float(def.get("spawn_max", 100)))
		var c := around + Vector3(cos(a), 0, sin(a)) * d
		if not _good_spot(c.x, c.z) or not habitat_ok(species, c.x, c.z):
			continue
		if dangerous and _near_camp(c, camp):
			continue
		if attempt < 16 and cam and _in_view(cam, c):
			continue
		out = _place_herd(species, n, c)
		break
	return out


## The marked grounds (data/animal_ranges.json). Empty for prey, which still wanders.
static func range_table() -> Dictionary:
	if not _range_table.is_empty():
		return _range_table
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/animal_ranges.json"))
	if parsed is Dictionary:
		_range_table = parsed
	return _range_table


func _homes(species: StringName) -> Array:
	var raw: Variant = range_table().get(String(species), [])
	return raw if raw is Array else []


## The ground the player is standing in, or {} when none of this species' grounds are within `extra` metres of the edge.
func _home_near(species: StringName, pos: Vector3, extra: float) -> Dictionary:
	var p := Vector2(pos.x, pos.z)
	var best: Dictionary = {}
	var best_d := INF
	for entry in _homes(species):
		var home: Dictionary = entry
		var at: Array = home.get("at", [0.0, 0.0])
		var c := Vector2(float(at[0]), float(at[1]))
		var d := p.distance_to(c)
		if d <= float(home.get("radius", 60.0)) + extra and d < best_d:
			best = home
			best_d = d
	return best


func _out_of_range(a: Animal, player_pos: Vector3) -> bool:
	if bool(a.get_meta("roaming", false)):
		return a.global_position.distance_to(player_pos) > DESPAWN_DISTANCE
	if not _homes(a.species).is_empty():
		return _home_near(a.species, player_pos, HOME_KEEP).is_empty()
	return a.global_position.distance_to(player_pos) > DESPAWN_DISTANCE


## Existing packs may leave after dawn, but never disappear near or in view of the player, or during an encounter.
func _wolf_retires_by_day(a: Animal, player_pos: Vector3) -> bool:
	if a.species != &"wolf" or world.day_night == null or world.day_night.is_night():
		return false
	if a.state not in [Animal.State.IDLE, Animal.State.PATROL, Animal.State.WANDER, Animal.State.REST]:
		return false
	if a.threat != null and is_instance_valid(a.threat):
		return false
	if a.global_position.distance_to(player_pos) < WOLF_DAY_RETIRE_DISTANCE:
		return false
	var home := _home_near(&"wolf", a.global_position, HOME_KEEP)
	if home.is_empty() or wolf_roams(world.day_night.day, false, str(home.get("id", ""))):
		return false
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return cam == null or not _in_view(cam, a.global_position)


## Place a dangerous group on the ground the player has walked into. The pin is the home, not a ring around the player.
func spawn_home(species: StringName, n: int, around: Vector3, camp: Array[Vector3] = []) -> Array[Animal]:
	var home := _home_near(species, around, HOME_MEET)
	if home.is_empty():
		return []
	var at: Array = home.get("at", [0.0, 0.0])
	var center := Vector3(float(at[0]), 0.0, float(at[1]))
	var radius := float(home.get("radius", 60.0))
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var spot := center
	var found := false
	for attempt in 16:
		var ang := _rng.randf() * TAU
		var dist := _rng.randf() * radius * 0.75
		var c := center + Vector3(cos(ang), 0.0, sin(ang)) * dist
		if attempt > 10:
			c = center
		if not _good_spot(c.x, c.z) or _near_camp(c, camp):
			continue
		if attempt < 8 and cam and _in_view(cam, c):
			continue
		spot = c
		found = true
		break
	if not found:
		return []
	return _place_herd(species, n, spot)


## A herd stands shoulder to shoulder. Body length sets the gap, so seven mammoths are a herd and not a pile.
func _place_herd(species: StringName, n: int, spot: Vector3) -> Array[Animal]:
	var def := ItemDB.get_animal(species)
	var gap := maxf(float(def.get("length", 1.5)) * 1.05, 2.0)
	var cols := maxi(1, ceili(sqrt(float(n))))
	var rows := ceili(float(n) / float(cols))
	var out: Array[Animal] = []
	for i in n:
		var col := i % cols
		var row := int(i / float(cols))
		var off := Vector3((float(col) - (cols - 1) * 0.5) * gap, 0.0, (float(row) - (rows - 1) * 0.5) * gap)
		var pos := spot + off
		if not _good_spot(pos.x, pos.z):
			pos = spot
		out.append(spawn(species, world.ground_point(pos.x, pos.z) + Vector3.UP * 0.3))
	for m in out:
		m.herd = out.duplicate()
	return out


## Marked grounds for dangerous species. Prey keeps the region, climate and wildness rules.
func habitat_ok(species: StringName, x: float, z: float) -> bool:
	if not _homes(species).is_empty():
		return not _home_near(species, Vector3(x, 0.0, z), 0.0).is_empty()
	var def := ItemDB.get_animal(species)
	if Vector2(x, z).distance_to(ForestWorld.SPAWN) < float(def.get("min_wild", 0.0)):
		return false
	# climate bands come first: only jungle animals in the jungle, only cold-hardy ones on the tundra
	if ForestWorld.jungle_at(x, z) > 0.5:
		return bool(def.get("jungle", false))
	if ForestWorld.cold_at(x, z) > 0.5:  # the tundra and the snowy taiga
		return bool(def.get("tundra", false))
	var hab: Array = def.get("habitat", [])
	return hab.is_empty() or hab.has(String(world.region_at(x, z)))


func _near_camp(pos: Vector3, camp: Array[Vector3], radius: float = CAMP_SAFE_RADIUS) -> bool:
	for q in camp:
		if Vector2(q.x, q.z).distance_to(Vector2(pos.x, pos.z)) < radius:
			return true
	return false


## Days 1 and 2 keep dangerous animals on their marked grounds. From day 3 one comes to the player.
func _visit_danger(around: Vector3, camp: Array[Vector3]) -> void:
	if world.day_night == null or not world.is_inside_tree() or world.day_night.day < DANGER_FROM_DAY:
		return
	var day := world.day_night.day
	var budget := {
		"predator": DayPressure.predator_groups(day, world.day_night.is_night()) - _active_groups("predator"),
		"defensive": DayPressure.defensive_groups(day) - _active_groups("defensive"),
	}
	var hunters: Array[StringName] = []
	var herds: Array[StringName] = []
	for species: StringName in ItemDB.animals.keys():
		var def := ItemDB.get_animal(species)
		if not is_dangerous(def) or not can_respawn(species) or living(species).size() > 0:
			continue
		var diet := str(def.get("diet", "prey"))
		if int(budget.get(diet, 0)) <= 0 or not _climate_ok(species, around.x, around.z):
			continue
		(hunters if diet == "predator" else herds).append(species)
	var pool: Array[StringName] = hunters if not hunters.is_empty() else herds
	if pool.is_empty():
		return
	var species: StringName = pool[_rng.randi_range(0, pool.size() - 1)]
	var def := ItemDB.get_animal(species)
	var group: Array = def.get("group", [1, 1])
	var extra := DayPressure.pack_extra(day) if str(def.get("diet", "")) == "predator" else 0
	var n := mini(_rng.randi_range(int(group[0]), int(group[1])) + extra, int(def.get("max", 1)) + extra)
	if n <= 0:
		return
	for a in _spawn_visit(species, n, around, camp):
		a.set_meta("roaming", true)


## Climate and region only. A visit ignores the marked ground and the distance from the first camp.
func _climate_ok(species: StringName, x: float, z: float) -> bool:
	var def := ItemDB.get_animal(species)
	if ForestWorld.jungle_at(x, z) > 0.5:
		return bool(def.get("jungle", false))
	if ForestWorld.cold_at(x, z) > 0.5:
		return bool(def.get("tundra", false))
	var hab: Array = def.get("habitat", [])
	return hab.is_empty() or hab.has(String(world.region_at(x, z)))


func _spawn_visit(species: StringName, n: int, around: Vector3, camp: Array[Vector3]) -> Array[Animal]:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	for attempt in 24:
		var ang := _rng.randf() * TAU
		var c := around + Vector3(cos(ang), 0.0, sin(ang)) * _rng.randf_range(VISIT_MIN, VISIT_MAX)
		if not _good_spot(c.x, c.z) or _near_camp(c, camp, VISIT_CLEAR):
			continue
		if attempt < 16 and cam and _in_view(cam, c):
			continue
		return _place_herd(species, n, c)
	return []


func _in_view(cam: Camera3D, pos: Vector3) -> bool:
	var fwd := -cam.global_transform.basis.z
	var to := pos - cam.global_position
	var f2 := Vector2(fwd.x, fwd.z)
	var t2 := Vector2(to.x, to.z)
	if f2.length_squared() < 1e-4 or t2.length_squared() < 1e-4:
		return false
	return rad_to_deg(absf(f2.angle_to(t2))) < VIEW_HALF_ANGLE


func spawn(species: StringName, pos: Vector3, id: String = "") -> Animal:
	_seq += 1
	var a := Animal.new()
	a.setup(species, world, pos, ForestWorld.SEED + _seq * 7919, id)
	DayPressure.embolden(a, _pressure_day())
	a.rotation.y = _rng.randf() * TAU
	add_child(a)
	a.died.connect(_on_died)
	return a


func _good_spot(x: float, z: float) -> bool:
	return ForestWorld.in_playable(x, z, 6.0) \
		and world.height_at(x, z) > 0.6 and world.normal_at(x, z).y > 0.85 \
		and not world.blocks_flora(x, z)


func _on_died(a: Animal) -> void:
	if a.has_meta(&"staged"):
		return
	# A kill empties the species locally for a while; dangerous ones stay gone for good until then.
	_set_cooldown(a.species, float(a.def.get("respawn_h", 4)))
	if a.killed_by == &"player" and a.species == &"wolf":
		world.add_journal("JOURNAL_WOLF")


var _aw_at := -1
var _aw := {"value": 0.0, "hostile": false}

## Strongest awareness any animal has of the player: {value, hostile}. The ring on the reticle reads it.
func max_awareness() -> Dictionary:
	var now := Time.get_ticks_msec()
	if _aw_at >= 0 and now - _aw_at < 150:
		return _aw
	_aw_at = now
	var v := 0.0
	var hostile := false
	for a in living():
		if a.awareness > v:
			v = a.awareness
		if a.is_hostile() and a.threat == world.player:
			hostile = true
	_aw = {"value": v, "hostile": hostile}
	return _aw


func save_state() -> Array:
	var out: Array = []
	for a: Animal in get_tree().get_nodes_in_group("carcass"):
		if a.is_dead() and not a.butchered and not a.has_meta(&"staged") and not a.is_queued_for_deletion():
			out.append(a.save_state())
	return out


func load_state(arr: Array) -> void:
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		a.queue_free()
	for d: Dictionary in arr:
		var p: Array = d.get("pos", [0, 0, 0])
		var a := spawn(StringName(str(d.species)), Vector3(float(p[0]), float(p[1]), float(p[2])), str(d.get("id", "")))
		a.rotation.y = float(d.get("yaw", 0.0))
		a.killed_by = StringName(str(d.get("killed_by", "")))
		a.die(a.killed_by)
		if bool(d.get("skinned", false)):
			a.skinned = true
			a._bare_hide()


## Respawn timers: {species: absolute in-game hour}.
func save_director() -> Dictionary:
	var out := {}
	for k: StringName in _next_ok:
		out[String(k)] = _next_ok[k]
	return out


func load_director(d: Dictionary) -> void:
	_next_ok.clear()
	for k: String in d:
		_next_ok[StringName(k)] = float(d[k])
