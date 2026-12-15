extends TestCase
## MQ19 through MQ48 close from what stands and happens in the valley (world/chapter_steps.gd).


func _later_steps() -> Array:
	var out: Array = []
	for row: Variant in Chapter.data().get("quests", []):
		var quest: Dictionary = row
		if int(str(quest.id).trim_prefix("mq")) < 19:
			continue
		for obj: Variant in quest.get("objectives", []):
			out.append([str(quest.id), str((obj as Dictionary).id)])
	return out


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 6:
		await tree.physics_frame
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _open(s: GameSession, quest: String) -> void:
	var c: Chapter = s.world.chapter
	c.dormant = false
	c.active = quest
	for key: String in c.flags.keys():
		if key.begins_with(quest + "."):
			c.flags.erase(key)


func _put(s: GameSession, id: String, offset: Vector3) -> BuildingPiece:
	var at := s.player.global_position + offset
	at.y = s.world.height_at(at.x, at.z)
	var p: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), at), {"piece": id})
	p.complete()
	return p


func _open_steps(c: Chapter, quest: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for obj: Variant in c._quest(quest).get("objectives", []):
		var id := str((obj as Dictionary).id)
		if not c._flag(quest, id):
			out.append(id)
	return out


func test_every_later_step_has_a_reader() -> void:
	var steps := _later_steps()
	check(steps.size() >= 45, "MQ19 to MQ48 are loaded (%d steps)" % steps.size())
	var probe := ChapterSteps.new(null)
	var named := {}
	for step: Array in steps:
		check(ChapterSteps.has_reader(step[0], step[1]), "%s.%s has a reader" % step)
		named["%s.%s" % step] = true
	for key: String in ChapterSteps.READERS:
		check(named.has(key), "%s is still a step of the story" % key)
		check(probe.has_method(ChapterSteps.READERS[key]), "%s reads with a real method" % key)


func test_hud_yields_to_a_running_clock() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	_open(s, "mq19")
	w.campaign.stage = 0
	for post: String in ["ford", "ash", "depot", "price"]:
		w.campaign.set(post, "")
	check(w.chapter.hud_line() != "", "the story has the hud")
	for pair: Array in [["ford", "held"], ["ash", "held"], ["depot", "held"], ["price", "wait"]]:
		w.campaign.set(pair[0], pair[1])
		eq(w.chapter.hud_line(), "", "%s %s takes the hud" % pair)
		w.campaign.set(pair[0], "")
	for stage in [1, 2]:
		w.campaign.stage = stage
		eq(w.chapter.hud_line(), "", "signal stage %d takes the hud" % stage)
	w.campaign.stage = 3
	check(w.chapter.hud_line() != "", "and the story gets it back")
	await _teardown(s)


func test_a_new_game_closes_nothing() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var c: Chapter = w.chapter
	var steps: ChapterSteps = c.steps
	c.dormant = false
	s.player.global_position = w.ground_point(ForestWorld.SPAWN.x, ForestWorld.SPAWN.y)
	for step: Array in _later_steps():
		if step[0] == c.active:
			continue
		_open(s, step[0])
		steps.read()
		check(not c._flag(step[0], step[1]), "%s.%s waits at the start" % step)
		c.flags.erase("%s.%s" % step)
	check(not steps.deeds.has("ridge") and not steps.deeds.has("wild") and not steps.deeds.has("marsh"), "the camp is not a far land")
	await _teardown(s)


func test_buildings_close_the_settlement() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var c: Chapter = w.chapter
	var fire: Campfire = w.spawn_structure(&"campfire", Transform3D(Basis(), s.player.global_position + Vector3(2, 0, 0)))
	_open(s, "mq19")
	c.steps.read()
	eq(_open_steps(c, "mq19").size(), 1, "a fire alone is not a settlement")
	_put(s, "hut", Vector3(-9, 0, 0))
	_put(s, "chest", Vector3(0, 0, -4))
	_put(s, "drying_rack", Vector3(3, 0, -4))
	c.steps.read()
	eq(c.active, "mq20", "a fire and three pieces are the site")
	c.steps.read()
	eq(c.active, "mq20", "one dwelling is not enough")
	_put(s, "hut", Vector3(-9, 0, 10))
	c.steps.read()
	eq(c.active, "mq21", "two dwellings are homes")
	Events.crafted.emit(&"torch")
	c.steps.read()
	eq(_open_steps(c, "mq21"), PackedStringArray(["craft", "tools"]), "a torch is not the craftsmen's corner")
	var bench := _put(s, "workbench", Vector3(5, 0, 3))
	check(&"workbench" in w.get_stations_near(bench.global_position), "the bench is a station")
	c.steps.read()
	eq(_open_steps(c, "mq21"), PackedStringArray(["tools"]), "the bench closes its own step")
	Events.crafted.emit(&"copper_knife")
	c.steps.read()
	eq(c.active, "mq22", "work at the bench closes the other")
	c.steps.read()
	eq(c.active, "mq23", "the chest and the rack he already had count")
	for i in 4:
		_put(s, "palisade", Vector3(8, 0, i * 2.0 - 3.0))
	c.steps.read()
	eq(c.active, "mq24", "a fence round the camp keeps the beasts out")
	check(not c._flag("mq24", "members"), "nobody has joined yet")
	w.missions.states["help"] = Missions.DONE
	c.steps.read()
	check(c._flag("mq24", "members"), "the man he helped is one of them")
	for id: String in ["tanning_rack", "kiln"]:
		var piece := _put(s, id, Vector3(14, 0, 6 if id == "kiln" else 10))
		check(StringName(id) in w.get_stations_near(piece.global_position), "%s is a station" % id)
	_put(s, "fence", Vector3(-4, 0, -8))
	c.steps.read()
	eq(c.active, "mq25", "twelve pieces are a grown settlement")
	check(is_instance_valid(fire), "the fire still stands")
	await _teardown(s)


func test_deeds_before_the_quest_count() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var c: Chapter = w.chapter
	c.dormant = false
	c.steps.read()
	s.player.global_position = w.ground_point(1850.0, -1600.0)
	c.steps.read()
	check(c.steps.deeds.has("ridge"), "the far side of the Spine is past the crest")
	w.factions.change(&"kharum", 8.0, &"offering")
	w.factions.change(&"kharum", 1.0, &"barter")
	s.player.inventory.add_item(&"obsidian", 1)
	Events.item_gained.emit(&"obsidian", 1)
	s.player.inventory.remove_item(&"obsidian", 1)
	var kept: Dictionary = JSON.parse_string(JSON.stringify(c.save_state()))
	c.load_state(kept)
	for pair: Array in [["mq25", "ridge"], ["mq27", "contact"], ["mq29", "obsidian"], ["mq30", "trade"]]:
		_open(s, pair[0])
		c.steps.read()
		check(c._flag(pair[0], pair[1]), "%s.%s was already done, and the save kept it" % pair)
	_open(s, "mq30")
	w.map_fog.fill(0)
	c.steps.read()
	check(not c._flag("mq30", "routes"), "a blank map is no route")
	w.map_fog.fill(255)
	c.steps.read()
	check(c._flag("mq30", "routes"), "a walked map is")
	await _teardown(s)


func test_storm_choice_and_the_ending() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var c: Chapter = w.chapter
	var home := s.player.global_position
	w.weather.set_state(&"clear", true)
	w.day_night.day = 8
	w.day_night.time_hours = 14.0
	_open(s, "mq42")
	c.steps.read()
	eq(w.weather.state, &"clear", "no storm by day")
	w.day_night.time_hours = 23.0
	c.steps.read()
	eq(w.weather.state, &"storm", "the longest night brings the storm")
	c.steps.read()
	check(not c._flag("mq42", "storm"), "it is not over while it blows")
	w.weather.set_state(&"cloudy", true)
	c.steps.read()
	check(c._flag("mq42", "storm"), "he lived through it")

	_open(s, "mq41")
	var fire: Campfire = w.spawn_structure(&"campfire", Transform3D(Basis(), home + Vector3(2, 0, 0)))
	fire.add_fuel(1000.0)
	fire.lit = true
	fire.state = Campfire.FireState.BURNING_HIGH
	_put(s, "hut", Vector3(-9, 0, 0))
	_put(s, "hut", Vector3(-9, 0, 10))
	c.steps.read()
	check(not c._flag("mq41", "choice"), "a choice takes a night")
	w.day_night.day = 9
	w.day_night.time_hours = 7.0
	c.steps.read()
	check(c._flag("mq41", "choice") and not w.endings.leave, "a morning at home is staying")

	w.missions.states["help"] = Missions.DONE
	for id: StringName in w.factions.relations:
		w.factions.relations[id] = -10.0
	w.mark_day("raid")
	_open(s, "mq47")
	c.steps.read()
	check(not c._flag("mq47", "future"), "homes without food are no future")
	var chest := _put(s, "chest", Vector3(1, 0, -5))
	chest.storage.add_item(&"meat_dried", 14)
	for id: String in ["mq43", "mq44", "mq45", "mq46", "mq47", "mq48"]:
		for obj: Variant in c._quest(id).get("objectives", []):
			c.flags.erase("%s.%s" % [id, str((obj as Dictionary).id)])
	_open(s, "mq43")
	var friend := w.missions.get_node_or_null("Survivor") as Node3D
	for i in 12:
		s.player.global_position = friend.global_position + Vector3(1, 0, 0) if friend and i % 2 == 0 else home
		c.steps.read()
	check(c.finished(), "the last chapter closes at home (still on %s)" % c.active)
	eq(w.endings.people, 1, "the endings count his people")
	eq(w.endings.id, Endings.MASTER, "and the valley earns its card")
	w.endings.dismiss()
	await _teardown(s)


func test_obsidian_lies_where_he_can_reach_it() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var found: Array[ResourceNode] = []
	for node: Node in tree.get_nodes_in_group("resource_node"):
		if node is ResourceNode and (node as ResourceNode).kind == &"obsidian":
			found.append(node)
	check(found.size() >= 12, "the valley holds obsidian (%d)" % found.size())
	var nearest := INF
	var ridge := false
	for node: ResourceNode in found:
		var p := node.global_position
		nearest = minf(nearest, Vector2(p.x, p.z).distance_to(ForestWorld.SPAWN))
		ridge = ridge or (p.x > -2300.0 and p.x < ChapterSteps._crest_x(p.z))
		check(w.normal_at(p.x, p.z).y > 0.75 and p.y > 1.0, "%s stands on walkable dry ground" % node.node_id)
	check(nearest < 700.0, "one lies on the rise by the camp (%.0f m)" % nearest)
	check(ridge, "and one on the way up to the crest")
	var one := found[0]
	var hammer := ItemDB.get_item(&"stone_axe")
	check(one.on_hit(s.player, hammer), "a hammer breaks it")
	check(s.player.inventory.count_of(&"obsidian") >= 1, "and the glass comes off")
	await _teardown(s)
