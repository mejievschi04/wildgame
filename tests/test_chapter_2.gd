extends TestCase
## Chapter II, MQ07 through MQ12. The table matches chapter I.
## Each step names a thing the game already has: a print, the ruins of Aruun,
## a cave, a recipe, or a person. Chapter I's list is left where it was.


const PATH := "res://data/chapter_2.json"
const QUEST_KEYS: PackedStringArray = ["done_journal", "id", "journal", "objectives", "title_key"]
const STEP_KEYS: PackedStringArray = ["id", "kind", "text_key"]
const IDS: PackedStringArray = ["mq07", "mq08", "mq09", "mq10", "mq11", "mq12"]


func test_chapter_ii_is_mq07_through_mq12() -> void:
	var data := _table()
	eq(int(data.get("chapter", 0)), 2, "this is chapter II")
	eq(str(data.get("title_key", "")), "CHAPTER_II", "the chapter has a title")
	var ids := _ids(data)
	eq(ids, IDS, "six quests, in order, and no further")
	check(not ids.has("mq06"), "chapter I stays in its own table")
	check(not ids.has("mq13"), "chapter III stays in its own table")
	check(not ids.has("sq01"), "side quests are not in the table")
	var loaded := Chapter.loaded_files()
	check(loaded.has("res://data/chapter_2.json"), "the chapter list reads this file")
	var played := Chapter.quest_ids()
	check(played.find("mq07") == played.find("mq06") + 1, "MQ07 follows the tracks")


func test_the_table_matches_chapter_i() -> void:
	var prior: Dictionary = _json("res://data/chapter_1.json")
	var sample: Dictionary = prior.get("quests", [])[0]
	_same_keys(sample, QUEST_KEYS, "chapter I quest shape")
	for quest: Variant in _table().get("quests", []):
		var row: Dictionary = quest
		_same_keys(row, QUEST_KEYS, "%s keeps the chapter I fields" % row.get("id", ""))
		var steps: Array = row.get("objectives", [])
		check(not steps.is_empty(), "%s has a step" % row.get("id", ""))
		for step: Variant in steps:
			_same_keys(step, STEP_KEYS, "%s.%s keeps the step fields" % [row.get("id", ""), (step as Dictionary).get("id", "")])


func test_every_step_names_a_live_thing() -> void:
	var systems: Dictionary = {}
	for quest: Variant in _table().get("quests", []):
		for step: Variant in (quest as Dictionary).get("objectives", []):
			var kind := str((step as Dictionary).get("kind", ""))
			var bits := kind.split(":")
			eq(bits.size(), 2, "%s is system:target" % kind)
			systems[bits[0]] = true
			_live(bits[0], bits[1])
	for system in ["tracks", "craft", "cave", "npc"]:
		check(systems.has(system), "chapter II uses %s" % system)
	check(ItemDB.get_item(&"poultice").cures.has("bleeding"), "the poultice is the bleeding dressing")
	check(_cave("three_fires").families.has("human"), "the ochre is in the cave people used")
	var herd: Array = ItemDB.get_animal(&"deer").get("group", [])
	check(herd.size() == 2 and int(herd[0]) >= 2, "the deer already moves in a herd")
	var meat: RecipeData = ItemDB.get_recipe(&"meat_dried")
	check(meat.ingredients.has(&"meat_raw"), "drying starts from raw meat")
	check((ItemDB.get_animal(&"deer").get("loot", {}) as Dictionary).has("meat_raw"), "the deer drops that meat")


func test_the_copy_is_russian_and_cites_the_hook() -> void:
	var data := _table()
	_line(str(data.get("title_key", "")), "Глава II")
	for quest: Variant in data.get("quests", []):
		var row: Dictionary = quest
		_line(str(row.get("title_key", "")), "")
		_line(str(row.get("journal", "")), "")
		_line(str(row.get("journal", "")) + "_TITLE", "")
		_line(str(row.get("done_journal", "")), "")
		_line(str(row.get("done_journal", "")) + "_TITLE", "")
		for step: Variant in row.get("objectives", []):
			var obj: Dictionary = step
			var text := _line(str(obj.get("text_key", "")), "")
			var shown := _shown(str(obj.get("kind", "")))
			check(text.to_lower().contains(Loc.t(shown).to_lower()), "%s names %s" % [obj.get("text_key", ""), shown])
	check(Loc.t("JOURNAL_MQ07").contains(Loc.t("REGION_ARUUN")), "the ash is the ruins")
	check(Loc.t("JOURNAL_MQ10").contains(Loc.t("REGION_KHARUM")), "the refuge is under the stone spine")
	check(Loc.t("JOURNAL_MQ11").contains(Loc.t("NPC_WOUNDED")), "the one left behind is the wounded man")


func _table() -> Dictionary:
	return _json(PATH)


func _json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Dictionary, "%s is an object" % path)
	return parsed if parsed is Dictionary else {}


func _ids(data: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for row: Variant in data.get("quests", []):
		out.append(str((row as Dictionary).get("id", "")))
	return out


func _same_keys(row: Dictionary, want: PackedStringArray, msg: String) -> void:
	var got: PackedStringArray = []
	for key: Variant in row.keys():
		got.append(str(key))
	got.sort()
	var expect := want.duplicate()
	expect.sort()
	eq(got, expect, msg)


func _line(key: String, exact: String) -> String:
	check(key != "", "a string key is set")
	check(Loc.has_key(key), "missing ru key %s" % key)
	var text := Loc.t(key)
	check(text != key and text != "", "%s is translated" % key)
	if exact != "":
		eq(text, exact, key)
	return text


func _shown(kind: String) -> String:
	var bits := kind.split(":")
	var target := bits[1]
	match bits[0]:
		"tracks":
			return "ANIMAL_%s" % target.to_upper()
		"craft":
			return ItemDB.get_item(ItemDB.get_recipe(StringName(target)).result).name_key
		"cave":
			return str(_cave(target).name_key)
		"npc":
			return target
		"camp":
			return "REGION_%s" % target.to_upper()
	return ""


func _live(system: String, target: String) -> void:
	match system:
		"tracks":
			if target == "kin":
				eq(target, String(Chapter.KIN), "kin is the print chapter I already lays")
				check(Loc.has_key("ANIMAL_KIN"), "the print has a name")
			else:
				var animal := ItemDB.get_animal(StringName(target))
				check(not animal.is_empty(), "no such animal %s" % target)
				check(str(animal.get("track", "")) in ["hoof", "pad", "paw", "foot"], "%s leaves a print" % target)
		"craft":
			var recipe := ItemDB.get_recipe(StringName(target))
			check(recipe != null, "no such recipe %s" % target)
			check(ItemDB.get_item(recipe.result) != null, "%s makes an item" % target)
			check(recipe.group in RecipeData.GROUPS, "%s sits in a crafting tab" % target)
			for ing: StringName in recipe.ingredients.keys():
				check(ItemDB.get_item(ing) != null, "%s needs a real %s" % [target, ing])
			if recipe.required_tag != &"":
				check(Loc.has_key("TAG_%s" % String(recipe.required_tag).to_upper()), "%s names its tool" % target)
			if recipe.station != &"":
				check(Loc.has_key("REQ_STATION_%s" % String(recipe.station).to_upper()), "%s names its fire" % target)
		"cave":
			var def := _cave(target)
			check(def != null, "no such cave %s" % target)
			check(Loc.has_key(def.name_key), "%s has a name" % target)
			check(Loc.has_key(def.journal_key), "%s already writes a journal" % target)
		"npc":
			check(Loc.has_key(target), "no such person %s" % target)
			check(_person(target), "%s is already in the world" % target)
		"camp":
			check(Camps.RUINS.has(target), "%s is an abandoned camp" % target)
			check(not Camps.REGIONAL_BASES.has(target), "%s is not a lived-in camp" % target)
		_:
			check(false, "unknown system %s" % system)


func _cave(id: String) -> CaveDefinition:
	var dir := DirAccess.open("res://world/cave/defs")
	if dir == null:
		return null
	for file_name: String in dir.get_files():
		var f := file_name.trim_suffix(".remap")
		if not f.ends_with(".tres"):
			continue
		var def := load("res://world/cave/defs".path_join(f)) as CaveDefinition
		if def != null and String(def.id) == id:
			return def
	return null


func _person(key: String) -> bool:
	var faction := key.trim_prefix("NPC_").to_lower()
	var factions: Dictionary = _json("res://data/factions.json")
	if factions.has(faction):
		return key == "NPC_%s" % faction.to_upper()
	return FileAccess.get_file_as_string("res://world/campaign.gd").contains("\"%s\"" % key)
