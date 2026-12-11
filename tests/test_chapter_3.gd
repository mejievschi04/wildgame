extends TestCase
## Chapter III, MQ13 through MQ18. The same table as chapter I.
## A clan already in the world, the deer herd, the spear, the healer, and the tonic.
## Then the stranger from another clan, food for every mouth, and a lived-in camp.


const PATH := "res://data/chapter_3.json"
const QUEST_KEYS: PackedStringArray = ["done_journal", "id", "journal", "objectives", "title_key"]
const STEP_KEYS: PackedStringArray = ["id", "kind", "text_key"]
const IDS: PackedStringArray = ["mq13", "mq14", "mq15", "mq16", "mq17", "mq18"]


func test_chapter_iii_is_mq13_through_mq18() -> void:
	var data := _table()
	eq(int(data.get("chapter", 0)), 3, "this is chapter III")
	eq(str(data.get("title_key", "")), "CHAPTER_III", "the chapter has a title")
	var ids := _ids(data)
	eq(ids, IDS, "six quests, in order")
	check(not ids.has("mq12"), "chapter II stays in its own table")
	check(not ids.has("mq19"), "chapter IV starts on its own ground")
	check(not ids.has("sq01"), "side quests are not in the table")
	var prior := _ids(_json("res://data/chapter_2.json"))
	eq(prior[prior.size() - 1], "mq12", "chapter II ends where this one starts")
	var next := _ids(_json("res://data/chapter_4.json"))
	eq(next[0], "mq19", "chapter IV takes the next id")


func test_the_table_matches_chapter_i() -> void:
	var sample: Dictionary = _json("res://data/chapter_1.json").get("quests", [])[0]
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
	for system in ["tracks", "craft", "npc", "camp"]:
		check(systems.has(system), "chapter III uses %s" % system)
	var herd: Array = ItemDB.get_animal(&"deer").get("group", [])
	check(herd.size() == 2 and int(herd[0]) >= 2, "the common hunt is a herd the deer already form")
	check(ItemDB.get_recipe(&"spear").group == &"weapons", "the hunt uses the spear recipe")
	check(ItemDB.get_item(&"herbal_tonic").cures.has("illness"), "the tonic is for the sick")
	check(ItemDB.get_recipe(&"herbal_tonic").station == &"campfire", "the tonic is boiled at a fire")
	check(ItemDB.get_item(&"bandage").cures.has("bleeding"), "the bandage is what keeps the stranger")
	var ration := ItemDB.get_recipe(&"hunter_ration")
	eq(ration.result_count, 2, "the ration is made for more than one mouth")
	check(ration.group == &"food", "the ration is food")
	check(Camps.REGIONAL_BASES.has("kharum"), "the safe ground is a lived-in camp")
	check(not Camps.RUINS.has("kharum"), "that camp is not a ruin")


func test_the_copy_is_russian_and_cites_the_hook() -> void:
	var data := _table()
	_line(str(data.get("title_key", "")), "Глава III")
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
	check(Loc.t("JOURNAL_MQ13").contains(Loc.t("NPC_KHARUM")), "the voice is the stone clan")
	check(Loc.t("JOURNAL_MQ15").contains(Loc.t("NPC_HEALER")), "the sick are brought to the healer")
	check(Loc.t("JOURNAL_MQ16").contains(Loc.t("NPC_VARKAI")), "the stranger is the other clan")
	check(Loc.t("JOURNAL_MQ18").contains(Loc.t("REGION_KHARUM")), "they go to the stone spine")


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
		"npc":
			return target
		"camp":
			return "REGION_%s" % target.to_upper()
	return ""


func _live(system: String, target: String) -> void:
	match system:
		"tracks":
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
		"npc":
			check(Loc.has_key(target), "no such person %s" % target)
			check(_person(target), "%s is already in the world" % target)
		"camp":
			check(Camps.REGIONAL_BASES.has(target), "%s is a lived-in camp" % target)
			check(not Camps.RUINS.has(target), "%s is not an abandoned camp" % target)
			check(Loc.has_key("REGION_%s" % target.to_upper()), "%s has a place name" % target)
		_:
			check(false, "unknown system %s" % system)


func _person(key: String) -> bool:
	var faction := key.trim_prefix("NPC_").to_lower()
	var factions: Dictionary = _json("res://data/factions.json")
	if factions.has(faction):
		return key == "NPC_%s" % faction.to_upper()
	return FileAccess.get_file_as_string("res://world/campaign.gd").contains("\"%s\"" % key)
