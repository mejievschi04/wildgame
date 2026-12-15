class_name MainMenu
extends Control
## Start screen with the herd at dusk. The navigation shares rows with the pause menu.
const BACKDROP := "res://assets/ui/BG_Menu_Herd.jpg"

var _home: Control
var _rows: Array[Button] = []
var _dim: ColorRect
var _settings: SettingsMenu
var _credits: PanelContainer
var _slots: SaveSlotsPanel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	var bg := PrimalBackdrop.new()
	bg.texture = load(BACKDROP)
	bg.left_shade = 0.99
	bg.bottom_shade = 0.78
	add_child(bg)
	_home = Control.new()
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_home)
	resized.connect(_fit_home)
	_fit_home()
	_build_column()
	_build_card()
	_build_footer()
	_build_overlays()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)
	_focus_default.call_deferred()


# ---------------------------------------------------------------- layout

func _fit_home() -> void:
	UITheme.fit_canvas(_home, size)


func _build_column() -> void:
	var col := VBoxContainer.new()
	col.position = Vector2(92, 40)
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(col)
	var logo := PrimalLogo.new()
	logo.show_tagline = false
	logo.scale_factor = 0.94
	col.add_child(logo)
	var gap := Control.new()
	gap.custom_minimum_size.y = 28
	col.add_child(gap)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	rows.custom_minimum_size.x = 460
	col.add_child(rows)
	var has_save := SaveManager.has_any_save()
	var day := _latest_day()
	if has_save:
		var sub := Loc.t("MENU_DAY", {"day": day}) if day > 0 else ""
		rows.add_child(_row("play", Loc.t("MENU_CONTINUE"), sub, _on_continue, true))
	rows.add_child(_row("tent", Loc.t("MENU_NEW_GAME"), "" if has_save else Loc.t("MENU_SOLO"), Game.new_game, not has_save))
	var load_row := _row("load", Loc.t("MENU_LOAD"), "", _show_load)
	load_row.disabled = not has_save
	rows.add_child(load_row)
	rows.add_child(_row("settings", Loc.t("MENU_SETTINGS"), "", _show_settings))
	var mp := _row("tribe", Loc.t("MENU_MULTIPLAYER"), Loc.t("MENU_SOON"), func() -> void: pass)
	mp.disabled = true
	mp.tooltip_text = Loc.t("MP_LATER")
	rows.add_child(mp)
	rows.add_child(_row("damage", Loc.t("MENU_ARENA"), Loc.t("MENU_ARENA_SUB"), Game.enter_arena))
	rows.add_child(_row("credits", Loc.t("MENU_CREDITS"), "", _show_credits))
	rows.add_child(_row("power", Loc.t("MENU_QUIT"), "", Game.quit))


func _row(icon_name: String, text: String, sub: String, cb: Callable, primary := false) -> Button:
	var b := UITheme.Row.new()
	b.home = true
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.grab_focus())
	b.icon_name = icon_name
	b.row_title = text
	b.subtitle = sub
	b.primary = primary
	b.pressed.connect(cb)
	b.pressed.connect(Sfx.ui_click)
	_rows.append(b)
	return b


func _build_card() -> void:
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	v.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	v.grow_vertical = Control.GROW_DIRECTION_BEGIN
	v.offset_right = -76
	v.offset_bottom = -100
	v.add_theme_constant_override("separation", 5)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(v)
	var title := UITheme.caption(Loc.t("MENU_NOW").to_upper(), 16, UITheme.GOLD_HI, 500, 4)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(title)
	var heading := UITheme.caption(Loc.t("MENU_NOW_TITLE").to_upper(), 36, UITheme.BONE_HI, 600, 2)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(heading)
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(293, 1)
	rule.color = Color(UITheme.GOLD_HI, 0.58)
	v.add_child(rule)
	for entry: Array in [["damage", "MENU_NOW_HERDS"], ["fire", "MENU_NOW_CAMP"], ["map", "MENU_NOW_WORLD"]]:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		row.add_theme_constant_override("separation", 14)
		row.add_child(UITheme.caption(Loc.t(entry[1]), 17, UITheme.BONE, 400, 1))
		var glyph := TextureRect.new()
		glyph.texture = UITheme.icon(entry[0], UITheme.GOLD_HI, 19)
		glyph.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		row.add_child(glyph)
		v.add_child(row)


func _build_footer() -> void:
	var hints := HBoxContainer.new()
	hints.add_theme_constant_override("separation", 28)
	hints.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hints.offset_left = 98
	hints.offset_bottom = -26
	hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hints.add_child(UITheme.hint("↑↓", Loc.t("HINT_NAV")))
	hints.add_child(UITheme.hint("Enter", Loc.t("HINT_CONFIRM")))
	_home.add_child(hints)
	var build := UITheme.caption(Loc.t("BUILD_INFO"), 14, Color(UITheme.BONE, 0.55), 400, 1)
	build.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	build.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	build.grow_vertical = Control.GROW_DIRECTION_BEGIN
	build.offset_right = -76
	build.offset_bottom = -30
	_home.add_child(build)


func _build_overlays() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.02, 0.015, 0.01, 0.72)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.visible = false
	_dim.gui_input.connect(_dim_clicked)
	add_child(_dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_settings = SettingsMenu.new()
	_settings.visible = false
	_settings.closed.connect(_back)
	center.add_child(_settings)
	_credits = _build_credits()
	_credits.visible = false
	center.add_child(_credits)
	_slots = SaveSlotsPanel.new()
	_slots.visible = false
	_slots.mode = "load"
	_slots.closed.connect(_back)
	_slots.slot_chosen.connect(_on_slot)
	center.add_child(_slots)


func _latest_day() -> int:
	var day := 0
	var best := -1.0
	for info: Dictionary in SaveManager.list_slots():
		if info.exists and float(info.saved_at) > best:
			best = float(info.saved_at)
			day = int(info.day)
	return day


func _focus_default() -> void:
	for b in _rows:
		if not b.disabled:
			b.grab_focus()
			return


# ---------------------------------------------------------------- actions

func _on_continue() -> void:
	Game.continue_game()


func _show_settings() -> void:
	_open_overlay(_settings)
	_settings.focus_first.call_deferred()


func _show_credits() -> void:
	_open_overlay(_credits)
	(_credits.get_child(0).get_child(-1) as Button).grab_focus.call_deferred()


func _show_load() -> void:
	_open_overlay(_slots)
	_slots.refresh()


func _on_slot(slot: String) -> void:
	Game.load_slot(slot)


func _open_overlay(panel: Control) -> void:
	_home.visible = false
	_dim.visible = true
	UITheme.show_animated(panel, true)


func _back() -> void:
	_settings.visible = false
	_credits.visible = false
	_slots.visible = false
	_dim.visible = false
	_home.visible = true
	_focus_default()


func _dim_clicked(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_back()
		get_viewport().set_input_as_handled()


func _build_credits() -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(660, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	v.add_child(UITheme.label(Loc.t("MENU_CREDITS").to_upper(), "HeadingLabel"))
	var l := UITheme.label(Loc.t("CREDITS_TEXT"), "SmallLabel")
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)
	var back := UITheme.button(Loc.t("BTN_BACK"), _back)
	back.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.add_child(back)
	return p


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and not _home.visible:
		_back()
		get_viewport().set_input_as_handled()
