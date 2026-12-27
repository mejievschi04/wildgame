extends Node
## Headless test runner:  godot --headless --path . res://tests/test_runner.tscn
## Exit code 0 = all passed. Each suite method starting with test_ is run (may be a coroutine).

const SUITES := [
	"res://tests/test_data.gd",
	"res://tests/test_inventory.gd",
	"res://tests/test_crafting.gd",
	"res://tests/test_survival.gd",
	"res://tests/test_save.gd",
	"res://tests/test_world.gd",
	"res://tests/test_swim.gd",
	"res://tests/test_day_pressure.gd",
	"res://tests/test_building.gd",
	"res://tests/test_audio.gd",
	"res://tests/test_weather.gd",
	"res://tests/test_snow.gd",
	"res://tests/test_fire.gd",
	"res://tests/test_wildlife.gd",
	"res://tests/test_traps.gd",
	"res://tests/test_animal_ai.gd",
	"res://tests/test_wolf_combat.gd",
	"res://tests/test_wolf_activity.gd",
	"res://tests/test_lion_combat.gd",
	"res://tests/test_trees.gd",
	"res://tests/test_probe_cut.gd",
	"res://tests/test_tribes.gd",
	"res://tests/test_npc_ai.gd",
	"res://tests/test_raids.gd",
	"res://tests/test_combat.gd",
	"res://tests/test_viewmodel.gd",
	"res://tests/test_farming.gd",
	"res://tests/test_fish_strikes.gd",
	"res://tests/test_survival_loop.gd",
	"res://tests/test_underground.gd",
	"res://tests/test_first_night_needs.gd",
	"res://tests/test_first_night_kit.gd",
	"res://tests/test_first_night_camp.gd",
	"res://tests/test_first_night_wolf.gd",
	"res://tests/test_first_night.gd",
	"res://tests/test_free_camp.gd",
	"res://tests/test_placement_kits.gd",
	"res://tests/test_world_events.gd",
	"res://tests/test_story.gd",
	"res://tests/test_bands.gd",
	"res://tests/test_minerals.gd",
	"res://tests/test_ground_dig.gd",
	"res://tests/test_rock_break.gd",
	"res://tests/test_dig_and_pick.gd",
]


func _ready() -> void:
	await get_tree().process_frame  # root must finish setting up before suites add scenes
	SaveManager.save_dir = "user://test_saves"
	for s: String in SaveManager.SLOTS:
		SaveManager.delete_slot(s)
	var total := 0
	var failed := 0
	var only := OS.get_environment("TEST_ONLY")  # e.g. TEST_ONLY=wildlife or TEST_ONLY=weather,island
	var only_method := OS.get_environment("TEST_METHOD")  # e.g. TEST_METHOD=waterfalls runs matching tests only
	for path: String in SUITES:
		if only != "" and not Array(only.split(",", false)).any(func(part: String) -> bool: return path.contains(part.strip_edges())):
			continue
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			total += 1
			failed += 1
			print("  FAIL  %s (script failed to load)" % path)
			continue
		var suite: TestCase = script.new()
		suite.tree = get_tree()
		for m: Dictionary in suite.get_method_list():
			var mname: String = m.name
			if not mname.begins_with("test_") or (only_method != "" and not mname.contains(only_method)):
				continue
			total += 1
			suite.failures.clear()
			var began := Time.get_ticks_msec()
			await suite.call(mname)
			var took := (Time.get_ticks_msec() - began) / 1000.0
			if suite.failures.is_empty():
				print("  PASS  %s::%s  (%.1f s)" % [path.get_file(), mname, took])
			else:
				failed += 1
				print("  FAIL  %s::%s  (%.1f s)" % [path.get_file(), mname, took])
				for f in suite.failures:
					print("        - ", f)
	print("\n%d tests, %d failed" % [total, failed])
	get_tree().quit(1 if failed > 0 else 0)
