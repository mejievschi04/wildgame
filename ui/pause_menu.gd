class_name PauseMenu
extends Control
## Pause overlay: resume, save, load, settings, main menu, quit. Pauses the SceneTree.

signal resumed
signal save_requested(slot: String)

var _main: VBoxContainer
var _resume: Button
var _settings: SettingsMenu
var _slots: SaveSlotsPanel
var _day_label: Label
var day_text_provider: Callable


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(UITheme.INK, 0.68)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(506, 0)
	panel.add_theme_stylebox_override("panel", UITheme.slab_box(40.0))
	_main = VBoxContainer.new()
	_main.add_theme_constant_override("separation", 2)
	panel.add_child(_main)
	center.add_child(panel)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 18)
	var sigil := TextureRect.new()
	sigil.texture = UITheme.tex("Hand")
	sigil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sigil.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sigil.custom_minimum_size = Vector2(47, 52)
	sigil.modulate = UITheme.GOLD
	heading.add_child(sigil)
	heading.add_child(UITheme.caption(Loc.t("MENU_PAUSED").to_upper(), 38, UITheme.BONE_HI, 600, 3))
	_main.add_child(heading)
	_day_label = UITheme.caption("", 16, Color(UITheme.BONE, 0.75), 400)
	_main.add_child(_day_label)
	_main.add_child(_rule())
	_resume = _row("play", Loc.t("MENU_RESUME"), resume, true)
	_main.add_child(_resume)
	_main.add_child(_row("book", Loc.t("MENU_SAVE"), _show_slots.bind("save")))
	_main.add_child(_row("load", Loc.t("MENU_LOAD"), _show_slots.bind("load")))
	_main.add_child(_row("settings", Loc.t("MENU_SETTINGS"), _show_settings))
	_main.add_child(_row("tent", Loc.t("MENU_MAIN_MENU"), Game.to_main_menu))
	_main.add_child(_row("power", Loc.t("MENU_QUIT"), Game.quit))
	_settings = SettingsMenu.new()
	_settings.visible = false
	_settings.closed.connect(_back)
	center.add_child(_settings)
	_slots = SaveSlotsPanel.new()
	_slots.visible = false
	_slots.closed.connect(_back)
	_slots.slot_chosen.connect(_on_slot)
	center.add_child(_slots)
	_main.set_meta("panel", panel)


func open() -> void:
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if day_text_provider.is_valid():
		_day_label.text = day_text_provider.call()
	_back()
	UITheme.show_animated(self, true)


func resume() -> void:
	get_tree().paused = false
	UITheme.show_animated(self, false)
	resumed.emit()


func _panel() -> PanelContainer:
	return _main.get_meta("panel")


func _back() -> void:
	_settings.visible = false
	_slots.visible = false
	_panel().visible = true
	_resume.grab_focus.call_deferred()


func _show_settings() -> void:
	_panel().visible = false
	_settings.visible = true
	_settings.focus_first.call_deferred()


func _show_slots(mode: String) -> void:
	_panel().visible = false
	_slots.mode = mode
	_slots.visible = true
	_slots.refresh()


func _on_slot(slot: String) -> void:
	if _slots.mode == "save":
		save_requested.emit(slot)
		_slots.refresh()
	else:
		Game.load_slot(slot)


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


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause"):
		if _panel().visible:
			resume()
		else:
			_back()
		get_viewport().set_input_as_handled()
