class_name SkillScreen
extends Control
## The skills tab: four trees, like Primal. A point is spent on one skill. The next rank waits on the one before it.

var player: Player
var _tree := "gather"
var _tree_buttons: Array[Button] = []
var _list: VBoxContainer
var _head: Label
var _bar: ProgressBar


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", UITheme.hide_box(48.0))
	add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)
	root.add_child(UITheme.caption(Loc.t("TAB_SKILLS").to_upper(), 30, UITheme.GOLD_HI, 600, 2))
	_head = UITheme.caption("", 16, UITheme.BONE, 400)
	root.add_child(_head)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size.y = 14
	_bar.show_percentage = false
	root.add_child(_bar)
	var trees := HBoxContainer.new()
	trees.add_theme_constant_override("separation", 8)
	root.add_child(trees)
	var book := SkillBook.new()
	for tree in book.trees():
		var b := UITheme.button(Loc.t("SKILL_TREE_%s" % tree.to_upper()), _show_tree.bind(tree))
		b.custom_minimum_size = Vector2(160, 40)
		trees.add_child(b)
		_tree_buttons.append(b)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)


func bind(p: Player) -> void:
	player = p
	if not p.skills.changed.is_connected(_refresh):
		p.skills.changed.connect(_refresh)


func shown() -> void:
	_refresh()


func _show_tree(tree: String) -> void:
	_tree = tree
	_refresh()


func _refresh() -> void:
	if player == null or _head == null:
		return
	var book := player.skills
	_head.text = Loc.t("SKILL_HEADER", {"level": book.level, "points": book.points, "xp": book.xp, "need": book.xp_for(book.level)})
	_bar.max_value = book.xp_for(book.level)
	_bar.value = book.xp
	for i in _tree_buttons.size():
		_tree_buttons[i].modulate = UITheme.GOLD if book.trees()[i] == _tree else Color.WHITE
	for c in _list.get_children():
		c.queue_free()
	for id in book.in_tree(_tree):
		_list.add_child(_row(id))


func _row(id: StringName) -> Control:
	var book := player.skills
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var owned := book.has(id)
	var title := UITheme.caption(Loc.t("SKILL_%s" % String(id).to_upper()), 18, UITheme.GOLD if owned else UITheme.BONE, 600)
	text.add_child(title)
	var desc := UITheme.caption(Loc.t("SKILL_%s_DESC" % String(id).to_upper()), 15, Color(UITheme.BONE, 0.8), 400)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(desc)
	var b := UITheme.button(Loc.t("SKILL_OWNED") if owned else Loc.t("SKILL_LEARN"), _learn.bind(id))
	b.custom_minimum_size = Vector2(150, 40)
	b.disabled = owned or not book.can_learn(id)
	row.add_child(b)
	return row


func _learn(id: StringName) -> void:
	if player and player.skills.learn(id):
		player.apply_skill_body()
		Sfx.ui_click()
