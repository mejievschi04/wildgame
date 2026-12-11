extends TestCase
## Open-world errands. They are not the campaign: take, ignore, or finish any of them, in any order.


class Tale extends Node:
	var stage := 3
	var trail := false
	var ford := ""


class Pouch extends Node3D:
	var inventory: Inventory


func _board() -> Missions:
	ForestWorld._load_bake()
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	world.day_night.frozen = true
	var body := Node3D.new()
	body.position = Vector3(ForestWorld.SPAWN.x, 0.0, ForestWorld.SPAWN.y)
	world.player = body
	var board := Missions.new()
	board.bind(world)
	return board


func _pouch(fiber: int) -> Pouch:
	var pouch := Pouch.new()
	pouch.inventory = Inventory.new()
	if fiber > 0:
		pouch.inventory.add_item(&"fiber", fiber)
	return pouch


func _marked(wildlife: Wildlife) -> Animal:
	for child in wildlife.get_children():
		if child is Animal and bool((child as Animal).get_meta(&"errand_mark", false)):
			return child
	return null


func _drop(board: Missions, wildlife: Wildlife = null) -> void:
	if wildlife != null and is_instance_valid(wildlife):
		for child in wildlife.get_children():
			if child is Animal:
				(child as Animal).set_physics_process(false)
		wildlife.free()
	var world := board.world
	board.free()
	if world == null:
		return
	var player := world.player as Node
	if player != null and is_instance_valid(player):
		player.free()
	if world.day_night != null:
		world.day_night.free()
	world.free()


func test_four_errands_start_open() -> void:
	var board := _board()
	var ids: Array = []
	for row in board.list():
		ids.append(row.id)
		eq(row.state, Missions.OPEN, "%s starts open" % row.id)
		check(board.ignore(row.id), "%s can be ignored" % row.id)
		eq(board.state_of(row.id), Missions.OPEN, "ignoring %s leaves it open" % row.id)
	eq(ids, ["hunt", "fetch", "scout", "help"], "hunt, fetch, scout, help")
	check(board.world.journal.is_empty(), "ignoring writes no journal line")
	var tale := Tale.new()
	board.world.campaign = tale
	check(board.take("fetch"), "a fetch can be taken while the campaign is elsewhere")
	eq(tale.stage, 3, "taking an errand does not move the campaign")
	check(not tale.trail, "taking an errand does not open the trail")
	eq(tale.ford, "", "taking an errand does not touch the ford")
	check("JOURNAL_ERRAND_FETCH" in board.world.journal, "the fetch is written in the journal")
	check(not ("JOURNAL_FORD" in board.world.journal), "the campaign ford is not written")
	eq(board.state_of("hunt"), Missions.OPEN, "the hunt stays open")
	eq(board.state_of("scout"), Missions.OPEN, "the scout stays open")
	eq(board.state_of("help"), Missions.OPEN, "the help stays open")
	check(not board.take("fetch"), "a taken errand is not taken twice")
	_drop(board)
	tale.free()


func test_finish_in_any_order() -> void:
	var board := _board()
	var at := board.scout_at()
	(board.world.player as Node3D).position = at
	board.tick()
	eq(board.state_of("scout"), Missions.OPEN, "standing on the landmark does not finish a scout he did not take")
	check(not board.aid(), "helping finishes nothing until the errand is taken")
	var unused := _pouch(Missions.NEED_COUNT)
	check(not board.hand_in(unused), "fiber finishes nothing until the errand is taken")
	unused.free()
	check(board.take("help"), "help can be taken first")
	check(board.take("scout"), "scout can be taken second")
	check(board.aid(), "help can be finished before the scout")
	eq(board.state_of("help"), Missions.DONE, "help is finished")
	eq(board.state_of("scout"), Missions.TAKEN, "the scout is still open work")
	eq(board.state_of("hunt"), Missions.OPEN, "the hunt was never taken")
	eq(board.state_of("fetch"), Missions.OPEN, "the fetch was never taken")
	board.tick()
	eq(board.state_of("scout"), Missions.DONE, "reaching the landmark finishes the scout")
	eq(board.state_of("hunt"), Missions.OPEN, "finishing the scout does not take the hunt")
	check(not board.take("help"), "a finished errand stays finished")
	check("JOURNAL_ERRAND_HELP_DONE" in board.world.journal, "the help is written as done")
	check("JOURNAL_ERRAND_SCOUT_DONE" in board.world.journal, "the scout is written as done")
	check(not ("JOURNAL_ERRAND_HUNT" in board.world.journal), "an ignored hunt is not written")
	_drop(board)


func test_scout_picks_a_landmark() -> void:
	var board := _board()
	var marks := Landmarks.new()
	var camp := ForestWorld.SPAWN
	marks.placed.append([&"stones", Vector3(camp.x + 40.0, 5.0, camp.y)])
	marks.placed.append([&"totem", Vector3(camp.x + 220.0, 8.0, camp.y + 30.0)])
	marks.placed.append([&"mammoth", Vector3(camp.x + 800.0, 8.0, camp.y)])
	board.world.landmarks = marks
	board.take("scout")
	var at := board.scout_at()
	near(at.x, camp.x + 220.0, 0.01, "the nearest landmark beyond the camp is the scout")
	near(at.z, camp.y + 30.0, 0.01, "a closer stone and a farther bone are not the scout")
	_drop(board)


func test_fiber_is_handed_back() -> void:
	var board := _board()
	var short := _pouch(2)
	check(board.take("fetch"), "the fetch can be taken on its own")
	check(not board.hand_in(short), "two bundles are not the camp's need")
	eq(short.inventory.count_of(&"fiber"), 2, "a refused hand-over keeps the fiber")
	var full := _pouch(Missions.NEED_COUNT)
	check(board.hand_in(full), "three bundles finish the fetch")
	eq(full.inventory.count_of(&"fiber"), 0, "the fiber leaves the bag")
	eq(board.state_of("fetch"), Missions.DONE, "the fetch is finished")
	eq(board.state_of("hunt"), Missions.OPEN, "the hunt was not part of the fetch")
	check("JOURNAL_ERRAND_FETCH_DONE" in board.world.journal, "the hand-over is written")
	short.free()
	full.free()
	_drop(board)


func test_marked_deer_finishes_the_hunt() -> void:
	var board := _board()
	var wildlife := Wildlife.new()
	wildlife.world = board.world
	wildlife.enabled = false
	board.world.wildlife = wildlife
	tree.root.add_child(wildlife)
	check(board.take("hunt"), "the hunt can be taken on its own")
	var marked := _marked(wildlife)
	check(marked != null, "taking the hunt calls the marked deer")
	eq(marked.species, &"deer", "the marked beast is a deer")
	marked.set_physics_process(false)
	var other := wildlife.spawn(&"deer", marked.global_position + Vector3(4.0, 0.0, 0.0), "plain_deer")
	other.set_physics_process(false)
	other.state = Animal.State.DEAD
	board.beast_killed(other)
	eq(board.state_of("hunt"), Missions.TAKEN, "another dead deer is not the marked one")
	marked.die(&"player")
	eq(board.state_of("hunt"), Missions.DONE, "the marked deer's death finishes the hunt")
	eq(wildlife.living(&"deer").size(), 0, "no living deer is left from the hunt")
	board.tick()
	eq(wildlife.living(&"deer").size(), 0, "a finished hunt does not call another deer")
	check("JOURNAL_ERRAND_HUNT_DONE" in board.world.journal, "the kill is written")
	_drop(board, wildlife)


func test_ion_starts_one_at_the_asker() -> void:
	var board := _board()
	board._place_posts(false)
	var asker := board.get_node("Asker")
	var camp := ForestWorld.SPAWN
	check(asker.position.z > camp.y, "the asker stands south of camp")
	check(asker.position.x < camp.x, "the asker stands off the river side")
	var survivor: Node3D = board.get_node("Survivor")
	check(survivor.position.x < asker.position.x, "the survivor stands further west")
	var opts: Array = asker.get_interactions(null)
	eq(opts.size(), 2, "take this errand, or look at the next")
	eq(str(opts[0].text), Loc.t("ACT_ERRAND_TAKE"), "interact takes the errand in front of him")
	eq(str(opts[1].text), Loc.t("ACT_ERRAND_NEXT"), "the other key does not take it")
	asker.perform_interaction(null, &"interact")
	eq(board.state_of("hunt"), Missions.TAKEN, "the first prompt is the hunt")
	eq(board.state_of("fetch"), Missions.OPEN, "looking away from the others leaves them open")
	eq(board.state_of("scout"), Missions.OPEN, "the scout was not taken")
	eq(board.state_of("help"), Missions.OPEN, "the help was not taken")
	asker.perform_interaction(null, &"alt_interact")
	var pouch := _pouch(Missions.NEED_COUNT)
	asker.perform_interaction(pouch, &"interact")
	eq(board.state_of("fetch"), Missions.TAKEN, "the next prompt is the fetch, and interact takes it")
	eq(pouch.inventory.count_of(&"fiber"), Missions.NEED_COUNT, "taking the fetch does not spend the fiber")
	var give: Array = asker.get_interactions(pouch)
	eq(str(give[0].text), Loc.t("ACT_ERRAND_GIVE"), "the same person then takes the fiber")
	check(bool(give[0].enabled), "three bundles enable the hand-over")
	asker.perform_interaction(pouch, &"interact")
	eq(board.state_of("fetch"), Missions.DONE, "handing the fiber over finishes the fetch")
	eq(pouch.inventory.count_of(&"fiber"), 0, "the bag is empty of fiber")
	eq(board.state_of("scout"), Missions.OPEN, "the scout is still ignored")
	var lived: Array = survivor.get_interactions(null)
	eq(str(lived[0].text), Loc.t("ACT_ERRAND_TAKE"), "the survivor offers the help, not the hunt")
	survivor.perform_interaction(null, &"interact")
	eq(board.state_of("help"), Missions.TAKEN, "speaking to the survivor starts the help")
	eq(board.state_of("scout"), Missions.OPEN, "that start does not take the scout")
	survivor.perform_interaction(null, &"interact")
	eq(board.state_of("help"), Missions.DONE, "speaking again helps them")
	eq(survivor.get_interactions(null).size(), 0, "a helped survivor has nothing left to ask")
	pouch.free()
	_drop(board)


func test_save_remembers_what_was_taken() -> void:
	var board := _board()
	board.take("hunt")
	board.take("scout")
	var at := board.scout_at()
	(board.world.player as Node3D).position = at
	board.tick()
	var again := Missions.new()
	again.bind(board.world)
	again.load_state(board.save_state())
	eq(again.state_of("hunt"), Missions.TAKEN, "a taken hunt is still taken")
	eq(again.state_of("scout"), Missions.DONE, "a finished scout stays finished")
	eq(again.state_of("fetch"), Missions.OPEN, "an ignored fetch is still open")
	eq(again.state_of("help"), Missions.OPEN, "an ignored help is still open")
	near(again.scout_at().x, at.x, 0.01, "the scout stays on the landmark he was sent to")
	near(again.scout_at().z, at.z, 0.01, "the scout stays on that ground")
	again.load_state({})
	eq(again.state_of("hunt"), Missions.TAKEN, "an old save with no errands does not clear this one")
	again.free()
	_drop(board)


func test_journal_lines_are_russian_keys() -> void:
	var keys: PackedStringArray = [
		"JOURNAL_ERRAND_HUNT", "JOURNAL_ERRAND_HUNT_DONE",
		"JOURNAL_ERRAND_FETCH", "JOURNAL_ERRAND_FETCH_DONE",
		"JOURNAL_ERRAND_SCOUT", "JOURNAL_ERRAND_SCOUT_DONE",
		"JOURNAL_ERRAND_HELP", "JOURNAL_ERRAND_HELP_DONE",
		"ACT_ERRAND_TAKE", "ACT_ERRAND_NEXT", "ACT_ERRAND_GIVE", "ACT_ERRAND_HELP",
		"NPC_ERRAND", "NPC_ERRAND_SURVIVOR",
	]
	for key in keys:
		check(Loc.has_key(key), key)
		check(Loc.t(key) != key, "%s has a Russian line" % key)
		check(Loc.t(key).find("ERRAND") < 0, "%s is not the raw key" % key)
	for id in ["HUNT", "FETCH", "SCOUT", "HELP"]:
		var title := "JOURNAL_ERRAND_%s_TITLE" % id
		var done := "JOURNAL_ERRAND_%s_DONE_TITLE" % id
		check(Loc.has_key(title), title)
		check(Loc.has_key(done), done)
