extends TestCase
## Chapter VII, the great winter. MQ37 through MQ42 live in data/chapter_7.json.
## Chapter still loads chapter I only. These string keys are new, and the lines are Russian.
## The journal screen reads a key and that key plus "_TITLE", so those titles are named here too.


const DATA := "res://data/chapter_7.json"
const CHAPTER_ONE := "res://data/chapter_1.json"
const STRINGS := "res://locale/strings.json"
const IDS: PackedStringArray = ["mq37", "mq38", "mq39", "mq40", "mq41", "mq42"]
const CHAPTER_ONE_KINDS: PackedStringArray = [
	"wounds", "water", "gather", "tool", "fire", "warm", "food", "prepare", "shelter", "night", "tracks",
]

const STEPS := {
	"mq37": ["roofs", "wind"],
	"mq38": ["cache", "bring"],
	"mq39": ["herd", "follow"],
	"mq40": ["wood", "keep"],
	"mq41": ["choice"],
	"mq42": ["storm"],
}

const RU := {
	"CHAPTER_VII": "Глава VII",
	"MQ37_TITLE": "Первый снег",
	"JOURNAL_MQ37_TITLE": "Первый снег",
	"JOURNAL_MQ37": "Выпал первый снег. В домах ещё щели, тонкие стены и холодный пол.",
	"JOURNAL_MQ37_DONE_TITLE": "Дома закрыты",
	"JOURNAL_MQ37_DONE": "Жильё закрыто от ветра. Внутри можно держать тепло.",
	"MQ37_ROOFS": "Поставь 2 крыши или 2 жилища",
	"MQ37_WIND": "Поставь 4 стены или дом",
	"MQ38_TITLE": "Мёрзлая земля",
	"JOURNAL_MQ38_TITLE": "Мёрзлая земля",
	"JOURNAL_MQ38": "Земля схватилась. Зверь ушёл, река встала. Еду надо искать иначе.",
	"JOURNAL_MQ38_DONE_TITLE": "Еда зимы",
	"JOURNAL_MQ38_DONE": "Нашли то, что зима не забрала: запасы, коренья, рыбу подо льдом.",
	"MQ38_CACHE": "Добудь еду без охоты: рыбу, ягоды, коренья",
	"MQ38_BRING": "Сложи в короб 5 порций такой еды",
	"MQ39_TITLE": "Последнее стадо",
	"JOURNAL_MQ39_TITLE": "Последнее стадо",
	"JOURNAL_MQ39": "Последнее стадо уходит из долины. Кто не пойдёт следом, останется без мяса.",
	"JOURNAL_MQ39_DONE_TITLE": "Путь стада",
	"JOURNAL_MQ39_DONE": "Стадо выслежено. Путь ухода известен.",
	"MQ39_HERD": "Найди стадо и подойди ближе",
	"MQ39_FOLLOW": "Пройди за стадом 150 шагов",
	"MQ40_TITLE": "Гаснущие костры",
	"JOURNAL_MQ40_TITLE": "Гаснущие костры",
	"JOURNAL_MQ40": "Костры едят дерево быстрее, чем его рубят. Без топлива община остынет.",
	"JOURNAL_MQ40_DONE_TITLE": "Дрова на ночь",
	"JOURNAL_MQ40_DONE": "Дров хватит на долгие ночи. Огонь общины не гаснет сам.",
	"MQ40_WOOD": "Запаси топливо: 10 поленьев или уголь",
	"MQ40_KEEP": "Наполни свой костёр топливом до половины",
	"MQ41_TITLE": "Невозможный выбор",
	"JOURNAL_MQ41_TITLE": "Невозможный выбор",
	"JOURNAL_MQ41": "Зима сильнее войны. Можно держать долину или увести людей, пока путь ещё открыт.",
	"JOURNAL_MQ41_DONE_TITLE": "Долина или дорога",
	"JOURNAL_MQ41_DONE": "Решение сказано. Либо долина, либо дорога из неё.",
	"MQ41_CHOICE": "Встреть утро дома или зажги костёр у перевала",
	"MQ42_TITLE": "Самая долгая ночь",
	"JOURNAL_MQ42_TITLE": "Самая долгая ночь",
	"JOURNAL_MQ42": "Буря закрыла долину. Это самая долгая ночь: холод, ветер и голод вместе.",
	"JOURNAL_MQ42_DONE_TITLE": "Утро после бури",
	"JOURNAL_MQ42_DONE": "Буря прошла. Кто готовился, потерял мало. Кто нет — почти всех.",
	"MQ42_STORM": "Переживи бурю у огня или под крышей",
}


func test_the_great_winter_is_mq37_through_mq42() -> void:
	var data := _dict(DATA)
	eq(int(data.get("chapter", -1)), 7, "this is chapter VII")
	eq(str(data.get("title_key", "")), "CHAPTER_VII", "the chapter key is new")
	var quests: Array = data.get("quests", [])
	eq(quests.size(), 6, "the winter is six quests")
	for i in IDS.size():
		var quest: Dictionary = quests[i]
		eq(str(quest.get("id", "")), IDS[i], "quest order")
		var n := IDS[i].substr(2)
		eq(str(quest.get("title_key", "")), "MQ%s_TITLE" % n, "title key")
		eq(str(quest.get("journal", "")), "JOURNAL_MQ%s" % n, "open journal")
		eq(str(quest.get("done_journal", "")), "JOURNAL_MQ%s_DONE" % n, "done journal")
		var steps: Array = STEPS[IDS[i]]
		var objectives: Array = quest.get("objectives", [])
		eq(objectives.size(), steps.size(), "%s step count" % IDS[i])
		for j in steps.size():
			var row: Dictionary = objectives[j]
			eq(str(row.get("id", "")), str(steps[j]), "%s step" % IDS[i])
			eq(str(row.get("kind", "")), str(steps[j]), "kind matches the step, as in chapter I")
			eq(str(row.get("text_key", "")), "MQ%s_%s" % [n, str(steps[j]).to_upper()], "objective key")
	var choice: Dictionary = (quests[4] as Dictionary).get("objectives", [])[0]
	eq(RU[str(choice.get("text_key", ""))], "Встреть утро дома или зажги костёр у перевала", "stay or leave the valley")
	check(RU["JOURNAL_MQ42_DONE"].contains("готовился"), "a prepared village loses less")
	var live := Chapter.quest_ids()
	var at := live.find("mq37")
	check(at >= 0, "the winter is on the played list")
	if at >= 0:
		for i in IDS.size():
			eq(str(live[at + i]), IDS[i], "the winter plays in order")


func test_the_file_uses_the_chapter_one_schema() -> void:
	var data := _dict(DATA)
	var prior := _dict(CHAPTER_ONE)
	eq(_keyset(data), _keyset(prior), "top-level keys match chapter I")
	var quests: Array = data.get("quests", [])
	var prior_quests: Array = prior.get("quests", [])
	eq(_keyset(quests[0]), _keyset(prior_quests[0]), "quest keys match chapter I")
	var objectives: Array = (quests[0] as Dictionary).get("objectives", [])
	var prior_objectives: Array = (prior_quests[0] as Dictionary).get("objectives", [])
	eq(_keyset(objectives[0]), _keyset(prior_objectives[0]), "objective keys match chapter I")
	for row: Variant in quests:
		var quest: Dictionary = row
		check(str(quest.get("done_journal", "")) != "", "the outcome is in the data")
		for obj: Variant in quest.get("objectives", []):
			var step: Dictionary = obj
			var kind := str(step.get("kind", ""))
			check(not CHAPTER_ONE_KINDS.has(kind), "kind %s belongs to chapter I" % kind)
	check(not _ids(data).has("mq31"), "the war is not in the winter")
	check(not _ids(data).has("sq11"), "side quests are not in the data")


func test_string_keys_are_new_and_russian() -> void:
	var data := _dict(DATA)
	var keys := _string_keys(data)
	var named := _sorted_keys(RU)
	eq(keys, named, "every key has one Russian line, and there are no extras")
	var ru_table := _ru_table()
	var prior_text := FileAccess.get_file_as_string(CHAPTER_ONE)
	for key in keys:
		var line := str(RU[key])
		check(_russian(key, line), "%s is Russian" % key)
		check(ru_table.has(key), "%s is in the Russian table" % key)
		eq(str(ru_table.get(key, "")), line, key)
		check(not prior_text.contains("\"%s\"" % key), "%s is not a chapter I key" % key)
	eq(str(ru_table.get("CHAPTER_I", "")), "Глава I", "chapter I was not rewritten")
	eq(str(ru_table.get("MQ06_TITLE", "")), "Следы в грязи", "the tracks title was not rewritten")
	var war := _dict("res://data/chapter_6.json")
	for key in _string_keys(war):
		check(not RU.has(key), "chapter VI key %s is not reused here" % key)


func _dict(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Dictionary, "%s is a json object" % path)
	return parsed if parsed is Dictionary else {}


func _ids(data: Dictionary) -> PackedStringArray:
	var ids: PackedStringArray = []
	for row: Variant in data.get("quests", []):
		ids.append(str((row as Dictionary).get("id", "")))
	return ids


func _keyset(d: Dictionary) -> PackedStringArray:
	var keys: PackedStringArray = []
	for k: Variant in d.keys():
		keys.append(str(k))
	keys.sort()
	return keys


func _sorted_keys(d: Dictionary) -> PackedStringArray:
	return _keyset(d)


func _string_keys(data: Dictionary) -> PackedStringArray:
	var keys: PackedStringArray = [str(data.get("title_key", ""))]
	for row: Variant in data.get("quests", []):
		var quest: Dictionary = row
		keys.append(str(quest.get("title_key", "")))
		var journal := str(quest.get("journal", ""))
		var done := str(quest.get("done_journal", ""))
		keys.append(journal)
		keys.append(journal + "_TITLE")
		keys.append(done)
		keys.append(done + "_TITLE")
		for obj: Variant in quest.get("objectives", []):
			keys.append(str((obj as Dictionary).get("text_key", "")))
	keys.sort()
	return keys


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


func _ru_table() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(STRINGS))
	if not parsed is Dictionary:
		return {}
	var table: Variant = (parsed as Dictionary).get("ru", {})
	return table if table is Dictionary else {}
