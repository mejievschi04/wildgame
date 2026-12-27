extends TestCase


func test_save_load_roundtrip() -> void:
	var data := {"world": {"day": 3, "time_hours": 7.5}, "player": {"pos": [1, 2, 3]}}
	check(SaveManager.save_game("slot3", data), "saved")
	var loaded := SaveManager.load_game("slot3")
	eq(int(loaded.world.day), 3, "day restored")
	eq(int(loaded.version), SaveManager.SAVE_VERSION, "version stamped")
	check(SaveManager.has_any_save(), "has a save")
	SaveManager.delete_slot("slot3")
	check(not SaveManager.has_save("slot3"), "slot deleted")


## A save made when the towns stood on level ground: what lies in a town goes up with the hill, the rest stays.
func test_old_saves_rise_with_the_town_hills() -> void:
	ForestWorld._load_bake()
	var relief := ForestWorld.Relief
	var c := relief.center_of("kharum") + Vector2(23, -67)
	var lift: float = relief.lift_at(c.x, c.y)
	check(lift > 5.0, "the high houses stand high (%.1f m)" % lift)
	eq(relief.lift_at(0.0, 0.0), 0.0, "the wilds keep their ground")
	var d := {"player": {"pos": [c.x, 60.0, c.y], "respawn": [0.0, 5.0, 0.0]},
		"world": {"structures": [{"id": "s_1", "pos": [c.x, 60.0, c.y]}]}}
	relief.raise_save(d)
	check(absf(d.player.pos[1] - 60.0 - lift) < 0.01, "the player is raised")
	eq(d.player.respawn[1], 5.0, "a bed in the wilds is not")
	check(absf(d.world.structures[0].pos[1] - 60.0 - lift) < 0.01, "a hut is raised")


func test_future_version_rejected() -> void:
	var f := FileAccess.open(SaveManager.slot_path("slot3"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 999}))
	f.close()
	check(SaveManager.load_game("slot3").is_empty(), "newer save version refused")
	SaveManager.delete_slot("slot3")


func test_missing_json_loads_backup() -> void:
	_save_days([3, 4])
	DirAccess.remove_absolute(SaveManager.slot_path("slot3"))
	check(SaveManager.has_save("slot3"), "backup counts as a save")
	eq(_loaded_day(), 3, "backup loaded")
	eq(SaveManager.latest_slot(), "slot3", "backup is listed")
	SaveManager.delete_slot("slot3")


func test_corrupt_json_loads_backup() -> void:
	_save_days([3, 4])
	_write(SaveManager.slot_path("slot3"), "{\"world\": {\"da")
	check(SaveManager.has_save("slot3"), "backup counts as a save")
	eq(_loaded_day(), 3, "backup loaded")
	_save_days([5])
	eq(_loaded_day(), 5, "saved over the corrupt file")
	DirAccess.remove_absolute(SaveManager.slot_path("slot3"))
	eq(_loaded_day(), 3, "corrupt file did not replace the good backup")
	SaveManager.delete_slot("slot3")


func test_future_version_does_not_fall_back() -> void:
	_save_days([3, 4])
	_write(SaveManager.slot_path("slot3"), JSON.stringify({"version": 999}))
	check(SaveManager.load_game("slot3").is_empty(), "newer save refused despite the backup")
	SaveManager.delete_slot("slot3")


func test_second_save_has_new_content() -> void:
	_save_days([3, 4])
	eq(_loaded_day(), 4, "newest content loaded")
	check(not FileAccess.file_exists(SaveManager.slot_path("slot3") + ".tmp"), "no temp file left")
	SaveManager.delete_slot("slot3")


func test_delete_slot_removes_every_file() -> void:
	_save_days([3, 4])
	var path := SaveManager.slot_path("slot3")
	_write(path + ".tmp", "{}")
	SaveManager.delete_slot("slot3")
	for suffix: String in ["", ".bak", ".tmp"]:
		check(not FileAccess.file_exists(path + suffix), "slot3.json%s deleted" % suffix)
	check(not SaveManager.has_save("slot3"), "slot does not come back")


## A folder in the way of the .tmp or .bak file makes that step fail.
func test_failed_save_keeps_old_one() -> void:
	for suffix: String in [".tmp", ".bak"]:
		_save_days([3])
		var blocker := SaveManager.slot_path("slot3") + suffix
		DirAccess.make_dir_absolute(blocker)
		_write(blocker + "/keep", "x")
		check(not SaveManager.save_game("slot3", {"world": {"day": 4}}), "save fails with %s blocked" % suffix)
		eq(_loaded_day(), 3, "old save intact with %s blocked" % suffix)
		DirAccess.remove_absolute(blocker + "/keep")
		DirAccess.remove_absolute(blocker)
		SaveManager.delete_slot("slot3")


func _save_days(days: Array[int]) -> void:
	for day in days:
		check(SaveManager.save_game("slot3", {"world": {"day": day}}), "day %d saved" % day)


func _loaded_day() -> int:
	return int(SaveManager.load_game("slot3").get("world", {}).get("day", -1))


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
