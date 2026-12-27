extends TestCase
## People have something to do: the work of their hands (ChorePose), errands, and the bands met on the way (Bands).


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	s.world.story.active = false
	s.world.day_night.day = 4
	s.world.day_night.time_hours = 11.0
	s.world.day_night.frozen = true
	return s


func _shut(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Far from towns, camps and the story, on dry level ground.
func _ground(s: GameSession, kind: StringName) -> Vector3:
	var b := s.world.bands
	for i in 4000:
		var a := i * 2.4
		var r := 12.0 * sqrt(float(i))
		var p := s.world.ground_point(cos(a) * r, sin(a) * r)
		if kind == &"fish":
			p = b._bank(p)
			if p == Vector3.INF:
				continue
			p = s.world.ground_point(p.x, p.z)
		if b._fit(p, kind):
			return p
	return Vector3.INF


func test_every_scene_is_at_work() -> void:
	var s: GameSession = await _boot()
	var b := s.world.bands
	var p := s.player
	p.spectating = true  # nobody sees him
	for kind: StringName in Bands.SCENES:
		var at := _ground(s, kind)
		check(at != Vector3.INF, "%s: there is ground for it" % kind)
		if at == Vector3.INF:
			continue
		p.teleport_to(s.world.ground_point(at.x + 62.0, at.z) + Vector3.UP)
		for i in 10:
			await tree.physics_frame
		check(b.start(kind, at, 4), "%s: it starts" % kind)
		var seen := {}
		for i in 600:
			await tree.physics_frame
			if i % 15 == 0:
				b.step(0.25)
			for n in b.men:
				if is_instance_valid(n) and n._chores and n._chores.busy():
					seen[n.npc_id] = n._chores.kind
		check(seen.size() >= b.men.size() - 1, "%s: they are busy (%d of %d: %s)" % [kind, seen.size(), b.men.size(), seen.values()])
		for n in b.men:
			check(n.global_position.y > s.world.height_at(n.global_position.x, n.global_position.z) - 0.6, "%s: on the ground" % kind)
			check(n.state != HumanNPC.State.COMBAT, "%s: they mind their own business" % kind)
		if kind == &"march":
			check(b.men[0].global_position.distance_to(b._path[0]) > 8.0, "the file is on its way")
		var saved := JSON.stringify(s.build_save())
		check(not saved.contains("band_fire") and not saved.contains("band_kill") and not saved.contains("band_%d_" % b._count), "%s: nothing of it is saved" % kind)
		b.clear()
		await tree.process_frame
		check(not b.active() and b.get_child_count() == 0, "%s: gone without a trace" % kind)
	await _shut(s)


func test_they_drop_their_work_for_the_player() -> void:
	var s: GameSession = await _boot()
	var b := s.world.bands
	var at := _ground(s, &"rest")
	s.player.teleport_to(s.world.ground_point(at.x + 16.0, at.z) + Vector3.UP)
	b.start(&"rest", at, 3)
	s.player.spectating = true
	for i in 120:
		await tree.physics_frame
	s.player.spectating = false
	var first := b.men[0]
	check(first._laid_down(), "his weapon lies beside him while he works")
	first._engage(s.player)
	for i in 240:
		s.player.stats.health = 100.0
		await tree.physics_frame
		if i % 15 == 0:
			b.step(0.25)
	check(not first._laid_down() and not first._chores.busy(), "he has it in hand again")
	var up := b.men.filter(func(n: HumanNPC) -> bool: return n.state == HumanNPC.State.COMBAT and n.foe == s.player)
	eq(up.size(), 3, "the others are up as well")
	var last: HumanNPC = b.men.back()
	last.die(true)
	var before := s.player.inventory.count_of(&"meat_cooked")
	last._search_body(s.player)
	check(s.player.inventory.count_of(&"meat_cooked") >= before + 2, "what they were at is on them")
	# a body carried off is freed while the others still fight
	var gone: HumanNPC = b.men[0]
	var kin: TribeGroup = gone.group
	gone.queue_free()
	await tree.process_frame
	await tree.process_frame
	# one dead, one on his feet: it breaks off at false if the freed one stops the count
	check(kin.should_retreat(s.player), "the last one sees that it is lost")
	check(not is_instance_valid(gone), "the body is gone")
	await _shut(s)


func test_when_a_band_may_come() -> void:
	var s: GameSession = await _boot()
	var b := s.world.bands
	var home := s.player.global_position
	check(b._may(home), "in the open, with enemies about")
	check(not b._fit(s.world.ground_point(ForestWorld.SPAWN.x + 20, ForestWorld.SPAWN.y), &"rest"), "not on his doorstep")
	s.world.story.active = true
	s.world.story.q = 0
	check(not b._may(home), "not on the first day")
	s.world.story.active = false
	s.player.teleport_to(_ground(s, &"rest") + Vector3.UP)
	for i in 10:
		await tree.physics_frame
	b._walked = Bands.WALKED + 1.0
	b._since = Bands.PAUSE + 1.0
	b._way = Vector3(8, 0, 0)
	b._was = s.player.global_position
	for i in 12:
		b.step(6.0)
		if b.active():
			break
	check(b.active(), "one comes")
	if b.active():
		var d := b.men[0].global_position.distance_to(s.player.global_position)
		check(d > 50.0 and d < 130.0, "well ahead of him (%.0f m)" % d)
	await _shut(s)
