class_name MapScreen
extends Control
## Full-screen world map: a wide hide, twice as wide as it is deep, with fog of war, the player, your fires,
## the clans' camps once found, region names, and a waypoint you set with a click (shown in the HUD too).
## Mouse wheel zooms about the cursor, drag pans, left click sets / clears the waypoint, F centres on you.

signal closed

const MIN_ZOOM := 1.0
const MAX_ZOOM := 7.0
## Unexplored land: a faded, smoky hide you can just make out the relief through (not a black void).
const FOG_COLOR := Color(0.20, 0.16, 0.10, 0.14)

var player: Player
var _view: Control  # the map canvas (clips, draws everything)
var _map_tex: Texture2D
var _fog_tex: ImageTexture
var _zoom := 1.85
var _center := Vector2(0.5, 0.5)  # map uv at the middle of the view
var _drag := false
var _dragged := 0.0
var _teleport_click := false
var _hover_uv := Vector2(-1, -1)
var _info: Label
var _place: Label
var _loading: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.02, 0.015)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var hide := NinePatchRect.new()
	hide.texture = UITheme.tex("Hide")
	hide.patch_margin_left = UITheme.HIDE_EDGE
	hide.patch_margin_top = UITheme.HIDE_EDGE
	hide.patch_margin_right = UITheme.HIDE_EDGE
	hide.patch_margin_bottom = UITheme.HIDE_EDGE
	hide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hide)
	_view = Control.new()
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.offset_left = 78
	_view.offset_top = 86
	_view.offset_right = -78
	_view.offset_bottom = -74
	_view.clip_contents = true
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_view.draw.connect(_draw_map)
	_view.gui_input.connect(_on_input)
	add_child(_view)
	_place = UITheme.label("", "HeadingLabel")
	_place.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_place.offset_top = 28
	_place.offset_bottom = 68
	_place.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_place)
	var hint := UITheme.label(Loc.t("MAP_HINT", {"key": InputSetup.label(&"map")}), "SmallLabel")
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -46
	hint.offset_bottom = -18
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.03))
	hint.add_theme_constant_override("outline_size", 7)
	add_child(hint)
	_info = UITheme.label("", "SmallLabel")
	_info.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_info.offset_top = 60
	_info.offset_bottom = 82
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_info)
	_loading = UITheme.label(Loc.t("MAP_LOADING"), "HeadingLabel")
	_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_loading.visible = false
	add_child(_loading)


func open() -> void:
	if _map_tex == null:
		_loading.visible = true
		UITheme.show_animated(self, true)
		await get_tree().process_frame
		var img := player.world.get_map_image()
		if img:
			_map_tex = ImageTexture.create_from_image(img)
		_loading.visible = false
	_fog_tex = ImageTexture.create_from_image(MapData.fog_image(player.world.map_fog))
	_center = _clamp_center(MapData.to_uv(player.global_position.x, player.global_position.z))
	UITheme.show_animated(self, true)
	_view.queue_redraw()


func close() -> void:
	UITheme.show_animated(self, false)
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("map") or event.is_action_pressed("pause") or event.is_action_pressed("inventory"):
		close()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and (event as InputEventKey).physical_keycode == KEY_F:
		_center = _clamp_center(MapData.to_uv(player.global_position.x, player.global_position.z))
		_view.queue_redraw()


func _process(_delta: float) -> void:
	if visible:
		_view.queue_redraw()  # the player arrow and fires are live


# ---------------------------------------------------------------- view maths

## Pixel size of the whole map at this zoom. Zoom 1 fits the short side to the view height;
## the long side is twice that, so the hide is a 2:1 rectangle.
func _map_px() -> Vector2:
	var depth := _view.size.y * _zoom
	return Vector2(depth * ForestWorld.PLAYABLE_X / ForestWorld.PLAYABLE_Z, depth)


func _uv_to_screen(uv: Vector2) -> Vector2:
	return _view.size * 0.5 + (uv - _center) * _map_px()


func _screen_to_uv(p: Vector2) -> Vector2:
	return _center + (p - _view.size * 0.5) / _map_px()


func _world_to_screen(x: float, z: float) -> Vector2:
	return _uv_to_screen(MapData.to_uv(x, z))


func _clamp_center(c: Vector2) -> Vector2:
	var half := _view.size * 0.5 / _map_px()
	var lo := Vector2(minf(half.x, 0.5), minf(half.y, 0.5))
	return Vector2(clampf(c.x, lo.x, 1.0 - lo.x), clampf(c.y, lo.y, 1.0 - lo.y))


func _on_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var before := _screen_to_uv(mb.position)
			_zoom = clampf(_zoom * (1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), MIN_ZOOM, MAX_ZOOM)
			_center += before - _screen_to_uv(mb.position)  # zoom about the cursor
			_center = _clamp_center(_center)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag = true
				_dragged = 0.0
				_teleport_click = mb.shift_pressed
			elif _drag:
				_drag = false
				if _dragged < 6.0:
					var uv := _screen_to_uv(mb.position)
					if _teleport_click:
						_teleport_on_map(uv)
					else:
						_toggle_waypoint(uv)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			player.world.waypoint = Vector3.INF
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_hover_uv = _screen_to_uv(mm.position)
		if _drag:
			_dragged += mm.relative.length()
			_center = _clamp_center(_center - mm.relative / _map_px())
	_view.queue_redraw()


func _toggle_waypoint(uv: Vector2) -> void:
	if uv.x < 0.0 or uv.y < 0.0 or uv.x > 1.0 or uv.y > 1.0:
		return
	var w := player.world
	if w.waypoint != Vector3.INF and _uv_to_screen(MapData.to_uv(w.waypoint.x, w.waypoint.z)).distance_to(_uv_to_screen(uv)) < 18.0:
		w.waypoint = Vector3.INF
		return
	var p := MapData.from_uv(uv)
	w.waypoint = w.ground_point(p.x, p.y)
	Sfx.play(&"ui_click")


## Temporary map shortcut for testing distant sites.
func _teleport_on_map(uv: Vector2) -> void:
	if not uv.is_finite() or uv != uv.clamp(Vector2.ZERO, Vector2.ONE) or player.dead:
		return
	var world := player.world
	var point := MapData.from_uv(uv)
	var vegetation := world.get_node_or_null("Vegetation") as Vegetation
	if vegetation:
		vegetation._stream_near(point)
	var candidates := [point]
	for radius in [2.0, 5.0, 10.0]:
		for i in 8:
			candidates.append(point + Vector2.RIGHT.rotated(i * TAU / 8.0) * radius)
	for candidate: Vector2 in candidates:
		if not ForestWorld.in_playable(candidate.x, candidate.y):
			continue
		var destination := world.ground_point(candidate.x, candidate.y)
		destination.y = maxf(destination.y, ForestWorld.WATER_LEVEL) + 0.25
		var pose := Transform3D(player.global_basis, destination)
		if player.test_move(pose, Vector3.ZERO, null, 0.001, true):
			continue
		player.teleport_to(destination)
		world.reveal_map(candidate.x, candidate.y, MapData.REVEAL_RADIUS)
		Sfx.play(&"ui_click")
		close()
		return
	Events.toast(Loc.t("MAP_TELEPORT_BLOCKED"), &"warn")


# ---------------------------------------------------------------- drawing

func _draw_map() -> void:
	var v := _view
	var tl := _uv_to_screen(Vector2.ZERO)
	var span := Vector2.ONE * _map_px()
	if _map_tex:
		v.draw_texture_rect(_map_tex, Rect2(tl, span), false)
	else:
		v.draw_rect(Rect2(tl, span), Color(0.7, 0.6, 0.45))
	if _fog_tex:
		v.draw_texture_rect(_fog_tex, Rect2(tl, span), false, FOG_COLOR)
	_draw_edge()
	if _zoom > 2.7:
		_draw_camps()
	_draw_key_places()
	_draw_animal_grounds()
	_draw_fires()
	_draw_my_camp()
	_draw_waypoint()
	_draw_player()
	_draw_compass()
	_draw_scale()
	_draw_legend()
	var w := player.world
	if _hover_uv.x >= 0.0 and _hover_uv.x <= 1.0 and _hover_uv.y >= 0.0 and _hover_uv.y <= 1.0:
		var hp := MapData.from_uv(_hover_uv)
		var ground := _ground_name_at(hp.x, hp.y)
		var hovered := ground
		if hovered == "" and MapData.explored(w.map_fog, hp.x, hp.y):
			hovered = Loc.t("REGION_%s" % String(w.region_at(hp.x, hp.y)).to_upper())
		if hovered != "":
			_ink(UITheme.display_font(500, 1), _uv_to_screen(_hover_uv) + Vector2(14, -6), hovered, 15, UITheme.BONE_HI, HORIZONTAL_ALIGNMENT_LEFT)
	_info.text = "" if w.waypoint == Vector3.INF else Loc.t("MAP_WAYPOINT_DIST", {"n": roundi(w.waypoint.distance_to(player.global_position))})
	var stood := ""
	if MapData.explored(w.map_fog, player.global_position.x, player.global_position.z):
		stood = Loc.t("REGION_%s" % String(w.region_at(player.global_position.x, player.global_position.z)).to_upper())
	_place.text = stood if stood != "" else Loc.t("MAP_UNEXPLORED")


func _draw_camps() -> void:
	var w := player.world
	if w.factions == null:
		return
	var font := get_theme_default_font()
	for f: StringName in w.factions.defs.keys():
		var def := w.factions.def_of(f)
		if not def.has("camp"):
			continue
		var c := Camps.site(def)
		if not MapData.explored(w.map_fog, c.x, c.y):
			continue
		var p := _world_to_screen(c.x, c.y)
		var stance: StringName = w.factions.stance(f)
		var col: Color = {&"hostile": Color(0.62, 0.12, 0.08), &"wary": Color(0.7, 0.45, 0.12),
			&"neutral": Color(0.35, 0.3, 0.22), &"friendly": Color(0.25, 0.42, 0.2)}.get(stance, Color(0.3, 0.25, 0.2))
		# a hut glyph: ring + roof
		_view.draw_circle(p, 8.0, Color(UITheme.BONE_HI, 0.92))
		_view.draw_arc(p, 8.0, 0, TAU, 20, col, 2.0, true)
		_view.draw_colored_polygon(PackedVector2Array([p + Vector2(-5, 2), p + Vector2(5, 2), p + Vector2(0, -5)]), col)
		var key := "JOURNAL_%s_TITLE" % String(f).to_upper()
		var label := Loc.t(key) if Loc.has_key(key) else String(f)
		_ink(font, p + Vector2(0, 22), label, 14, UITheme.BONE, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_key_places() -> void:
	# the three rival tribes of the C3 world (faction ids kept from the old map) and the Ruins of Arun
	var entries := {
		"north": ["JOURNAL_NORTH_TITLE", Color("224a73")],
		"kharum": ["JOURNAL_KHARUM_TITLE", Color("813f31")],
		"varkai": ["JOURNAL_VARKAI_TITLE", Color("a34323")],
		"aruun": ["REGION_ARUUN", Color("90765b")],
	}
	for id: String in entries:
		var site := Camps.site(Camps.REGIONAL_BASES[id] if Camps.REGIONAL_BASES.has(id) else Camps.RUINS[id])
		_place_label(_world_to_screen(site.x, site.y), Loc.t(entries[id][0]), entries[id][1], id)


func _place_label(p: Vector2, label: String, color: Color, _kind: String) -> void:
	Minimap.mark(_view, p, color, "clan")
	if _zoom < 1.8:
		return
	var font := UITheme.display_font(600, 1)
	_ink(font, p + Vector2(0, 20), label, 15, UITheme.BONE_HI, HORIZONTAL_ALIGNMENT_CENTER)


func _ink(font: Font, at: Vector2, text: String, size: int, color: Color, align: HorizontalAlignment) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := at if align != HORIZONTAL_ALIGNMENT_CENTER else at - Vector2(width * 0.5, 0)
	var shadow := Color(0.05, 0.03, 0.02, 0.88)
	for o: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(0, 1)]:
		_view.draw_string(font, pos + o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, shadow)
	_view.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


const GROUND_COLOR: Dictionary = {
	"wolf": Color("3e4a55"),
	"bear": Color("6b4226"),
	"lion": Color("c4a15a"),
	"smilodon": Color("8c3a2a"),
	"rhino": Color("5c6158"),
	"bison": Color("7a4e32"),
	"mammoth": Color("4d6270"),
}


func _ground_name_at(x: float, z: float) -> String:
	var p := Vector2(x, z)
	for species: String in Wildlife.range_table():
		var homes: Array = Wildlife.range_table()[species]
		for entry in homes:
			var home: Dictionary = entry
			var at: Array = home.get("at", [0.0, 0.0])
			if p.distance_to(Vector2(float(at[0]), float(at[1]))) <= float(home.get("radius", 60.0)):
				return String(home.get("name", species))
	return ""


## Fixed hunting grounds. The dot is always on the hide, so a ground can be walked to; the name shows up close.
func _draw_animal_grounds() -> void:
	var font := get_theme_default_font()
	for species: String in Wildlife.range_table():
		var col := GROUND_COLOR.get(species, Color("8c3a2a")) as Color
		var homes := Wildlife.range_table()[species] as Array
		for entry in homes:
			var home: Dictionary = entry
			var at: Array = home.get("at", [0.0, 0.0])
			var p := _world_to_screen(float(at[0]), float(at[1]))
			Minimap.mark(_view, p, col, "ground")
			if _zoom > 3.6:
				_ink(font, p + Vector2(0, 16), String(home.get("name", species)), 13, UITheme.BONE, HORIZONTAL_ALIGNMENT_CENTER)


## The standing you woke in. There is no fire built for you; the mark is the place itself.
func _draw_my_camp() -> void:
	var c := ForestWorld.SPAWN
	var p := _world_to_screen(c.x, c.y)
	Minimap.mark(_view, p, UITheme.OCHRE, "camp")
	if _zoom < 1.4:
		return
	_ink(UITheme.display_font(600, 1), p + Vector2(0, 18), Loc.t("MAP_MY_CAMP"), 15, UITheme.BONE_HI, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_fires() -> void:
	for f: Campfire in get_tree().get_nodes_in_group("campfire"):
		if f.eternal or f.structure_id == "player_camp_fire":
			continue
		var p := _world_to_screen(f.global_position.x, f.global_position.z)
		var col := Color(0.95, 0.52, 0.16) if f.is_lit() else Color(0.45, 0.4, 0.34)
		Minimap.mark(_view, p, col, "fire")


func _draw_waypoint() -> void:
	var w := player.world
	if w.waypoint == Vector3.INF:
		return
	var p := _world_to_screen(w.waypoint.x, w.waypoint.z)
	var here := _world_to_screen(player.global_position.x, player.global_position.z)
	_view.draw_line(here, p, Color(UITheme.OCHRE, 0.45), 1.6, true)
	Minimap.mark(_view, p, UITheme.DANGER, "waypoint")


## The player: an arrow pointing where you look.
func _draw_player() -> void:
	var p := _world_to_screen(player.global_position.x, player.global_position.z)
	var fwd3 := -player.global_transform.basis.z
	var dir := Vector2(fwd3.x, fwd3.z)
	if dir.length_squared() < 0.01:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var pts := Minimap.chevron(dir, 13.0)
	for i in pts.size():
		pts[i] += p
	_view.draw_circle(p, 10.0, Color(0.05, 0.03, 0.02, 0.28))
	_view.draw_colored_polygon(pts, UITheme.BONE_HI)
	_view.draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.1, 0.06, 0.03), 1.8, true)


func _draw_compass() -> void:
	var c := Vector2(_view.size.x - 58, 58)
	_view.draw_circle(c, 34.0, Color(0.07, 0.05, 0.032, 0.78))
	_view.draw_arc(c, 30.0, 0, TAU, 56, Color(0.16, 0.11, 0.07, 0.95), 5.0, true)
	_view.draw_arc(c, 26.0, 0, TAU, 56, Color(UITheme.OCHRE, 0.9), 1.4, true)
	_view.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -22), c + Vector2(6, -2), c + Vector2(-6, -2)]), UITheme.GOLD)
	_view.draw_colored_polygon(PackedVector2Array([c + Vector2(0, 20), c + Vector2(5, 2), c + Vector2(-5, 2)]), Color(UITheme.BONE, 0.75))
	var font := UITheme.display_font(600, 1)
	var n := Loc.t("MAP_NORTH")
	var sz := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	_view.draw_string(font, c + Vector2(-sz.x * 0.5, -sz.y * 0.35), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.GOLD)


func _draw_edge() -> void:
	var s := _view.size
	var ink := Color(UITheme.OCHRE, 0.72)
	var arm := 26.0
	for corner: Vector2 in [Vector2(10, 10), Vector2(s.x - 10, 10), Vector2(10, s.y - 10), Vector2(s.x - 10, s.y - 10)]:
		var sx := -1.0 if corner.x > s.x * 0.5 else 1.0
		var sy := -1.0 if corner.y > s.y * 0.5 else 1.0
		_view.draw_line(corner, corner + Vector2(arm * sx, 0), ink, 2.0, true)
		_view.draw_line(corner, corner + Vector2(0, arm * sy), ink, 2.0, true)


func _draw_scale() -> void:
	var metres := 500.0 if _zoom < 3.0 else 100.0
	var px := metres / (2.0 * MapData.extent_x()) * _map_px().x
	var o := Vector2(_view.size.x - 36.0 - px, _view.size.y - 36.0)
	var ink := Color(UITheme.BONE, 0.92)
	_view.draw_rect(Rect2(o + Vector2(-10, -22), Vector2(px + 20, 36)), Color(0.06, 0.04, 0.028, 0.72))
	_view.draw_line(o, o + Vector2(px, 0), ink, 2.0, true)
	for x in [0.0, px]:
		_view.draw_line(o + Vector2(x, -5), o + Vector2(x, 5), ink, 1.6, true)
	var label := Loc.t("HUD_DISTANCE", {"n": int(metres)})
	var font := UITheme.display_font(500)
	var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_view.draw_string(font, o + Vector2((px - w) * 0.5, -8), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)


func _draw_legend() -> void:
	var rows: Array = [
		["you", UITheme.BONE_HI, Loc.t("MAP_LEGEND_YOU")],
		["waypoint", UITheme.DANGER, Loc.t("MAP_LEGEND_MARK")],
		["fire", Color(0.95, 0.52, 0.16), Loc.t("MAP_LEGEND_FIRE")],
		["clan", Color("813f31"), Loc.t("MAP_LEGEND_CLAN")],
		["ground", Color("6b4226"), Loc.t("MAP_LEGEND_HUNT")],
	]
	var font := UITheme.display_font(500)
	var o := Vector2(22, _view.size.y - 28.0 - rows.size() * 22.0)
	_view.draw_rect(Rect2(o + Vector2(-12, -8), Vector2(168, rows.size() * 22.0 + 16)), Color(0.06, 0.04, 0.028, 0.72))
	for i in rows.size():
		var at := o + Vector2(8, i * 22.0 + 8)
		if rows[i][0] == "you":
			var pts := Minimap.chevron(Vector2(0, -1), 7.0)
			for k in pts.size():
				pts[k] += at
			_view.draw_colored_polygon(pts, UITheme.BONE_HI)
		else:
			Minimap.mark(_view, at, rows[i][1], rows[i][0], 0.7)
		_view.draw_string(font, at + Vector2(16, 5), rows[i][2], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.BONE_HI)
