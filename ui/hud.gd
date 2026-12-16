class_name HUD
extends Control
## Restrained HUD (GDD §12): 4 permanent indicators bottom-left (health, stamina, satiety, hydration);
## temperature/rest/conditions/weight appear only when relevant; minimal reticle; prompts only on interaction.

const CONDITION_KEYS := [&"hypothermia", &"overheat", &"bleeding", &"food_poisoning", &"illness", &"fracture", &"wet"]
const TOAST_TIME := 3.2
const MAX_TOASTS := 5
## Camp markers: your own fires get a flame + distance on screen once you are this far from them.
const MARKER_MIN_DIST := 18.0
const MAX_MARKERS := 3

## Set while a full-screen menu (inventory / craft) covers the game.
var suppressed := false
var player: Player

var _health: VitalGauge
var _stamina: VitalGauge
var _hunger: VitalGauge
var _thirst: VitalGauge
var _context_box: VBoxContainer
var _temp_label: Label
var _rest_label: Label
var _weight_label: Label
var _cond_label: Label
var _armor_label: Label
var _reticle: Control
var _markers: Control
var _reticle_hold := -1.0
var _reticle_draw := -1.0
var _reticle_aw := -1.0
var _reticle_target: Object = null
var _reticle_flags := -1
var _mark_fires: Array[Campfire] = []
var _mark_t := 0.0
var _marks_on := true
var _ctx_key := ""
var _eq_key := ""
var _prompt_idle := false
var _vig_s := -1.0
var _vig_cold := false
var _prompt_box: VBoxContainer
var _target_label: Label
var _status_label: Label
var _option_rows: Array[HBoxContainer] = []
var _hold_bar: VitalGauge
# Equipped weapon (bottom right, Far Cry Primal style): no hotbar, the weapon wheel picks what you hold.
var _eq_box: Control
var _eq_icon: TextureRect
var _eq_name: Label
var _eq_sub: Label
var _eq_bar: VitalGauge
var _eq_hint: Label
var _toasts: VBoxContainer
var _vignette: ColorRect
var _fade: ColorRect
var _build_box: VBoxContainer
var _radar: Minimap
var _caption: Label
var _build_title: Label
var _build_info: Label
var _build_keys: Label
var _days_plate: PanelContainer
var _day_title: Label
var _story_row: Label
var _day_rows: Array[Label] = []
var _days_t := 0.0
const _DAY_STEPS := ["gather", "knife", "fire", "skin", "shelter"]
const _WEEK_STEPS := ["cure", "fish", "plant", "sleep", "return"]
const _HOLD_STEPS := ForestWorld.HOLD_STEPS


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	_build_vignette()
	_build_stats()
	_build_markers()
	_build_reticle()
	_build_prompt()
	_build_hotbar()
	_build_toasts()
	_build_build_hint()
	_build_days()
	_caption = UITheme.label("", "SmallLabel")
	_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_caption.offset_top = -250
	_caption.offset_bottom = -222
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_color_override("font_color", Color(UITheme.BONE, 0.9))
	_caption.modulate.a = 0.0
	add_child(_caption)
	Sfx.caption.connect(_on_caption)
	_radar = Minimap.new()
	add_child(_radar)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	Events.notify.connect(_on_notify)
	Events.item_gained.connect(_on_item_gained)
	Events.journal_added.connect(_on_journal_added)
	Events.game_saved.connect(func(_s: String) -> void: _on_notify(Loc.t("MSG_SAVED"), &"good"))
	Settings.changed.connect(func(_s: String, _k: String) -> void:
		theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast"))))


func bind(p: Player) -> void:
	player = p
	_radar.player = p
	p.slept.connect(func(_h: float) -> void: fade_flash())
	p.hurt.connect(func(_a: float) -> void: _hit_flash())


func _on_journal_added(_key: String) -> void:
	_on_notify(Loc.t("MSG_JOURNAL_UPDATED"), &"good")


func _build_vignette() -> void:
	_vignette = ColorRect.new()
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.72, 0.36, 0.29, 1.0);
uniform float strength = 0.0;
void fragment() {
	float d = distance(UV, vec2(0.5));
	float v = smoothstep(0.35, 0.78, d) * strength;
	COLOR = vec4(tint.rgb, v);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	_vignette.material = m
	add_child(_vignette)


func _build_stats() -> void:
	var plate := PanelContainer.new()
	plate.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	plate.offset_left = 212
	plate.offset_bottom = -34
	plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var skin := UITheme.flat(Color(UITheme.INK, 0.78), Color(UITheme.BONE, 0.18), 1, 2, 15)
	plate.add_theme_stylebox_override("panel", skin)
	add_child(plate)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 368
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(box)
	_context_box = VBoxContainer.new()
	_context_box.add_theme_constant_override("separation", 2)
	box.add_child(_context_box)
	_temp_label = UITheme.label("", "SmallLabel")
	_rest_label = UITheme.label("", "SmallLabel")
	_weight_label = UITheme.label("", "SmallLabel")
	_cond_label = UITheme.label("", "SmallLabel")
	_cond_label.add_theme_color_override("font_color", UITheme.DANGER.lightened(0.25))
	_armor_label = UITheme.label("", "SmallLabel")
	_armor_label.add_theme_color_override("font_color", Color(UITheme.BONE, 0.8))
	for l in [_cond_label, _temp_label, _rest_label, _weight_label, _armor_label]:
		_context_box.add_child(l)
	var meters := HBoxContainer.new()
	meters.add_theme_constant_override("separation", 12)
	box.add_child(meters)
	var bars := VBoxContainer.new()
	bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars.add_theme_constant_override("separation", 1)
	meters.add_child(bars)
	_health = _gauge(bars, "health", UITheme.DANGER, 30.0)
	_stamina = _gauge(bars, "stamina", UITheme.BONE_HI, 25.0)
	_hunger = _gauge(meters, "hunger", UITheme.OCHRE, 56.0)
	_thirst = _gauge(meters, "thirst", UITheme.WATER, 56.0)


func _gauge(parent: Container, icon: String, color: Color, h: float) -> VitalGauge:
	var g := VitalGauge.new()
	g.icon_name = icon
	g.fill = color
	g.custom_minimum_size.y = h
	g.hud_meter = true
	g.dial = icon in ["hunger", "thirst"]
	if g.dial:
		g.custom_minimum_size.x = h
		g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(g)
	return g


func _build_markers() -> void:
	_markers = Control.new()
	_markers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_markers.draw.connect(_draw_markers)
	add_child(_markers)


## Flame + distance over each of your fires (not the clans' ever-burning ones). Off screen or behind you,
## the marker sticks to the screen edge with an arrow pointing the way home. Bright when lit, ash-grey when out.
func _draw_markers() -> void:
	if player == null or player.camera == null or player.dead:
		return
	var cam: Camera3D = player.camera
	var size := _markers.size
	var centre := size * 0.5
	_draw_waypoint_marker(cam, size, centre)
	var fires: Array = []
	for f: Campfire in _mark_fires:
		if not is_instance_valid(f):
			continue
		var d := f.global_position.distance_to(player.global_position)
		if d >= MARKER_MIN_DIST:
			fires.append([d, f])
	fires.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var font := get_theme_default_font()
	for e: Array in fires.slice(0, MAX_MARKERS):
		var f: Campfire = e[1]
		var world_pos := f.global_position + Vector3.UP * 1.8
		var p := cam.unproject_position(world_pos)
		var behind := cam.is_position_behind(world_pos)
		if behind:  # behind you: bottom edge, left or right of centre depending on the side it lies
			var lp := cam.to_local(world_pos)
			p = Vector2(centre.x + clampf(lp.x / maxf(absf(lp.z), 0.1), -1.0, 1.0) * centre.x, size.y * 2.0)
		var lo := Vector2(46, 46)
		var hi := size - Vector2(46, 150)  # stay clear of the hotbar
		var at := p.clamp(lo, hi)
		var off := behind or not at.is_equal_approx(p)
		var lit := f.is_lit()
		var col := Color(1.0, 0.62, 0.25) if lit else Color(0.72, 0.7, 0.66)
		var fade := clampf((float(e[0]) - MARKER_MIN_DIST) / 12.0, 0.0, 1.0) * 0.9
		col.a = fade
		_draw_flame(at, col, lit)
		if off:
			var dir := (p - centre).normalized()
			var tip := at + dir * 24.0
			var side := Vector2(-dir.y, dir.x)
			_markers.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 10.0 + side * 6.0, tip - dir * 10.0 - side * 6.0]), col)
		var txt := Loc.t("HUD_DISTANCE", {"n": roundi(float(e[0]))})
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		_markers.draw_string(font, at + Vector2(-w * 0.5 + 1, 25), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0, 0, 0, col.a * 0.6))
		_markers.draw_string(font, at + Vector2(-w * 0.5, 24), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(UITheme.BONE, col.a))


## The waypoint set on the map: a red cross + distance, stuck to the screen edge when off screen.
## Cleared automatically when you get there.
func _draw_waypoint_marker(cam: Camera3D, size: Vector2, centre: Vector2) -> void:
	var w := player.world
	if w == null or w.waypoint == Vector3.INF:
		return
	var d := Vector2(w.waypoint.x - player.global_position.x, w.waypoint.z - player.global_position.z).length()
	if d < 6.0:
		w.waypoint = Vector3.INF
		Events.toast(Loc.t("MSG_WAYPOINT_REACHED"), &"good")
		return
	_draw_target_marker(cam, size, centre, w.waypoint + Vector3.UP * 2.0, d,
		Color(0.85, 0.2, 0.14, 0.95))


func _draw_target_marker(cam: Camera3D, size: Vector2, centre: Vector2, world_pos: Vector3,
		d: float, col: Color, objective := false) -> void:
	var p := cam.unproject_position(world_pos)
	if cam.is_position_behind(world_pos):
		var lp := cam.to_local(world_pos)
		p = Vector2(centre.x + clampf(lp.x / maxf(absf(lp.z), 0.1), -1.0, 1.0) * centre.x, size.y * 2.0)
	var at := p.clamp(Vector2(46, 46), size - Vector2(46, 150))
	_markers.draw_circle(at, 12.0, Color(0.05, 0.04, 0.03, 0.45))
	if objective:
		_markers.draw_colored_polygon(PackedVector2Array([
			at + Vector2(0, -7), at + Vector2(7, 0), at + Vector2(0, 7), at + Vector2(-7, 0),
		]), col)
	else:
		_markers.draw_line(at + Vector2(-6, -6), at + Vector2(6, 6), col, 3.0, true)
		_markers.draw_line(at + Vector2(-6, 6), at + Vector2(6, -6), col, 3.0, true)
	if not at.is_equal_approx(p):
		var dir := (p - centre).normalized()
		var tip := at + dir * 24.0
		var side := Vector2(-dir.y, dir.x)
		_markers.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 10.0 + side * 6.0, tip - dir * 10.0 - side * 6.0]), col)
	var font := get_theme_default_font()
	var txt := Loc.t("HUD_DISTANCE", {"n": roundi(d)})
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_markers.draw_string(font, at + Vector2(-tw * 0.5, 25), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(UITheme.BONE, 0.95))


func _draw_flame(at: Vector2, col: Color, lit: bool) -> void:
	var pts := PackedVector2Array()
	for i in 13:  # teardrop: round base, pointed top
		var a := TAU * i / 12.0
		var r := 7.0
		var v := Vector2(sin(a) * r, cos(a) * r)
		if v.y < 0.0:
			v = Vector2(v.x * (1.0 + v.y / r * 0.7), v.y * 2.0)
		pts.append(at + v + Vector2(0, 2))
	_markers.draw_circle(at + Vector2(0, 1), 12.0, Color(0.05, 0.04, 0.03, col.a * 0.45))
	_markers.draw_colored_polygon(pts, col)
	if lit:
		_markers.draw_circle(at + Vector2(0, 4), 3.0, Color(1.0, 0.92, 0.6, col.a))


func _build_reticle() -> void:
	_reticle = Control.new()
	_reticle.set_anchors_preset(Control.PRESET_CENTER)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.draw.connect(_draw_reticle)
	add_child(_reticle)


func _draw_reticle() -> void:
	var has_target := player != null and player.look_target != null
	var c := Color(UITheme.BONE, 0.9 if has_target else 0.55)
	_reticle.draw_circle(Vector2.ZERO, 2.2, c)
	if has_target:
		_reticle.draw_arc(Vector2.ZERO, 9.0, 0, TAU, 28, Color(UITheme.BONE, 0.35), 1.5, true)
	if player != null and player.world and player.world.wildlife:
		var aw: Dictionary = player.world.wildlife.max_awareness()
		if float(aw.value) > 0.15:
			var col := UITheme.DANGER if aw.hostile else UITheme.OCHRE
			_reticle.draw_arc(Vector2.ZERO, 18.0, PI * 1.15, PI * 1.85, 24, Color(col, clampf(float(aw.value), 0.2, 0.85)), 2.0, true)
	if player != null and player.aiming:
		_reticle.draw_line(Vector2(-6, 0), Vector2(6, 0), Color(UITheme.BONE, 0.8), 1.0)
		_reticle.draw_line(Vector2(0, -6), Vector2(0, 6), Color(UITheme.BONE, 0.8), 1.0)
	if player != null and player.drawing:  # bow draw strength; turns bright when fully drawn
		var k: float = player.draw_ratio()
		var dc := UITheme.BONE if k >= 1.0 else Color(UITheme.OCHRE, 0.8)
		_reticle.draw_arc(Vector2.ZERO, 15.0, PI / 2 - PI * 0.5 * k, PI / 2 + PI * 0.5 * k, 24, dc, 2.0, true)
	if player != null and player.hold_ratio > 0.0:
		_reticle.draw_arc(Vector2.ZERO, 12.0, -PI / 2, -PI / 2 + TAU * player.hold_ratio, 32, UITheme.OCHRE, 3.0, true)


func _build_prompt() -> void:
	_prompt_box = VBoxContainer.new()
	_prompt_box.set_anchors_preset(Control.PRESET_CENTER)
	_prompt_box.position = Vector2(-220, 34)
	_prompt_box.custom_minimum_size = Vector2(440, 0)
	_prompt_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_prompt_box.add_theme_constant_override("separation", 2)
	_prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_prompt_box)
	_target_label = UITheme.caption("", 22, UITheme.GOLD_HI, 600, 1)
	_status_label = UITheme.caption("", 16, Color(UITheme.BONE, 0.78), 400)
	for l in [_target_label, _status_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_prompt_box.add_child(l)
	for i in 3:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cap := UITheme.keycap("")
		cap.name = "key"
		var plate := UITheme.flat(Color(UITheme.INK, 0.78), UITheme.GOLD, 1, 3, 8.0)
		plate.content_margin_top = 1
		plate.content_margin_bottom = 1
		cap.add_theme_stylebox_override("panel", plate)
		var verb := UITheme.caption("", 18, UITheme.BONE, 500)
		verb.name = "verb"
		row.add_child(cap)
		row.add_child(verb)
		_prompt_box.add_child(row)
		_option_rows.append(row)
	_hold_bar = VitalGauge.new()
	_hold_bar.show_icon = false
	_hold_bar.fill = UITheme.OCHRE
	_hold_bar.custom_minimum_size = Vector2(160, 12)
	_hold_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt_box.add_child(_hold_bar)


func _build_hotbar() -> void:
	var plate := PanelContainer.new()
	plate.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	plate.offset_right = -34
	plate.offset_bottom = -34
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var skin := UITheme.flat(Color(UITheme.INK, 0.7), UITheme.OCHRE, 0, 0, 16)
	skin.border_width_right = 2
	plate.add_theme_stylebox_override("panel", skin)
	add_child(plate)
	_eq_box = VBoxContainer.new()
	_eq_box.add_theme_constant_override("separation", 3)
	_eq_box.alignment = BoxContainer.ALIGNMENT_END
	_eq_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(_eq_box)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_eq_box.add_child(row)
	var txt := VBoxContainer.new()
	txt.alignment = BoxContainer.ALIGNMENT_CENTER
	txt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(txt)
	_eq_name = UITheme.label("", "HeadingLabel")
	_eq_name.add_theme_font_size_override("font_size", 20)
	_eq_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	txt.add_child(_eq_name)
	_eq_sub = UITheme.label("", "SmallLabel")
	_eq_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	txt.add_child(_eq_sub)
	_eq_bar = VitalGauge.new()
	_eq_bar.show_icon = false
	_eq_bar.fill = UITheme.BONE
	_eq_bar.custom_minimum_size = Vector2(120, 10)
	_eq_bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	txt.add_child(_eq_bar)
	_eq_icon = TextureRect.new()
	_eq_icon.custom_minimum_size = Vector2(76, 76)
	_eq_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_eq_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_eq_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_eq_icon)
	_eq_hint = UITheme.caption("", 16, UITheme.BONE, 400)
	_eq_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_eq_box.add_child(_eq_hint)


func _update_equipped() -> void:
	var h: ItemStack = player.inventory.hand
	var id := String(h.id) if h else ""
	var dur := h.durability if h else 0
	var ammo := player.current_arrow() if h and h.id == &"bow" else &""
	var extra := player.inventory.count_of(ammo) if ammo != &"" else (player.inventory.count_of(h.id) if h else 0)
	var key := "%s|%d|%d|%s" % [id, dur, extra, ammo]
	if key == _eq_key:
		return
	_eq_key = key
	_eq_hint.text = Loc.t("HUD_WHEEL_HINT", {"key": InputSetup.label(&"weapon_wheel")})
	if h == null:
		_eq_icon.texture = null
		_eq_name.text = Loc.t("WHEEL_HANDS")
		_eq_sub.text = ""
		_eq_bar.visible = false
		_eq_box.modulate.a = 1.0
		_eq_icon.visible = false
		_eq_sub.visible = false
		return
	var d := h.get_data()
	_eq_box.modulate.a = 1.0
	_eq_icon.visible = true
	_eq_sub.visible = true
	_eq_icon.texture = AssetLib.item_icon(h.id)
	_eq_name.text = d.display_name()
	_eq_bar.visible = d.has_durability()
	if d.has_durability():
		_eq_bar.ratio = float(h.durability) / float(maxi(d.max_durability, 1))
		_eq_bar.fill = UITheme.GOOD if _eq_bar.ratio > 0.35 else UITheme.BAD
	if h.id == &"bow":
		_eq_sub.text = Loc.t("HUD_ARROW_TYPE", {"name": ItemDB.get_item(ammo).display_name(), "n": extra, "key": InputSetup.label(&"cycle_arrow")})
	else:
		var spare := player.inventory.count_of(h.id)
		_eq_sub.text = Loc.t("HUD_SPARE", {"n": spare}) if spare > 0 else ""


func _build_build_hint() -> void:
	_build_box = VBoxContainer.new()
	_build_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_build_box.offset_top = -200
	_build_box.offset_bottom = -104
	_build_box.alignment = BoxContainer.ALIGNMENT_END
	_build_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_box.add_theme_constant_override("separation", 2)
	add_child(_build_box)
	_build_title = UITheme.label("", "HeadingLabel")
	_build_title.add_theme_font_size_override("font_size", 22)
	_build_info = UITheme.label("", "SmallLabel")
	_build_keys = UITheme.label("", "MutedLabel")
	for l in [_build_title, _build_info, _build_keys]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_build_box.add_child(l)
	_build_box.visible = false


func _update_build_hint() -> void:
	var b := player.build
	if not b.active:
		if _build_box.visible:
			_build_box.visible = false
		return
	_build_box.visible = true
	_build_title.text = Loc.t("BUILD_%s" % String(b.piece_id).to_upper())
	if b.valid:
		var parts := PackedStringArray()
		var cost := ItemDB.piece_cost(b.piece_id)
		for id: StringName in cost.keys():
			parts.append("%s %d/%d" % [ItemDB.get_item(id).display_name(), mini(player.inventory.count_of(id), int(cost[id])), int(cost[id])])
		_build_info.text = Loc.t("BUILD_COST") + " " + ", ".join(parts)
		_build_info.add_theme_color_override("font_color", UITheme.BONE)
	else:
		_build_info.text = b.reason
		_build_info.add_theme_color_override("font_color", UITheme.DANGER.lightened(0.3))
	_build_keys.text = Loc.t("HINT_BUILD_MODE", {
		"place": InputSetup.label(&"primary_action"), "rotate": InputSetup.label(&"alt_interact"),
		"snap": InputSetup.label(&"toggle_snap"), "snapstate": Loc.t("BUILD_SNAP_ON" if b.snap else "BUILD_SNAP_OFF"),
		"cancel": InputSetup.label(&"secondary_action")})


func _build_toasts() -> void:
	_toasts = VBoxContainer.new()
	_toasts.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toasts.position = Vector2(-28, 28)
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)


func _on_item_gained(id: StringName, count: int) -> void:
	var d := ItemDB.get_item(id)
	if d:
		_on_notify("+%d  %s" % [count, d.display_name()], &"good")


func _on_notify(text: String, kind: StringName) -> void:
	var panel := PanelContainer.new()
	var ink := UITheme.BONE
	match kind:
		&"danger": ink = UITheme.DANGER.lightened(0.35)
		&"warn": ink = UITheme.OCHRE.lightened(0.15)
		&"good": ink = UITheme.GOLD_HI
	panel.add_theme_stylebox_override("panel", UITheme.cell_box(Color(1, 1, 1, 0.96), 12.0))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UITheme.caption(text, 16, ink, 500)
	panel.add_child(l)
	_toasts.add_child(panel)
	while _toasts.get_child_count() > MAX_TOASTS:
		_toasts.get_child(0).free()
	panel.modulate.a = 0.0
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, UITheme.ANIM)
	tw.tween_interval(TOAST_TIME)
	tw.tween_property(panel, "modulate:a", 0.0, 0.4)
	tw.tween_callback(panel.queue_free)


func _on_caption(text: String) -> void:
	_caption.text = text
	var tw := _caption.create_tween()
	_caption.modulate.a = 1.0
	tw.tween_interval(2.2)
	tw.tween_property(_caption, "modulate:a", 0.0, 0.4)


func _hit_flash() -> void:
	var m := _vignette.material as ShaderMaterial
	m.set_shader_parameter("tint", UITheme.DANGER)
	m.set_shader_parameter("strength", 0.9)
	_hit_t = 0.35


var _hit_t := 0.0


func fade_flash() -> void:
	_fade.color.a = 1.0
	var tw := create_tween()
	tw.tween_interval(0.35)
	tw.tween_property(_fade, "color:a", 0.0, 1.2)


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"hud", int(Time.get_ticks_usec() - t0))


func _build_days() -> void:
	_days_plate = PanelContainer.new()
	_days_plate.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_days_plate.position = Vector2(32, 30)
	_days_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var skin := UITheme.flat(Color(UITheme.INK, 0.68), UITheme.GOLD, 0, 0, 18)
	skin.border_width_left = 3
	_days_plate.add_theme_stylebox_override("panel", skin)
	add_child(_days_plate)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 1)
	_days_plate.add_child(box)
	_day_title = UITheme.caption(Loc.t("DAY_HEADER"), 20, UITheme.GOLD_HI, 600, 2)
	_day_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_day_title)
	_story_row = UITheme.caption("", 17, UITheme.BONE_HI, 500, 1)
	_story_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_story_row.visible = false
	box.add_child(_story_row)
	for i in _DAY_STEPS.size():
		var row := UITheme.caption("", 16, Color(UITheme.BONE, 0.88), 400)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(row)
		_day_rows.append(row)


func _player_built(id: String) -> bool:
	return id.begins_with("s_")


## The third tier's steps that are seen from the pack and the camp (the cave and the raid mark themselves).
func _check_hold(w: ForestWorld, inv: Inventory) -> void:
	if not w.days_done.has("armor") and inv.armor() > 0.0:
		w.mark_day("armor")
	if not w.days_done.has("bow") and (inv.count_of(&"bow") > 0 or (inv.hand and inv.hand.id == &"bow")):
		var arrows := 0
		for id: StringName in Player.ARROW_TYPES:
			arrows += inv.count_of(id)
		if arrows >= 5:
			w.mark_day("bow")
	if not w.days_done.has("wall"):
		var n := 0
		for p: BuildingPiece in get_tree().get_nodes_in_group("building"):
			if p.built and _player_built(p.structure_id) and p.piece_id in [&"palisade", &"defensive_spikes"]:
				n += 1
		if n >= 4:
			w.mark_day("wall")


func _update_days() -> void:
	if _days_plate == null or player == null or player.world == null:
		return
	var w := player.world
	var inv: Inventory = player.inventory
	if not w.days_done.has("gather") and inv.count_of(&"stick") >= 6 and inv.count_of(&"fiber") >= 4 and inv.count_of(&"stone") >= 2:
		w.mark_day("gather")
	if not w.days_done.has("knife") and inv.has_tag(&"tool_knife"):
		w.mark_day("knife")
	# Clan fires burn on their own. Only a fire the player laid counts.
	if not w.days_done.has("fire"):
		for f: Campfire in get_tree().get_nodes_in_group("campfire"):
			if f.is_lit() and not f.eternal and _player_built(f.structure_id):
				w.mark_day("fire")
				break
	if not w.days_done.has("shelter"):
		for n: Node in get_tree().get_nodes_in_group("structure"):
			if str(n.get("structure_type")) == "bed" and _player_built(str(n.get("structure_id"))):
				w.mark_day("shelter")
				break
		if not w.days_done.has("shelter"):
			for p: BuildingPiece in get_tree().get_nodes_in_group("building"):
				if p.built and _player_built(p.structure_id) and p.piece_id in [&"hut", &"house", &"longhouse", &"canopy", &"lookout"]:
					w.mark_day("shelter")
					break
	var opening := not w.first_days_done()
	if not opening:
		w.note_return(player.global_position)
	var holding := not opening and w.week_done()
	if holding:
		_check_hold(w, inv)
	var steps: Array = _DAY_STEPS if opening else (_HOLD_STEPS if holding else _WEEK_STEPS)
	var prefix := "DAY_" if opening else ("HOLD_" if holding else "WEEK_")
	_day_title.text = Loc.t("DAY_HEADER" if opening else ("HOLD_HEADER" if holding else "WEEK_HEADER")).to_upper()
	var story := story_line(w)
	_story_row.visible = story != ""
	_story_row.text = story
	var left: PackedStringArray = []
	for id: String in steps:
		if not w.days_done.has(id):
			left.append(id)
	_days_plate.visible = (not left.is_empty() or story != "") and not suppressed
	for i in _day_rows.size():
		if i < left.size():
			_day_rows[i].text = "›    " + Loc.t("%s%s" % [prefix, left[i].to_upper()])
			_day_rows[i].visible = true
		else:
			_day_rows[i].visible = false


## The gold line: the step of the story the player is on. The map shows the same words.
static func story_line(w: ForestWorld) -> String:
	var story := ""
	if w.chapter and w.chapter.hud_line() != "":
		story = w.chapter.hud_line()
	elif w.campaign:
		if w.campaign.stage == 1:
			story = Loc.t("STORY_SIGNAL")
		elif w.campaign.stage == 2:
			story = Loc.t("STORY_SIGNAL_MID")
		elif w.campaign.found == 1:
			story = Loc.t("STORY_CHISEL")
		elif w.campaign.found == 2 and w.campaign.heard < 3:
			story = Loc.t("STORY_ENAR")
		elif w.campaign.heard >= 3 and not w.campaign.raised:
			story = Loc.t("STORY_CAMP")
		elif w.campaign.raised and w.campaign.ford == "":
			story = Loc.t("STORY_FORD")
		elif w.campaign.ford == "held":
			story = Loc.t("STORY_COUNTER")
		elif w.campaign.flame == "open":
			story = Loc.t("STORY_RUIN")
		elif w.campaign.flame == "seen":
			story = Loc.t("STORY_CHOICE")
		elif w.campaign.price == "wait" and w.campaign.flame == "route":
			story = Loc.t("STORY_PRICE_ROAD")
		elif w.campaign.price == "wait" and w.campaign.flame == "lit":
			story = Loc.t("STORY_PRICE_HEARTH")
		elif w.campaign.ash == "open":
			story = Loc.t("STORY_ASH")
		elif w.campaign.ash == "held":
			story = Loc.t("STORY_ASH_NIGHT")
		elif w.campaign.depot == "open":
			story = Loc.t("STORY_DEPOT")
		elif w.campaign.depot == "held":
			story = Loc.t("STORY_DEPOT_NIGHT")
		elif w.campaign.fort == "open":
			story = Loc.t("STORY_FORT")
		elif w.campaign.fort == "kavor":
			story = Loc.t("STORY_KAVOR")
		elif w.campaign.channel == "open":
			story = Loc.t("STORY_CHANNEL")
		elif w.campaign.isle == "open":
			story = Loc.t("STORY_ISLE")
		elif w.campaign.dry == "open":
			story = Loc.t("STORY_DRY")
		elif w.campaign.mound == "open":
			story = Loc.t("STORY_MOUND")
		elif w.campaign.deer == "open":
			story = Loc.t("STORY_DEER")
		elif w.campaign.oak == "open":
			story = Loc.t("STORY_OAK")
		elif w.campaign.gap == "blocked":
			story = Loc.t("STORY_PASS")
		elif w.campaign.mouth == "shut":
			story = Loc.t("STORY_MOUTH")
		elif w.campaign.hall == "held":
			story = Loc.t("STORY_HALL")
	return story


func _process_work(_delta: float) -> void:
	if player == null:
		return
	var s := player.stats
	_health.ratio = s.health / SurvivalStats.MAX
	_stamina.ratio = s.stamina / s.max_stamina()
	_hunger.ratio = s.hunger / SurvivalStats.MAX
	_thirst.ratio = s.thirst / SurvivalStats.MAX
	_health.readout = str(roundi(s.health))
	_stamina.readout = str(roundi(s.stamina))
	_hunger.readout = str(roundi(s.hunger))
	_thirst.readout = str(roundi(s.thirst))
	_update_context(s)
	_update_prompt()
	_update_build_hint()
	_update_equipped()
	_days_t -= _delta
	if _days_t <= 0.0:
		_days_t = 0.45
		_update_days()
	var aw := {}
	if player.world and player.world.wildlife:
		aw = player.world.wildlife.max_awareness()
	var hold := player.hold_ratio
	var draw := player.draw_ratio() if player.drawing else 0.0
	var flags := (1 if player.aiming else 0) | (2 if player.drawing else 0) | (4 if bool(aw.get("hostile", false)) else 0)
	var awv := float(aw.get("value", 0.0))
	if player.look_target != _reticle_target or absf(hold - _reticle_hold) > 0.01 or absf(draw - _reticle_draw) > 0.01 \
			or absf(awv - _reticle_aw) > 0.02 or flags != _reticle_flags:
		_reticle_target = player.look_target
		_reticle_hold = hold
		_reticle_draw = draw
		_reticle_aw = awv
		_reticle_flags = flags
		_reticle.queue_redraw()
	_mark_t -= _delta
	if _mark_t <= 0.0:
		_mark_t = 0.4
		_mark_fires.clear()
		for f: Campfire in get_tree().get_nodes_in_group("campfire"):
			if not f.eternal and not f.is_queued_for_deletion():
				_mark_fires.append(f)
	var marks := player.world != null and player.world.waypoint != Vector3.INF
	if not marks:
		var here := player.global_position
		for f: Campfire in _mark_fires:
			if f.global_position.distance_squared_to(here) >= MARKER_MIN_DIST * MARKER_MIN_DIST:
				marks = true
				break
	if marks or _marks_on:
		_marks_on = marks
		_markers.queue_redraw()
	if _hit_t > 0.0:
		_hit_t -= _delta
		return
	var low_health := clampf((40.0 - s.health) / 40.0, 0.0, 1.0)
	var cold := clampf((36.2 - s.body_temp) / 1.5, 0.0, 1.0)
	var use_cold := cold > low_health
	var strength := (cold if use_cold else low_health) * (0.55 if use_cold else 0.7)
	if absf(strength - _vig_s) > 0.015 or use_cold != _vig_cold:
		_vig_s = strength
		_vig_cold = use_cold
		var m := _vignette.material as ShaderMaterial
		m.set_shader_parameter("tint", Color(0.55, 0.7, 0.85) if use_cold else UITheme.DANGER)
		m.set_shader_parameter("strength", strength)
	visible = not player.dead and not suppressed


func _update_context(s: SurvivalStats) -> void:
	var bits := 0
	for i in CONDITION_KEYS.size():
		if s.has_condition(CONDITION_KEYS[i]):
			bits |= 1 << i
	var worn := player.inventory.worn
	var wear := roundi(100.0 * worn.durability_ratio()) if worn else -1
	var key := "%d|%d|%d|%d|%d|%d|%d" % [wear,
		int(s.body_temp * 10.0), int(s.last_effective_temp), int(s.rest),
		1 if player.inventory.is_overweight() else 0,
		roundi(player.oxygen * 100.0) if player.diving else 100, bits]
	if key == _ctx_key:
		return
	_ctx_key = key
	var feels_cold := s.last_effective_temp < 8.0
	var show_temp := s.body_temp < 36.5 or s.body_temp > 37.6 or feels_cold
	_temp_label.visible = show_temp
	if show_temp:
		var temp_key := "HUD_COLD" if (s.body_temp < 37.0 or feels_cold) else "HUD_HOT"
		_temp_label.text = Loc.t(temp_key, {"t": "%.1f" % s.body_temp})
		_temp_label.add_theme_color_override("font_color",
			Color(0.65, 0.8, 0.95) if temp_key == "HUD_COLD" else UITheme.OCHRE)
	_rest_label.visible = s.rest < 30.0
	_rest_label.text = Loc.t("HUD_TIRED")
	_weight_label.visible = player.inventory.is_overweight()
	_weight_label.text = Loc.t("HUD_OVERWEIGHT")
	_armor_label.visible = worn != null
	if worn:
		_armor_label.text = Loc.t("HUD_WORN", {"item": worn.get_data().display_name(), "n": wear})
		_armor_label.add_theme_color_override("font_color", UITheme.DANGER.lightened(0.25) if wear < 20 else Color(UITheme.BONE, 0.8))
	var conds := PackedStringArray()
	for c: StringName in CONDITION_KEYS:
		if s.has_condition(c):
			conds.append(Loc.t("COND_%s" % String(c).to_upper()))
	if player.diving and player.oxygen < 0.98:
		conds.append(Loc.t("HUD_BREATH", {"n": roundi(player.oxygen * 100.0)}))
	_cond_label.visible = not conds.is_empty()
	_cond_label.text = " · ".join(conds)


func _update_prompt() -> void:
	var t := player.look_target
	var options := player.look_options
	if t == null and options.is_empty() and player.look_track.is_empty() and player.hold_ratio <= 0.0:
		if _prompt_idle:
			return
		_prompt_idle = true
	else:
		_prompt_idle = false
	_prompt_box.visible = t != null and not options.is_empty()
	if t == null and not player.look_track.is_empty():
		var tr: Dictionary = player.look_track
		_prompt_box.visible = true
		_target_label.text = Loc.t("TRACKS_OF", {"name": Loc.t("ANIMAL_%s" % String(tr.species).to_upper())})
		var mins := int(float(tr.age) / 60.0)
		_status_label.text = Loc.t("TRACK_FRESH") if mins < 2 else Loc.t("TRACK_AGE", {"m": mins})
		_status_label.visible = true
		for row in _option_rows:
			row.visible = false
		_hold_bar.visible = false
		return
	if not _prompt_box.visible:
		if t != null and options.is_empty():
			_prompt_box.visible = true
			_target_label.text = t.get_display_name()
			_status_label.visible = false
			for row in _option_rows:
				row.visible = false
			_hold_bar.visible = false
		return
	_target_label.text = t.get_display_name()
	var status: String = t.get_status_text() if t.has_method("get_status_text") else ""
	_status_label.text = status
	_status_label.visible = status != ""
	for i in _option_rows.size():
		var row := _option_rows[i]
		if i >= options.size():
			row.visible = false
			continue
		var o: Dictionary = options[i]
		row.visible = true
		var cap := row.get_node("key") as PanelContainer
		var verb := row.get_node("verb") as Label
		var show_key: bool = not (bool(o.get("swing", false)) and not bool(o.enabled))
		cap.visible = show_key
		if show_key:
			(cap.get_child(0) as Label).text = InputSetup.label(o.action)
		verb.text = str(o.text) + (Loc.t("HOLD_SUFFIX") if float(o.hold) > 0.0 and o.enabled else "")
		row.modulate.a = 1.0 if o.enabled else 0.45
	_hold_bar.visible = player.hold_ratio > 0.0
	_hold_bar.ratio = player.hold_ratio
