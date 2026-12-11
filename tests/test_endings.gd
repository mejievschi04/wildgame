extends TestCase
## Chapter VIII and the four cards. The valley campaign keeps its own seal-or-leave card.


class Clock extends Node:
	var day := 1


class Body extends Node3D:
	var input_enabled := true
	var dead := false
	var stats := SurvivalStats.new()


class Valley extends Node:
	var journal: Array[String] = []
	var day_night: Node
	var player: Node
	var factions: Factions

	func add_journal(key: String) -> void:
		if key in journal:
			return
		journal.append(key)


class Hut extends Node:
	var built := true
	var structure_id := "s_1"
	var piece_id: StringName = &"house"

	func _ready() -> void:
		add_to_group("building")


func test_chapter_eight_uses_the_first_chapters_shape() -> void:
	var first: Dictionary = _file("res://data/chapter_1.json")
	var eighth: Dictionary = _file("res://data/chapter_8.json")
	eq(_names(eighth), _names(first), "chapter VIII has the same top-level fields")
	eq(_names(Endings.data()), _names(eighth), "the cards read that file")
	eq(int(eighth.get("chapter", 0)), 8, "it is chapter VIII")
	eq(str(eighth.get("title_key", "")), "CHAPTER_VIII", "the title is chapter VIII")
	var a: Array = first.get("quests", [])
	var b: Array = eighth.get("quests", [])
	eq(b.size(), 6, "chapter VIII is six quests")
	eq(_names(a[0]), _names(b[0]), "a quest has the same fields")
	eq(_names((a[0] as Dictionary).get("objectives", [])[0]), _names((b[0] as Dictionary).get("objectives", [])[0]), "an objective has the same fields")
	var ids := Endings.quest_ids()
	eq(ids[0], "mq43", "it opens on the thaw")
	eq(ids[1], "mq44", "then the ones who return")
	eq(ids[2], "mq45", "then the knowledge")
	eq(ids[3], "mq46", "then the one valley")
	eq(ids[4], "mq47", "then the future")
	eq(ids[5], "mq48", "then the close")
	eq(str((b[5] as Dictionary).get("done_journal", "x")), "", "the close keeps its line for the card")
	check(Chapter.loaded_files().has("res://data/chapter_8.json"), "chapter VIII is in the story files")
	for row: Variant in b:
		var quest: Dictionary = row
		for key: String in ["title_key", "journal"]:
			check(Loc.has_key(str(quest.get(key, ""))), "missing %s" % str(quest.get(key, "")))
		var done := str(quest.get("done_journal", ""))
		if done != "":
			check(Loc.has_key(done), "missing %s" % done)
		for obj: Variant in quest.get("objectives", []):
			check(Loc.has_key(str((obj as Dictionary).get("text_key", ""))), "missing objective text")
	eq(Loc.t("CHAPTER_VIII"), "Глава VIII", "the chapter name is Russian")
	eq(Loc.t("END_BEGINNING_TITLE"), "Новое начало", "the first card is named")
	eq(Loc.t("END_MASTER_TITLE"), "Хозяин долины", "the second card is named")
	eq(Loc.t("END_MIGRATION_TITLE"), "Великое переселение", "the third card is named")
	eq(Loc.t("END_SURVIVOR_TITLE"), "Последний выживший", "the fourth card is named")
	check(Loc.has_key("END_CONTINUE"), "the card has a way to stay")


func test_each_ending_is_read_from_the_valley() -> void:
	eq(Endings.pick(_facts(false, 0, true, 1, 0, 3, 1, 30)), "", "a death is not a card")
	eq(Endings.pick(_facts(true, 0, true, 1, 0, 3, 1, 30)), Endings.SURVIVOR, "nobody left is the last survivor")
	eq(Endings.pick(_facts(true, 2, true, 1, 0, 3, 1, 30)), Endings.MIGRATION, "a living camp that chose to leave migrates")
	eq(Endings.pick(_facts(true, 2, false, 1, 2, 3, 1, 30)), Endings.BEGINNING, "winter, a home and an alliance is a new beginning")
	eq(Endings.pick(_facts(true, 2, false, 1, 2, 3, 1, 29)), "", "an alliance before the long cold waits")
	eq(Endings.pick(_facts(true, 2, false, 1, 2, 3, 0, 30)), "", "an alliance without a home waits")
	eq(Endings.pick(_facts(true, 2, false, 0, 3, 3, 1, 10)), Endings.MASTER, "a home with every neighbour tense is the valley master")
	eq(Endings.pick(_facts(true, 2, false, 0, 2, 3, 1, 30)), "", "one neighbour at ease is not mastery")
	eq(Endings.pick(_facts(true, 2, false, 0, 3, 3, 0, 30)), "", "tension without a home waits")
	eq(Endings.WINTER_DAY, DayPressure.LAST_DAY, "winter is the day the cold stops deepening")


func test_the_card_stays_and_the_world_does_not_reset() -> void:
	var world := _valley()
	var body := world.player as Body
	var at := body.global_position
	world.day_night.day = Endings.WINTER_DAY
	_stand(world, "home", &"house", true, "s_1")
	_stand(world, "lean", &"canopy", true, "s_2")
	_stand(world, "frame", &"hut", false, "s_3")
	_stand(world, "clan", &"house", true, "camp_1")
	_relations(world, {&"kharum": 60.0, &"varkai": -40.0, &"north": -20.0})
	var book := _book(world)
	eq(book.settle(), "", "an unopened inheritance raises nothing")
	book.begin()
	eq(book.settle(), "", "open objectives raise nothing")
	_close(book)
	book.note_people(2)
	eq(book.facts().get("dwellings"), 1, "a player house counts, a canopy, a frame and a clan house do not")
	eq(book.settle(), Endings.BEGINNING, "the winter camp with an ally begins again")
	var card := book.get_node_or_null("ending_card")
	check(card != null, "the card is up")
	var title: Label = card.find_child("title", true, false)
	var body_label: Label = card.find_child("body", true, false)
	eq(title.text, Loc.t("END_BEGINNING_TITLE"), "the card names the new beginning")
	eq(body_label.text, Loc.t("END_BEGINNING_BODY"), "the card says the camp held")
	eq(book.get_node_or_null("ending_card").find_child("continue", true, false).text, Loc.t("END_CONTINUE"), "the card stays in the valley")
	check(not body.input_enabled, "the card holds him")
	eq(world.journal.size(), 1, "one line is written")
	eq(world.journal[0], "JOURNAL_END_BEGINNING", "the journal names the new beginning")
	book.settle()
	eq(world.journal.size(), 1, "a second look does not write it again")
	book.note_people(0)
	eq(book.id, Endings.BEGINNING, "the card stays the one it raised")
	eq(body.global_position, at, "he is not moved")
	eq(world.day_night.day, Endings.WINTER_DAY, "the day stays")
	eq(world.factions.relation(&"kharum"), 60.0, "the alliance stays")
	check((_child(world, "home") as Hut).built, "the house stays")
	var go: Button = card.find_child("continue", true, false)
	go.pressed.emit()
	await tree.process_frame
	check(book.get_node_or_null("ending_card") == null, "continuing puts the card away")
	check(body.input_enabled, "he can walk again")
	eq(body.global_position, at, "continuing leaves him where he was")
	eq(world.day_night.day, Endings.WINTER_DAY, "continuing leaves the day")
	eq(world.journal.size(), 1, "continuing does not write another line")
	var kept := book.save_state()
	var again := Endings.new()
	again.bind(world)
	world.add_child(again)
	again.load_state(kept)
	check(again.get_node_or_null("ending_card") == null, "a put-away card stays down")
	eq(again.id, Endings.BEGINNING, "the ending is remembered")
	eq(world.journal.size(), 1, "loading does not write the line again")
	_drop(world)


func test_a_raised_card_comes_back_up_and_the_other_three_read_the_camp() -> void:
	var world := _valley()
	world.day_night.day = 12
	_stand(world, "home", &"longhouse", true, "s_4")
	_relations(world, {&"kharum": -50.0, &"varkai": -65.0, &"north": -15.0})
	var book := _book(world)
	_close(book)
	book.note_people(4)
	eq(book.settle(), Endings.MASTER, "tense neighbours and a standing home make him master")
	var title: Label = book.get_node_or_null("ending_card").find_child("title", true, false)
	eq(title.text, Loc.t("END_MASTER_TITLE"), "the card names the master of the valley")
	var saved := book.save_state()
	book.free()
	var back := Endings.new()
	back.bind(world)
	world.add_child(back)
	back.load_state(saved)
	check(back.up, "the card was still up")
	var again: Label = back.get_node_or_null("ending_card").find_child("title", true, false)
	eq(again.text, Loc.t("END_MASTER_TITLE"), "loading shows the same card")
	eq(world.journal.size(), 1, "loading does not write the master line again")
	_drop(world)
	var left := _valley()
	_stand(left, "home", &"hut", true, "s_8")
	_relations(left, {&"kharum": 80.0, &"varkai": 70.0, &"north": 55.0})
	var trek := _book(left)
	_close(trek)
	trek.note_people(3)
	trek.note_leave()
	eq(trek.settle(), Endings.MIGRATION, "the living camp that leaves migrates")
	eq(left.journal[0], "JOURNAL_END_MIGRATION", "the departure is written")
	eq((left.player as Body).global_position, Vector3(3, 0, 4), "leaving the story does not move him")
	_drop(left)
	var alone := _valley()
	_stand(alone, "home", &"house", true, "s_9")
	var last := _book(alone)
	_close(last)
	last.note_leave()
	last.note_people(0)
	eq(last.settle(), Endings.SURVIVOR, "a leave with nobody left is the last survivor")
	var survivor: Label = last.get_node_or_null("ending_card").find_child("title", true, false)
	eq(survivor.text, Loc.t("END_SURVIVOR_TITLE"), "the card names the last survivor")
	eq(alone.day_night.day, 1, "starting again keeps the day")
	check((_child(alone, "home") as Hut).built, "the empty house stays")
	_drop(alone)


func _facts(alive: bool, people: int, leave: bool, allies: int, tense: int, factions: int, dwellings: int, day: int) -> Dictionary:
	return {
		"alive": alive, "people": people, "leave": leave, "allies": allies,
		"tense": tense, "factions": factions, "dwellings": dwellings, "day": day,
	}


func _file(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _names(v: Variant) -> PackedStringArray:
	var out: PackedStringArray = []
	var keys: Array = (v as Dictionary).keys() if v is Dictionary else []
	for key: Variant in keys:
		out.append(str(key))
	out.sort()
	return out


func _valley() -> Valley:
	var world := Valley.new()
	tree.root.add_child(world)
	var clock := Clock.new()
	world.day_night = clock
	world.add_child(clock)
	var body := Body.new()
	body.position = Vector3(3, 0, 4)
	world.player = body
	world.add_child(body)
	var factions := Factions.new()
	world.factions = factions
	world.add_child(factions)
	return world


func _book(world: Valley) -> Endings:
	var book := Endings.new()
	book.bind(world)
	world.add_child(book)
	return book


func _stand(world: Valley, hut_name: String, piece: StringName, built: bool, structure_id: String) -> void:
	var hut := Hut.new()
	hut.name = hut_name
	hut.piece_id = piece
	hut.built = built
	hut.structure_id = structure_id
	world.add_child(hut)


func _relations(world: Valley, standing: Dictionary) -> void:
	for key: StringName in standing.keys():
		world.factions.relations[key] = float(standing[key])


func _close(book: Endings) -> void:
	book.begin()
	for row: Variant in Endings.data().get("quests", []):
		var quest: Dictionary = row
		for obj: Variant in quest.get("objectives", []):
			book.mark(str(quest.get("id", "")), str((obj as Dictionary).get("id", "")))


func _child(world: Valley, node_name: String) -> Node:
	return world.get_node(node_name)


func _drop(world: Valley) -> void:
	if is_instance_valid(world):
		world.free()
