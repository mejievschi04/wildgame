extends TestCase
## A pick breaks stone: the single boulders and, one at a time, the rocks of the outcrops on the slopes.


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _rock(s: GameSession, id: String, size: float) -> ResourceNode:
	var rock := ResourceNode.new()
	rock.setup(id, &"rock", size)
	s.world.nodes_root.add_child(rock)
	rock.global_position = s.player.global_position + Vector3(6, 0, 6)
	return rock


func _shards(s: GameSession) -> int:
	return s.world.get_children().filter(func(n: Node) -> bool: return n is RigidBody3D).size()


## A chunk with rocks, found by walking the near flank of the Stone Spine.
func _outcrops(s: GameSession) -> Vegetation.OutcropRocks:
	var veg := s.world.find_children("*", "Vegetation", true, false)[0] as Vegetation
	for at: Vector2 in [Vector2(769, 688), Vector2(722, 829), Vector2(-690, -330), Vector2(900, -300), Vector2(-300, -900)]:
		s.player.teleport_to(s.world.ground_point(at.x, at.y) + Vector3.UP)
		veg._stream_near(at)
		for body: Node in veg.find_children("Outcrops", "StaticBody3D", true, false):
			if (body as Vegetation.OutcropRocks).rock_count() >= 3:
				return body
	return null


func test_size_sets_the_blows() -> void:
	eq(RockBreak.blows(Vector3(0.6, 0.4, 0.5), 8), 3, "a small rock takes three")
	eq(RockBreak.blows(Vector3(3.0, 1.2, 2.0), 8), 6, "a boulder takes six")
	eq(RockBreak.blows(Vector3(9.0, 4.0, 5.0), 8), 8, "a single boulder never more than eight")
	eq(RockBreak.blows(Vector3(9.0, 4.0, 5.0), 12), 12, "a crag up to twelve")


func test_a_boulder_cracks() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var rock := _rock(s, "test_rock", 1.0)
	var again := _rock(s, "test_rock_copy", 1.0)
	check(rock.capacity >= 3 and rock.capacity <= 8, "three to eight blows (%d)" % rock.capacity)
	check(rock.is_in_group("interactable"), "it can be aimed at")
	eq(rock.collision_layer, 1, "a whole boulder is solid")
	check(rock._shape != null and not rock._shape.disabled, "its shape is active")
	check(rock._shape.shape is BoxShape3D and (rock._shape.shape as BoxShape3D).size.length() > 0.3, "its hull has size")
	var flint := ResourceNode.new()
	flint.setup("test_flint_solid", &"flint")
	s.world.nodes_root.add_child(flint)
	flint.global_position = s.player.global_position + Vector3(-6, 0, 6)
	eq(flint.collision_layer, 1, "flint is solid")
	check(flint._shape != null and not flint._shape.disabled, "flint shape is active")
	check(flint._shape.shape is BoxShape3D and (flint._shape.shape as BoxShape3D).size.length() > 0.3, "flint hull has size")
	var told: Array[String] = []
	var hear := func(text: String, _kind: StringName) -> void: told.append(text)
	Events.notify.connect(hear)
	check(not rock.on_hit(p, ItemDB.get_item(&"stone_axe")), "an axe only rings on it")
	Events.notify.disconnect(hear)
	check(Loc.t("NEED_TOOL_PICK") in told, "and he is told what breaks it")
	eq(rock.remaining, rock.capacity, "not chipped")
	var pick := ItemDB.get_item(&"stone_pick")
	var stones := p.inventory.count_of(&"stone")
	check(rock.on_hit(p, pick), "a pick bites")
	eq(p.inventory.count_of(&"stone") - stones, 2, "two stones a blow")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(rock.save_state()))
	var twin := _rock(s, "test_rock_twin", 1.0)
	twin.capacity = rock.capacity
	twin.load_state(saved)
	eq(twin.remaining, rock.capacity - 1, "the save keeps the blows already struck")
	while rock.remaining > 0:
		rock.on_hit(p, pick)
	await tree.physics_frame
	await tree.physics_frame
	check(rock._shape.disabled, "the broken rock no longer blocks")
	check(not rock._full_parts[0].visible, "and is not drawn")
	var fell := _shards(s)
	check(fell >= 6 and fell <= 10, "six to ten shards (%d)" % fell)
	check(not rock.on_hit(p, pick), "nothing left to strike")
	rock.simulate(1.0e6)
	eq(rock.remaining, 0, "stone does not grow back")

	again.capacity = 6
	again.remaining = 6
	var blows := 0
	stones = p.inventory.count_of(&"stone")
	while again.remaining > 0:
		again.on_hit(p, ItemDB.get_item(&"copper_pick"))
		blows += 1
	eq(blows, 3, "copper needs half the blows")
	check(p.inventory.count_of(&"stone") - stones >= 12 or p.inventory.free_slots() == 0, "and takes all the stone")
	await tree.create_timer(6.5).timeout
	eq(_shards(s), 0, "the shards are gone by themselves")
	await _teardown(s)


func test_clay_takes_a_shovel() -> void:
	var s: GameSession = await _boot()
	for id: StringName in [&"digging_stick", &"shovel"]:
		var clay := ResourceNode.new()
		clay.setup("test_clay_%s" % id, &"clay")
		s.world.nodes_root.add_child(clay)
		check(clay.on_hit(s.player, ItemDB.get_item(id)), "%s takes clay" % id)
	await _teardown(s)


func test_one_outcrop_rock_breaks_and_stays_broken() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var p := s.player
	var body := _outcrops(s)
	check(body != null, "the Spine has outcrops")
	if body == null:
		await _teardown(s)
		return
	eq(body.rock_count(), body.get_child_count(), "every solid shape is one rock and nothing else was added")
	eq(body.collision_layer, 1, "the outcrop body is solid")
	for i in body.rock_count():
		var hull := body.get_child(i) as CollisionShape3D
		check(hull != null and not hull.disabled and hull.shape is ConvexPolygonShape3D \
			and (hull.shape as ConvexPolygonShape3D).points.size() >= 4, "rock %d has an active hull" % i)
	var id := body.save_id
	var taken := {}
	for i in body.rock_count():
		var full := body.blows_left(i)
		check(full >= 3 and full <= 12, "rock %d takes three to twelve blows (%d)" % [i, full])
		var mm := body.drawn[body._meshes[i]] as MultiMesh
		var key := "%d:%d" % [mm.get_instance_id(), body._instances[i]]
		check(body._instances[i] < mm.instance_count and not taken.has(key), "rock %d has a drawn instance of its own" % i)
		taken[key] = true
	var pick := ItemDB.get_item(&"stone_pick")
	check(not body.hit_rock(0, p, ItemDB.get_item(&"stone_axe")), "an axe does nothing")
	check(not body.is_modified(), "an untouched chunk saves nothing")
	var before := PackedInt32Array()
	for i in body.rock_count():
		before.append(body.blows_left(i))

	# a blow down the player's own ray finds the rock under it
	var target := body.get_child(1) as CollisionShape3D
	var shape_index := 1
	p.blow_shape = shape_index
	p.blow_point = target.global_position
	check(body.on_hit(p, pick), "the struck shape names the rock")
	eq(body.blows_left(1), before[1] - 1, "that rock is chipped")
	p.blow_shape = -1
	while body.blows_left(0) > 0:
		body.hit_rock(0, p, pick)
	await tree.physics_frame
	await tree.physics_frame
	check((body.get_child(0) as CollisionShape3D).disabled, "the broken rock no longer blocks")
	for i in range(2, body.rock_count()):
		eq(body.blows_left(i), before[i], "rock %d is whole" % i)

	var veg := w.find_children("*", "Vegetation", true, false)[0] as Vegetation
	var home := Vector2(p.global_position.x, p.global_position.z)
	veg._stream_near(ForestWorld.SPAWN)
	await tree.process_frame
	check(w.get_node_by_save_id(id) == null, "the chunk streamed out")
	var save: Dictionary = JSON.parse_string(JSON.stringify(w.collect_save()))
	check((save.nodes as Dictionary).has(id), "its broken rocks are in the save while it is away")
	veg._stream_near(home)
	var back := w.get_node_by_save_id(id) as Vegetation.OutcropRocks
	check(back != null and back != body, "it came back")
	if back != null:
		eq(back.rock_count(), before.size(), "with the same rocks")
		eq(back.blows_left(0), 0, "the broken one still broken")
		eq(back.blows_left(1), before[1] - 1, "the chipped one still chipped")
		eq(back.blows_left(2), before[2], "the others whole")
		eq(JSON.stringify(back.save_state()), JSON.stringify((save.nodes as Dictionary)[id]).replace(".0", ""), "and the same state")
	await _teardown(s)
