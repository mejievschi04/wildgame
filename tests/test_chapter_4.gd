extends TestCase
## Chapter IV, as data. Aren chooses ground and raises the first settlement.
## mq19 through mq24. The loader plays every chapter file in numeric order.


const PATH := "res://data/chapter_4.json"
const ROMAN := "IV"
const IDS: PackedStringArray = ["mq19", "mq20", "mq21", "mq22", "mq23", "mq24"]

const STEPS := {
	"mq19": ["site"],
	"mq20": ["homes"],
	"mq21": ["craft", "tools"],
	"mq22": ["store", "keep"],
	"mq23": ["fangs"],
	"mq24": ["members", "grow"],
}

const COPY := {
	"CHAPTER_IV": "Глава IV",
	"MQ19_TITLE": "Наша земля",
	"MQ19_SITE": "Разведи свой костёр и построй рядом 3 части",
	"JOURNAL_MQ19_TITLE": "Наша земля",
	"JOURNAL_MQ19": "Поселению нужно своё место. Его берут там, где есть вода, лес и еда.",
	"JOURNAL_MQ19_DONE_TITLE": "Место выбрано",
	"JOURNAL_MQ19_DONE": "Место выбрано. Рядом вода, лес и еда.",
	"MQ20_TITLE": "Первые жилища",
	"MQ20_HOMES": "Построй 2 жилища: хижину или дом",
	"JOURNAL_MQ20_TITLE": "Первые жилища",
	"JOURNAL_MQ20": "Общине нужны жилища, не один навес на всех.",
	"JOURNAL_MQ20_DONE_TITLE": "Кров для своих",
	"JOURNAL_MQ20_DONE": "Жилища стоят. Своим есть где спать.",
	"MQ21_TITLE": "Умелые руки",
	"MQ21_CRAFT": "Сделай верстак и поставь его в лагере",
	"MQ21_TOOLS": "Сделай любую вещь у верстака",
	"JOURNAL_MQ21_TITLE": "Умелые руки",
	"JOURNAL_MQ21": "Ремесленников расставляют по делу. Выделку орудий ведут уже не одни руки.",
	"JOURNAL_MQ21_DONE_TITLE": "Дело рук",
	"JOURNAL_MQ21_DONE": "Ремесленники при деле. Орудия делают не одни руки.",
	"MQ22_TITLE": "Еда на завтра",
	"MQ22_STORE": "Поставь плетёный короб или сундук",
	"MQ22_KEEP": "Поставь сушильную раму или коптильню",
	"JOURNAL_MQ22_TITLE": "Еда на завтра",
	"JOURNAL_MQ22": "Добыча портится. Нужны склад и сушка припасов.",
	"JOURNAL_MQ22_DONE_TITLE": "Запас",
	"JOURNAL_MQ22_DONE": "Склад и сушильня стоят. Еда доживёт до завтра.",
	"MQ23_TITLE": "Клыки ночи",
	"MQ23_FANGS": "Убей хищника или огради лагерь: 4 части",
	"JOURNAL_MQ23_TITLE": "Клыки ночи",
	"JOURNAL_MQ23": "Ночью к жилью выходят хищники. Их надо не пустить.",
	"JOURNAL_MQ23_DONE_TITLE": "Ночь устояла",
	"JOURNAL_MQ23_DONE": "Ночь отбита. Хищники ушли от жилищ.",
	"MQ24_TITLE": "Новое начало",
	"MQ24_MEMBERS": "Спаси или прими хотя бы одного человека",
	"MQ24_GROW": "Доведи лагерь до 12 построек",
	"JOURNAL_MQ24_TITLE": "Новое начало",
	"JOURNAL_MQ24": "К поселению подходят новые люди. Их принимают, и место для них ещё надо поднять.",
	"JOURNAL_MQ24_DONE_TITLE": "Поселение растёт",
	"JOURNAL_MQ24_DONE": "Новые люди остались. Поселение стало больше стоянки.",
}


func test_chapter_iv_matches_the_chapter_schema() -> void:
	var data := _load(PATH)
	var model := _load("res://data/chapter_1.json")
	_same_keys(data, model, "chapter IV has the same fields as chapter I")
	_same_quest_shape(data, model)


func test_chapter_iv_is_mq19_through_mq24() -> void:
	var data := _load(PATH)
	eq(int(data["chapter"]), 4, "this is chapter IV")
	eq(str(data["title_key"]), "CHAPTER_%s" % ROMAN, "the chapter key is new")
	var quests: Array = data["quests"]
	eq(quests.size(), IDS.size(), "six quests")
	for i in IDS.size():
		var quest: Dictionary = quests[i]
		var id := IDS[i]
		var n := id.substr(2)
		eq(str(quest["id"]), id, "quest %d" % i)
		eq(str(quest["title_key"]), "MQ%s_TITLE" % n, "%s title key" % id)
		eq(str(quest["journal"]), "JOURNAL_MQ%s" % n, "%s journal" % id)
		eq(str(quest["done_journal"]), "JOURNAL_MQ%s_DONE" % n, "%s closes with a line" % id)
		var want: Array = STEPS[id]
		var objs: Array = quest["objectives"]
		eq(objs.size(), want.size(), "%s steps" % id)
		for j in want.size():
			var row: Dictionary = objs[j]
			var step := str(want[j])
			eq(str(row["id"]), step, "%s step" % id)
			eq(str(row["kind"]), step, "%s kind names the step" % id)
			eq(str(row["text_key"]), "MQ%s_%s" % [n, step.to_upper()], "%s text key" % id)
	check(not _ids(data).has("mq01"), "chapter I is not copied in")
	check(not _ids(data).has("mq25"), "chapter V is not in this file")


func test_chapter_iv_strings_are_new_russian_keys() -> void:
	var ru := _ru()
	var keys := _string_keys(_load(PATH))
	var prior := _string_keys(_load("res://data/chapter_1.json"))
	eq(keys.size(), COPY.size(), "every new key has a line, and no extra line")
	for key in keys:
		check(not prior.has(key), "%s is not a chapter I key" % key)
		check(COPY.has(key), "%s is one of the new lines" % key)
		check(ru.has(key), "%s is in the Russian table" % key)
		var text := str(ru.get(key, ""))
		eq(text, str(COPY[key]), key)
		check(_russian(key, text), "%s is Russian" % key)
	eq(str(ru["CHAPTER_I"]), "Глава I", "chapter I was not rewritten")
	eq(str(ru["MQ01_TITLE"]), "Пробуждение", "the wake title was not rewritten")
	var live := Chapter.quest_ids()
	eq(live[0], "mq01", "chapter I still opens the list")
	var at := live.find("mq19")
	check(at > live.find("mq06"), "the settlement comes after the tracks")
	for i in IDS.size():
		eq(live[at + i], IDS[i], "chapter IV plays in order")
	var files := Chapter.loaded_files()
	check(files.has("res://data/chapter_4.json"), "chapter IV is one of the loaded files")
	check(files.find("res://data/chapter_1.json") < files.find("res://data/chapter_4.json"), "chapter I is read before it")


func _same_quest_shape(data: Dictionary, model: Dictionary) -> void:
	var quests: Array = data["quests"]
	var model_quests: Array = model["quests"]
	check(not quests.is_empty() and not model_quests.is_empty(), "both chapters list quests")
	_same_keys(quests[0], model_quests[0], "a quest has the same fields as chapter I")
	var objs: Array = (quests[0] as Dictionary)["objectives"]
	var model_objs: Array = (model_quests[0] as Dictionary)["objectives"]
	check(not objs.is_empty() and not model_objs.is_empty(), "a quest has a step")
	_same_keys(objs[0], model_objs[0], "a step has the same fields as chapter I")
	for row: Variant in quests:
		var quest: Dictionary = row
		for field in ["id", "title_key", "journal", "done_journal"]:
			check(quest[field] is String and str(quest[field]) != "", "%s is a filled string" % field)
		check(quest["objectives"] is Array, "objectives is a list")


func _string_keys(data: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = [str(data.get("title_key", ""))]
	for row: Variant in data.get("quests", []):
		var quest: Dictionary = row
		var journal := str(quest.get("journal", ""))
		var done := str(quest.get("done_journal", ""))
		out.append(str(quest.get("title_key", "")))
		out.append(journal)
		out.append(journal + "_TITLE")
		if done != "":
			out.append(done)
			out.append(done + "_TITLE")
		for obj: Variant in quest.get("objectives", []):
			out.append(str((obj as Dictionary).get("text_key", "")))
	out.sort()
	return out


func _ids(data: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for row: Variant in data.get("quests", []):
		out.append(str((row as Dictionary).get("id", "")))
	return out


func _same_keys(got: Dictionary, model: Dictionary, where: String) -> void:
	eq(",".join(_names(got)), ",".join(_names(model)), where)


func _names(d: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for k: Variant in d.keys():
		out.append(str(k))
	out.sort()
	return out


func _load(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Dictionary, "%s is a json object" % path)
	return parsed if parsed is Dictionary else {}


func _ru() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://locale/strings.json"))
	check(parsed is Dictionary, "strings.json is an object")
	if not parsed is Dictionary:
		return {}
	var ru: Variant = (parsed as Dictionary).get("ru", {})
	return ru if ru is Dictionary else {}


func _russian(key: String, text: String) -> bool:
	var cyr := false
	var roman := "IVX" if key.begins_with("CHAPTER_") else ""
	for i in text.length():
		var code := text.unicode_at(i)
		if code >= 0x0400 and code <= 0x04FF:
			cyr = true
		var ch := text.substr(i, 1)
		if ch >= "a" and ch <= "z":
			return false
		if ch >= "A" and ch <= "Z" and not roman.contains(ch):
			return false
		if "ăâîșțĂÂÎȘȚ".contains(ch):
			return false
	return cyr
