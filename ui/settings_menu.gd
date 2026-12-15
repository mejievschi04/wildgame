class_name SettingsMenu
extends PanelContainer
## Settings: video / audio / gameplay / accessibility / controls (rebinding). Persists via Settings.

signal closed

var _rebinding: StringName = &""
var _rebind_buttons: Dictionary = {}
var _tab_buttons: Array[Button] = []
var _pages: Array[Control] = []


func _ready() -> void:
	custom_minimum_size = Vector2(820, 600)
	add_theme_stylebox_override("panel", UITheme.hide_box(32.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	v.add_child(UITheme.caption(Loc.t("MENU_SETTINGS").to_upper(), 30, UITheme.GOLD_HI, 600, 1))
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 4)
	v.add_child(strip)
	var titles := ["SET_TAB_VIDEO", "SET_TAB_AUDIO", "SET_TAB_GAMEPLAY", "SET_TAB_ACCESS", "SET_TAB_CONTROLS"]
	var pages: Array[Control] = [_video_tab(), _audio_tab(), _gameplay_tab(), _access_tab(), _controls_tab()]
	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.custom_minimum_size.y = 340
	v.add_child(stack)
	for i in titles.size():
		var b := Button.new()
		b.text = Loc.t(titles[i])
		b.focus_mode = Control.FOCUS_ALL
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_show_tab.bind(i))
		b.pressed.connect(Sfx.ui_click)
		strip.add_child(b)
		_tab_buttons.append(b)
		pages[i].set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pages[i].visible = false
		stack.add_child(pages[i])
		_pages.append(pages[i])
	_show_tab(0)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	row.add_child(UITheme.button(Loc.t("BTN_BACK"), func() -> void: closed.emit(), "MenuButtonBig"))


func focus_first() -> void:
	if not _tab_buttons.is_empty():
		_tab_buttons[0].grab_focus()


func _show_tab(index: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == index
		_paint_tab(_tab_buttons[i], i == index)


func _paint_tab(b: Button, on: bool) -> void:
	var idle := StyleBoxEmpty.new()
	idle.content_margin_left = 8
	idle.content_margin_right = 8
	idle.content_margin_top = 6
	idle.content_margin_bottom = 8
	var line := UITheme.flat(Color(UITheme.GOLD, 0.12) if on else Color(UITheme.BONE, 0.08), UITheme.GOLD_HI if on else UITheme.OCHRE, 0, 0, 8)
	line.border_width_bottom = 3 if on else 1
	line.content_margin_top = 6
	line.content_margin_bottom = 8
	for state in ["normal", "pressed", "hover_pressed", "disabled"]:
		b.add_theme_stylebox_override(state, line if on else idle)
	b.add_theme_stylebox_override("hover", line)
	b.add_theme_stylebox_override("focus", line)
	var ink := UITheme.GOLD_HI if on else UITheme.BONE
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(key, ink)
	b.add_theme_font_override("font", UITheme.display_font(500, 1))
	b.add_theme_font_size_override("font_size", 16)


func _page() -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 24)
	g.add_theme_constant_override("v_separation", 10)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(g)
	return s


func _grid(page: ScrollContainer) -> GridContainer:
	return page.get_child(0) as GridContainer


func _row(page: ScrollContainer, key: String, control: Control) -> void:
	var l := UITheme.caption(Loc.t(key), 18, UITheme.BONE, 500)
	l.custom_minimum_size.x = 280
	_grid(page).add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid(page).add_child(control)


func _check(section: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.button_pressed = bool(Settings.get_value(section, key))
	c.toggled.connect(func(on: bool) -> void: Settings.set_value(section, key, on))
	return c


func _slider(section: String, key: String, mn: float, mx: float, step: float, fmt: String = "%.2f") -> HBoxContainer:
	var h := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = float(Settings.get_value(section, key))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.x = 220
	var l := UITheme.label(fmt % s.value, "SmallLabel")
	l.custom_minimum_size.x = 56
	s.value_changed.connect(func(val: float) -> void:
		l.text = fmt % val
		Settings.set_value(section, key, val))
	h.add_child(s)
	h.add_child(l)
	return h


func _options(section: String, key: String, labels: Array, values: Array) -> OptionButton:
	var o := OptionButton.new()
	for i in labels.size():
		o.add_item(Loc.t(labels[i]), i)
	var cur: Variant = Settings.get_value(section, key)
	o.selected = maxi(values.find(cur), 0)
	o.item_selected.connect(func(i: int) -> void: Settings.set_value(section, key, values[i]))
	return o


func _video_tab() -> Control:
	var p := _page()
	_row(p, "SET_QUALITY", _options("video", "quality", ["QUALITY_LOW", "QUALITY_MEDIUM", "QUALITY_HIGH", "QUALITY_ULTRA"], [0, 1, 2, 3]))
	# each feature on its own; "as preset" follows the preset above
	var lv := ["QUALITY_PRESET", "QUALITY_LOW", "QUALITY_MEDIUM", "QUALITY_HIGH", "QUALITY_ULTRA"]
	var lvv := [-1, 0, 1, 2, 3]
	_row(p, "SET_SHADOW_Q", _options("video", "shadow_q", lv, lvv))
	_row(p, "SET_VIEW_DIST", _options("video", "view_dist", lv, lvv))
	_row(p, "SET_VEG_Q", _options("video", "veg_q", lv, lvv))
	_row(p, "SET_TEX_Q", _options("video", "tex_q", lv, lvv))
	_row(p, "SET_GI", _options("video", "gi", ["QUALITY_PRESET", "GI_OFF", "GI_SSAO", "GI_SSIL", "GI_SDFGI"], lvv))
	_row(p, "SET_VOLFOG", _options("video", "volfog", ["QUALITY_PRESET", "OPT_OFF", "OPT_ON"], [-1, 0, 1]))
	_row(p, "SET_SSR", _options("video", "ssr", ["QUALITY_PRESET", "OPT_OFF", "OPT_ON"], [-1, 0, 1]))
	_row(p, "SET_PARTICLES", _options("video", "particles", lv, lvv))
	_row(p, "SET_DOF", _check("video", "dof"))
	_row(p, "SET_GRAIN", _check("video", "grain"))
	_row(p, "SET_WATER", _options("video", "water", ["WATER_LOW", "WATER_MEDIUM", "WATER_HIGH", "WATER_ULTRA"], [0, 1, 2, 3]))
	_row(p, "SET_AA", _options("video", "aa", ["AA_OFF", "AA_FXAA", "AA_SMAA", "AA_TAA", "AA_MSAA"], [0, 1, 2, 3, 4]))
	_row(p, "SET_UPSCALER", _options("video", "upscaler", ["UPSCALE_BILINEAR", "UPSCALE_FSR1", "UPSCALE_FSR2", "UPSCALE_METALFX"], [0, 3, 1, 2]))
	_row(p, "SET_FULLSCREEN", _check("video", "fullscreen"))
	_row(p, "SET_VSYNC", _check("video", "vsync"))
	_row(p, "SET_FOV", _slider("video", "fov", 60, 110, 1, "%.0f°"))
	_row(p, "SET_RENDER_SCALE", _slider("video", "render_scale", 0.5, 1.0, 0.05, "%.2f"))
	_row(p, "SET_DYN_RES", _check("video", "dyn_res"))
	_row(p, "SET_SHADOWS", _check("video", "shadows"))
	_row(p, "SET_MAX_FPS", _options("video", "max_fps", ["FPS_UNLIMITED", "FPS_30", "FPS_60", "FPS_120"], [0, 30, 60, 120]))
	return p


func _audio_tab() -> Control:
	var p := _page()
	_row(p, "SET_MASTER", _slider("audio", "master", 0, 1, 0.05, "%.2f"))
	_row(p, "SET_MUSIC", _slider("audio", "music", 0, 1, 0.05, "%.2f"))
	_row(p, "SET_AMBIENCE", _slider("audio", "ambience", 0, 1, 0.05, "%.2f"))
	_row(p, "SET_SFX", _slider("audio", "sfx", 0, 1, 0.05, "%.2f"))
	return p


func _gameplay_tab() -> Control:
	var p := _page()
	_row(p, "SET_SENSITIVITY", _slider("gameplay", "mouse_sensitivity", 0.2, 3.0, 0.05, "%.2f"))
	_row(p, "SET_INVERT_Y", _check("gameplay", "invert_y"))
	_row(p, "SET_DIFFICULTY", _options("gameplay", "difficulty", ["DIFF_EASY", "DIFF_NORMAL", "DIFF_HARD"], [0, 1, 2]))
	_row(p, "SET_TOGGLE_SPRINT", _check("gameplay", "toggle_sprint"))
	_row(p, "SET_TOGGLE_CROUCH", _check("gameplay", "toggle_crouch"))
	_row(p, "SET_DAY_LENGTH", _slider("gameplay", "day_length_min", 12, 60, 2, "%.0f"))
	_row(p, "SET_GORE", _check("gameplay", "gore"))
	return p


func _access_tab() -> Control:
	var p := _page()
	_row(p, "SET_HUD_SCALE", _slider("accessibility", "hud_scale", 0.75, 1.5, 0.05, "%.2f"))
	_row(p, "SET_HIGH_CONTRAST", _check("accessibility", "high_contrast"))
	_row(p, "SET_REDUCE_MOTION", _check("accessibility", "reduce_motion"))
	_row(p, "SET_SUBTITLES", _check("accessibility", "subtitles"))
	return p


func _controls_tab() -> Control:
	var p := _page()
	for action: StringName in InputSetup.REMAPPABLE:
		var b := Button.new()
		b.text = InputSetup.label(action)
		b.pressed.connect(_start_rebind.bind(action))
		_rebind_buttons[action] = b
		_row(p, "ACTION_%s" % String(action).to_upper(), b)
	_row(p, "SET_RESET_BINDINGS", UITheme.button(Loc.t("BTN_RESET"), func() -> void:
		Settings.reset_bindings()
		_refresh_bindings()))
	return p


func _start_rebind(action: StringName) -> void:
	_rebinding = action
	(_rebind_buttons[action] as Button).text = Loc.t("PRESS_KEY")


func _refresh_bindings() -> void:
	for action: StringName in _rebind_buttons.keys():
		(_rebind_buttons[action] as Button).text = InputSetup.label(action)


func _input(event: InputEvent) -> void:
	if _rebinding == &"" or not is_visible_in_tree():
		return
	var accept := false
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.physical_keycode == KEY_ESCAPE:
			_rebinding = &""
			_refresh_bindings()
			get_viewport().set_input_as_handled()
			return
		var e := InputEventKey.new()
		e.physical_keycode = k.physical_keycode
		Settings.set_binding(_rebinding, e)
		accept = true
	elif event is InputEventMouseButton and event.pressed:
		var e := InputEventMouseButton.new()
		e.button_index = (event as InputEventMouseButton).button_index
		Settings.set_binding(_rebinding, e)
		accept = true
	if accept:
		_rebinding = &""
		_refresh_bindings()
		get_viewport().set_input_as_handled()
