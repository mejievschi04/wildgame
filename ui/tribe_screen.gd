class_name TribeScreen
extends Control
## The tribe tab: who lives in the camp and what they have for him today, how the neighbours look at him, and the road
## of the story so far. Whoever goes along is let go or called from his card.

const FACES := "res://assets/ui/people/P_%s.png"
const NEIGHBOURS: Array[StringName] = [&"kharum", &"north", &"varkai"]

var player: Player
var _people: GridContainer
var _near: VBoxContainer
var _road: VBoxContainer
var _head: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.add_theme_constant_override("separation", 26)
	add_child(h)
	var sheet := PanelContainer.new()
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.add_theme_stylebox_override("panel", UITheme.hide_box(34.0))
	h.add_child(sheet)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	sheet.add_child(v)
	var head := UITheme.page_head(v, Loc.t("TAB_TRIBE"))
	_head = UITheme.caption("", 17, Color(UITheme.BONE, 0.75), 400)
	_head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_people = GridContainer.new()
	_people.columns = 4
	_people.add_theme_constant_override("h_separation", 14)
	_people.add_theme_constant_override("v_separation", 14)
	scroll.add_child(_people)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 452
	card.add_theme_stylebox_override("panel", UITheme.slab_box(26.0))
	h.add_child(card)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 10)
	card.add_child(side)
	side.add_child(UITheme.caption(Loc.t("TRIBE_NEIGHBOURS").to_upper(), 19, UITheme.GOLD, 600, 1))
	_near = VBoxContainer.new()
	_near.add_theme_constant_override("separation", 8)
	side.add_child(_near)
	side.add_child(UITheme.paint_rule())
	side.add_child(UITheme.caption(Loc.t("TRIBE_ROAD").to_upper(), 19, UITheme.GOLD, 600, 1))
	var rs := ScrollContainer.new()
	rs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(rs)
	_road = VBoxContainer.new()
	_road.add_theme_constant_override("separation", 6)
	_road.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.add_child(_road)


func bind(p: Player) -> void:
	player = p


func shown() -> void:
	if player == null or player.world == null or _people == null:
		return
	for box: Container in [_people, _near, _road]:
		for c in box.get_children():
			c.queue_free()
	var story := player.world.story
	var joined: Array[String] = []
	if story:
		joined.assign(story.joined)
		for id: String in story.mates:
			if not id in joined:
				joined.append(id)
	_head.text = Loc.t("TRIBE_COUNT", {"n": joined.size()}) if not joined.is_empty() else ""
	if joined.is_empty():
		_people.add_child(UITheme.caption(Loc.t("TRIBE_ALONE"), 18, Color(UITheme.BONE, 0.7), 400))
	for id in joined:
		_people.add_child(_person(id, story))
	var factions := player.world.factions
	for f in NEIGHBOURS:
		_near.add_child(_neighbour(f, factions))
	if story == null or not story.active:
		return
	for i in mini(story.q + 1, Story.quests().size()):
		_road.add_child(_leg(Story.quests()[i], i < story.q, story))


func _person(id: String, story: Story) -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size.x = 226
	p.add_theme_stylebox_override("panel", UITheme.cell_box(Color.WHITE, 10.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	p.add_child(v)
	var path := FACES % id
	var face := UITheme.picture(load(path) if ResourceLoader.exists(path) else UITheme.icon("tribe", UITheme.GOLD, 96), 206)
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	face.clip_contents = true
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.flat(Color("#4A3018"), Color(UITheme.GOLD, 0.35), 1, 2, 0.0))
	frame.add_child(face)
	v.add_child(frame)
	var parts := Loc.t("NPC_%s" % id.to_upper()).split(", ")
	v.add_child(UITheme.caption(parts[0], 21, UITheme.BONE_HI, 600, 1))
	if parts.size() > 1:
		v.add_child(UITheme.caption(parts[1], 15, UITheme.GOLD, 400))
	var line := ""
	var color := Color(UITheme.BONE, 0.7)
	var def: Dictionary = Story.doc().people.get(id, {})
	if story.mates.has(id):
		var m := story.mate(id)
		var away := m != null and m.waiting
		line = (Loc.t("MATE_HOME") if m.sent else Loc.t("MATE_WAITS")) if away else Loc.t("TRIBE_WITH_YOU")
		color = Color(UITheme.BONE, 0.7) if away else UITheme.GOLD_HI
	elif def.has("gift"):
		if int(story.gift_day.get(id, 0)) < player.world.day_night.day:
			line = Loc.t("TRIBE_GIFT", {"item": "%s ×%d" % [ItemDB.get_item(StringName(str(def.gift[0]))).display_name(), int(def.gift[1])]})
			color = UITheme.GOOD
		else:
			line = Loc.t("TRIBE_GIVEN")
	else:
		line = Loc.t("TRIBE_AT_CAMP")
	var l := UITheme.caption(line, 14, color, 400)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)
	var goes := story.mate(id)
	if goes:
		var b := UITheme.button("%s  [%s]" % [Loc.t("MATE_CALL" if goes.waiting else "MATE_LET_GO"), InputSetup.label(&"call_mate")], func() -> void:
			if goes.waiting:
				goes.come()
			else:
				goes.send_home()
			shown())
		b.disabled = goes.down
		b.focus_mode = Control.FOCUS_NONE
		v.add_child(b)
	return p


func _neighbour(f: StringName, factions: Factions) -> Control:
	var met := factions != null and bool(factions.known.get(f, false))
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	row.add_child(top)
	var name := UITheme.caption(Loc.t("TRIBE_%s" % String(f).to_upper()) if met else Loc.t("TRIBE_UNKNOWN"), 17,
		UITheme.BONE_HI if met else Color(UITheme.BONE, 0.5), 600)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name)
	if not met:
		return row
	var stance := factions.stance(f)
	var color: Color = {&"hostile": UITheme.BAD, &"friendly": UITheme.GOOD, &"wary": UITheme.GOLD}.get(stance, UITheme.BONE)
	top.add_child(UITheme.caption(Loc.t("STANCE_%s" % String(stance).to_upper()), 15, color, 500))
	var bar := VitalGauge.new()
	bar.show_icon = false
	bar.fill = color
	bar.ratio = clampf((factions.relation(f) + 100.0) / 200.0, 0.02, 1.0)
	bar.custom_minimum_size = Vector2(0, 10)
	row.add_child(bar)
	return row


func _leg(quest: Dictionary, done: bool, story: Story) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var mark := UITheme.picture(UITheme.icon("check" if done else "play", UITheme.GOOD if done else UITheme.GOLD_HI, 18), 22, true)
	mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(mark)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	row.add_child(v)
	v.add_child(UITheme.caption(Loc.t("ST_%s_TITLE" % str(quest.id).to_upper()), 17,
		Color(UITheme.BONE, 0.65) if done else UITheme.BONE_HI, 500))
	if not done:
		var now := UITheme.caption(story.line(), 15, UITheme.GOLD, 400)
		now.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(now)
	return row
