extends TestCase
## Chapter VI, the valley war. MQ31 through MQ36 live in data/chapter_6.json.
## Chapter still loads chapter I only. These string keys are new, and the lines are Russian.
## The journal screen reads a key and that key plus "_TITLE", so those titles are named here too.


const DATA := "res://data/chapter_6.json"
const CHAPTER_ONE := "res://data/chapter_1.json"
const STRINGS := "res://locale/strings.json"
const IDS: PackedStringArray = ["mq31", "mq32", "mq33", "mq34", "mq35", "mq36"]
const CHAPTER_ONE_KINDS: PackedStringArray = [
	"wounds", "water", "gather", "tool", "fire", "warm", "food", "prepare", "shelter", "night", "tracks",
]

const STEPS := {
	"mq31": ["marks", "who"],
	"mq32": ["party", "fate"],
	"mq33": ["speak", "terms"],
	"mq34": ["warn", "ready"],
	"mq35": ["choice"],
	"mq36": ["end", "cost"],
}

const RU := {
	"CHAPTER_VI": "Глава VI",
	"MQ31_TITLE": "Невидимые границы",
	"JOURNAL_MQ31_TITLE": "Невидимые границы",
	"JOURNAL_MQ31": "На земле рода чужие следы. Кто-то берёт добычу и уходит за межу, которой не видно.",
	"JOURNAL_MQ31_DONE_TITLE": "Чужие на меже",
	"JOURNAL_MQ31_DONE": "Чужие ходят по долине. Это люди, и они голодны.",
	"MQ31_MARKS": "Найди чужих: их стоянку или руины Аруна",
	"MQ31_WHO": "Узнай клан: поговори или прими бой",
	"MQ32_TITLE": "Пропавшие охотники",
	"JOURNAL_MQ32_TITLE": "Пропавшие охотники",
	"JOURNAL_MQ32": "Охотничий выход не вернулся. Костры их стоянки остыли.",
	"JOURNAL_MQ32_DONE_TITLE": "Судьба выхода",
	"JOURNAL_MQ32_DONE": "Выход нашли. Их увели люди Карна: племени нечем кормить своих.",
	"MQ32_PARTY": "Ищи пропавших у руин Аруна",
	"MQ32_FATE": "Осмотри середину руин Аруна",
	"MQ33_TITLE": "Язык мира",
	"JOURNAL_MQ33_TITLE": "Язык мира",
	"JOURNAL_MQ33": "Карн не зол ради злобы. Он спасает своих. С ним ещё можно говорить.",
	"JOURNAL_MQ33_DONE_TITLE": "Слова Карну",
	"JOURNAL_MQ33_DONE": "Слова сказаны. Мир возможен, но голод никуда не делся.",
	"MQ33_SPEAK": "Дойди до стоянки любого клана",
	"MQ33_TERMS": "Покажи ладонь или поднеси дар клану",
	"MQ34_TITLE": "Огни на горизонте",
	"JOURNAL_MQ34_TITLE": "Огни на горизонте",
	"JOURNAL_MQ34": "На краю долины чужие костры. Договор может не удержаться.",
	"JOURNAL_MQ34_DONE_TITLE": "Долина предупреждена",
	"JOURNAL_MQ34_DONE": "Люди предупреждены. Подходы готовы, если слов не хватит.",
	"MQ34_WARN": "Вернись к своим и предупреди их",
	"MQ34_READY": "Поставь 6 частей: ограду, колья, ловушки",
	"MQ35_TITLE": "Цена выживания",
	"JOURNAL_MQ35_TITLE": "Цена выживания",
	"JOURNAL_MQ35": "Три дороги: говорить дальше, увести своих или ударить первыми. Каждая что-то отнимет.",
	"JOURNAL_MQ35_DONE_TITLE": "Цена названа",
	"JOURNAL_MQ35_DONE": "Выбор сделан. Долина запомнит, чем его оплатили.",
	"MQ35_CHOICE": "Задобри клан, уйди к перевалу или дай бой",
	"MQ36_TITLE": "Хозяева долины",
	"JOURNAL_MQ36_TITLE": "Хозяева долины",
	"JOURNAL_MQ36": "Конфликт надо кончить. Кто останется в долине, тот и будет кормиться с неё.",
	"JOURNAL_MQ36_DONE_TITLE": "Долина решена",
	"JOURNAL_MQ36_DONE": "Долина решена. Последствия остались на людях.",
	"MQ36_END": "Отбей набег или помирись со всеми кланами",
	"MQ36_COST": "Вернись к своим, когда бой утихнет",
}


func test_the_valley_war_is_mq31_through_mq36() -> void:
	var data := _dict(DATA)
	eq(int(data.get("chapter", -1)), 6, "this is chapter VI")
	eq(str(data.get("title_key", "")), "CHAPTER_VI", "the chapter key is new")
	var quests: Array = data.get("quests", [])
	eq(quests.size(), 6, "the war is six quests")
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
	eq(RU[str(choice.get("text_key", ""))], "Задобри клан, уйди к перевалу или дай бой", "three ways through the war")
	check(RU["JOURNAL_MQ33"].contains("Карн"), "Karn is the rival, and he is hungry, not a villain")
	var live := Chapter.quest_ids()
	var at := live.find("mq31")
	check(at >= 0, "the war is on the played list")
	if at >= 0:
		for i in IDS.size():
			eq(str(live[at + i]), IDS[i], "the war plays in order")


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
	var winter := _dict("res://data/chapter_7.json")
	for key in _string_keys(winter):
		check(not RU.has(key), "chapter VII key %s is not reused here" % key)


func _dict(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Dictionary, "%s is a json object" % path)
	return parsed if parsed is Dictionary else {}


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
