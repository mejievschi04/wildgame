extends TestCase
## Chapter V, as data. Aren crosses the range and meets other people.
## mq25 through mq30. The loader plays every chapter file in numeric order.


const PATH := "res://data/chapter_5.json"
const ROMAN := "V"
const IDS: PackedStringArray = ["mq25", "mq26", "mq27", "mq28", "mq29", "mq30"]

const STEPS := {
	"mq25": ["ridge"],
	"mq26": ["mammoths"],
	"mq27": ["contact"],
	"mq28": ["marsh", "wild"],
	"mq29": ["obsidian"],
	"mq30": ["routes", "trade"],
}

const COPY := {
	"CHAPTER_V": "Глава V",
	"MQ25_TITLE": "За горизонтом",
	"MQ25_RIDGE": "Перейди Каменный Хребет на восток",
	"JOURNAL_MQ25_TITLE": "За горизонтом",
	"JOURNAL_MQ25": "Долина — ещё не весь мир. За хребтом земля, которой род ещё не видел.",
	"JOURNAL_MQ25_DONE_TITLE": "Хребет пройден",
	"JOURNAL_MQ25_DONE": "Хребет пройден. За ним другая земля.",
	"MQ26_TITLE": "Земля великанов",
	"MQ26_MAMMOTHS": "Найди мамонтов и подойди ближе",
	"JOURNAL_MQ26_TITLE": "Земля великанов",
	"JOURNAL_MQ26": "За горами равнина, и по ней ходят мамонты.",
	"JOURNAL_MQ26_DONE_TITLE": "Равнина мамонтов",
	"JOURNAL_MQ26_DONE": "Равнина мамонтов найдена. Стадо здесь ещё ходит.",
	"MQ27_TITLE": "Другие люди",
	"MQ27_CONTACT": "Покажи ладонь чужому или поднеси дар",
	"JOURNAL_MQ27_TITLE": "Другие люди",
	"JOURNAL_MQ27": "За хребтом живут другие люди. С ними можно говорить: не всякий чужой поднимает копьё.",
	"JOURNAL_MQ27_DONE_TITLE": "Чужое слово",
	"JOURNAL_MQ27_DONE": "С другим народом заговорили. Этот народ не поднял копьё.",
	"MQ28_TITLE": "Тёмная вода",
	"MQ28_MARSH": "Дойди до болота и войди в него",
	"MQ28_WILD": "Дойди до тундры, тайги или джунглей",
	"JOURNAL_MQ28_TITLE": "Тёмная вода",
	"JOURNAL_MQ28": "В топях вода тёмная, тропа узкая, и не всякая кочка держит.",
	"JOURNAL_MQ28_DONE_TITLE": "Топи пройдены",
	"JOURNAL_MQ28_DONE": "Топи пройдены. Опасная земля запомнена.",
	"MQ29_TITLE": "Чёрный камень",
	"MQ29_OBSIDIAN": "Отбей камнем или топором кусок обсидиана",
	"JOURNAL_MQ29_TITLE": "Чёрный камень",
	"JOURNAL_MQ29": "В камне есть чёрное стекло. Кромка из него острее речной гальки.",
	"JOURNAL_MQ29_DONE_TITLE": "Чёрное стекло",
	"JOURNAL_MQ29_DONE": "Залежь обсидиана найдена. Чёрный камень можно брать.",
	"MQ30_TITLE": "Неведомый мир",
	"MQ30_ROUTES": "Открой больше земли на карте",
	"MQ30_TRADE": "Обменяй вещь у человека из клана",
	"JOURNAL_MQ30_TITLE": "Неведомый мир",
	"JOURNAL_MQ30": "Одной тропы мало. Нужны пути разведки и обмен с теми, кто живёт дальше.",
	"JOURNAL_MQ30_DONE_TITLE": "Пути обмена",
	"JOURNAL_MQ30_DONE": "Пути проложены. По ним ходят и меняются.",
}


func test_chapter_v_matches_the_chapter_schema() -> void:
	var data := _load(PATH)
	var model := _load("res://data/chapter_1.json")
	_same_keys(data, model, "chapter V has the same fields as chapter I")
	_same_quest_shape(data, model)


func test_chapter_v_is_mq25_through_mq30() -> void:
	var data := _load(PATH)
	eq(int(data["chapter"]), 5, "this is chapter V")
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
	check(not _ids(data).has("mq19"), "chapter IV is not in this file")
	check(not _ids(data).has("mq31"), "chapter VI is not in this file")
	var other := _string_keys(_load("res://data/chapter_4.json"))
	for key in _string_keys(data):
		check(not other.has(key), "%s is not a chapter IV key" % key)


func test_chapter_v_strings_are_new_russian_keys() -> void:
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
	eq(str(ru["MQ06_TITLE"]), "Следы в грязи", "the tracks title was not rewritten")
	var live := Chapter.quest_ids()
	eq(live[0], "mq01", "chapter I still opens the list")
	var at := live.find("mq25")
	eq(at, live.find("mq24") + 1, "chapter V follows the settlement")
	for i in IDS.size():
		eq(live[at + i], IDS[i], "chapter V plays in order")
	var files := Chapter.loaded_files()
	check(files.has("res://data/chapter_5.json"), "chapter V is one of the loaded files")
	check(files.find("res://data/chapter_4.json") < files.find("res://data/chapter_5.json"), "chapter IV is read before it")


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
