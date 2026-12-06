class_name DeathScreen
extends Control
## Shown when the player dies: cause + come to at camp / load last save / main menu.

signal respawn_requested

var _cause: Label
var _wake_btn: UITheme.Row
var _load_btn: UITheme.Row
var _menu_btn: UITheme.Row


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.07, 0.02, 0.015, 0.84)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	panel.add_theme_stylebox_override("panel", UITheme.hide_box(40.0))
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	v.add_child(UITheme.caption(Loc.t("DEATH_TITLE").to_upper(), 36, UITheme.GOLD_HI, 600, 2))
	_cause = UITheme.caption("", 18, Color(UITheme.BONE, 0.82), 400)
	v.add_child(_cause)
	v.add_child(_rule())
	_wake_btn = _row("fire", Loc.t("BTN_WAKE_CAMP"), _on_wake, true)
	v.add_child(_wake_btn)
	var wake_hint := UITheme.caption(Loc.t("DEATH_WAKE_HINT"), 14, Color(UITheme.BONE, 0.6), 400)
	wake_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wake_hint.custom_minimum_size.x = 520
	v.add_child(wake_hint)
	_load_btn = _row("load", Loc.t("BTN_LOAD_LAST"), func() -> void: Game.continue_game())
	v.add_child(_load_btn)
	_menu_btn = _row("tent", Loc.t("MENU_MAIN_MENU"), Game.to_main_menu)
	v.add_child(_menu_btn)


func show_death(cause: StringName) -> void:
	_cause.text = Loc.t("DEATH_%s" % String(cause).to_upper())
	_load_btn.disabled = not SaveManager.has_any_save()
	_load_btn._paint()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	UITheme.show_animated(self, true)
	_wake_btn.grab_focus.call_deferred()


func _on_wake() -> void:
	visible = false
	respawn_requested.emit()


func _row(icon_name: String, text: String, cb: Callable, primary := false) -> UITheme.Row:
	var b := UITheme.Row.new()
	b.icon_name = icon_name
	b.row_title = text
	b.primary = primary
	b.pressed.connect(cb)
	b.pressed.connect(Sfx.ui_click)
	return b


func _rule() -> TextureRect:
	var r := TextureRect.new()
	r.texture = UITheme.tex("Stroke")
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.custom_minimum_size.y = 8
	r.modulate = UITheme.GOLD
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
