class_name SkillScreen
extends Control
## The skills tab: the four trees side by side, each skill a card on its stem. A point is spent on one skill; the next
## rank hangs under the one it needs, joined to it by a painted line, and stays dim until then.

const MARKS := {"gather": "materials", "hunt": "arms", "craft": "tools", "survive": "fire"}

var player: Player
var _columns: Dictionary = {}  # tree -> VBoxContainer
var _counts: Dictionary = {}  # tree -> Label
var _level: Label
var _xp: Label
var _points: Label
var _bar: VitalGauge


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", UITheme.hide_box(34.0))
	add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	panel.add_child(root)
	var head := UITheme.page_head(root, Loc.t("TAB_SKILLS"))
	_level = UITheme.caption("", 19, UITheme.BONE_HI, 600)
	_level.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_level)
	_bar = VitalGauge.new()
	_bar.show_icon = false
	_bar.fill = UITheme.GOLD
	_bar.custom_minimum_size = Vector2(0, 12)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_bar)
	_xp = UITheme.caption("", 15, Color(UITheme.BONE, 0.7), 400)
	_xp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_xp)
	_points = UITheme.caption("", 19, UITheme.INK, 600, 1)
	_points.add_theme_constant_override("outline_size", 0)
	_points.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_points)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var trees := HBoxContainer.new()
	trees.add_theme_constant_override("separation", 22)
	trees.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(trees)
	for tree in SkillBook.new().trees():
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 10)
		trees.add_child(col)
		var title := HBoxContainer.new()
		title.add_theme_constant_override("separation", 10)
		col.add_child(title)
		title.add_child(UITheme.picture(UITheme.icon(MARKS.get(tree, "skills"), UITheme.GOLD_HI, 26), 28, true))
		var l := UITheme.caption(Loc.t("SKILL_TREE_%s" % tree.to_upper()).to_upper(), 20, UITheme.BONE_HI, 600, 1)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.add_child(l)
		var n := UITheme.caption("", 16, Color(UITheme.BONE, 0.65), 500)
		title.add_child(n)
		_counts[tree] = n
		var stems := VBoxContainer.new()
		stems.add_theme_constant_override("separation", 0)
		col.add_child(stems)
		_columns[tree] = stems


func bind(p: Player) -> void:
	player = p
	if not p.skills.changed.is_connected(_refresh):
		p.skills.changed.connect(_refresh)


func shown() -> void:
	_refresh()


func _refresh() -> void:
	if player == null or _level == null:
		return
	var book := player.skills
	_level.text = Loc.t("SKILL_LEVEL", {"n": book.level})
	_xp.text = Loc.t("SKILL_XP", {"xp": book.xp, "need": book.xp_for(book.level)})
	_bar.ratio = float(book.xp) / float(book.xp_for(book.level))
	_points.text = Loc.t("SKILL_POINTS", {"n": book.points})
	var some := book.points > 0
	_points.add_theme_stylebox_override("normal", UITheme.stroke_box(UITheme.GOLD, 22.0, 6.0) if some
		else UITheme.cell_box(Color.WHITE, 10.0) as StyleBox)
	_points.add_theme_color_override("font_color", UITheme.INK if some else Color(UITheme.BONE, 0.6))
	for tree: String in _columns:
		var stems: VBoxContainer = _columns[tree]
		for c in stems.get_children():
			c.queue_free()
		var ids := book.in_tree(tree)
		_counts[tree].text = "%d / %d" % [ids.filter(func(id: StringName) -> bool: return book.has(id)).size(), ids.size()]
		for id in ids:
			if id != ids[0]:
				var stem := _Stem.new()
				stem.joined = not book.needs(id).is_empty()
				stem.lit = stem.joined and book.has(book.needs(id)[0])
				stems.add_child(stem)
			stems.add_child(_card(id))


func _card(id: StringName) -> Control:
	var book := player.skills
	var owned := book.has(id)
	var open := owned or book.needs(id).all(func(r: StringName) -> bool: return book.has(r))
	var p := PanelContainer.new()
	var box := UITheme.chosen_box(11.0) if owned else UITheme.cell_box(Color(1, 1, 1, 1.0 if open else 0.5), 11.0)
	p.add_theme_stylebox_override("panel", box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	p.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	var ink := UITheme.GOLD_HI if owned else (UITheme.BONE_HI if open else Color(UITheme.BONE, 0.5))
	var title := UITheme.caption(Loc.t("SKILL_%s" % String(id).to_upper()), 18, ink, 600)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	if owned:
		top.add_child(UITheme.picture(UITheme.icon("check", UITheme.GOLD_HI, 18), 20, true))
	elif not open:
		top.add_child(UITheme.picture(UITheme.icon("lock", Color(UITheme.BONE, 0.5), 17), 20, true))
	var desc := UITheme.caption(Loc.t("SKILL_%s_DESC" % String(id).to_upper()), 14, Color(UITheme.BONE, 0.8 if open else 0.45), 400)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(desc)
	if not owned and book.can_learn(id):
		var b := UITheme.button(Loc.t("SKILL_LEARN"), _learn.bind(id))
		b.custom_minimum_size.y = 34
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.add_theme_font_size_override("font_size", 16)
		b.add_theme_stylebox_override("normal", UITheme.stroke_box(UITheme.GOLD, 20.0, 3.0))
		b.add_theme_stylebox_override("hover", UITheme.stroke_box(UITheme.GOLD_HI, 20.0, 3.0))
		b.add_theme_stylebox_override("focus", UITheme.stroke_box(UITheme.GOLD_HI, 20.0, 3.0))
		for c in ["font_color", "font_hover_color", "font_focus_color"]:
			b.add_theme_color_override(c, UITheme.INK)
		v.add_child(b)
	return p


func _learn(id: StringName) -> void:
	if player and player.skills.learn(id):
		player.apply_skill_body()
		Sfx.play(&"ui_craft", null, -2.0)


## Between two cards: a gap, or the line from a skill down to its next rank.
class _Stem extends Control:
	var joined := false
	var lit := false

	func _ready() -> void:
		custom_minimum_size.y = 14 if joined else 10
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if joined:
			draw_line(Vector2(26, 0), Vector2(26, size.y), UITheme.GOLD if lit else Color(UITheme.BONE, 0.3), 4.0)
