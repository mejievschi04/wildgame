class_name VitalGauge
extends Control
## A painted groove: dark hide track, a brush of colour, an icon at the left.
## Used for the body's four needs and for any small meter (a hold, a tool's wear, a recipe's stock).

var ratio := 1.0:
	set(v):
		v = clampf(v, 0.0, 1.0)
		if is_equal_approx(v, ratio):
			return
		ratio = v
		queue_redraw()
## A lighter reach past `ratio`: what a meal or a bandage would add, drawn behind the solid fill.
var extra := 0.0:
	set(v):
		v = clampf(v, 0.0, 1.0)
		if is_equal_approx(v, extra):
			return
		extra = v
		queue_redraw()
var fill := Color("#B75C4A")
var icon_name := ""
var show_icon := true
var hud_meter := false
var dial := false
## Points written at the right of the groove ("42" or "+28"). Empty keeps the quiet HUD look.
var readout := "":
	set(v):
		if v == readout:
			return
		readout = v
		queue_redraw()
## Below this the icon takes the fill colour and the number is written, so a low need reads without a caption.
const LOW := 0.3


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw_hud() -> void:
	var col := fill if ratio >= LOW else UITheme.DANGER
	var font := UITheme.display_font(600)
	if dial:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 4.0
		draw_circle(c, r + 3, Color(UITheme.INK, 0.86), true, -1, true)
		draw_arc(c, r, 0, TAU, 48, Color(UITheme.BONE, 0.24), 3.5, true)
		if ratio > 0.0:
			draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * ratio, 48, col, 3.5, true)
		draw_texture(UITheme.icon(icon_name, col, 20), c - Vector2(10, 18))
		draw_string(font, c + Vector2(-20, 16), readout, HORIZONTAL_ALIGNMENT_CENTER, 40, 15, UITheme.BONE_HI)
		return
	var hp := icon_name == "health"
	var mid := size.y * 0.5
	var h := 13.0 if hp else 7.0
	var w := size.x - 73.0
	draw_texture(UITheme.icon(icon_name, col, 22), Vector2(0, mid - 11))
	var segments := 5 if hp else 1
	var step := w / segments
	for i in segments:
		var x := 30.0 + i * step
		var span := step - 3.0
		var frac := clampf(ratio * segments - i, 0.0, 1.0)
		for layer in 2:
			var length_px := span * (frac if layer else 1.0)
			if length_px < 0.5:
				continue
			var a := Vector2(x, mid + h * 0.5)
			var b := Vector2(x + 4.0, mid - h * 0.5)
			var reach := Vector2(length_px, 0)
			draw_colored_polygon(PackedVector2Array([a, b, b + reach, a + reach]), col if layer else Color(UITheme.BONE, 0.18))
	draw_string(font, Vector2(size.x - 36, mid + 7), readout, HORIZONTAL_ALIGNMENT_RIGHT, 36, 19, UITheme.BONE_HI)


func _draw() -> void:
	if hud_meter:
		_draw_hud()
		return
	var icon_w := 0.0
	if show_icon and icon_name != "":
		var ink := fill if ratio < LOW else UITheme.BONE_HI
		var ic := UITheme.icon(icon_name, ink, int(size.y))
		draw_texture_rect(ic, Rect2(Vector2.ZERO, Vector2(size.y, size.y)), false)
		icon_w = size.y + 8.0
	var num_w := 0.0
	var font := UITheme.display_font(600)
	if readout != "":
		num_w = font.get_string_size(readout, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 10.0
	var track := Rect2(Vector2(icon_w, size.y * 0.22), Vector2(maxf(size.x - icon_w - num_w, 4.0), size.y * 0.56))
	_shape(self, track, Color(0.05, 0.035, 0.022, 0.88))
	draw_rect(Rect2(track.position, Vector2(track.size.x, 1.0)), Color(UITheme.BONE, 0.22))
	if extra > 0.01:
		paint_fill(self, track, minf(ratio + extra, 1.0), fill.lerp(Color.WHITE, 0.42))
	paint_fill(self, track, ratio, fill)
	if readout != "":
		var at := Vector2(track.end.x + 8.0, track.position.y + track.size.y * 0.5 + 5.0)
		draw_string(font, at + Vector2(1, 1), readout, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.05, 0.03, 0.02, 0.8))
		draw_string(font, at, readout, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.BONE_HI)
	elif ratio < LOW and track.size.x > 64.0:
		var n := str(roundi(ratio * 100.0))
		var sz := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
		var at2 := track.position + Vector2(track.size.x - sz.x - 6.0, track.size.y * 0.5 + 5.0)
		draw_string(font, at2 + Vector2(1, 1), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.05, 0.03, 0.02, 0.8))
		draw_string(font, at2, n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.BONE_HI)


## A rounded groove of `frac` filled with `color`, drawn on any canvas.
static func capsule(canvas: CanvasItem, rect: Rect2, frac: float, color: Color) -> void:
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	_shape(canvas, rect, Color(0.05, 0.035, 0.022, 0.88))
	canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 1.0)), Color(UITheme.BONE, 0.22))
	paint_fill(canvas, rect, frac, color)


## The coloured reach of a groove, without the dark track under it.
static func paint_fill(canvas: CanvasItem, rect: Rect2, frac: float, color: Color) -> void:
	var f := clampf(frac, 0.0, 1.0)
	if f <= 0.01 or rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	var fw := maxf(rect.size.y, rect.size.x * f)
	var inner := Rect2(rect.position, Vector2(minf(fw, rect.size.x), rect.size.y))
	_shape(canvas, inner, color)
	var lit := Rect2(inner.position + Vector2(inner.size.y * 0.5, 1.0),
		Vector2(maxf(inner.size.x - inner.size.y, 0.0), inner.size.y * 0.34))
	if lit.size.x > 1.0:
		canvas.draw_rect(lit, Color(1.0, 0.96, 0.88, 0.32))


static func _shape(canvas: CanvasItem, rect: Rect2, color: Color) -> void:
	var rad := rect.size.y * 0.5
	canvas.draw_circle(rect.position + Vector2(rad, rad), rad, color)
	canvas.draw_circle(rect.end - Vector2(rad, rad), rad, color)
	if rect.size.x > rect.size.y + 0.5:
		canvas.draw_rect(Rect2(rect.position + Vector2(rad, 0.0), Vector2(rect.size.x - rect.size.y, rect.size.y)), color)


## The four needs, with the number on each groove, and a line for rest, cold and wounds.
## `preview` paints a lighter reach for what the recipe in hand would give.
class Plate extends PanelContainer:
	var player: Player
	var _health: VitalGauge
	var _stamina: VitalGauge
	var _hunger: VitalGauge
	var _thirst: VitalGauge
	var _note: Label
	var _food := 0.0
	var _water := 0.0
	var _heal := 0.0
	var _sig := ""
	## One row, for the build ring, so the piece text underneath still has room.
	var compact := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pad := 8.0 if compact else 12.0
		add_theme_stylebox_override("panel", UITheme.flat(Color(0.06, 0.045, 0.03, 0.82), Color(UITheme.OCHRE, 0.38), 1, 2, pad))
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4 if compact else 6)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(box)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10 if compact else 14)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(top)
		_health = _gauge(top, "health", UITheme.DANGER, "STAT_HEALTH")
		_stamina = _gauge(top, "stamina", UITheme.BONE_HI, "STAT_STAMINA")
		var row := top if compact else HBoxContainer.new()
		if not compact:
			row.add_theme_constant_override("separation", 14)
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(row)
		_hunger = _gauge(row, "hunger", UITheme.OCHRE, "STAT_HUNGER")
		_thirst = _gauge(row, "thirst", UITheme.WATER, "STAT_THIRST")
		_note = UITheme.caption("", 13 if compact else 14, Color(UITheme.BONE, 0.78), 400)
		_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if compact else HORIZONTAL_ALIGNMENT_LEFT
		box.add_child(_note)

	func preview(food: float, water: float, heal: float) -> void:
		if is_equal_approx(food, _food) and is_equal_approx(water, _water) and is_equal_approx(heal, _heal):
			return
		_food = food
		_water = water
		_heal = heal
		_sig = ""

	func _process(_delta: float) -> void:
		if player == null or not is_visible_in_tree():
			return
		var s := player.stats
		var bits := 0
		for i in HUD.CONDITION_KEYS.size():
			if s.has_condition(HUD.CONDITION_KEYS[i]):
				bits |= 1 << i
		var sig := "%d|%d|%d|%d|%d|%d|%d|%d|%.0f|%.0f|%.0f" % [
			roundi(s.health), roundi(s.stamina), roundi(s.hunger), roundi(s.thirst),
			roundi(s.rest), int(s.body_temp * 10.0), int(s.last_effective_temp), bits, _food, _water, _heal]
		if sig == _sig:
			return
		_sig = sig
		_apply(_health, s.health / SurvivalStats.MAX, _heal / SurvivalStats.MAX, s.health, _heal)
		_apply(_stamina, s.stamina / maxf(s.max_stamina(), 1.0), 0.0, s.stamina, 0.0)
		_apply(_hunger, s.hunger / SurvivalStats.MAX, _food / SurvivalStats.MAX, s.hunger, _food)
		_apply(_thirst, s.thirst / SurvivalStats.MAX, _water / SurvivalStats.MAX, s.thirst, _water)
		var parts := PackedStringArray(["%s %d" % [Loc.t("STAT_REST"), roundi(s.rest)]])
		var feels_cold := s.last_effective_temp < 8.0
		if s.body_temp < 36.5 or s.body_temp > 37.6 or feels_cold:
			var temp_key := "HUD_COLD" if (s.body_temp < 37.0 or feels_cold) else "HUD_HOT"
			parts.append(Loc.t(temp_key, {"t": "%.1f" % s.body_temp}))
		var hurt := false
		for c: StringName in HUD.CONDITION_KEYS:
			if s.has_condition(c):
				hurt = true
				parts.append(Loc.t("COND_%s" % String(c).to_upper()))
		if player.inventory.is_overweight():
			parts.append(Loc.t("HUD_OVERWEIGHT"))
		_note.text = " · ".join(parts)
		_note.add_theme_color_override("font_color", UITheme.BAD if hurt else Color(UITheme.BONE, 0.78))

	func _gauge(row: HBoxContainer, icon: String, color: Color, key: String) -> VitalGauge:
		var g := VitalGauge.new()
		g.icon_name = icon
		g.fill = color
		g.tooltip_text = Loc.t(key)
		g.mouse_filter = Control.MOUSE_FILTER_STOP
		g.custom_minimum_size = Vector2(70 if compact else 120, 22 if compact else 26)
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(g)
		return g

	func _apply(g: VitalGauge, ratio: float, extra: float, now: float, add: float) -> void:
		g.ratio = ratio
		g.extra = extra
		g.readout = "%d+%d" % [roundi(now), roundi(add)] if add > 0.5 else str(roundi(now))


## The same hide shield the inventory wears: health, hunger, thirst and stamina around a handprint.
class Ring extends Control:
	var stats: SurvivalStats
	var _last_values := PackedInt32Array()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _process(_delta: float) -> void:
		if not is_visible_in_tree():
			return
		if stats:
			var values := PackedInt32Array([roundi(stats.health), roundi(stats.hunger), roundi(stats.thirst), roundi(stats.stamina), roundi(stats.max_stamina())])
			if values == _last_values:
				return
			_last_values = values
			queue_redraw()
			tooltip_text = "%s %d · %s %d · %s %d · %s %d" % [Loc.t("STAT_HEALTH"), roundi(stats.health),
				Loc.t("STAT_HUNGER"), roundi(stats.hunger), Loc.t("STAT_THIRST"), roundi(stats.thirst),
				Loc.t("STAT_STAMINA"), roundi(stats.stamina)]

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.36
		draw_circle(c, r + 22.0, UITheme.INK)
		draw_arc(c, r + 22.0, 0, TAU, 72, Color(UITheme.GOLD, 0.4), 2.0, true)
		draw_arc(c, r + 16.0, 0, TAU, 72, Color(UITheme.OCHRE, 0.75), 1.4, true)
		var parts := [
			["health", -PI * 0.5, UITheme.DANGER, 1.0],
			["hunger", 0.0, UITheme.OCHRE, 1.0],
			["thirst", PI * 0.5, UITheme.WATER, 1.0],
			["stamina", PI, UITheme.BONE_HI, 1.0],
		]
		if stats:
			parts[0][3] = stats.health / SurvivalStats.MAX
			parts[1][3] = stats.hunger / SurvivalStats.MAX
			parts[2][3] = stats.thirst / SurvivalStats.MAX
			parts[3][3] = stats.stamina / maxf(stats.max_stamina(), 1.0)
		var half := TAU / 8.0 - 0.12
		for p: Array in parts:
			var mid: float = p[1]
			var col: Color = p[2]
			draw_arc(c, r, mid - half, mid + half, 28, Color(0.04, 0.028, 0.018, 0.9), 11.0, true)
			var span := clampf(float(p[3]), 0.0, 1.0) * half * 2.0
			if span > 0.02:
				draw_arc(c, r, mid - half, mid - half + span, 28, col, 8.0, true)
				var tip := c + Vector2(cos(mid - half + span), sin(mid - half + span)) * r
				draw_circle(tip, 4.0, col.lightened(0.25))
			var at := c + Vector2(cos(mid), sin(mid)) * (r + 14.0)
			var low := float(p[3]) < 0.3
			var ic := UITheme.icon(str(p[0]), col if low else UITheme.BONE_HI, 15)
			draw_texture(ic, at - ic.get_size() * 0.5)
		var inner := r - 30.0
		for i in parts.size():
			var p: Array = parts[i]
			var angle: float = p[1]
			var pos := c + Vector2(cos(angle), sin(angle)) * (r - 18.0)
			draw_string(UITheme.display_font(600), pos + Vector2(-18, 5), str(_last_values[i] if _last_values.size() > i else 100), HORIZONTAL_ALIGNMENT_CENTER, 36, 15, p[2])
		draw_circle(c, inner, UITheme.CHARCOAL)
		draw_arc(c, inner, 0, TAU, 48, Color(UITheme.GOLD, 0.45), 1.4, true)
		var hand := UITheme.tex("Hand")
		var hs := Vector2(inner, inner) * 1.55
		draw_texture_rect(hand, Rect2(c - hs * 0.5, hs), false, Color("#E8DCC4", 0.55))
