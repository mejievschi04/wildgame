class_name StorageScreen
extends Control
## Two-grid transfer screen for a storage piece. Click (or Enter on a focused slot) moves a stack.

signal closed

var player: Player
var piece: BuildingPiece
var _player_grid: GridContainer
var _box_grid: GridContainer
var _box_title: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.035, 0.025, 0.016, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	center.add_child(row)
	_player_grid = _panel(row, Loc.t("COL_ITEMS"), 6, true)
	_box_grid = _panel(row, Loc.t("STORAGE_TITLE"), 4, false)
	var bar := CenterContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.offset_top = -78
	bar.offset_bottom = -30
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	bar.add_child(UITheme.hint("@mouse_l", Loc.t("STORAGE_HINT")))


func _panel(parent: Container, title: String, cols: int, hide: bool) -> GridContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.hide_box(28.0) if hide else UITheme.slab_box(22.0))
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var title_label := UITheme.caption(title.to_upper(), 22, UITheme.GOLD_HI, 600, 1)
	if not hide:
		_box_title = title_label
	v.add_child(title_label)
	var rule := TextureRect.new()
	rule.texture = UITheme.tex("Stroke")
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.custom_minimum_size.y = 8
	rule.modulate = UITheme.GOLD
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(rule)
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	return g


func open(p: Player, target: BuildingPiece) -> void:
	player = p
	piece = target
	if _box_title:
		_box_title.text = piece.display_name().to_upper()
	_box_grid.columns = 6 if piece.storage.size > 16 else 4
	_fill(_player_grid, player.inventory)
	_fill(_box_grid, piece.storage)
	UITheme.show_animated(self, true)


func _fill(grid: GridContainer, inv: Inventory) -> void:
	for c in grid.get_children():
		c.queue_free()
	for i in inv.size:
		var s := ItemSlot.new()
		s.index = i
		s.inventory = inv
		s.focus_mode = Control.FOCUS_ALL
		s.clicked.connect(func(slot: ItemSlot, _b: int, _d: bool) -> void: transfer(slot.inventory, slot.index))
		grid.add_child(s)


func transfer(from: Inventory, index: int) -> void:
	var to := piece.storage if from == player.inventory else player.inventory
	var st := from.take_from_slot(index)
	if st == null:
		return
	var left := to.add_stack(st)
	if left > 0:
		from.add_item(st.id, left, st.durability)


func close() -> void:
	UITheme.show_animated(self, false)
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("inventory") or event.is_action_pressed("interact"):
		close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		var f := get_viewport().gui_get_focus_owner()
		if f is ItemSlot:
			transfer((f as ItemSlot).inventory, (f as ItemSlot).index)
			get_viewport().set_input_as_handled()
