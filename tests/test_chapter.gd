extends TestCase

const Layout := preload("res://world/world_layout.gd")
## A new game plays every data/chapter_*.json in order.
## MQ01 through MQ06 stay the opening. The valley campaign and the open errands stay put.


class Body extends Node3D:
	var stats := SurvivalStats.new()
	var inventory := Inventory.new()
	var look_track := {}
	var _crouching := false
	var dead := false
	var respawn_point := Vector3.ZERO


class Tale extends Node:
	var stage := 0


func _world() -> ForestWorld:
	ForestWorld._load_bake()
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	world.day_night.day = 1
	world.day_night.time_hours = FirstNight.START_HOUR
	world.day_night.frozen = true
	var tracks := Tracks.new()
	tracks.name = "Tracks"
	world.tracks = tracks
	tree.root.add_child(tracks)
	var chapter := Chapter.new()
	chapter.bind(world)
	world.chapter = chapter
	var body := Body.new()
	body.position = Vector3(ForestWorld.SPAWN.x, 0.0, ForestWorld.SPAWN.y)
	world.player = body
	tree.root.add_child(body)
	return world


func _drop(world: ForestWorld) -> void:
	var chapter: Chapter = world.chapter
	if chapter != null and is_instance_valid(chapter):
		chapter.free()
	var body := world.player as Node
	if body != null and is_instance_valid(body):
		body.free()
	if world.tracks != null and is_instance_valid(world.tracks):
		world.tracks.free()
	if world.day_night != null:
		world.day_night.free()
	world.free()


func _count(world: ForestWorld, key: String) -> int:
	var n := 0
	for entry: String in world.journal:
		if entry == key:
			n += 1
	return n


func test_chapters_load_in_order_and_keep_mq01_through_mq06() -> void:
	var ids := Chapter.quest_ids()
	var files := Chapter.loaded_files()
	var disk := _disk_chapters()
	eq(files.size(), disk.size(), "every chapter file is loaded")
	for i in files.size():
		eq(files[i], disk[i], "chapter files play in numeric order")
	check(files.size() >= 1 and files[0].ends_with("chapter_1.json"), "chapter I is first")
	var expected := _expected_ids(disk)
	eq(ids.size(), expected.size(), "quest ids are the files in order, with no repeat dropped in")
	for i in ids.size():
		eq(ids[i], expected[i], "quest %s stays in place" % expected[i])
	check(ids.size() >= 6, "MQ01 through MQ06 are still in the list")
	if ids.size() >= 6:
		eq(ids[0], "mq01", "it still opens on the wake")
		eq(ids[1], "mq02", "then the first tool")
		eq(ids[2], "mq03", "then the fire")
		eq(ids[3], "mq04", "then the food")
		eq(ids[4], "mq05", "then the night")
		eq(ids[5], "mq06", "then the tracks")
	for path: String in files:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(parsed is Dictionary, "%s is a chapter object" % path.get_file())
		if not parsed is Dictionary:
			continue
		for row: Variant in (parsed as Dictionary).get("quests", []):
			if not row is Dictionary:
				check(false, "%s has a quest that is not an object" % path.get_file())
				continue
			var quest: Dictionary = row
			check(str(quest.get("id", "")) != "", "%s quests keep an id" % path.get_file())
			check(quest.has("title_key") and quest.has("journal") and quest.has("done_journal"), "%s keeps the quest fields" % path.get_file())
			check(quest.get("objectives") is Array, "%s uses the objective list" % path.get_file())
			for obj: Variant in quest.get("objectives", []):
				if not obj is Dictionary:
					check(false, "%s has an objective that is not an object" % path.get_file())
					continue
				var step: Dictionary = obj
				check(str(step.get("id", "")) != "" and str(step.get("kind", "")) != "" and step.has("text_key"), "objectives keep id, kind and text_key")
	print("CHAPTERS %s" % " ".join(files))


func test_aren_wakes_on_the_near_bank() -> void:
	var world := _world()
	var body := world.player as Body
	var camp := ForestWorld.SPAWN
	world.chapter.begin(body)
	check(body.stats.has_condition(&"bleeding"), "he wakes wounded")
	near(body.stats.thirst, Chapter.WAKE_THIRST, 0.01, "he wakes thirsty")
	near(body.stats.health, Chapter.WAKE_HEALTH, 0.01, "the wound has already cost him")
	check(body.stats.body_temp < 36.2, "the evening is cold on him")
	var river_x := Layout.river_x(world.chapter._nearest_river(), camp.y)
	var wake := Vector2(body.global_position.x, body.global_position.z)
	check(absf(wake.x - river_x) < absf(camp.x - river_x), "the bank is closer to the river than camp")
	check(signf(wake.x - camp.x) == signf(river_x - camp.x), "he is on the camp's side of the water")
	check(world.water_distance(wake.x, wake.y) < world.water_distance(camp.x, camp.y), "water is nearer than it was at camp")
	eq(world.chapter.active_id(), "mq01", "the wake is MQ01")
	check("JOURNAL_MQ01" in world.journal, "the journal names the wake")
	check(world.chapter.hud_line().find("Пробуждение") >= 0, "the hud names the quest")
	check(world.chapter.track_points.size() >= 2, "the people's tracks leave the bank")
	eq(world.tracks.nearest(world.chapter.track_points[0], 1.2).get("species"), &"kin", "the print is a person's")
	_drop(world)


func test_aren_walks_mq01_through_mq06() -> void:
	var world := _world()
	var body := world.player as Body
	var tale := Tale.new()
	world.campaign = tale
	var board := Missions.new()
	board.bind(world)
	board.states["fetch"] = Missions.TAKEN
	var chapter: Chapter = world.chapter
	chapter.begin(body)
	var prints := world.tracks.count()
	chapter.examine(body)
	check(chapter.hud_line().find("воду") >= 0, "water is the open step")
	chapter.note_water()
	eq(chapter.active_id(), "mq02", "water closes the wake")
	check("JOURNAL_MQ01_DONE" in world.journal, "the wake is written down")
	var fiber := int(ItemDB.get_recipe(&"stone_axe").ingredients[&"fiber"])
	check(chapter.hud_line().find(str(fiber)) >= 0, "the gather line uses the axe recipe")
	body.inventory.add_item(&"stick", 1)
	body.inventory.add_item(&"stone", 1)
	body.inventory.add_item(&"fiber", fiber)
	chapter.tick()
	eq(chapter.active_id(), "mq02", "materials alone are not the tool")
	check(chapter.hud_line().find("орудие") >= 0, "the tool is still to make")
	chapter.note_crafted(&"stone_axe")
	eq(chapter.active_id(), "mq03", "the axe opens the fire")
	chapter.note_fire()
	eq(chapter.active_id(), "mq03", "a lit fire still has to warm him")
	chapter.note_warm()
	eq(chapter.active_id(), "mq04", "warmth opens the food")
	chapter.note_item(&"berries")
	eq(chapter.active_id(), "mq04", "found food still has to be cooked")
	chapter.note_crafted(&"flatbread")
	eq(chapter.active_id(), "mq05", "a prepared meal opens the night")
	chapter.note_shelter()
	eq(chapter.active_id(), "mq05", "the shelter still has to see the night out")
	chapter.observe_night(true, true, false, true, false, 22.0)
	eq(chapter.night_way, "", "dusk is not the end of the night")
	chapter.observe_night(false, true, false, false, false, 30.0)
	eq(chapter.night_way, "hide", "crouching the night through is enough")
	eq(chapter.active_id(), "mq06", "the night opens the tracks")
	check("JOURNAL_MQ05_HIDE" in world.journal, "the night is written as hiding")
	check(not ("JOURNAL_MQ05_FIRE" in world.journal), "hiding does not also write the fire")
	body.look_track = {"species": &"kin", "age": 4.0, "yaw": 0.0}
	chapter.tick()
	var at := Chapter.quest_ids().find("mq06")
	if chapter.active_id() == "":
		eq(at, Chapter.quest_ids().size() - 1, "the tracks close the story when they are last")
		check(chapter.finished(), "the story is finished")
	else:
		check(Chapter.quest_ids().find(chapter.active_id()) > at, "the tracks open the next chapter")
		check(not chapter.finished(), "later chapters are still ahead")
	check("JOURNAL_MQ06_DONE" in world.journal, "the kin are written down")
	eq(_count(world, "JOURNAL_MQ06_DONE"), 1, "the line is written once")
	_play_remaining(chapter, body)
	var stuck := chapter.active_id()
	var ids := Chapter.quest_ids()
	var stop := ids.find(stuck) if stuck != "" else ids.size()
	for i in stop:
		check(bool(chapter.closed.get(ids[i], false)), "%s closed" % ids[i])
	if stuck == "":
		check(chapter.finished(), "the last chapter quest closes the story")
	else:
		check(not _listener_kind(_open_kind(chapter)), "stopped on a step the listener should close")
		check(not chapter.finished(), "a step with no listener stays open")
	if ids.has("mq07"):
		check(bool(chapter.closed.get("mq07", false)), "the kin prints and the ruins close mq07")
	eq(tale.stage, 0, "the valley campaign did not move")
	eq(board.state_of("fetch"), Missions.TAKEN, "the errand he took is still his")
	eq(board.state_of("hunt"), Missions.OPEN, "the hunt he did not take is still open")
	var saved := chapter.save_state()
	var again := Chapter.new()
	again.bind(world)
	again.load_state(saved)
	again.tick()
	eq(world.tracks.count(), prints, "loading does not lay the tracks again")
	eq(again.active_id(), stuck, "loading does not move the quest")
	if stuck == "":
		check(again.finished(), "the finished story stays finished")
	else:
		check(not again.finished(), "an open chapter stays open")
	eq(_count(world, "JOURNAL_MQ01"), 1, "the wake is not written twice")
	eq(body.stats.health, Chapter.WAKE_HEALTH, "loading does not wound him again")
	again.free()
	board.free()
	tale.free()
	_drop(world)


func test_a_tool_already_made_skips_the_gathering() -> void:
	var world := _world()
	var body := world.player as Body
	var chapter: Chapter = world.chapter
	chapter.begin(body)
	body.inventory.add_item(&"stone_axe", 1)
	chapter.examine(body)
	chapter.note_water()
	eq(chapter.active_id(), "mq02", "the axe is noticed on the next look")
	chapter.tick()
	eq(chapter.active_id(), "mq03", "a tool already in the bag closes MQ02")
	check("JOURNAL_MQ02_DONE" in world.journal, "the tool is written down")
	_drop(world)


func test_the_night_can_be_fire_or_leaving_and_a_death_does_not_count() -> void:
	var world := _world()
	var body := world.player as Body
	var chapter: Chapter = world.chapter
	chapter.begin(body)
	_to_night(chapter)
	chapter.observe_night(true, true, true, false, false, 22.0)
	chapter.observe_night(false, true, false, false, false, 30.0)
	eq(chapter.night_way, "fire", "keeping the fire gets him through")
	check("JOURNAL_MQ05_FIRE" in world.journal, "the night is written as the fire")
	var world_b := _world()
	var leave: Chapter = world_b.chapter
	leave.begin(world_b.player)
	_to_night(leave)
	leave.observe_night(true, true, false, false, true, 22.0)
	leave.observe_night(false, true, false, false, false, 30.0)
	eq(leave.night_way, "leave", "walking away gets him through")
	var world_c := _world()
	var died: Chapter = world_c.chapter
	died.begin(world_c.player)
	_to_night(died)
	died.observe_night(true, true, true, false, false, 22.0)
	died.observe_night(true, false, false, false, false, 23.0)
	died.observe_night(false, true, false, false, false, 30.0)
	eq(died.night_way, "", "a death clears the night")
	check(not died._flag("mq05", "night"), "he still has the night to live")
	_drop(world)
	_drop(world_b)
	_drop(world_c)


func test_standing_the_night_in_the_open_does_not_finish_it() -> void:
	var world := _world()
	var chapter: Chapter = world.chapter
	chapter.begin(world.player)
	_to_night(chapter)
	chapter.observe_night(true, true, false, false, false, 22.0)
	chapter.observe_night(false, true, false, false, false, 30.0)
	eq(chapter.night_way, "", "the open bank is not fire, hiding or leaving")
	check(not chapter._flag("mq05", "night"), "MQ05 is still open")
	_drop(world)


func test_an_old_save_does_not_start_the_wake() -> void:
	var world := _world()
	var body := world.player as Body
	var at := body.global_position
	world.chapter.load_state({})
	check(world.chapter.dormant, "a save with no chapter stays quiet")
	eq(world.chapter.active_id(), "", "no quest is pushed onto an old game")
	eq(body.global_position, at, "he is not moved to the bank")
	check(not body.stats.has_condition(&"bleeding"), "he is not wounded by the load")
	_drop(world)


func _disk_chapters() -> PackedStringArray:
	var names: Array[String] = []
	for file_name: String in DirAccess.get_files_at("res://data"):
		if not file_name.begins_with("chapter_") or not file_name.ends_with(".json"):
			continue
		var stem := file_name.trim_suffix(".json").trim_prefix("chapter_")
		if stem.is_valid_int() and int(stem) > 0:
			names.append(file_name)
	names.sort_custom(func(a: String, b: String) -> bool:
		var na := int(a.trim_suffix(".json").trim_prefix("chapter_"))
		var nb := int(b.trim_suffix(".json").trim_prefix("chapter_"))
		if na == nb:
			return a < b
		return na < nb
	)
	var out: PackedStringArray = []
	for file_name: String in names:
		out.append("res://data/%s" % file_name)
	return out


func _expected_ids(files: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = []
	var seen := {}
	for path: String in files:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary:
			continue
		for row: Variant in (parsed as Dictionary).get("quests", []):
			if not row is Dictionary:
				continue
			var id := str((row as Dictionary).get("id", ""))
			if id == "" or bool(seen.get(id, false)):
				continue
			seen[id] = true
			out.append(id)
	return out


## Chapter I kinds, system:target, and a bare word whose target is the objective id.
func _listener_kind(kind: String) -> bool:
	return kind != ""


func _open_kind(chapter: Chapter) -> String:
	var id := chapter.active_id()
	for obj: Variant in chapter._quest(id).get("objectives", []):
		var row: Dictionary = obj
		var oid := str(row.get("id", ""))
		if oid != "" and not chapter._flag(id, oid):
			return str(row.get("kind", ""))
	return ""


func _play_remaining(chapter: Chapter, body: Body) -> void:
	var guard := 0
	while chapter.active_id() != "" and guard < 120:
		guard += 1
		var id := chapter.active_id()
		var open := ""
		var kind := ""
		for obj: Variant in chapter._quest(id).get("objectives", []):
			var row: Dictionary = obj
			var oid := str(row.get("id", ""))
			if oid != "" and not chapter._flag(id, oid):
				open = oid
				kind = str(row.get("kind", ""))
				break
		if open == "":
			check(false, "%s is open but has no open objective" % id)
			return
		if not _listener_kind(kind):
			return
		_play_kind(chapter, body, kind, open)
		if chapter._flag(id, open):
			continue
		check(false, "kind %s does not close %s.%s" % [kind, id, open])
		return


func _play_kind(chapter: Chapter, body: Body, kind: String, obj_id: String) -> void:
	if not kind.contains(":") and not Chapter._plain_kind(kind):
		chapter.note_step(obj_id)
		return
	var head := kind
	var arg := ""
	if kind.contains(":"):
		head = kind.get_slice(":", 0)
		arg = kind.substr(kind.find(":") + 1)
	match head:
		"wounds":
			chapter.examine(body)
		"water":
			chapter.note_water()
		"gather":
			var fiber := int(ItemDB.get_recipe(&"stone_axe").ingredients[&"fiber"])
			body.inventory.add_item(&"stick", 1)
			body.inventory.add_item(&"stone", 1)
			body.inventory.add_item(&"fiber", fiber)
			chapter.tick()
		"tool":
			chapter.note_crafted(&"stone_axe")
		"fire":
			chapter.note_fire()
		"warm":
			chapter.note_warm()
		"food":
			chapter.note_item(&"berries")
		"prepare":
			chapter.note_crafted(&"flatbread")
		"shelter":
			chapter.note_shelter()
		"night":
			chapter.observe_night(true, true, false, true, false, 70.0)
			chapter.observe_night(false, true, false, false, false, 78.0)
		"tracks":
			var species := StringName(arg) if arg != "" else &"kin"
			body.look_track = {"species": species, "age": 1.0, "yaw": 0.0}
			chapter.tick()
		"craft":
			chapter.note_crafted(StringName(arg))
		"camp":
			var site := Chapter._camp_site(arg)
			if not is_nan(site.x):
				body.global_position = Vector3(site.x, body.global_position.y, site.y)
			chapter.tick()
		"cave":
			var mouths: Array = Chapter._cave_mouths(arg)
			if not mouths.is_empty():
				var mouth: Vector2 = mouths[0]
				body.global_position = Vector3(mouth.x, body.global_position.y, mouth.y)
			chapter.tick()
		"npc":
			var person := Node3D.new()
			person.set_meta("name_key", arg)
			person.add_to_group("interactable")
			body.get_parent().add_child(person)
			person.global_position = body.global_position
			chapter.tick()
			person.free()
		_:
			chapter.note_step(obj_id)


func _to_night(chapter: Chapter) -> void:
	chapter.examine(chapter.world.player)
	chapter.note_water()
	chapter.note_crafted(&"stone_axe")
	chapter.note_fire()
	chapter.note_warm()
	chapter.note_item(&"berries")
	chapter.note_crafted(&"flatbread")
	chapter.note_shelter()
