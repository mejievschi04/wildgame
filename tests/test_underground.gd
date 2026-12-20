extends TestCase
## The baked underground (world/cave/): the Cave of Three Fires streamed in under the hill. Checks the bake as the
## game reads it (rooms, route, water, light, formations), the rock's collision along every way through it, the
## streaming in and out, and what the save keeps.

const CAVE_ID := &"three_fires"


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 5:
		await tree.physics_frame
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _cave(s: GameSession) -> UndergroundCave:
	var cs := s.world.cave_system
	if cs == null:
		return null
	for c in cs.caves:
		if c.def.id == CAVE_ID:
			return c
	return null


## Takes the player (and the camera with them) to the cave's first mouth, then loads all of the cave: a cave further
## than its unload distance from the camera is let go again on the next frame.
func _go_to(s: GameSession, cave: UndergroundCave) -> void:
	var at := _v(cave.meta.route[0])
	s.player.global_position = Vector3(at.x, s.world.height_at(at.x, at.z) + 1.0, at.z)
	await tree.process_frame
	await tree.process_frame
	cave.load_now()
	await tree.physics_frame


func _v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


## Every point of the main way and of the side ways, in order.
func _ways(cave: UndergroundCave) -> Array:
	var ways: Array = [cave.meta.route]
	ways.append_array(cave.meta.side_routes)
	return ways


func _ray(s: GameSession, from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.hit_back_faces = true
	return s.world.get_world_3d().direct_space_state.intersect_ray(q)


## A point 1.2 m over the floor of a room, near its middle (offset in x, z), or Vector3.INF if no floor is found.
func _in_room(cave: UndergroundCave, id: String, offset := Vector2.ZERO) -> Vector3:
	var a: Array = cave.rooms[cave.room_index[id]].aabb
	var x := (float(a[0]) + float(a[3])) * 0.5 + offset.x
	var z := (float(a[2]) + float(a[5])) * 0.5 + offset.y
	var y := float(a[1]) + 0.3
	while y < float(a[4]):
		var f := cave.floor_at(Vector3(x, y, z))
		if not is_nan(f):
			return Vector3(x, f + 1.2, z)
		y += 0.5
	return Vector3.INF


func _rope_at(p: Vector3) -> CaveRope:
	for r: Node in tree.get_nodes_in_group("climbable"):
		if r is CaveRope and Vector2((r as Node3D).global_position.x - p.x, (r as Node3D).global_position.z - p.z).length() < 4.0:
			return r
	return null


func _rope_near(p: Vector3) -> bool:
	for r: Node in tree.get_nodes_in_group("climbable"):
		if r is Node3D and Vector2((r as Node3D).global_position.x - p.x, (r as Node3D).global_position.z - p.z).length() < 4.0:
			return true
	return false


## The first hit on the cave rock itself along a ray (going through formations' and props' own bodies).
func _rock_ray(s: GameSession, from: Vector3, to: Vector3) -> Dictionary:
	var ex: Array[RID] = []
	for i in 6:
		var q := PhysicsRayQueryParameters3D.create(from, to, 1, ex)
		q.hit_back_faces = true
		var hit := s.world.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() or _is_rock(hit):
			return hit
		ex.append(hit.rid)
	return {}


func _is_rock(hit: Dictionary) -> bool:
	return not hit.is_empty() and hit.collider is Node and (hit.collider as Node).is_in_group(UndergroundCave.CAVE_GROUP)


# ---------------------------------------------------------------- the plan

func test_cave_is_built_from_its_definition() -> void:
	var s := await _boot()
	var cave := _cave(s)
	check(cave != null, "the Cave of Three Fires is in the world")
	if cave == null:
		await _teardown(s)
		return
	var fams := cave.def.families
	for f: String in ["limestone", "river", "den", "human", "giant"]:
		check(f in fams, "the cave has its %s part" % f)
	var ids: Array = []
	for r: Dictionary in cave.rooms:
		ids.append(r.id)
	for id: String in ["mouth_a", "mouth_b", "den", "sanctuary", "flooded", "cavern", "chimney", "squeeze", "crawl"]:
		check(id in ids, "room %s is baked" % id)
	var stats: Dictionary = cave.meta.stats
	check(int(stats.stalactites) > 100 and int(stats.stalagmites) > 50 and int(stats.columns) > 0,
			"formations baked (%s)" % stats)
	check(cave.meta.falls.size() >= 1, "a waterfall")
	var skylight := false
	for l: Dictionary in cave.meta.lights:
		skylight = skylight or l.type == "skylight"
	check(skylight, "an opening in the roof lets the sky in")
	await _teardown(s)


## The rooms are not all the same: a monumental hall, narrow ways, rooms of different size and sound.
func test_rooms_differ() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var sizes := {}
	var monumental := 0
	var reverbs := {}
	for r: Dictionary in cave.rooms:
		sizes[snappedf(float(r.size), 5.0)] = true
		monumental += 1 if bool(r.get("monumental", false)) else 0
		reverbs[str(r.reverb)] = true
	check(monumental >= 1, "at least one monumental room")
	check(sizes.size() >= 6, "rooms of many sizes (%d)" % sizes.size())
	check(reverbs.size() >= 6, "rooms sound different (%d reverbs)" % reverbs.size())
	await _teardown(s)


# ---------------------------------------------------------------- walking it

## Each way through the cave stays in the cave's air with room for a crouching body over a floor, and its steps are
## no taller than a climb (the rope stretch in the climb is the one exception the bake flags as a rope).
func test_every_way_is_walkable() -> void:
	var s := await _boot()
	for cave: UndergroundCave in s.world.cave_system.caves:  # every cave of world/cave/defs
		await _every_way_is_walkable(s, cave)
	await _teardown(s)


func _every_way_is_walkable(s: GameSession, cave: UndergroundCave) -> void:
	print("  [%s]" % cave.def.id)
	await _go_to(s, cave)
	await tree.physics_frame
	for way: Array in _ways(cave):
		var lost := 0
		var low := 0
		for pt: Array in way:
			var p := _v(pt) + Vector3.UP * 0.4
			var f := cave.floor_at(p)
			if is_nan(f) or not cave.in_cave_air(p):
				# the approach to a mouth is open hillside: the heightmap carries it there
				var ground := s.world.height_at(p.x, p.z)
				if cave.sky_at(p) < 0.5 or absf(ground - float(pt[1])) > 0.5:
					lost += 1
				continue
			if cave.clearance_at(p) < 1.15:
				low += 1
		check(lost == 0, "way from %s: every point in the cave's air (%d lost of %d)" % [_v(way[0]).snappedf(1), lost, way.size()])
		check(low == 0, "way from %s: room to crouch everywhere (%d too low)" % [_v(way[0]).snappedf(1), low])


## The rock's collision is there under every point of every way, and nothing solid stands in the way at head height
## between neighbouring points (no wall across a passage, no gap to fall through).
func test_rock_holds_along_every_way() -> void:
	var s := await _boot()
	for cave: UndergroundCave in s.world.cave_system.caves:  # every cave of world/cave/defs
		await _rock_holds_along_every_way(s, cave)
	await _teardown(s)


func _rock_holds_along_every_way(s: GameSession, cave: UndergroundCave) -> void:
	print("  [%s]" % cave.def.id)
	await _go_to(s, cave)
	await tree.physics_frame
	await tree.physics_frame
	for way: Array in _ways(cave):
		var holes := 0
		var walls := 0
		var where: Array = []
		var prev := Vector3.INF
		for pt: Array in way:
			var p := _v(pt)
			var down := _ray(s, p + Vector3.UP * 1.0, p + Vector3.DOWN * 3.0)
			if down.is_empty():
				holes += 1
			if prev != Vector3.INF and not _connected(cave, prev, p):
				walls += 1
				where.append("%s → %s" % [prev.snappedf(0.1), p.snappedf(0.1)])
			prev = p
		check(holes == 0, "way from %s: solid floor under every point (%d holes)" % [_v(way[0]).snappedf(1), holes])
		check(walls == 0, "way from %s: no rock across the passage (%d at %s)" % [_v(way[0]).snappedf(1), walls, where])


## A crouching body can get from a to b over the cave's floor grid (0.5 m cells): each step to a neighbouring cell
## keeps to a floor within a stride (0.6 m up or down) with head room for a crouch, a bigger step is taken where it
## is within a pull-up or a rope hangs. Searched in a box round the two points.
func _connected(cave: UndergroundCave, a: Vector3, b: Vector3) -> bool:
	var step := cave.vox
	var box := AABB(a, Vector3.ZERO).expand(b).grow(8.0)
	var key := func(p: Vector3) -> Vector2i: return Vector2i(roundi(p.x / step), roundi(p.z / step))
	var goal: Vector2i = key.call(b)
	var seen := {}
	var open: Array = [Vector3(a.x, a.y, a.z)]
	seen[key.call(a)] = true
	var n := 0
	while not open.is_empty() and n < 20000:
		var c: Vector3 = open.pop_front()
		n += 1
		var kc: Vector2i = key.call(c)
		if absi(kc.x - goal.x) <= 1 and absi(kc.y - goal.y) <= 1 and absf(c.y - b.y) < 1.0:
			return true
		for d: Vector2 in [Vector2(step, 0), Vector2(-step, 0), Vector2(0, step), Vector2(0, -step)]:
			var q := Vector3(c.x + d.x, c.y, c.z + d.y)
			if not box.has_point(Vector3(q.x, box.position.y + 1.0, q.z)):
				continue
			var kq: Vector2i = key.call(q)
			if seen.has(kq):
				continue
			var f := cave.floor_at(Vector3(q.x, c.y + 0.6, q.z))
			if is_nan(f) or f < c.y - 0.6:
				# down a drop, or up a ledge: a pull-up, or a rope
				var up := cave.floor_at(Vector3(q.x, c.y + Player.MANTLE_MAX, q.z))
				var down := cave.floor_at(Vector3(q.x, c.y - 0.2, q.z))
				if not is_nan(up) and up > c.y + 0.5 and up - c.y <= Player.MANTLE_MAX:
					f = up
				elif not is_nan(down) and (c.y - down <= 2.5 or _rope_near(q)):
					f = down
				else:
					var rope := _rope_at(q)
					if rope:  # hand over hand to the top of the rope
						f = cave.floor_at(Vector3(q.x, rope.top_y + 0.3, q.z))
				if is_nan(f):
					continue
			var head := cave.clearance_at(Vector3(q.x, f + 0.3, q.z))
			if is_nan(head) or head < 1.15:
				continue
			seen[kq] = true
			open.append(Vector3(q.x, f, q.z))
	return false


## A player put down anywhere along the main way lands on the cave floor and stays in the cave (no fall through
## the rock, no pop out through the hill).
func test_player_stands_on_the_cave_floor() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var cs := s.world.cave_system
	var w := s.world
	cave.load_now()
	var p := s.player
	var route: Array = cave.meta.route
	var bad: Array = []
	for k in range(0, route.size(), maxi(1, route.size() / 10)):
		var at := _v(route[k])
		p.global_position = at + Vector3.UP * 0.6
		p.velocity = Vector3.ZERO
		for i in 30:
			await tree.physics_frame
		var feet := p.global_position
		var f := cs.floor_at(feet + Vector3.UP * 0.5)
		if is_nan(f):
			f = w.height_at(feet.x, feet.z)  # out on the hillside in front of a mouth
		if is_nan(f) or absf(feet.y - f) > 0.6 or feet.y < at.y - 1.0:
			bad.append("%s→%s" % [at.snappedf(0.1), feet.snappedf(0.1)])
	check(bad.is_empty(), "the player stands where put on the route: %s" % [bad])
	await _teardown(s)


## Two ways out: both ends of the main way are under the open sky, so nobody is shut in by one path.
func test_two_ways_out() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var route: Array = cave.meta.route
	var a := _v(route[0]) + Vector3.UP * 1.0
	var b := _v(route[-1]) + Vector3.UP * 1.0
	check(cave.sky_at(a) > 0.5, "the first mouth sees the sky (%.2f)" % cave.sky_at(a))
	check(cave.sky_at(b) > 0.5, "the second mouth sees the sky (%.2f)" % cave.sky_at(b))
	check(a.distance_to(b) > 60.0, "the two mouths are apart (%.0f m)" % a.distance_to(b))
	await _teardown(s)


# ---------------------------------------------------------------- light, air, water

## Dark deep in: no daylight in the sanctuary or the den; daylight fades from the mouth inwards.
func test_dark_deep_in_and_fades_from_the_mouth() -> void:
	var s := await _boot()
	var cave := _cave(s)
	for id: String in ["sanctuary", "den", "burial"]:
		var c := _in_room(cave, id)
		check(cave.sky_at(c) < 0.05, "%s is dark (sky %.3f)" % [id, cave.sky_at(c)])
	var route: Array = cave.meta.route
	var first := cave.sky_at(_v(route[0]) + Vector3.UP)
	var fifth := cave.sky_at(_v(route[mini(5, route.size() - 1)]) + Vector3.UP)
	var deep := cave.sky_at(_v(route[route.size() / 2]) + Vector3.UP)
	check(first > fifth and fifth >= deep, "light falls off inwards (%.2f > %.2f >= %.2f)" % [first, fifth, deep])
	await _teardown(s)


## The air deep in holds the cave's temperature whatever the weather; at the mouth it is the weather's.
func test_cave_air_temperature_and_shelter() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var cs := s.world.cave_system
	var deep := _in_room(cave, "sanctuary")
	var t_cold := cs.temperature_at(deep, -20.0)
	var t_hot := cs.temperature_at(deep, 30.0)
	check(absf(t_cold - t_hot) < 3.0, "deep air barely follows the weather (%.1f / %.1f)" % [t_cold, t_hot])
	check(cs.roofed(deep), "rock overhead deep in")
	check(cs.shelter_at(deep) > 7.0, "deep in shelters (%.1f)" % cs.shelter_at(deep))
	await _teardown(s)


## Water only where the bake put it: the lake under the cavern is water, the dry sanctuary is not, and no water
## surface stands above the rock's own floor-to-ceiling interval (water does not pass walls).
func test_water_lies_in_the_rock() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var cs := s.world.cave_system
	var lake: Dictionary = cave.meta.water[0]
	var fall: Dictionary = cave.meta.falls[0]
	var pool := _v(fall.bottom) + Vector3(2.0, -0.6, 0.0)
	check(not is_nan(cs.water_depth(pool)), "water at the foot of the fall")
	eq(snappedf(cave.water_at(pool), 0.1), snappedf(float(lake.level), 0.1), "the pool is the lake")
	check(is_nan(cs.water_depth(_in_room(cave, "sanctuary"))), "no water in the sanctuary")
	# every wet column has its floor under its water and air over it
	var bad := 0
	var checked := 0
	for cz in range(0, cave.nz, 3):
		for cx in range(0, cave.nx, 3):
			var c := cz * cave.nx + cx
			var lv := cave.water_level[c]
			if lv < -500.0:
				continue
			checked += 1
			var p := Vector3(cave.g_lo.x + (cx + 0.5) * cave.vox, lv - 0.1, cave.g_lo.y + (cz + 0.5) * cave.vox)
			if not cave.in_cave_air(p + Vector3.UP * 0.2) and cave.sky_at(p) < 0.5:
				bad += 1
	check(checked > 100, "water columns to check (%d)" % checked)
	check(bad <= checked / 50, "water surfaces lie in open air, not in the rock (%d of %d)" % [bad, checked])
	await _teardown(s)


## The fall runs from its lip down into the lake, and the lip sits on the stream that feeds it.
func test_the_fall_drops_into_the_lake() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var fall: Dictionary = cave.meta.falls[0]
	var lip := _v(fall.lip)
	var bottom := _v(fall.bottom)
	check(lip.y - bottom.y > 6.0, "a real drop (%.1f m)" % (lip.y - bottom.y))
	eq(snappedf(bottom.y, 0.1), snappedf(float(cave.meta.water[0].level), 0.1), "it lands on the lake")
	var fed := false
	for w: Dictionary in cave.meta.water:
		if bool(w.get("stream", false)) and absf(float(w.level) - lip.y) < 2.0:
			fed = true
	check(fed, "a stream at the lip's height feeds it")
	await _teardown(s)


# ---------------------------------------------------------------- formations

## Stalactites hang from rock and stalagmites stand on rock: nothing floats.
func test_formations_are_rooted() -> void:
	var s := await _boot()
	for cave: UndergroundCave in s.world.cave_system.caves:  # every cave of world/cave/defs
		await _formations_are_rooted(s, cave)
	await _teardown(s)


func _formations_are_rooted(s: GameSession, cave: UndergroundCave) -> void:
	print("  [%s]" % cave.def.id)
	await _go_to(s, cave)
	await tree.physics_frame
	await tree.physics_frame
	var f: Dictionary = cave.meta.formations
	var tites: Array = f.stalactites
	var mites: Array = f.stalagmites
	var floating := 0
	var n := 0
	for k in range(0, tites.size(), maxi(1, tites.size() / 150)):
		var at := _v(tites[k])
		n += 1
		if not _is_rock(_ray(s, at + Vector3.DOWN * 0.15, at + Vector3.UP * 0.6)):
			floating += 1
	check(floating <= ceili(n / 20.0), "stalactites hang from the ceiling (%d of %d float)" % [floating, n])
	floating = 0
	n = 0
	var report: Array = []
	var buried := 0
	for k in range(0, mites.size(), maxi(1, mites.size() / 150)):
		var at := CaveDressing.mite_base(cave, _v(mites[k]))  # where the dressing stands it
		n += 1
		# the rock surface under its foot: from a metre above, down
		var hit := _rock_ray(s, at + Vector3.UP * 1.0, at + Vector3.DOWN * 1.0)
		var surface: float = (hit.position as Vector3).y if _is_rock(hit) else -INF
		if surface < at.y - 0.45:
			floating += 1
		elif surface > at.y + 0.35:
			buried += 1
		else:
			continue
		if report.size() < 6:
			report.append("%s rock %.2f" % [at.snappedf(0.01), surface])
	check(floating <= ceili(n / 20.0), "stalagmites stand on the floor (%d of %d float): %s" % [floating, n, report])
	check(buried <= ceili(n / 20.0), "stalagmites are not sunk in the floor (%d of %d): %s" % [buried, n, report])
	# a stalagmite grows under drip: one within reach above it
	var under := 0
	for m: Array in mites:
		var mp := _v(m)
		for t: Array in tites:
			if Vector2(mp.x - float(t[0]), mp.z - float(t[2])).length() < 0.4 and float(t[1]) > mp.y:
				under += 1
				break
	check(under >= mites.size() * 9 / 10, "stalagmites stand under stalactites (%d of %d)" % [under, mites.size()])


# ---------------------------------------------------------------- streaming and sight

## The cave loads before the player reaches it and goes again when far, as often as one walks in and out.
func test_streams_in_and_out_repeatedly() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var slot := s.world.cave_system.caves.find(cave)
	var p := s.player
	var mouth := _v(cave.meta.route[0])
	for round_ in 3:
		p.set_physics_process(false)
		p.global_position = mouth + Vector3(cave.def.unload_distance + 80.0, 40.0, 0.0)
		for i in 10:
			await tree.process_frame
		check(not cave.is_loaded() and cave._nodes.is_empty(), "round %d: unloaded when far" % round_)
		check(s.world._terrain_mat.get_shader_parameter("cave_loaded")[slot] == 0.0, "distant hillside has no empty hole")
		p.global_position = mouth + Vector3(cave.def.preload_distance - 20.0, 20.0, 0.0)
		var frames := 0
		while not cave.is_loaded() and frames < 600:
			await tree.process_frame
			frames += 1
		check(cave.is_loaded(), "round %d: loaded before the mouth (%d frames)" % [round_, frames])
		check(s.world._terrain_mat.get_shader_parameter("cave_loaded")[slot] == 1.0, "loaded cave opens the terrain")
	p.set_physics_process(true)
	await _teardown(s)


## From the sanctuary one sees neither the cavern nor the mouths: the rooms there are hidden.
func test_room_visibility() -> void:
	var s := await _boot()
	var cave := _cave(s)
	cave.load_now()
	cave.update_visibility(_in_room(cave, "sanctuary"))
	check(cave.room_visible("sanctuary"), "the sanctuary is drawn from inside it")
	check(not cave.room_visible("cavern"), "the cavern is not drawn from the sanctuary")
	check(not cave.room_visible("mouth_b"), "the far mouth is not drawn from the sanctuary")
	await _teardown(s)


# ---------------------------------------------------------------- life and the save

## A bear's den: the way there is big enough for the bear, and the bear lives in it.
func test_bear_den_fits_a_bear() -> void:
	var s := await _boot()
	var cave := _cave(s)
	cave.load_now()
	for i in 10:
		await tree.physics_frame
	var bears: Array = []
	for a: Node in tree.get_nodes_in_group("animal"):
		if a.has_meta("cave_den") and s.world.is_ancestor_of(a):  # (a world torn down by an earlier test may linger a frame)
			bears.append(a)
	check(bears.size() == 1, "one animal lives in the den (%d)" % bears.size())
	var den_way: Array = []
	for way: Array in cave.meta.side_routes:
		var end := _v(way[-1])
		if cave.room_at(end + Vector3.UP) == cave.room_index["den"]:
			den_way = way
	check(not den_way.is_empty(), "a way leads to the den")
	var tight := INF
	for pt: Array in den_way:
		tight = minf(tight, cave.clearance_at(_v(pt) + Vector3.UP * 0.4))
	var bear: Dictionary = ItemDB.get_animal(&"bear") if ItemDB.has_method("get_animal") else {}
	var tall := float(bear.get("height", 1.95)) * float(bear.get("model_scale", 1.35)) * 0.75
	check(tight > tall, "the den's way is tall enough for a bear on all fours (%.2f m, needs %.2f)" % [tight, tall])
	await _teardown(s)


## Finding the cave and killing what lived in it are kept across a save; the plan itself is not re-rolled.
func test_save_keeps_the_cave() -> void:
	var s := await _boot()
	var cs := s.world.cave_system
	cs._discovered[String(CAVE_ID)] = true
	cs.resident_died("three_fires:bear")
	var d := cs.save_state()
	cs.load_state({})
	check(not cs.is_discovered(String(CAVE_ID)), "cleared")
	cs.load_state(JSON.parse_string(JSON.stringify(d)))
	check(cs.is_discovered(String(CAVE_ID)), "discovery survives the save")
	check(cs.resident_gone("three_fires:bear"), "a killed bear stays dead")
	var cave := _cave(s)
	var before: Array = cave.meta.route.duplicate(true)
	cave.load_now()
	eq(cave.meta.route, before, "the cave is the same after loading again")
	await _teardown(s)


# ---------------------------------------------------------------- building

## In the cave the rock is the room: nothing through the ceiling or into the walls, nothing in the cave's water;
## a fire wants head room for its smoke. Outside the cave the cave has no say.
func test_building_respects_the_rock() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var cs := s.world.cave_system
	var spot := _in_room(cave, "sanctuary", Vector2(4.0, -3.0))
	check(spot != Vector3.INF, "a floor in the sanctuary")
	var floor_y := cave.floor_at(spot)
	var at := Transform3D(Basis(), Vector3(spot.x, floor_y, spot.z))
	var head := cave.clearance_at(spot)
	eq(cs.build_problem(at, Vector3(0.6, 0.5, 0.6), true), "", "a small piece fits on the sanctuary floor")
	eq(cs.build_problem(at, Vector3(0.6, head + 0.5, 0.6), true), "BUILD_INVALID_CEILING",
			"a piece taller than the room (%.1f m) is refused" % head)
	eq(cs.build_problem(at, Vector3(60.0, 0.5, 60.0), true), "BUILD_INVALID_BLOCKED", "a footprint into the walls is refused")
	var fall: Dictionary = cave.meta.falls[0]
	var pool := _v(fall.bottom) + Vector3(3.0, 0.0, 0.0)
	var pf := cave.floor_at(pool + Vector3.DOWN * 0.5)
	if not is_nan(pf):
		pool.y = pf
	eq(cs.build_problem(Transform3D(Basis(), pool), Vector3(1.0, 0.5, 1.0), false), "BUILD_INVALID_WATER", "not in the lake")
	# the crawl: a fire under the low rock is refused, a bed is not
	var crawl := Vector3.INF
	var lowest := INF
	for way: Array in cave.meta.side_routes:
		for pt: Array in way:
			var p := _v(pt) + Vector3.UP * 0.4
			if cave.room_at(p) == cave.room_index["crawl"] and cave.clearance_at(p) < lowest:
				lowest = cave.clearance_at(p)
				crawl = _v(pt)
	if crawl != Vector3.INF and lowest < 3.0:
		var cf := Transform3D(Basis(), Vector3(crawl.x, cave.floor_at(crawl + Vector3.UP * 0.4), crawl.z))
		eq(cs.build_problem(cf, Vector3(1.4, 0.6, 1.4), true, true), "BUILD_INVALID_CEILING",
				"no fire under %.1f m of rock" % lowest)
	var outside := _v(cave.meta.route[0]) + Vector3(40.0, 0.0, 0.0)
	outside.y = s.world.height_at(outside.x, outside.z)
	eq(cs.build_problem(Transform3D(Basis(), outside), Vector3(2, 2.5, 2), true), "", "outside, the cave has no say")
	await _teardown(s)


## A foundation aimed at the cave floor sits on that floor, not on the hillside over the cave.
func test_foundation_sits_on_the_cave_floor() -> void:
	var s := await _boot()
	var cave := _cave(s)
	cave.load_now()
	await tree.physics_frame
	var bc := s.player.build
	bc.piece_id = &"foundation"
	bc.def = ItemDB.get_piece(&"foundation")
	var spot := _in_room(cave, "sanctuary", Vector2(4.0, -3.0))
	var f := cave.floor_at(spot)
	var res := bc.evaluate(Vector3(spot.x, f, spot.z), Vector3.UP, null, 0.0)
	var y: float = (res.xform as Transform3D).origin.y
	check(absf(y - f) < 0.6, "the foundation is at the cave floor (%.2f vs floor %.2f, hill %.2f)" % [y, f,
			s.world.height_at(spot.x, spot.z)])
	await _teardown(s)


# ---------------------------------------------------------------- climbing

func _block(s: GameSession, at: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	s.world.add_child(b)
	b.global_position = at + Vector3.UP * size.y * 0.5
	return b


## Holding jump and forward against a waist-to-head high block pulls the body up onto it; a ledge with no room
## over it (a slab of rock just above) is not climbed, and the body never ends inside rock.
func test_pull_up_onto_a_ledge() -> void:
	var s := await _boot()
	var p := s.player
	var w := s.world
	for i in 60:
		await tree.physics_frame
	var feet := p.global_position
	p.rotation.y = 0.0  # facing -z
	var ground := w.height_at(feet.x, feet.z - 1.2)
	var block := _block(s, Vector3(feet.x, ground - 0.2, feet.z - 1.6), Vector3(2.0, maxf(feet.y - ground, 0.0) + 1.6, 1.4))
	await tree.physics_frame
	p.teleport_to(Vector3(feet.x, feet.y, feet.z - 0.45))
	for i in 10:
		await tree.physics_frame
	var ledge := p.find_ledge()
	check(not ledge.is_empty(), "a 1.4 m ledge is found in front")
	var top_y := block.global_position.y + (block.get_child(0).shape as BoxShape3D).size.y * 0.5
	check(ledge.is_empty() or absf((ledge.top as Vector3).y - top_y) < 0.1, "the ledge's top is the block's (%s vs %.2f)" % [ledge.get("top"), top_y])
	if not ledge.is_empty():
		p.start_mantle(ledge)
	for i in 90:
		await tree.physics_frame
	check(absf(p.global_position.y - top_y) < 0.3, "the body is on top (%.2f vs %.2f)" % [p.global_position.y, top_y])
	# a slab 0.6 m over the top: no room, no climb
	var slab := _block(s, Vector3(feet.x, top_y + 0.6, feet.z - 1.6), Vector3(2.0, 0.4, 1.4))
	p.teleport_to(Vector3(feet.x, w.height_at(feet.x, feet.z), feet.z))
	for i in 20:
		await tree.physics_frame
	p.teleport_to(Vector3(feet.x, p.global_position.y, feet.z - 0.45))
	await tree.physics_frame
	check(p.find_ledge().is_empty(), "no pull-up under a low slab")
	block.queue_free()
	slab.queue_free()
	await _teardown(s)


## The den's owner: a warning before it comes for someone who walks in without fire; it gives ground before a torch
## while the den goes on behind it; with the rock at its back the torch no longer holds it off.
func test_den_owner_warns_and_gives_ground_to_fire() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var p := s.player
	cave.load_now()
	var bear: Animal = null
	for i in 400:
		await tree.physics_frame
		for a: Node in tree.get_nodes_in_group("animal"):
			if a.has_meta("cave_den") and s.world.is_ancestor_of(a):
				bear = a
		if bear:
			break
	check(bear != null, "the den has its bear")
	if bear == null:
		await _teardown(s)
		return
	for i in 30:
		await tree.physics_frame
	var den_way: Array = cave.meta.side_routes[0]
	var toward := (_v(den_way[0]) - bear.global_position)
	toward.y = 0.0
	var stand := bear.global_position + toward.normalized() * 7.0
	stand.y = cave.floor_at(stand + Vector3.UP)
	# bare-handed: the warning first
	p.teleport_to(stand)
	var warned := false
	var came_first := false
	for i in 180:  # up to 3 s: in a long run the AI of the worlds still being torn down shares the frame
		await tree.physics_frame
		came_first = came_first or (not warned and bear.state in [Animal.State.CHASE, Animal.State.ATTACK])
		warned = warned or bear.state == Animal.State.THREAT
		if warned:
			break
	check(not came_first, "it does not come before it warns")
	check(warned, "it warns before it comes (state %s)" % Animal.State.keys()[bear.state])
	# torch held up: it gives ground, no charge
	bear.threat = null
	bear._set_state(Animal.State.PATROL)
	p.give_item(&"torch", 1)
	p.equip_id(&"torch")
	var start := bear.global_position.distance_to(p.global_position)
	var charged := false
	for i in 60:
		await tree.physics_frame
		charged = charged or bear.state in [Animal.State.CHASE, Animal.State.ATTACK]
	var back := AnimalBehavior.den_retreat(bear, p.global_position)
	if back != Vector3.INF:
		check(not charged, "with room behind it, the torch holds it off")
		check(bear.global_position.distance_to(p.global_position) >= start - 0.5, "it does not come on against the fire")
	await _teardown(s)


## Ochre marks on the rock: drawn from the hotbar facing a cave wall, one lump makes several, kept across a save.
func test_ochre_marks_the_way() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var cs := s.world.cave_system
	var p := s.player
	cave.load_now()
	await tree.physics_frame
	await tree.physics_frame
	# stand in the sanctuary, find a wall within reach
	var spot := _in_room(cave, "sanctuary", Vector2(4.0, -3.0))
	p.teleport_to(Vector3(spot.x, cave.floor_at(spot), spot.z))
	for i in 10:
		await tree.physics_frame
	p.give_item(&"ochre", 1)
	var slot := -1
	for i in p.inventory.size:
		var st := p.inventory.get_slot(i)
		if st and st.id == &"ochre":
			slot = i
	var marked := false
	for k in 16:
		p.rotation.y = k * TAU / 16.0
		p.head.rotation.x = 0.0
		await tree.physics_frame
		var hit := _ray(s, p.camera.global_position, p.camera.global_position - p.camera.global_transform.basis.z * 2.6)
		if _is_rock(hit):
			p.use_slot(slot)
			marked = cs.marks.size() == 1
			break
	if not marked:
		await _teardown(s)
		return  # no wall in reach from here (the room is wide): nothing more to check
	eq(cs.mark_charges, CaveSystem.MARKS_PER_OCHRE - 1, "one lump of ochre makes several marks")
	eq(p.inventory.count_of(&"ochre"), 0, "the lump is taken")
	var d: Dictionary = JSON.parse_string(JSON.stringify(cs.save_state()))
	cs.load_state({})
	eq(cs.marks.size(), 0, "cleared")
	cs.load_state(d)
	eq(cs.marks.size(), 1, "the mark comes back with the save")
	eq(cs.mark_charges, CaveSystem.MARKS_PER_OCHRE - 1, "and so does what is left of the ochre")
	await _teardown(s)


# ---------------------------------------------------------------- what the captures found (2026-12-08)

## The heightmap is cut open over both mouths and the chimney. The bake keeps 0 / 1 per cell; the terrain shader
## reads the mask as a texture and cuts where it is over 0.5, so a 1 stored as is (1/255) cut nothing: the hillside
## stood across both mouths, hid them from outside and walled the daylight off from inside.
func test_mouths_cut_the_heightmap() -> void:
	var s := await _boot()
	for cave: UndergroundCave in s.world.cave_system.caves:  # every cave of world/cave/defs
		await _mouths_cut_the_heightmap(s, cave)
	await _teardown(s)


## Walk a standing player capsule across each outdoor seam in both directions,
## including the approach where the terrain collision is still active.
func test_walk_in_and_out_of_every_mouth() -> void:
	var s := await _boot()
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	body.floor_max_angle = deg_to_rad(50.0)
	body.floor_snap_length = 0.1
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	Graybox.add_shape(body, shape, Vector3.UP * 0.9)
	tree.root.add_child(body)
	var terrain := s.world.get_node("TerrainBody") as StaticBody3D
	for cave in s.world.cave_system.caves:
		await _go_to(s, cave)
		await tree.physics_frame
		var gaps := 0
		for i in cave.rim_distance.size():
			if cave.rim_distance[i] != UndergroundCave.CUT_CELLS + 1:
				continue
			var edge := s.world.ground_point(cave.g_lo.x + (i % cave.nx) * cave.vox, cave.g_lo.y + (i / cave.nx) * cave.vox)
			if not cave.terrain_ghost(edge) or _rock_ray(s, edge + Vector3.UP * 12.0, edge - Vector3.UP * 2.0).is_empty():
				gaps += 1
		eq(gaps, 0, "%s: solid ground all around the outer seam" % cave.def.id)
		var route: Array = cave.meta.route
		for end in [0, -1]:
			var mouth := _v(route[end])
			if absf(s.world.height_at(mouth.x, mouth.z) - mouth.y) > 1.0:
				continue  # a dead end underground
			var inner := _v(route[1 if end == 0 else -2])
			var tunnel := _v(route[2 if end == 0 else -3])
			var direction := (inner - mouth).slide(Vector3.UP).normalized()
			var outside := mouth - direction * 5.0
			outside.y = s.world.height_at(outside.x, outside.z)
			body.global_position = outside + Vector3.UP * 0.15
			var ghost := false
			for target: Vector3 in [mouth, inner, tunnel, inner, mouth, outside]:
				for step in 360:
					var p := body.global_position
					var delta := (target - p).slide(Vector3.UP)
					if delta.length() < 0.24:
						break
					var cut := cave.terrain_ghost(p)
					if cut != ghost:
						if cut:
							body.add_collision_exception_with(terrain)
						else:
							body.remove_collision_exception_with(terrain)
						ghost = cut
					body.velocity = delta.normalized() * 3.6 + Vector3.UP * (body.velocity.y - 0.35)
					body.move_and_slide()
				check(body.global_position.distance_to(target) < 0.85, "%s: walking to %s stopped at %s" % [cave.def.id, target, body.global_position])
			body.remove_collision_exception_with(terrain)
	body.queue_free()
	await _teardown(s)


func _mouths_cut_the_heightmap(s: GameSession, cave: UndergroundCave) -> void:
	print("  [%s]" % cave.def.id)
	var texs: Variant = s.world._terrain_mat.get_shader_parameter("cave_hole_tex")
	var slot := s.world.cave_system.caves.find(cave)
	var tex: Texture2D = texs[slot] if texs is Array and slot >= 0 and slot < (texs as Array).size() else null
	check(tex != null, "the terrain has the cave's hole mask (one slot per cave)")
	if tex == null:
		return
	var img := tex.get_image()
	var holes := 0
	var cut := 0
	for i in cave.hole.size():
		if cave.hole[i] == 0:
			continue
		holes += 1
		if img.get_pixel(i % cave.nx, i / cave.nx).r > 0.5:
			cut += 1
	check(holes > 100, "the bake opens the hillside (%d cells)" % holes)
	check(cut == holes, "every opening cell cuts the heightmap (%d of %d)" % [cut, holes])
	# the way in through each mouth passes where the heightmap is cut, or under it with rock overhead
	var route: Array = cave.meta.route
	for k: int in [1, 2, route.size() - 2]:
		var p := _v(route[k])
		var above := s.world.height_at(p.x, p.z)
		var c := cave._col(p.x, p.z)
		var open := c >= 0 and img.get_pixel(c % cave.nx, c / cave.nx).r > 0.5
		check(open or above < p.y or cave.roofed_at(p + Vector3.UP), "route point %d is not under bare heightmap" % k)


## The rooms are dark for what stands in them (an interior probe with no sky in it), the mouths are not: there the
## daylight outside stays the world's own.
func test_rooms_have_their_dark_and_mouths_their_daylight() -> void:
	var s := await _boot()
	var cave := _cave(s)
	cave.load_now()
	await tree.process_frame
	for id: String in ["sanctuary", "den", "cavern", "junction"]:
		var probe := cave.dressing.get_node_or_null("Dark_%s" % id) as ReflectionProbe
		check(probe != null and probe.interior and probe.ambient_mode == ReflectionProbe.AMBIENT_COLOR
			and probe.ambient_color.get_luminance() < 0.05, "%s has its dark" % id)
	for id: String in ["mouth_a", "mouth_b", "chimney"]:
		check(cave.dressing.get_node_or_null("Dark_%s" % id) == null, "%s keeps the sky's light" % id)
	await _teardown(s)


## The eyes open to the dark and close again to a flame: a torch in hand brings the exposure back down, so lit rock
## is not burned out; without it, deep in, the exposure rises.
func test_eyes_adapt_to_dark_and_to_the_torch() -> void:
	var s := await _boot()
	var cave := _cave(s)
	var cs := s.world.cave_system
	var p := s.player
	cave.load_now()
	s.world.day_night.time_hours = 13.0
	var at := _in_room(cave, "sanctuary")
	p.teleport_to(at + Vector3.DOWN * 1.1)
	if p.inventory.hand and p.inventory.hand.id == &"torch":
		p.equip_id(&"")
	for i in 600:
		await tree.process_frame
	var dark_exp := cs.exposure
	check(dark_exp > 1.8, "deep in the dark the eyes open (exposure %.2f)" % dark_exp)
	p.give_item(&"torch", 1)
	p.equip_id(&"torch")
	for i in 300:
		await tree.process_frame
	check(cs.exposure < 1.2, "with a torch they close back down (exposure %.2f)" % cs.exposure)
	await _teardown(s)


## The daylight down the chimney is drawn: the shaft shader is unshaded, and an unshaded shader shows its ALBEDO only
## (it wrote EMISSION, and the shaft never showed).
func test_light_shaft_is_drawn_by_day() -> void:
	var s := await _boot()
	var cave := _cave(s)
	cave.load_now()
	s.world.day_night.time_hours = 13.0
	for i in 30:
		await tree.process_frame
	var shaft := cave.dressing.find_child("Shaft", true, false) as MeshInstance3D
	check(shaft != null, "the chimney has its shaft of light")
	if shaft:
		var mat := shaft.material_override as ShaderMaterial
		check(float(mat.get_shader_parameter("intensity")) > 0.3, "it is lit at noon")
		var code := mat.shader.code
		check(code.contains("unshaded") and code.contains("ALBEDO = color * intensity"), "its light goes to the screen")
	await _teardown(s)
