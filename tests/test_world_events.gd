extends TestCase
## World events run on the day's clock, not on whether Ion is standing there.
## He can step in, wait, leave, or come back for what was left. A reload pays that once.


const Events := preload("res://world/world_events.gd")


class Pouch extends Node3D:
	var inventory: Inventory


func _world() -> ForestWorld:
	ForestWorld._load_bake()
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	world.day_night.frozen = true
	world.day_night.day = 1
	var body := Node3D.new()
	body.position = Vector3(ForestWorld.SPAWN.x, 0.0, ForestWorld.SPAWN.y)
	world.player = body
	return world


func _events(world: ForestWorld):
	var ev = Events.new()
	ev.bind(world)
	return ev


func _pouch(item: StringName, n: int) -> Pouch:
	var pouch := Pouch.new()
	pouch.inventory = Inventory.new()
	if n > 0:
		pouch.inventory.add_item(item, n)
	return pouch


func _stand(world: ForestWorld, flat: Vector2) -> void:
	(world.player as Node3D).position = Vector3(flat.x, 0.0, flat.y)


func _drop(world: ForestWorld, ev, wildlife: Wildlife = null) -> void:
	if wildlife != null and is_instance_valid(wildlife):
		for child in wildlife.get_children():
			if child is Animal:
				(child as Animal).set_physics_process(false)
		wildlife.free()
	if ev != null and is_instance_valid(ev):
		ev.free()
	var player := world.player as Node
	if player != null and is_instance_valid(player):
		player.free()
	if world.day_night != null:
		world.day_night.free()
	if world.weather != null and is_instance_valid(world.weather):
		world.weather.free()
	world.free()


func test_the_event_list() -> void:
	var ev = Events.new()
	eq(ev.ids(), PackedStringArray([
		"herd_attacked", "herd_migration", "predator_hunt", "territory_fight",
		"storm", "wildfire", "flood", "rockfall",
		"wounded_hunter", "refugees", "tribe_meeting",
		"sickness", "quarrel", "birth", "food_short",
		"incursion", "territory_dispute", "camp_attack",
		"game_migration", "water_freeze", "famine",
	]), "every event in the spec's six groups")
	eq(ev.categories(), PackedStringArray(["animal", "nature", "people", "community", "conflict", "season"]),
		"animal, nature, people, community, conflict, season")
	ev.free()


func test_the_mammoth_fight_starts_far_from_camp() -> void:
	var world := _world()
	var ev = _events(world)
	ev.tick()
	eq(_live_count(ev), 0, "the first day starts nothing")
	check(world.journal.is_empty(), "a quiet day writes nothing")
	world.day_night.day = 2
	ev.tick()
	check(ev.is_live("herd_attacked"), "the second day the wolves are already on the mammoth")
	var place := ev.place_of("herd_attacked")
	var camp := ForestWorld.SPAWN
	check(Vector2(place.x - camp.x, place.y - camp.y).length() > 1000.0, "the fight is not at the camp")
	check(not ev.act("herd_attacked", "intervene"), "stepping in from camp does not reach the steppe")
	check(ev.is_live("herd_attacked"), "the fight goes on without him")
	ev.tick()
	eq(_live_count(ev), 1, "the same day does not start the fight twice")
	check("JOURNAL_EVT_HERD_ATTACKED" in world.journal, "the valley writes it down wherever he is")
	_drop(world, ev)


func test_waiting_leaving_and_what_is_left() -> void:
	var world := _world()
	var ev = _events(world)
	world.day_night.day = 2
	ev.tick()
	world.day_night.day = 4
	ev.tick()
	eq(ev.outcome("herd_attacked"), "unseen", "with nobody there the wolves finish it")
	check(not ev.is_live("herd_attacked"), "the fight is over")
	var pouch := _pouch(&"meat_raw", 0)
	check(not ev.act("herd_attacked", "scavenge", pouch), "the meat is on the steppe, not at camp")
	eq(pouch.inventory.count_of(&"meat_raw"), 0, "nothing was taken from camp")
	_stand(world, ev.place_of("herd_attacked"))
	check(ev.act("herd_attacked", "scavenge", pouch), "coming back takes what was left")
	eq(pouch.inventory.count_of(&"meat_raw"), 2, "the mammoth leaves two cuts")
	check(not ev.act("herd_attacked", "scavenge", pouch), "the same meat is not taken twice")
	eq(pouch.inventory.count_of(&"meat_raw"), 2, "the bag does not grow")
	var again = Events.new()
	again.bind(world)
	again.load_state(ev.save_state())
	check(not again.act("herd_attacked", "scavenge", pouch), "a reload does not pay the meat again")
	eq(pouch.inventory.count_of(&"meat_raw"), 2, "the bag stays as it was")
	eq(again.outcome("herd_attacked"), "unseen", "the ending is the same after a reload")
	again.load_state({})
	eq(again.outcome("herd_attacked"), "unseen", "an empty save does not wipe the event")
	again.free()
	var waited = _events(world)
	world.day_night.day = 2
	world.journal.clear()
	waited.tick()
	_stand(world, waited.place_of("herd_attacked"))
	check(waited.act("herd_attacked", "wait"), "he can stand and watch")
	world.day_night.day = 4
	waited.tick()
	eq(waited.outcome("herd_attacked"), "waited", "watching lets the wolves finish it")
	var left = _events(world)
	world.day_night.day = 2
	left.tick()
	check(left.act("herd_attacked", "leave"), "he can walk away from the fight")
	world.day_night.day = 4
	left.tick()
	eq(left.outcome("herd_attacked"), "left", "leaving does not stop the fight")
	var stepped = _events(world)
	world.day_night.day = 2
	stepped.tick()
	check(stepped.act("herd_attacked", "intervene"), "at the fight he can step in")
	eq(stepped.outcome("herd_attacked"), "stepped", "stepping in saves the mammoth")
	check(not stepped.act("herd_attacked", "scavenge", pouch), "a living mammoth leaves no carcass to take")
	pouch.free()
	stepped.free()
	left.free()
	waited.free()
	_drop(world, ev)


func test_a_storm_and_a_hungry_camp_do_not_wait_for_him() -> void:
	var world := _world()
	var sky := Weather.new()
	sky.world = world
	world.weather = sky
	var ev = _events(world)
	check(ev.start_event("storm"), "the storm starts on the clock")
	eq(String(sky.state), "storm", "the sky changes while he is still at the fire")
	check(ev.is_live("storm"), "the storm is underway")
	check(not ev.act("storm", "intervene"), "the fire is not the storm's post")
	_stand(world, ev.place_of("storm"))
	check(ev.act("storm", "intervene"), "at the post he can batten the camp")
	eq(ev.outcome("storm"), "stepped", "battening is the intervention")
	var hunger = _events(world)
	check(hunger.start_event("food_short"), "the shortage starts at the camp's day, not at his heels")
	var far := ev.place_of("herd_attacked")
	_stand(world, far)
	check(hunger.is_live("food_short"), "the shortage is real while he is on the steppe")
	var meal := _pouch(&"meat_cooked", 1)
	check(not hunger.act("food_short", "intervene", meal), "he cannot hand the meat across the valley")
	eq(meal.inventory.count_of(&"meat_cooked"), 1, "the meat stays in the bag")
	_stand(world, hunger.place_of("food_short"))
	check(hunger.act("food_short", "intervene", meal), "at the camp the meat closes the shortage")
	eq(meal.inventory.count_of(&"meat_cooked"), 0, "the cooked meat is given")
	eq(hunger.outcome("food_short"), "stepped", "the camp ate")
	meal.free()
	hunger.free()
	_drop(world, ev)


func test_killing_the_wolves_is_stepping_in() -> void:
	var world := _world()
	var wildlife := Wildlife.new()
	wildlife.world = world
	wildlife.enabled = false
	world.wildlife = wildlife
	tree.root.add_child(wildlife)
	var ev = _events(world)
	world.day_night.day = 2
	ev.tick()
	var place := ev.place_of("herd_attacked")
	_stand(world, place + Vector2(40.0, 0.0))
	ev.tick()
	var wolves: Array = []
	var mammoth: Animal = null
	for child in wildlife.get_children():
		if not (child is Animal):
			continue
		var animal := child as Animal
		animal.set_physics_process(false)
		if str(animal.get_meta(&"event_id", "")) != "herd_attacked":
			continue
		if str(animal.get_meta(&"event_role", "")) == "hunter":
			wolves.append(animal)
		else:
			mammoth = animal
	eq(wolves.size(), 2, "two wolves are on the mammoth when he comes near")
	check(mammoth != null and mammoth.species == &"mammoth", "the mammoth is there without a quest")
	for wolf in wolves:
		(wolf as Animal).die(&"beast")
	ev.tick()
	eq(ev.outcome("herd_attacked"), "stepped", "killing the wolves is stepping in")
	check(mammoth != null and not mammoth.is_dead(), "the mammoth is not the one that falls")
	_drop(world, ev, wildlife)


func test_missions_save_carries_the_events() -> void:
	var world := _world()
	var board := Missions.new()
	board.bind(world)
	board._arm_events()
	var ev = board.get_node("WorldEvents")
	world.day_night.day = 2
	ev.tick()
	check(ev.is_live("herd_attacked"), "the fight is on the mission board's clock")
	eq(board.state_of("hunt"), Missions.OPEN, "the fight does not take the errand")
	var again := Missions.new()
	again.bind(world)
	again._arm_events()
	again.load_state(board.save_state())
	var kept = again.get_node("WorldEvents")
	check(kept.is_live("herd_attacked"), "the saved fight is still live")
	kept.tick()
	eq(_live_count(kept), 1, "loading does not start a second fight")
	again.free()
	board.free()
	_drop(world, null)


func test_event_lines_are_russian() -> void:
	var ev = Events.new()
	for id in ev.ids():
		_line(ev.journal_key(id))
		_line(ev.journal_key(id, "_TITLE"))
		for part in ["_STEPPED", "_WAITED", "_LEFT", "_UNSEEN"]:
			_line(ev.journal_key(id, part))
		var def: Dictionary = {}
		for row in Events.CATALOG:
			if str(row["id"]) == id:
				def = row
		if int(def.get("remain_n", 0)) > 0:
			_line(ev.journal_key(id, "_SCAVENGED"))
	for key in ["JOURNAL_EVT_STEPPED_TITLE", "JOURNAL_EVT_WAITED_TITLE", "JOURNAL_EVT_LEFT_TITLE",
			"JOURNAL_EVT_UNSEEN_TITLE", "JOURNAL_EVT_SCAVENGED_TITLE",
			"ACT_EVT_INTERVENE", "ACT_EVT_WAIT", "ACT_EVT_LEAVE", "ACT_EVT_SCAVENGE", "ACT_EVT_NEXT"]:
		_line(key)
	ev.free()


func _live_count(ev) -> int:
	var n := 0
	for id in ev.ids():
		if ev.is_live(id):
			n += 1
	return n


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
