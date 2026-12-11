class_name Endings
extends Node
## The four cards of chapter VIII. The valley's seal-or-leave card stays on Campaign.
## Chapter I stays on Chapter. This node only reads the valley and raises one card.
##
## A card is offered by settle(), once begin() has opened the inheritance and every
## objective in data/chapter_8.json has been marked. Aren has to be alive. Death is
## the death screen. The card locks the moment it is raised. Dismiss puts it away
## and leaves the day, the camp, the people and the factions where they are.
## A reload shows the card again only while it was still up, and does not write
## the journal a second time.
##
## Which card, read at that moment, first match:
##   survivor   — people is 0. That count is the living camp, and it does not
##                include Aren. A leave flag with nobody left is this card.
##   migration  — note_leave() was taken, and at least one person is still alive.
##   beginning  — at least one person, at least one player dwelling (hut, house,
##                longhouse), the day has reached DayPressure.LAST_DAY, and at
##                least one faction stands at Factions.FRIENDLY or above.
##   master     — at least one person, at least one player dwelling, no faction
##                is friendly, and every faction is below Factions.WARY.
## Anything else waits. settle() can be called again until a card locks.


const DATA_PATH := "res://data/chapter_8.json"
const BEGINNING := "beginning"
const MASTER := "master"
const MIGRATION := "migration"
const SURVIVOR := "survivor"
const WINTER_DAY := DayPressure.LAST_DAY
const DWELLINGS: Array[StringName] = [&"hut", &"house", &"longhouse"]
const _TEXT := {
	BEGINNING: "END_BEGINNING",
	MASTER: "END_MASTER",
	MIGRATION: "END_MIGRATION",
	SURVIVOR: "END_SURVIVOR",
}
const _JOURNAL := {
	BEGINNING: "JOURNAL_END_BEGINNING",
	MASTER: "JOURNAL_END_MASTER",
	MIGRATION: "JOURNAL_END_MIGRATION",
	SURVIVOR: "JOURNAL_END_SURVIVOR",
}

static var _data: Dictionary = {}

var world: Node
var dormant := true
var flags: Dictionary = {}
## Living members of Aren's camp. Rival camps are not in this count.
var people := 0
## The community has chosen to leave the valley.
var leave := false
## Locked card id. Empty until settle() raises one.
var id := ""
var up := false
var _mouse := -1


static func quest_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for row: Variant in data().get("quests", []):
		out.append(str((row as Dictionary).get("id", "")))
	return out


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


static func pick(facts: Dictionary) -> String:
	if not bool(facts.get("alive", false)):
		return ""
	var camp := int(facts.get("people", 0))
	var gone := bool(facts.get("leave", false))
	var allies := int(facts.get("allies", 0))
	var homes := int(facts.get("dwellings", 0))
	var day := int(facts.get("day", 1))
	var tribes := int(facts.get("factions", 0))
	var tense := int(facts.get("tense", 0))
	if camp <= 0:
		return SURVIVOR
	if gone:
		return MIGRATION
	if allies >= 1 and homes >= 1 and day >= WINTER_DAY:
		return BEGINNING
	if allies == 0 and homes >= 1 and tribes >= 1 and tense >= tribes:
		return MASTER
	return ""


func bind(w: Node) -> void:
	world = w


func begin() -> void:
	if not dormant:
		return
	dormant = false


func mark(quest: String, obj: String) -> void:
	if dormant:
		return
	flags["%s.%s" % [quest, obj]] = true


func note_people(n: int) -> void:
	if id != "":
		return
	people = maxi(n, 0)


func note_leave() -> void:
	if id != "":
		return
	leave = true


func note_stay() -> void:
	if id != "":
		return
	leave = false


func ready() -> bool:
	if dormant:
		return false
	var quests: Array = data().get("quests", [])
	if quests.is_empty():
		return false
	for row: Variant in quests:
		var quest: Dictionary = row
		var qid := str(quest.get("id", ""))
		for obj: Variant in quest.get("objectives", []):
			if not bool(flags.get("%s.%s" % [qid, str((obj as Dictionary).get("id", ""))], false)):
				return false
	return true


func facts() -> Dictionary:
	var allies := 0
	var tense := 0
	var tribes := 0
	var book: Node = world.get("factions") if world != null else null
	if book != null and book.has_method("relation"):
		var rel: Dictionary = book.get("relations")
		for key: Variant in rel.keys():
			tribes += 1
			var standing := float(book.call("relation", key))
			if standing >= Factions.FRIENDLY:
				allies += 1
			if standing < Factions.WARY:
				tense += 1
	return {
		"alive": _alive(),
		"people": people,
		"leave": leave,
		"allies": allies,
		"tense": tense,
		"factions": tribes,
		"dwellings": _dwellings(),
		"day": _day(),
	}


## Raises the card the valley has earned. Returns the id, or "" while it waits.
func settle() -> String:
	if id != "":
		return id
	if world == null or not ready() or not _alive():
		return ""
	var which := pick(facts())
	if which == "":
		return ""
	id = which
	up = true
	if world.has_method("add_journal"):
		world.call("add_journal", str(_JOURNAL.get(which, "")))
	_show()
	return id


func dismiss() -> void:
	if not up:
		return
	up = false
	_clear_card()


func save_state() -> Dictionary:
	return {
		"dormant": dormant,
		"flags": flags.duplicate(),
		"people": people,
		"leave": leave,
		"id": id,
		"up": up,
	}


func load_state(d: Dictionary) -> void:
	if d.is_empty():
		dormant = true
		flags = {}
		people = 0
		leave = false
		id = ""
		up = false
		_clear_card()
		return
	dormant = bool(d.get("dormant", true))
	flags = (d.get("flags", {}) as Dictionary).duplicate()
	people = int(d.get("people", 0))
	leave = bool(d.get("leave", false))
	id = str(d.get("id", ""))
	up = bool(d.get("up", false)) and id != ""
	if up:
		_show()
	else:
		_clear_card()


func _process(_delta: float) -> void:
	if up:
		_hold(true)


func _alive() -> bool:
	if world == null:
		return false
	var player: Node = world.get("player")
	if player == null:
		return false
	if bool(player.get("dead")):
		return false
	var stats: Object = player.get("stats")
	if stats != null and bool(stats.get("dead")):
		return false
	return true


func _day() -> int:
	if world == null:
		return 1
	var clock: Node = world.get("day_night")
	if clock == null:
		return 1
	return int(clock.get("day"))


func _dwellings() -> int:
	if world == null or not world.is_inside_tree():
		return 0
	var n := 0
	for node: Node in world.get_tree().get_nodes_in_group("building"):
		if not world.is_ancestor_of(node):
			continue
		if not bool(node.get("built")):
			continue
		if not _player_built(str(node.get("structure_id"))):
			continue
		if node.get("piece_id") in DWELLINGS:
			n += 1
	return n


func _show() -> void:
	if id == "" or not is_inside_tree():
		return
	var card := get_node_or_null("ending_card")
	if card == null:
		card = _build_card()
	var title: Label = card.find_child("title", true, false)
	var body: Label = card.find_child("body", true, false)
	var dim: ColorRect = card.find_child("dim", true, false)
	var key := str(_TEXT.get(id, ""))
	title.text = Loc.t(key + "_TITLE")
	body.text = Loc.t(key + "_BODY")
	var tone := _tone(id)
	title.add_theme_color_override("font_color", tone[0])
	dim.color = tone[1]
	_hold(true)


func _tone(which: String) -> Array:
	if which == BEGINNING:
		return [UITheme.GOLD_HI, Color(0.04, 0.07, 0.045, 0.92)]
	if which == MASTER:
		return [UITheme.OCHRE, Color(0.09, 0.06, 0.03, 0.93)]
	if which == MIGRATION:
		return [UITheme.BONE_HI, Color(0.03, 0.05, 0.08, 0.93)]
	return [UITheme.DANGER.lightened(0.2), Color(0.14, 0.02, 0.015, 0.93)]


func _build_card() -> CanvasLayer:
	var card := CanvasLayer.new()
	card.name = "ending_card"
	card.layer = 32
	add_child(card)
	var veil := Control.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_child(veil)
	var dim := ColorRect.new()
	dim.name = "dim"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.custom_minimum_size = Vector2(640, 0)
	center.add_child(box)
	var kicker := UITheme.caption(Loc.t("CHAPTER_VIII"), 16, Color(UITheme.BONE, 0.72), 500)
	kicker.name = "chapter"
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(kicker)
	var title := UITheme.caption("", 42, UITheme.GOLD_HI, 600)
	title.name = "title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var body := UITheme.caption("", 20, Color(UITheme.BONE, 0.92), 500)
	body.name = "body"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.custom_minimum_size = Vector2(640, 0)
	box.add_child(body)
	var go := Button.new()
	go.name = "continue"
	go.text = Loc.t("END_CONTINUE")
	go.pressed.connect(dismiss)
	box.add_child(go)
	return card


func _clear_card() -> void:
	var card := get_node_or_null("ending_card")
	if card != null:
		card.queue_free()
	if _mouse >= 0:
		_hold(false)


## Player placement uses s_<number>. Clan camps and authored bases do not.
static func _player_built(structure_id: String) -> bool:
	return structure_id.begins_with("s_") and structure_id.substr(2).is_valid_int()


func _hold(held: bool) -> void:
	var player: Node = world.get("player") if world != null else null
	if held:
		if player != null and "input_enabled" in player:
			player.set("input_enabled", false)
		if _mouse < 0:
			_mouse = int(Input.mouse_mode)
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if player != null and "input_enabled" in player:
		player.set("input_enabled", true)
	if _mouse < 0:
		return
	Input.mouse_mode = _mouse as Input.MouseMode
	_mouse = -1
