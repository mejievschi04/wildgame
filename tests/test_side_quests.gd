extends TestCase
## Sixteen side quests beside the four errands. Deadlines are said in the journal.
## Ignoring a lost hunt until the day named in that line loses the hunters.


const CODES := ["SQ01", "SQ02", "SQ03", "SQ04", "SQ05", "SQ06", "SQ07", "SQ08", "SQ09", "SQ10", "SQ11", "SQ12", "SQ13", "SQ14", "SQ15", "SQ16"]
const SIDE_IDS := ["sq01_lost_child", "sq02_last_mammoth", "sq03_bone_cave", "sq04_one_hand", "sq05_poison_water", "sq06_lone_wolf", "sq07_rival_kin", "sq08_wildfire", "sq09_lost_hunt", "sq10_elder_mountain", "sq11_winter_hunger", "sq12_empty_cradle", "sq13_dead_ground", "sq14_great_bear", "sq15_last_wish", "sq16_tribeless"]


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
	world.day_night.day = 1
	var body := Node3D.new()
	body.position = Vector3(ForestWorld.SPAWN.x, 0.0, ForestWorld.SPAWN.y)
	world.player = body
	var board := Missions.new()
	board.bind(world)
	return board


func _pouch(item: StringName, n: int) -> Pouch:
	var pouch := Pouch.new()
	pouch.inventory = Inventory.new()
	if n > 0:
		pouch.inventory.add_item(item, n)
	return pouch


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


func _stand(board: Missions, flat: Vector2) -> void:
	(board.world.player as Node3D).position = Vector3(flat.x, 0.0, flat.y)


func test_sixteen_beside_the_four_errands() -> void:
	var board := _board()
	var errands: Array = []
	for row in board.list():
		errands.append(row.id)
		eq(row.state, Missions.OPEN, "%s stays an open errand" % row.id)
	eq(errands, ["hunt", "fetch", "scout", "help"], "the errand list is still the four")
	eq(board.side_ids(), PackedStringArray(SIDE_IDS), "sixteen side quests, spec order")
	for i in SIDE_IDS.size():
		eq(board.side_code(SIDE_IDS[i]), CODES[i], CODES[i])
		eq(board.side_state(SIDE_IDS[i]), Missions.LOCKED, "%s is not heard on the first morning" % CODES[i])
		eq(board.state_of(SIDE_IDS[i]), "", "%s is not an errand" % CODES[i])
	board.tick()
	for id in SIDE_IDS:
		eq(board.side_state(id), Missions.LOCKED, "day 1 hears no side quest")
	board.world.day_night.day = 2
	board.tick()
	eq(board.side_state("sq01_lost_child"), Missions.OPEN, "the second day hears the lost child")
	eq(board.side_state("sq02_last_mammoth"), Missions.LOCKED, "the mammoth waits for its own day")
	check("JOURNAL_SQ01" in board.world.journal, "the premise is written")
	check("JOURNAL_SQ01_DEADLINE" in board.world.journal, "the two days are written")
	check(Loc.t("JOURNAL_SQ01_DEADLINE").find("дн") >= 0, "the deadline line names days")
	eq(board.state_of("hunt"), Missions.OPEN, "hearing a side quest does not take the hunt")
	check(not board.take("sq01_lost_child"), "the errand hand does not take a side quest")
	var tale := Tale.new()
	board.world.campaign = tale
	check(board.take_side("sq01_lost_child"), "the child can be taken on its own")
	eq(tale.stage, 3, "a side quest does not move the campaign")
	check(not tale.trail, "a side quest does not open the trail")
	eq(tale.ford, "", "a side quest does not touch the ford")
	tale.free()
	_drop(board)


func test_a_missed_hunt_dies_on_the_named_day() -> void:
	var board := _board()
	check(board.offer_side("sq09_lost_hunt"), "the lost hunt can be heard")
	eq(board.side_deadline("sq09_lost_hunt"), 4, "three days from the morning it was heard")
	check(not board.side_act("sq09_lost_hunt", "speak"), "walking is the work, not a word at camp")
	board.world.day_night.day = 3
	board.tick()
	eq(board.side_state("sq09_lost_hunt"), Missions.OPEN, "the day before the deadline they are still alive")
	board.world.day_night.day = 4
	board.tick()
	eq(board.side_state("sq09_lost_hunt"), Missions.FAILED, "on the named day the hunters are dead")
	eq(board.side_memory("sq09_lost_hunt"), "lost", "the loss is remembered")
	check(not board.take_side("sq09_lost_hunt"), "a lost hunt cannot be taken late")
	check(not board.side_act("sq09_lost_hunt", "take"), "the button does not reopen it")
	check("JOURNAL_SQ09_FAILED" in board.world.journal, "the death is written")
	check(Loc.t("JOURNAL_SQ09_FAILED").find("тел") >= 0, "the line says the hunters were found dead")
	eq(board.state_of("hunt"), Missions.OPEN, "their death does not take the marked deer")
	eq(board.state_of("fetch"), Missions.OPEN, "their death does not take the fiber")
	_drop(board)


func test_reaching_them_in_time_keeps_them() -> void:
	var board := _board()
	board.offer_side("sq09_lost_hunt")
	check(board.take_side("sq09_lost_hunt"), "the hunt is taken")
	board.tick()
	eq(board.side_state("sq09_lost_hunt"), Missions.TAKEN, "standing at camp does not find them")
	_stand(board, board.side_place("sq09_lost_hunt"))
	board.tick()
	eq(board.side_state("sq09_lost_hunt"), Missions.DONE, "reaching them finishes the hunt")
	check("JOURNAL_SQ09_DONE" in board.world.journal, "the rescue is written")
	board.world.day_night.day = 9
	board.tick()
	eq(board.side_state("sq09_lost_hunt"), Missions.DONE, "a finished rescue does not die on a later day")
	eq(board.state_of("scout"), Missions.OPEN, "the rescue does not take the scout")
	_drop(board)


func test_choices_are_remembered() -> void:
	var board := _board()
	board.offer_side("sq07_rival_kin")
	board.take_side("sq07_rival_kin")
	check(board.side_act("sq07_rival_kin", "treat"), "treating him closes the matter")
	eq(board.side_state("sq07_rival_kin"), Missions.DONE, "he is tended")
	eq(board.side_memory("sq07_rival_kin"), "treat", "the care is what is remembered")
	check("JOURNAL_SQ07_TREAT" in board.world.journal, "the care is written")
	check(not board.side_act("sq07_rival_kin", "drive"), "a closed choice does not flip")
	var left := _board()
	left.offer_side("sq07_rival_kin")
	left.world.day_night.day = left.side_deadline("sq07_rival_kin")
	left.tick()
	eq(left.side_state("sq07_rival_kin"), Missions.FAILED, "ignoring the wounded man loses him")
	eq(left.side_memory("sq07_rival_kin"), "lost", "the ignored man is remembered as lost")
	var mammoth := _board()
	mammoth.offer_side("sq02_last_mammoth")
	mammoth.take_side("sq02_last_mammoth")
	check(mammoth.side_act("sq02_last_mammoth", "leave"), "leaving the mammoth is a choice")
	eq(mammoth.side_memory("sq02_last_mammoth"), "leave", "leaving is remembered")
	eq(mammoth.side_state("sq02_last_mammoth"), Missions.DONE, "the mammoth quest closes on the choice")
	var nomads := _board()
	nomads.offer_side("sq16_tribeless")
	nomads.take_side("sq16_tribeless")
	check(nomads.side_act("sq16_tribeless", "welcome"), "the tribeless can be taken in")
	eq(nomads.side_memory("sq16_tribeless"), "welcome", "welcome is remembered")
	_drop(nomads)
	_drop(mammoth)
	_drop(left)
	_drop(board)


func test_one_meal_and_the_bear() -> void:
	var board := _board()
	board.offer_side("sq11_winter_hunger")
	board.take_side("sq11_winter_hunger")
	var empty := _pouch(&"meat_cooked", 0)
	check(not board.side_act("sq11_winter_hunger", "feed", empty), "an empty bag does not feed them")
	eq(board.side_state("sq11_winter_hunger"), Missions.TAKEN, "they are still waiting")
	var meal := _pouch(&"meat_cooked", 1)
	check(board.side_act("sq11_winter_hunger", "feed", meal), "one cooked portion is the meal")
	eq(meal.inventory.count_of(&"meat_cooked"), 0, "the meat leaves the bag")
	eq(board.side_state("sq11_winter_hunger"), Missions.DONE, "the family is fed")
	eq(board.state_of("fetch"), Missions.OPEN, "their meal is not the fiber errand")
	var yield_board := _board()
	yield_board.offer_side("sq14_great_bear")
	yield_board.take_side("sq14_great_bear")
	check(yield_board.side_act("sq14_great_bear", "yield"), "the ground can be given up")
	eq(yield_board.side_memory("sq14_great_bear"), "yield", "yielding is remembered")
	eq(yield_board.side_state("sq14_great_bear"), Missions.DONE, "yielding closes it")
	var hunt := _board()
	var wildlife := Wildlife.new()
	wildlife.world = hunt.world
	wildlife.enabled = false
	hunt.world.wildlife = wildlife
	tree.root.add_child(wildlife)
	hunt.offer_side("sq14_great_bear")
	hunt.take_side("sq14_great_bear")
	_stand(hunt, hunt.side_place("sq14_great_bear"))
	check(hunt.side_act("sq14_great_bear", "hunt"), "the other answer is to hunt")
	eq(hunt.side_state("sq14_great_bear"), Missions.TAKEN, "choosing the hunt does not finish it")
	hunt.tick()
	var bear: Animal = null
	for child in wildlife.get_children():
		if child is Animal and bool((child as Animal).get_meta(&"side_mark", false)):
			bear = child
	check(bear != null, "the bear is called when the hunt is chosen")
	eq(bear.species, &"bear", "the beast on the ground is a bear")
	check(not bool(bear.get_meta(&"errand_mark", false)), "the bear is not the marked deer")
	bear.set_physics_process(false)
	var deer := wildlife.spawn(&"deer", bear.global_position, "not_the_bear")
	deer.set_physics_process(false)
	deer.die(&"player")
	eq(hunt.side_state("sq14_great_bear"), Missions.TAKEN, "a dead deer is not the bear")
	eq(hunt.state_of("hunt"), Missions.OPEN, "the bear's hunt is not the errand")
	bear.die(&"player")
	eq(hunt.side_state("sq14_great_bear"), Missions.DONE, "the bear's death finishes it")
	eq(hunt.side_memory("sq14_great_bear"), "hunt", "the kill is the remembered choice")
	empty.free()
	meal.free()
	_drop(hunt, wildlife)
	_drop(yield_board)
	_drop(board)


func test_the_person_offers_one_answer_at_a_time() -> void:
	var board := _board()
	board.offer_side("sq04_one_hand")
	board._place_side("sq04_one_hand", false)
	var post := board.get_node("Side_sq04_one_hand")
	var opts: Array = post.get_interactions(null)
	eq(opts.size(), 1, "one answer: take the matter")
	eq(str(opts[0].text), Loc.t("ACT_SIDE_TAKE"), "interact takes it")
	post.perform_interaction(null, &"interact")
	eq(board.side_state("sq04_one_hand"), Missions.TAKEN, "the one-handed hunter is taken")
	var teach: Array = post.get_interactions(null)
	eq(str(teach[0].text), Loc.t("ACT_SQ04_TEACH"), "the next word is the teaching")
	post.perform_interaction(null, &"interact")
	eq(board.side_state("sq04_one_hand"), Missions.DONE, "teaching closes it")
	eq(post.get_interactions(null).size(), 0, "a taught hunter has nothing left to ask")
	var rival := _board()
	rival.offer_side("sq07_rival_kin")
	rival.take_side("sq07_rival_kin")
	rival._place_side("sq07_rival_kin", false)
	var man := rival.get_node("Side_sq07_rival_kin")
	var first: Array = man.get_interactions(null)
	eq(first.size(), 2, "one answer shown, and a way to the next")
	eq(str(first[0].text), Loc.t("ACT_SQ07_TREAT"), "the first answer is to treat him")
	eq(str(first[1].action), "alt_interact", "the other key does not decide")
	man.perform_interaction(null, &"alt_interact")
	var second: Array = man.get_interactions(null)
	eq(str(second[0].text), Loc.t("ACT_SQ07_ABANDON"), "the next answer is to leave him")
	man.perform_interaction(null, &"interact")
	eq(rival.side_memory("sq07_rival_kin"), "abandon", "interact commits the answer that was showing")
	_drop(rival)
	_drop(board)


func test_save_keeps_the_side_and_not_an_empty_load() -> void:
	var board := _board()
	board.offer_side("sq10_elder_mountain")
	board.take_side("sq10_elder_mountain")
	var at := board.side_place("sq10_elder_mountain")
	_stand(board, at)
	board.tick()
	eq(board.side_state("sq10_elder_mountain"), Missions.DONE, "the elder reaches the mountain")
	var again := Missions.new()
	again.bind(board.world)
	again.load_state(board.save_state())
	eq(again.side_state("sq10_elder_mountain"), Missions.DONE, "a finished side quest stays finished")
	eq(again.side_state("sq02_last_mammoth"), Missions.LOCKED, "an unheard quest stays unheard")
	eq(again.state_of("hunt"), Missions.OPEN, "the errand hunt is still open")
	again.load_state({})
	eq(again.side_state("sq10_elder_mountain"), Missions.DONE, "an old save does not clear the side quest")
	eq(again.state_of("hunt"), Missions.OPEN, "an old save does not clear the errands")
	again.free()
	_drop(board)


func test_side_lines_are_russian() -> void:
	var board := _board()
	for row in Missions.SIDES:
		var id := str(row["id"])
		var code := str(row["code"])
		_line("NPC_%s" % code)
		_line(board.side_journal(id))
		_line(board.side_journal(id, "_TITLE"))
		var days := int(row.get("days", 0))
		if days > 0:
			_line(board.side_journal(id, "_DEADLINE"))
			_line(board.side_journal(id, "_DEADLINE_TITLE"))
			_line(board.side_journal(id, "_FAILED"))
			_line(board.side_journal(id, "_FAILED_TITLE"))
			check(Loc.t(board.side_journal(id, "_DEADLINE")).find("дн") >= 0, "%s names the days" % code)
		var kind := str(row["kind"])
		if kind == "reach" or kind == "speak" or kind == "feed":
			_line(board.side_journal(id, "_DONE"))
			_line(board.side_journal(id, "_DONE_TITLE"))
		if kind == "bear":
			_line(board.side_journal(id, "_DONE"))
			_line(board.side_journal(id, "_DONE_TITLE"))
			_line(board.side_journal(id, "_YIELD"))
			_line(board.side_journal(id, "_YIELD_TITLE"))
		var verbs: Dictionary = row.get("verbs", {})
		for action in verbs.keys():
			_line(str(verbs[action]))
			if str(action) == "speak" or str(action) == "feed" or str(action) == "hunt":
				continue
			var key := board.side_journal(id, "_" + str(action).to_upper())
			_line(key)
			_line(key + "_TITLE")
	_line("ACT_SIDE_TAKE")
	_line("ACT_SIDE_NEXT")
	_drop(board)


func _line(key: String) -> void:
	check(Loc.has_key(key), key)
	var text := Loc.t(key)
	check(text != key, "%s is translated" % key)
	check(_cyr(text), "%s is Russian" % key)


func _cyr(text: String) -> bool:
	for i in text.length():
		var c := text.unicode_at(i)
		if c >= 0x0400 and c <= 0x04FF:
			return true
	return false
