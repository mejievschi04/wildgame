class_name Bands
extends Node3D
## People met on the way, busy with something of their own: the Grey People (and whoever else is the player's enemy)
## cut wood, butcher a kill, fish, dig, sit round a fire, carry loads along a trail, or are at each other's throats.
## They are put ahead of the player, out of sight, once he is well on his way, and they do not wait for him: they work,
## notice late (HumanNPC.BUSY) and fight only when they have seen him. So he may go round them, or come from behind.
## One band at a time. Nothing here is saved: a band is a meeting, not a place.

const SCENES := {  # weight, how many at least and at most
	&"wood": [3, 2, 4],
	&"kill": [3, 2, 4],
	&"rest": [3, 2, 4],
	&"march": [3, 2, 4],
	&"fish": [3, 1, 3],
	&"dig": [2, 2, 3],
	&"clash": [2, 4, 4],
}
## What the last of them still has on him from it.
const PACKS := {
	&"wood": {&"wood": 3}, &"kill": {&"meat_raw": 2, &"hide": 1}, &"rest": {&"meat_cooked": 2}, &"march": {&"hide": 2, &"flint": 2},
	&"fish": {&"fish_raw": 2}, &"dig": {&"herb": 2, &"flint": 1}, &"clash": {&"bandage": 1},
}
const AHEAD := Vector2(78.0, 104.0)
const WALKED := 130.0        # m on foot since the last meeting before there is another
const PAUSE := 150.0         # s
const HOME_CLEAR := 120.0    # not on his doorstep: those who come there are raiders
const TOWN_CLEAR := 160.0
const GONE := 175.0
const CLASH_AT := 58.0
const TELL := Vector2(0.4, 1.6)  # s until the others have understood the one who saw him
const REACH := 35.0

var world: ForestWorld
var enabled := true
var scene: StringName = &""
var men: Array[HumanNPC] = []
var place := Vector3.ZERO
var _rivals: Array[HumanNPC] = []
var _things: Array[Node3D] = []   # fires, baskets, piles: gone with the band
var _captive: StoryPerson
var _path := PackedVector3Array()
var _path_i := 0
var _last: Array[StringName] = []
var _walked := 0.0
var _since := 0.0
var _was := Vector3.INF
var _way := Vector3.ZERO          # where he has been heading
var _tick := 0.0
var _talk := 8.0
var _alarm := -1.0
var _told := false
var _count := 0
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.randomize()


func active() -> bool:
	return scene != &""


func _process(delta: float) -> void:
	if world == null or not is_instance_valid(world.player):
		return
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.25
	step(0.25)


func step(dt: float) -> void:
	var at: Vector3 = world.player.global_position
	if _was != Vector3.INF:
		var moved := at - _was
		moved.y = 0.0
		if moved.length() < 12.0:  # not a jump (sleep, death, a cave mouth)
			_walked += moved.length()
			_way = (_way * 0.96 + moved).limit_length(12.0)
		else:
			_way = Vector3.ZERO
	_was = at
	_since += dt
	if active():
		_run(dt, at)
	elif enabled and _walked > WALKED and _since > PAUSE and _way.length() > 3.0 and _may(at):
		if not start(_pick()):
			_since = PAUSE - 6.0  # no fit ground here: a little further on


func _may(at: Vector3) -> bool:
	if world.player.get("dead") == true or world.raids == null or world.raids.active() or not world.raids.enabled:
		return false
	if world.cave_at(at) != null:
		return false
	var story := world.story
	if story and story.active and str(story.quest().get("id", "")) == "white":
		return false  # the first day has its own meetings
	return not _enemies().is_empty()


func _enemies() -> Dictionary:
	return world.raids.raiders()


func _pick() -> StringName:
	var hour := world.day_night.time_hours
	var dark := hour < 6.0 or hour > 20.0
	var total := 0
	var bag := {}
	for s: StringName in SCENES:
		if s in _last or (dark and s not in [&"rest", &"march", &"kill"]):
			continue
		bag[s] = int(SCENES[s][0]) * (3 if dark and s == &"rest" else 1)
		total += bag[s]
	var r := rng.randi() % maxi(total, 1)
	for s: StringName in bag:
		r -= bag[s]
		if r < 0:
			return s
	return &"rest"


# ---------------------------------------------------------------- where

## Open enough, level, dry, away from towns and from his own camp, ahead of him and out of his sight.
func _find(kind: StringName) -> Vector3:
	var from: Vector3 = world.player.global_position
	var way := _way.normalized() if _way.length() > 0.5 else Vector3(sin(rng.randf() * TAU), 0, cos(rng.randf() * TAU))
	var best := Vector3.INF
	var best_n := 99
	for i in 30:
		var dir := way.rotated(Vector3.UP, rng.randf_range(-0.75, 0.75) * (1.0 + i * 0.03))
		var p := from + dir * rng.randf_range(AHEAD.x, AHEAD.y)
		if kind == &"fish":
			p = _bank(p)
			if p == Vector3.INF:
				continue
		p = world.ground_point(p.x, p.z)
		if not _fit(p, kind) or p.distance_to(from) < AHEAD.x - 12.0:
			continue
		var n := _crowding(p, 5.0) + _thicket(p, 6.5)
		if _in_sight(p):
			n += 4
		if n < best_n:
			best = p
			best_n = n
		if n == 0:
			break
	return best


func _fit(p: Vector3, kind: StringName) -> bool:
	if not ForestWorld.in_playable(p.x, p.z, 20.0) or world.normal_at(p.x, p.z).y < 0.93:
		return false
	if kind != &"fish" and (p.y < ForestWorld.WATER_LEVEL + 0.8 or world.water_distance(p.x, p.z) < 9.0):
		return false
	var at := Vector2(p.x, p.z)
	if at.distance_to(ForestWorld.SPAWN) < HOME_CLEAR:
		return false
	var home := world.player_home()
	if home != Vector3.INF and home.distance_to(p) < HOME_CLEAR:
		return false
	for id: String in Camps.settlements():
		if Camps.site(Camps.settlements()[id]).distance_to(at) < TOWN_CLEAR:
			return false
	if world.story and world.story.active:
		var spot := world.story.spot()
		if spot.is_finite() and spot.distance_to(at) < 70.0:
			return false
	return world.cave_at(p) == null and not world.in_cave_cut(p.x, p.z, 25.0) and not world.in_glade(p.x, p.z, 45.0)


## The river's edge within a walk of `p`: dry, with the water a step ahead. The bank falls gently, so it is found by height.
func _bank(p: Vector3) -> Vector3:
	if world.water_distance(p.x, p.z) > 65.0:
		return Vector3.INF
	for i in 40:
		var level := world.height_at(p.x, p.z) - ForestWorld.WATER_LEVEL
		if level > 0.1 and level < 0.3:
			return p
		p += _to_water(p) * (clampf(level * 4.0, 0.5, 5.0) if level > 0.0 else -1.5)
	return Vector3.INF


## Downhill to the river.
func _to_water(p: Vector3) -> Vector3:
	var best := Vector3.FORWARD
	var least := INF
	for i in 16:
		var dir := Vector3(sin(i * TAU / 16.0), 0, cos(i * TAU / 16.0))
		var d := world.water_distance(p.x + dir.x * 5.0, p.z + dir.z * 5.0) + world.height_at(p.x + dir.x * 5.0, p.z + dir.z * 5.0)
		if d < least:
			least = d
			best = dir
	return best


func _query(p: Vector3, r: float) -> PhysicsShapeQueryParameters3D:
	var cyl := CylinderShape3D.new()
	cyl.radius = r
	cyl.height = 1.0
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cyl
	q.collision_mask = 1
	q.exclude = [(world.get_node("TerrainBody") as CollisionObject3D).get_rid()]
	q.transform.origin = p + Vector3.UP * 1.3
	return q


func _crowding(p: Vector3, r: float) -> int:
	return get_world_3d().direct_space_state.intersect_shape(_query(p, r), 12).size()


## Bushes and young firs near by: people work where there is room to stand, and where they can be seen.
func _thicket(p: Vector3, r: float) -> int:
	var q := _query(p, r)
	q.collision_mask = 4
	return get_world_3d().direct_space_state.intersect_shape(q, 12).size()


func _in_sight(p: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not cam.is_position_in_frustum(p + Vector3.UP):
		return false
	var ray := PhysicsRayQueryParameters3D.create(cam.global_position, p + Vector3.UP * 1.4, 1)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


## A free place for one man near `p` (not in a trunk or a stone).
func _free(p: Vector3) -> Vector3:
	for k in 24:
		var at := p + Vector3(sin(k * 2.4), 0, cos(k * 2.4)) * sqrt(float(k)) * 0.7
		var g := world.ground_point(at.x, at.z)
		if g.y > ForestWorld.WATER_LEVEL + 0.05 and _crowding(g, 0.55) == 0:
			return g
	return world.ground_point(p.x, p.z)


# ---------------------------------------------------------------- the meeting

## Puts a band of `kind` ahead of the player, or at `at`. False when there is no ground for it.
func start(kind: StringName, at := Vector3.INF, size := -1) -> bool:
	if active() or not SCENES.has(kind):
		return false
	var spot := at if at != Vector3.INF else _find(kind)
	if spot == Vector3.INF:
		return false
	place = spot
	scene = kind
	_count += 1
	_told = false
	_alarm = -1.0
	_talk = rng.randf_range(3.0, 8.0)
	_last.append(kind)
	if _last.size() > 2:
		_last.pop_front()
	var day := world.day_night.day
	if size <= 0:
		size = clampi(rng.randi_range(int(SCENES[kind][1]), 2 + day / 3), int(SCENES[kind][1]), int(SCENES[kind][2]))
		if world.story and world.story.leads():
			size = maxi(mini(size, 2), int(SCENES[kind][1]))
	size = mini(size, int(SCENES[kind][2]))
	var plants := world.get_node_or_null("Vegetation") as Vegetation
	if plants and kind not in [&"march", &"fish"]:
		plants.tread(spot, 5.5)
	var tribe := _tribe()
	var group := TribeGroup.new("band_%d" % _count, tribe, spot, spot)
	match kind:
		&"wood": _wood(tribe, group, size)
		&"kill": _kill(tribe, group, size)
		&"rest": _rest(tribe, group, size)
		&"march": _march(tribe, group, size)
		&"fish": _fish(tribe, group, size)
		&"dig": _dig(tribe, group, size)
		&"clash": _clash(tribe, group, size)
	if not men.is_empty():
		men.back().pack = PACKS[kind].duplicate()
	return true


func _tribe() -> StringName:
	var who := _enemies()
	var total := 0.0
	for w: float in who.values():
		total += w
	var r := rng.randf() * total
	for f: StringName in who:
		r -= float(who[f])
		if r <= 0.0:
			return f
	return Story.GREY


func _man(tribe: StringName, group: TribeGroup, at: Vector3, face: Vector3, weapon: StringName, stops: Array) -> HumanNPC:
	var variants: Array = world.factions.def_of(tribe).get("variants", ["GREY1"])
	var n := HumanNPC.new()
	var i := group.members.size()
	n.setup("band_%d_%s_%d" % [_count, tribe, i], tribe, str(variants[(i + _count) % variants.size()]), world.factions, world,
		place, at + Vector3.UP * 0.08, rng.randi())
	n.armed = true
	n.weapon = weapon
	n.territory_radius = 60.0
	n.group = group
	n.errand = stops
	group.members.append(n)
	add_child(n)
	var to := face - at
	n.rotation.y = atan2(to.x, to.z)
	return n


static func stop(at: Vector3, face: Vector3, chore: StringName, time := 0.0, carry: StringName = &"") -> Dictionary:
	return {"at": at, "face": face, "chore": chore, "time": time, "carry": carry}


func _around(a: float, r: float) -> Vector3:
	return _free(place + Vector3(sin(a), 0, cos(a)) * r)


func _put(path: String, at: Vector3, yaw := 0.0) -> Node3D:
	var n := AssetLib.instance(path)
	if n:
		add_child(n)
		n.global_position = world.ground_point(at.x, at.z)
		n.rotation.y = yaw
		_things.append(n)
	return n


func _basket(at: Vector3) -> void:
	_put("res://assets/models/props/SM_WickerBasket_01.gltf", at, rng.randf() * TAU)


## One splits logs, one carries them to the pile; the third looks round, the fourth works on his spear.
func _wood(tribe: StringName, group: TribeGroup, size: int) -> void:
	var a := rng.randf() * TAU
	var block := _around(a, 2.0)
	men.append(_man(tribe, group, block, place, &"club", [stop(block, place, &"chop")]))
	var pile := _around(a + 0.9, 4.5)
	for i in 6:
		var billet := ChorePose._log(0.8, 0.5)
		add_child(billet)
		billet.rotation = Vector3(PI * 0.5, a, 0)
		var side := Vector3(cos(a), 0, -sin(a)) * ((i % 3) - 1.0 + (0.5 if i >= 3 else 0.0)) * 0.22
		billet.global_position = world.ground_point(pile.x, pile.z) + side + Vector3.UP * (0.1 + 0.18 * (i / 3))
		_things.append(billet)
	var beside := _free(pile + (place - pile).normalized() * 1.2)
	var stump := _around(a + 3.0, 13.0)
	men.append(_man(tribe, group, stump, place, &"club", [stop(stump, stump + (stump - place), &"pick", 5.0),
		stop(beside, pile, &"pick", 4.0, &"haul")]))
	if size > 2:
		var s := _around(a + 4.2, 5.0)
		men.append(_man(tribe, group, s, s + (s - place), &"spear", [stop(s, s + (s - place), &"watch")]))
	if size > 3:
		var s := _around(a + 5.3, 3.5)
		men.append(_man(tribe, group, s, place, &"bow", [stop(s, place, &"sharpen")]))


## A carcass between them. The meat is still there for whoever wins it.
func _kill(tribe: StringName, group: TribeGroup, size: int) -> void:
	var beast := world.wildlife.spawn(&"deer", place, "band_kill_%d" % _count) if world.wildlife else null
	var a := rng.randf() * TAU
	if beast:
		beast.set_meta(&"staged", true)  # neither saved nor counted as hunted (Wildlife)
		beast.rotation.y = a
		_things.append(beast)
		_fell(beast)
	for i in mini(size, 2):
		var s := _around(a + PI * i, 1.35)
		men.append(_man(tribe, group, _around(a + PI * i, 4.5), place, [&"spear", &"bow"][i], [stop(s, place, &"cut")]))
	if size > 2:
		var s := _around(a + 1.6, 6.0)
		men.append(_man(tribe, group, s, s + (s - place), &"bow", [stop(s, s + (s - place), &"watch", 14.0),
			stop(_around(a + 2.6, 5.0), place, &"watch", 10.0)]))
	if size > 3:
		var s := _around(a + 4.4, 4.0)
		men.append(_man(tribe, group, s, place, &"club", [stop(s, place, &"scrape")]))


## It has to have stood on its feet for a moment, or the limp body hangs where it was put.
func _fell(beast: Animal) -> void:
	await get_tree().create_timer(0.5).timeout
	if is_instance_valid(beast) and not beast.is_dead():
		beast._push_v = beast.global_transform.basis.x * 2.0  # over on its side
		beast.die(&"hunted")


## Round a fire. Sometimes not all of them sit there of their own will.
func _rest(tribe: StringName, group: TribeGroup, size: int) -> void:
	var fire := Campfire.new()
	fire.structure_id = "band_fire"
	add_child(fire)
	fire.remove_from_group("interactable")
	fire.remove_from_group("structure")
	fire.global_position = place
	fire.load_state({"fuel": Campfire.MAX_FUEL, "lit": true, "eternal": true})
	_things.append(fire)
	var a := rng.randf() * TAU
	var jobs: Array[StringName] = [&"roast", &"eat", &"sharpen", &"warm"]
	for i in size:
		var s := _around(a + TAU * i / (size + 1.0), 1.75)
		men.append(_man(tribe, group, s, place, [&"club", &"spear", &"bow"][i % 3], [stop(s, place, jobs[i], 20.0),
			stop(s, place, &"warm", 9.0)]))
	_basket(_around(a + 0.4, 3.0))
	if size >= 2 and rng.randf() < 0.45:
		_tie_up(_around(a + TAU * size / (size + 1.0), 2.6))


func _tie_up(at: Vector3) -> void:
	_captive = StoryPerson.new()
	_captive.id = "captive"
	_captive.name_key = "NPC_CAPTIVE"
	_captive.body = ["M3", "F1", "M1"][rng.randi() % 3]
	_captive.tribe = &"tua"
	_captive.idle = "SAY_CAPTIVE_HUSH"
	_captive.seated = true
	_captive.chore_seated = &""  # his hands are tied
	add_child(_captive)
	_captive.global_position = at
	_captive.rotation.y = atan2(place.x - at.x, place.z - at.z)
	_captive.spoke.connect(_thanks)


func _thanks(said: int) -> void:
	if said < 2:
		return
	var reward: Array = [[&"bandage", 2], [&"amulet", 1], [&"arrow", 6], [&"herbal_tonic", 1]][rng.randi() % 4]
	world.player.give_item(reward[0], reward[1])
	_captive.idle = ""
	_captive.seated = false
	_captive.remove_from_group("interactable")


## In file along the trail, loads on their shoulders.
func _march(tribe: StringName, group: TribeGroup, size: int) -> void:
	_path = _way_past()
	_path_i = 1
	place = _path[0]
	group.home = place
	var dir := (_path[1] - _path[0]).normalized()
	for i in size:
		var s := _free(_path[0] - dir * 2.4 * i)
		men.append(_man(tribe, group, s, s + dir, [&"spear", &"club", &"bow"][i % 3],
			[stop(s, s + dir, &"watch" if i == 0 else &"haul", 0.0, &"" if i == 0 else &"haul")]))


## A line that crosses the player's way: along the nearest trail if one runs by, else over open ground.
func _way_past() -> PackedVector3Array:
	var out := PackedVector3Array()
	var here := Vector2(place.x, place.z)
	var me := Vector2(world.player.global_position.x, world.player.global_position.z)
	var line := PackedVector2Array()
	var near := 40.0
	var from := 0
	for t: PackedVector2Array in ForestWorld.Layout.trails:
		for i in t.size():
			if t[i].distance_to(here) < near:
				near = t[i].distance_to(here)
				line = t
				from = i
	if line.size() > 4:
		var back := from > line.size() / 2
		var ahead := line[maxi(from - 4, 0) if back else mini(from + 4, line.size() - 1)]
		if ahead.distance_to(me) > here.distance_to(me) + 20.0 and from > 6 and from < line.size() - 6:
			back = not back
		var i := from
		while i >= 0 and i < line.size() and out.size() < 60:
			out.append(world.ground_point(line[i].x, line[i].y))
			i += -1 if back else 1
	if out.size() < 6:
		out.clear()
		var to := (me - here).normalized().rotated(rng.randf_range(0.18, 0.4) * (1.0 if rng.randf() < 0.5 else -1.0))
		var at := here
		for i in 34:
			var p := world.ground_point(at.x, at.y)
			if i > 5 and (not world.habitat_ok_for_people(p) or world.water_distance(p.x, p.z) < 2.0):
				break
			out.append(p)
			at += to * 7.0
	return out


func _fish(tribe: StringName, group: TribeGroup, size: int) -> void:
	var water := _to_water(place)
	var along := water.cross(Vector3.UP)
	for i in mini(size, 2):
		var s := _free(place + along * (i * 5.0))
		men.append(_man(tribe, group, s, s + water, &"spear", [stop(s, s + _to_water(s) * 3.0, &"fish", 26.0),
			stop(s, s + _to_water(s) * 3.0, &"drink", 8.0)]))
	_basket(place - water * 1.6 + along)
	if size > 2:
		var s := _free(place - water * 3.2 + along * 2.0)
		men.append(_man(tribe, group, s, place, &"club", [stop(s, place, &"cut")]))


func _dig(tribe: StringName, group: TribeGroup, size: int) -> void:
	var a := rng.randf() * TAU
	for i in size:
		var s := _around(a + 2.1 * i, 2.1)
		men.append(_man(tribe, group, s, place, [&"club", &"spear", &"bow"][i],
			[stop(s, place, &"dig" if i < 2 else &"pick", 17.0), stop(s, place, &"pick" if i < 2 else &"dig", 7.0)]))
	_basket(place)


## Two peoples who found the same ground. They face each other until he is near enough to see how it ends.
func _clash(tribe: StringName, group: TribeGroup, size: int) -> void:
	var other: StringName = &"kharum" if tribe != &"kharum" else Story.GREY
	var theirs := TribeGroup.new("band_%d_b" % _count, other, place, place)
	var a := rng.randf() * TAU
	for i in size:
		var mine := i % 2 == 0
		var off := Vector3(sin(a), 0, cos(a)) * (6.5 if mine else -6.5) + Vector3(cos(a), 0, -sin(a)) * (i / 2) * 2.4
		var s := _free(place + off)
		var n := _man(tribe if mine else other, group if mine else theirs, s, place, [&"spear", &"spear", &"club", &"club"][i % 4],
			[stop(s, place, &"watch")])
		if mine:
			men.append(n)
		else:
			_rivals.append(n)


# ---------------------------------------------------------------- while it lasts

func _living(list: Array[HumanNPC]) -> Array:
	return list.filter(func(n: Variant) -> bool: return is_instance_valid(n) and not n.is_dead())


func _run(dt: float, at: Vector3) -> void:
	var alive := _living(men)
	var rivals := _living(_rivals)
	var near := INF
	for n: Variant in men + _rivals:
		if is_instance_valid(n):
			near = minf(near, n.global_position.distance_to(at))
	if near == INF:
		near = place.distance_to(at)
	if near > GONE or (scene == &"march" and near > 120.0 and _path_i >= _path.size()):
		clear()
		return
	if scene == &"march" and not alive.is_empty():
		_lead(alive)
	if scene == &"clash":
		_set_on(alive, rivals, at)
	if is_instance_valid(_captive) and alive.is_empty() and _captive.idle == "SAY_CAPTIVE_HUSH":
		_captive.idle = "SAY_CAPTIVE_2"
		_captive.heard = 0
		_captive.lines = PackedStringArray(["SAY_CAPTIVE_1", "SAY_CAPTIVE_2"])
	_mind_alarm(dt, alive)
	_murmur(dt, alive, at)


func _lead(alive: Array) -> void:
	var first: HumanNPC = alive[0]
	if first.state != HumanNPC.State.WORK:
		return
	while _path_i < _path.size() and _flat(first.global_position, _path[_path_i]) < 4.0:
		_path_i += 1
	var goal := _path[mini(_path_i, _path.size() - 1)]
	first.errand[0].at = goal
	first.errand[0].face = goal + (goal - first.global_position)
	place = first.global_position
	for i in alive.size():
		var n: HumanNPC = alive[i]
		n.home = place  # what they hold is the ground they walk on
		if i == 0:
			continue
		var before: HumanNPC = alive[i - 1]
		var gap := before.global_position - n.global_position
		gap.y = 0.0
		n.errand[0].at = before.global_position - gap.normalized() * 1.3 if gap.length() > 2.3 else n.global_position
		n.errand[0].face = before.global_position


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _set_on(alive: Array, rivals: Array, at: Vector3) -> void:
	if alive.is_empty() or rivals.is_empty():
		for n: HumanNPC in alive + rivals:  # whoever is left goes through what the others had
			if n.errand.size() == 1 and n.errand[0].chore == &"watch":
				for d: Variant in men + _rivals:
					if is_instance_valid(d) and d.is_dead():
						var s := _free(d.global_position + (n.global_position - d.global_position).normalized() * 1.1)
						n.errand = [stop(s, d.global_position, &"search", 14.0), stop(s, d.global_position, &"watch", 8.0)]
						break
		return
	if place.distance_to(at) > CLASH_AT:
		return
	for side: Array in [[alive, rivals], [rivals, alive]]:
		for i in side[0].size():
			var n: HumanNPC = side[0][i]
			if n.state in [HumanNPC.State.WORK, HumanNPC.State.IDLE, HumanNPC.State.RECOVER]:
				n._engage(side[1][i % side[1].size()])


## The first to see him calls out; the rest drop what they hold a breath later.
func _mind_alarm(dt: float, alive: Array) -> void:
	var seen := false
	for n: HumanNPC in alive:
		seen = seen or (n.state == HumanNPC.State.COMBAT and n.foe == world.player)
		if seen and not _told:
			_told = true
			_alarm = rng.randf_range(TELL.x, TELL.y)
			Sfx.play_voice(&"raid_cry", n.global_position + Vector3.UP * 1.6, 80.0, -2.0)
	if not seen:
		_told = false
		return
	if _alarm > 0.0:
		_alarm -= dt
		if _alarm <= 0.0:
			for n: HumanNPC in alive:
				if n.global_position.distance_to(world.player.global_position) < REACH and n.state in \
						[HumanNPC.State.WORK, HumanNPC.State.IDLE, HumanNPC.State.SUSPICIOUS, HumanNPC.State.INVESTIGATE,
							HumanNPC.State.WARN, HumanNPC.State.RECOVER]:
					n._engage(world.player)


## They talk among themselves: heard before they are seen.
func _murmur(dt: float, alive: Array, at: Vector3) -> void:
	_talk -= dt
	if _talk > 0.0 or alive.size() < 2 or _told:
		return
	_talk = rng.randf_range(9.0, 20.0)
	var n: HumanNPC = alive[rng.randi() % alive.size()]
	if n.global_position.distance_to(at) < 45.0:
		Sfx.play_voice(&"raid_chatter", n.global_position + Vector3.UP * 1.5, 45.0, -9.0)


## The band is behind him, or the game moves him elsewhere.
func clear() -> void:
	for n: Variant in men + _rivals:
		if is_instance_valid(n):
			n.queue_free()
	for t in _things:
		if is_instance_valid(t):
			t.queue_free()
	if is_instance_valid(_captive):
		_captive.queue_free()
	_captive = null
	men.clear()
	_rivals.clear()
	_things.clear()
	_path.clear()
	scene = &""
	_walked = 0.0
	_since = 0.0
