class_name UITheme
extends RefCounted
## WILDBOUND UI design system. One look for every screen: smoked hide and stone panels, ochre brush strokes,
## cave paint, Oswald for titles and buttons. Textures come from tools/ui/gen_ui_textures.py.

const CHARCOAL := Color("#1B140E")
const BONE := Color("#EFE8D8")
const PINE := Color("#54391F")
const OCHRE := Color("#E7AC55")
const DANGER := Color("#EA6953")
const WATER := Color("#70CAD9")
const MUTED := Color("#E8DDC5", 0.6)
const ANIM := 0.18  # seconds; GDD: 150–250 ms
const INK := Color("#120C07")
const GOLD := Color("#EFA340")
const GOLD_HI := Color("#FFCE78")
const BONE_HI := Color("#F4EAD6")
const PAINT := Color("#C98A4B")
const GOOD := Color("#A9CC7C")
const BAD := Color("#DD836C")
## Stroke caps and panel edges, in texture pixels (the 9-slice margins of the T_UI_* textures).
const STROKE_CAP := 44
const SLAB_EDGE := 40
const HIDE_EDGE := 84
const CELL_EDGE := 16

static var _theme: Theme
static var _theme_hc: Theme
static var _tex: Dictionary = {}
static var _fonts: Dictionary = {}
static var _icons: Dictionary = {}


static func get_theme(high_contrast: bool = false) -> Theme:
	if high_contrast:
		if _theme_hc == null:
			_theme_hc = _build(true)
		return _theme_hc
	if _theme == null:
		_theme = _build(false)
	return _theme


static func body_font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Avenir Next", "Segoe UI", "Helvetica Neue", "Noto Sans", "DejaVu Sans", "sans-serif"])
	f.font_weight = 500
	return f


static func heading_font() -> Font:
	return display_font(600, 1)


## Oswald (OFL) at a given weight; spacing adds pixels between letters.
static func display_font(weight: int = 600, spacing: int = 0) -> Font:
	var key := "%d/%d" % [weight, spacing]
	if not _fonts.has(key):
		var f := FontVariation.new()
		f.base_font = load("res://assets/fonts/Oswald.ttf")
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		f.spacing_glyph = spacing
		f.fallbacks = [body_font()]
		_fonts[key] = f
	return _fonts[key]


static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		_tex[name] = load("res://assets/ui/%s" % name if "." in name else "res://assets/ui/T_UI_%s.png" % name)
	return _tex[name]


static func _tex_box(t: Texture2D, edge: int, pad_h: float, pad_v: float, tint: Color) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = t
	s.texture_margin_left = edge
	s.texture_margin_right = edge
	s.texture_margin_top = edge
	s.texture_margin_bottom = edge
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	s.modulate_color = tint
	return s


## A painted brush stroke behind text (selected tab, hovered row, primary button). Tinted by color.
static func stroke_box(color: Color, pad_h: float = 22.0, pad_v: float = 8.0) -> StyleBoxTexture:
	var s := _tex_box(tex("Stroke"), 0, pad_h, pad_v, color)
	s.texture_margin_left = STROKE_CAP
	s.texture_margin_right = STROKE_CAP
	return s


## A slab of dark stone: cards and dialogs. pad is the air between its edge and what is on it.
static func slab_box(pad: float = 24.0, tint: Color = Color.WHITE) -> StyleBoxTexture:
	var s := _tex_box(tex("Slab"), SLAB_EDGE, pad + 8.0, pad * 0.8 + 8.0, Color(1.0, 0.97, 0.94, 0.985) * tint)
	s.set_expand_margin_all(6.0)
	return s


## A smoked hide, torn along the edge: the sheet of a whole page.
static func hide_box(pad: float = 48.0) -> StyleBoxTexture:
	var s := _tex_box(tex("Hide"), HIDE_EDGE, pad + 4.0, pad * 0.75 + 6.0, Color(0.86, 0.83, 0.8, 0.985))
	s.set_expand_margin_all(16.0)
	return s


## A shallow place scraped in the hide or the stone: item cells, rows, fields.
static func cell_box(tint: Color = Color.WHITE, pad: float = 8.0) -> StyleBoxFlat:
	var hot := tint.r > 1.05
	var s := flat(Color(Color("#4A3422") if hot else Color("#2B2119"), tint.a * (1.0 if hot else 0.92)),
		Color(GOLD_HI if hot else BONE, (0.75 if hot else 0.13) * tint.a), 1, 3, pad)
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


## The chosen row or card: lit from the fire side.
static func chosen_box(pad: float = 8.0) -> StyleBoxFlat:
	var s := flat(Color("#5A3D22"), GOLD_HI, 1, 3, pad)
	s.border_width_left = 5
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


## Worn rim drawn over a selected cell.
static func rim_box(color: Color = GOLD_HI) -> StyleBoxTexture:
	return _tex_box(tex("Rim"), CELL_EDGE, 0.0, 0.0, color)


## Line icon from the built-in set (vector, crisp at any size).
static func icon(name: String, color: Color = BONE, px: int = 24) -> Texture2D:
	var key := "%s/%s/%d" % [name, color.to_html(true), px]
	if _icons.has(key):
		return _icons[key]
	var body: String = PrimalIcons.SVG.get(name, PrimalIcons.SVG["dots"])
	var hexc := "#" + color.to_html(false)
	var svg := ('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" '
		+ 'stroke="C" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" opacity="%.3f">' % color.a
		+ body + "</svg>").replace("\"C\"", "\"%s\"" % hexc)
	var img := Image.new()
	img.load_svg_from_string(svg, float(px) / 24.0)
	var t := ImageTexture.create_from_image(img)
	_icons[key] = t
	return t


## Small keyboard key, e.g. [Esc] [Q].
static func keycap(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var s := flat(Color(BONE, 0.14), Color(BONE, 0.5), 1, 4, 7.0)
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", s)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", display_font(500))
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", BONE_HI)
	l.add_theme_constant_override("outline_size", 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size.x = 14
	p.add_child(l)
	return p


## Key hint for the bottom bars: a keycap (or a mouse icon) and its action.
static func hint(key: String, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if key.begins_with("@"):
		var tr := TextureRect.new()
		tr.texture = icon(key.substr(1), BONE, 22)
		tr.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		h.add_child(tr)
	else:
		h.add_child(keycap(key))
	h.add_child(caption(text, 16, BONE, 400))
	return h


## A label in the display face.
static func caption(text: String, size: int = 16, color: Color = BONE, weight: int = 500, spacing: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", display_font(weight, spacing))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func flat(bg: Color, border: Color = Color.TRANSPARENT, border_w: int = 0, radius: int = 3,
		margin: float = 10.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin * 0.6
	s.content_margin_bottom = margin * 0.6
	s.anti_aliasing = true
	return s


static func panel_style(alpha: float = 0.9) -> StyleBoxFlat:
	var s := flat(Color(CHARCOAL, alpha), Color(OCHRE, 0.28), 1, 4, 18.0)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 10
	return s


static func _build(hc: bool) -> Theme:
	var t := Theme.new()
	var text := Color.WHITE if hc else BONE
	var bg_a := 0.98 if hc else 0.9
	t.default_font = body_font()
	t.default_font_size = 19

	t.set_color("font_color", "Label", text)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("shadow_offset_x", "Label", 0)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.55))
	t.set_constant("outline_size", "Label", 1)

	t.set_type_variation("HeadingLabel", "Label")
	t.set_font("font", "HeadingLabel", display_font(600, 1))
	t.set_font_size("font_size", "HeadingLabel", 30)
	t.set_color("font_color", "HeadingLabel", GOLD_HI if not hc else Color("#FFD48A"))
	t.set_type_variation("TitleLabel", "Label")
	t.set_font("font", "TitleLabel", display_font(700, 4))
	t.set_font_size("font_size", "TitleLabel", 64)
	t.set_color("font_color", "TitleLabel", text)
	t.set_type_variation("MutedLabel", "Label")
	t.set_color("font_color", "MutedLabel", Color(text, 0.85) if hc else Color(BONE, 0.72))
	t.set_font_size("font_size", "MutedLabel", 16)
	t.set_type_variation("SmallLabel", "Label")
	t.set_font_size("font_size", "SmallLabel", 15)

	# Buttons: a dark worn inset; hover warms it, press paints an ochre stroke, focus draws the gold rim.
	t.set_font("font", "Button", display_font(500, 1))
	t.set_font_size("font_size", "Button", 18)
	t.set_stylebox("normal", "Button", cell_box(Color(1, 1, 1, 0.95 if not hc else 1.0), 14.0))
	t.set_stylebox("hover", "Button", cell_box(Color(1.5, 1.3, 1.1), 14.0))
	t.set_stylebox("pressed", "Button", stroke_box(GOLD, 18.0, 8.0))
	t.set_stylebox("hover_pressed", "Button", stroke_box(GOLD_HI, 18.0, 8.0))
	t.set_stylebox("focus", "Button", rim_box(GOLD_HI))
	t.set_stylebox("disabled", "Button", cell_box(Color(1, 1, 1, 0.45), 14.0))
	t.set_color("font_color", "Button", text)
	t.set_color("font_hover_color", "Button", GOLD_HI)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_hover_pressed_color", "Button", INK)
	t.set_color("font_focus_color", "Button", BONE_HI)
	t.set_color("font_disabled_color", "Button", Color(text, 0.35))
	t.set_color("icon_hover_color", "Button", GOLD_HI)
	# Big menu rows: plain text; a dark stroke slides in behind on hover / focus.
	t.set_type_variation("MenuButtonBig", "Button")
	t.set_font("font", "MenuButtonBig", display_font(500, 2))
	t.set_font_size("font_size", "MenuButtonBig", 24)
	t.set_stylebox("normal", "MenuButtonBig", flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, 22.0))
	t.set_stylebox("hover", "MenuButtonBig", stroke_box(Color(0.05, 0.035, 0.025, 0.92), 26.0, 8.0))
	t.set_stylebox("focus", "MenuButtonBig", stroke_box(Color(0.05, 0.035, 0.025, 0.7), 26.0, 8.0))
	t.set_stylebox("pressed", "MenuButtonBig", stroke_box(GOLD, 26.0, 8.0))
	t.set_stylebox("hover_pressed", "MenuButtonBig", stroke_box(GOLD, 26.0, 8.0))
	t.set_stylebox("disabled", "MenuButtonBig", flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, 22.0))

	for type in ["PanelContainer", "Panel"]:
		t.set_stylebox("panel", type, slab_box(26.0) as StyleBox if not hc else panel_style(bg_a) as StyleBox)
	t.set_stylebox("panel", "TooltipPanel", flat(Color(INK, 0.97), Color(GOLD, 0.5), 1, 3, 12.0))
	t.set_color("font_color", "TooltipLabel", text)
	t.set_font_size("font_size", "TooltipLabel", 16)

	t.set_stylebox("background", "ProgressBar", flat(Color(0, 0, 0, 0.45), Color(BONE, 0.1), 1, 2, 0.0))
	t.set_stylebox("fill", "ProgressBar", flat(GOLD, Color.TRANSPARENT, 0, 2, 0.0))
	t.set_color("font_color", "ProgressBar", text)

	t.set_stylebox("slider", "HSlider", flat(Color(0, 0, 0, 0.5), Color(BONE, 0.15), 1, 2, 3.0))
	t.set_stylebox("grabber_area", "HSlider", flat(Color(OCHRE, 0.8), Color.TRANSPARENT, 0, 2, 3.0))
	t.set_stylebox("grabber_area_highlight", "HSlider", flat(OCHRE, Color.TRANSPARENT, 0, 2, 3.0))

	t.set_color("font_color", "CheckBox", text)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_pressed_color", "CheckBox", text)
	t.set_color("font_focus_color", "CheckBox", text)
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		t.set_stylebox(st, "CheckBox", flat(Color(PINE, 0.35) if st.begins_with("hover") else Color.TRANSPARENT,
			Color(OCHRE, 0.8) if st == "focus" else Color.TRANSPARENT, 1 if st == "focus" else 0, 3, 8.0))

	t.set_stylebox("panel", "TabContainer", panel_style(0.0))
	t.set_stylebox("tab_selected", "TabContainer", flat(Color(PINE, 0.9), OCHRE, 1, 3, 14.0))
	t.set_stylebox("tab_unselected", "TabContainer", flat(Color(CHARCOAL, 0.6), Color(BONE, 0.1), 1, 3, 14.0))
	t.set_stylebox("tab_hovered", "TabContainer", flat(Color(PINE, 0.6), Color(OCHRE, 0.6), 1, 3, 14.0))
	t.set_stylebox("tab_focus", "TabContainer", flat(Color.TRANSPARENT, OCHRE, 2, 3, 14.0))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", Color(text, 0.7))
	t.set_color("font_hovered_color", "TabContainer", text)

	t.set_stylebox("normal", "OptionButton", flat(Color(CHARCOAL, 0.7), Color(BONE, 0.15), 1, 3, 12.0))
	t.set_stylebox("hover", "OptionButton", flat(Color(PINE, 0.8), OCHRE, 1, 3, 12.0))
	t.set_stylebox("focus", "OptionButton", flat(Color.TRANSPARENT, OCHRE, 2, 3, 12.0))
	t.set_stylebox("pressed", "OptionButton", flat(Color(PINE, 0.9), OCHRE, 1, 3, 12.0))
	t.set_stylebox("panel", "PopupMenu", flat(Color(CHARCOAL, 0.98), Color(OCHRE, 0.4), 1, 3, 8.0))
	t.set_stylebox("hover", "PopupMenu", flat(Color(PINE, 0.9), Color.TRANSPARENT, 0, 2, 8.0))
	t.set_color("font_color", "PopupMenu", text)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)

	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	# a thin bar that keeps its distance from what it scrolls
	for part: Array in [["scroll", Color(0, 0, 0, 0.35)], ["grabber", Color(BONE, 0.35)], ["grabber_highlight", GOLD], ["grabber_pressed", GOLD_HI]]:
		var rail := flat(part[1], Color.TRANSPARENT, 0, 2, 0.0)
		rail.content_margin_left = 9
		rail.content_margin_right = 9
		rail.expand_margin_left = -12
		t.set_stylebox(part[0], "VScrollBar", rail)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 10)
	t.set_stylebox("separator", "HSeparator", flat(Color(OCHRE, 0.25), Color.TRANSPARENT, 0, 0, 0.0))
	return t


## Keep the full menu within the viewport when HUD magnification reduces logical space.
static func fit_canvas(canvas: Control, available: Vector2) -> void:
	if available.x < 1.0 or available.y < 1.0:
		return
	var k := minf(1.0, minf(available.x / 1520.0, available.y / 880.0))
	canvas.scale = Vector2.ONE * k
	canvas.offset_right = available.x / k - available.x
	canvas.offset_bottom = available.y / k - available.y


## Fade overlays, including when the scene tree is paused. A screen opened again while it still fades out stays open.
static func show_animated(c: Control, visible: bool) -> Tween:
	if c.has_meta("fade"):
		var old: Tween = c.get_meta("fade")
		if old and old.is_valid():
			old.kill()
	var tw := c.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	c.set_meta("fade", tw)
	if visible:
		c.visible = true
		c.modulate.a = 0.0
		tw.tween_property(c, "modulate:a", 1.0, ANIM).set_trans(Tween.TRANS_SINE)
	else:
		tw.tween_property(c, "modulate:a", 0.0, ANIM * 0.8).set_trans(Tween.TRANS_SINE)
		tw.tween_callback(func() -> void: c.visible = false)
	return tw


## The head of a page: its name, a line under it, a stroke of paint. Add more to the returned row, on the right.
static func page_head(parent: Container, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	var t := caption(title.to_upper(), 32, GOLD_HI, 600, 2)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(t)
	parent.add_child(paint_rule(5.0, Color(GOLD, 0.75)))
	return row


static func paint_rule(height: float = 4.0, color: Color = Color(BONE, 0.2)) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex("Stroke")
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.custom_minimum_size.y = height
	r.modulate = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A picture that fits its box and lets the mouse through.
static func picture(t: Texture2D, px: float, line_icon := false) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED if line_icon else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## The one thing a page is for: a bone-pale stroke with dark letters.
static func main_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 56)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_ALL
	for look: Array in [["normal", Color("#E6D7B8")], ["hover", Color("#FFF0D2")], ["pressed", GOLD], ["hover_pressed", GOLD],
			["disabled", Color(0.42, 0.36, 0.28, 0.6)]]:
		b.add_theme_stylebox_override(look[0], stroke_box(look[1], 24.0, 10.0))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, INK)
	b.add_theme_color_override("font_disabled_color", Color(BONE, 0.45))
	b.add_theme_constant_override("outline_size", 0)
	b.add_theme_font_override("font", display_font(600, 2))
	b.add_theme_font_size_override("font_size", 24)
	return b


## A tab in a strip: icon and word; the chosen one lies on a stroke of ochre. count > 0 is shown after the word.
static func paint_tab(b: Button, icon_name: String, text: String, on: bool, count := 0) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = text + ("   %d" % count if count > 0 else "")
	b.add_theme_font_override("font", display_font(500, 1))
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_constant_override("h_separation", 9)
	b.add_theme_constant_override("outline_size", 0)
	var ink := INK if on else BONE
	var idle := cell_box(Color(1, 1, 1, 0.75), 16.0)
	idle.content_margin_top = 8
	idle.content_margin_bottom = 8
	var sel := stroke_box(GOLD, 16.0, 8.0)
	sel.expand_margin_left = 6  # its dry end runs out past the word
	sel.expand_margin_right = 14
	var hov := cell_box(Color(1.5, 1.3, 1.1), 16.0)
	hov.content_margin_top = 8
	hov.content_margin_bottom = 8
	for st in ["normal", "pressed", "focus", "disabled", "hover_pressed"]:
		b.add_theme_stylebox_override(st, sel if on else (StyleBoxEmpty.new() as StyleBox if st == "focus" else idle as StyleBox))
	b.add_theme_stylebox_override("hover", sel if on else hov as StyleBox)
	for c in ["font_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, ink)
	b.add_theme_color_override("font_hover_color", ink if on else GOLD_HI)
	b.add_theme_color_override("icon_hover_color", Color.WHITE)
	b.icon = icon(icon_name, ink if on else Color(BONE, 0.85), 20)


static func label(text: String, variation: String = "") -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	return l


static func button(text: String, cb: Callable, variation: String = "") -> Button:
	var b := Button.new()
	b.text = text
	if variation != "":
		b.theme_type_variation = variation
	b.pressed.connect(cb)
	b.pressed.connect(Sfx.ui_click)
	b.focus_mode = Control.FOCUS_ALL
	return b


## A menu line like the start screen: an icon, a title, an optional second line. Gold when it is the main action.
class Row extends Button:
	var icon_name := ""
	var row_title := ""
	var subtitle := ""
	var primary := false
	var home := false
	var _motion: Tween
	var _content: HBoxContainer
	var _icon: TextureRect
	var _title: Label
	var _sub: Label

	func _ready() -> void:
		focus_mode = Control.FOCUS_ALL
		custom_minimum_size.y = (74 if primary else 56) if home else 60
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_content = h
		h.offset_left = 22
		h.offset_right = -14
		h.add_theme_constant_override("separation", 14)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(h)
		_icon = TextureRect.new()
		_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		_icon.custom_minimum_size = Vector2(28, 0)
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(_icon)
		var v := VBoxContainer.new()
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", -2)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(v)
		_title = UITheme.caption(row_title.to_upper(), (26 if primary else 22) if home else 21, UITheme.BONE, 600, 2)
		_title.add_theme_constant_override("outline_size", 0)
		_title.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		v.add_child(_title)
		if subtitle != "":
			_sub = UITheme.caption(subtitle, 14, Color(UITheme.BONE, 0.75), 400)
			_sub.add_theme_constant_override("outline_size", 0)
			_sub.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
			v.add_child(_sub)
		mouse_entered.connect(_paint)
		mouse_exited.connect(_paint)
		focus_entered.connect(_paint)
		focus_exited.connect(_paint)
		_paint()

	func _paint() -> void:
		var hot := (is_hovered() or has_focus()) and not disabled
		if _motion:
			_motion.kill()
		var inset := 36.0 if hot else 22.0
		if Settings.get_value("accessibility", "reduce_motion"):
			_content.offset_left = inset
		else:
			_motion = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_motion.tween_property(_content, "offset_left", inset, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		queue_redraw()
		var ink := UITheme.INK if hot else (Color(UITheme.BONE, 0.48) if disabled else (UITheme.GOLD_HI if primary else UITheme.BONE_HI))
		_title.add_theme_color_override("font_color", ink)
		if _sub:
			_sub.add_theme_color_override("font_color", Color(ink, 0.78))
		_icon.texture = UITheme.icon(icon_name, ink, 25)

	func _draw() -> void:
		var hot := (is_hovered() or has_focus()) and not disabled
		var w := size.x
		var h := size.y
		if hot:
			var points := PackedVector2Array([Vector2(0, 2), Vector2(w - 16, 2), Vector2(w, h * 0.5),
				Vector2(w - 16, h - 2), Vector2(0, h - 2), Vector2(6, h * 0.5)])
			draw_colored_polygon(points, UITheme.GOLD if is_pressed() else UITheme.GOLD_HI)
			draw_texture_rect(UITheme.tex("Stroke"), Rect2(6, 2, w - 28, h - 4), false, Color(UITheme.GOLD, 0.52))
			var c := Vector2(w - 32, h * 0.5)
			draw_polyline(PackedVector2Array([c + Vector2(-5,-7), c + Vector2(2,0), c + Vector2(-5,7)]), UITheme.INK, 2.5, true)
		else:
			draw_line(Vector2(18, h), Vector2(w - 34, h), Color(UITheme.BONE, 0.12), 1.0)
			if primary:
				draw_rect(Rect2(2, 7, 3, h - 14), UITheme.GOLD)


static func bar(color: Color, min_h: float = 8.0) -> ProgressBar:
	var p := ProgressBar.new()
	p.show_percentage = false
	p.max_value = 100.0
	p.custom_minimum_size.y = min_h
	p.add_theme_stylebox_override("fill", flat(color, Color.TRANSPARENT, 0, 2, 0.0))
	return p
