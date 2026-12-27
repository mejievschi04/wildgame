class_name Minimap
extends Control
## Circular radar, north-up like Red Dead: the land stays put, the arrow turns with you.
## The face is a round cut of the world map: the same painter (map_relief.gdshader) on the same atlas, with the
## same signs (MapMarkers, MapIcons), so what is learnt on one is read on the other. Over them RadarSense puts what is
## close by: enemies red, strangers bone, friends green, beasts as paws, and pictures of what can be gathered.

const SPAN_METRES := 150.0  # diameter of the radar: what is round him, a bow shot each way. The valley is on the big map
const DIAMETER := 168.0
const REFRESH := 1.5        # seconds between two readings of the signs
const SIGN := 0.6           # the map's signs, scaled to the dial
const RIM := 15.0           # signs keep this far from the edge

var player: Player
var _face: ColorRect
var _chrome: Control
var _mat: ShaderMaterial
var _painted := false
var _fog_tex: ImageTexture
var _fog_rev := -1
var _sent_center := Vector2(INF, INF)
var _chrome_center := Vector2(INF, INF)
var _sent_yaw := INF
var _chrome_t := 0.0
var _signs_t := 0.0
var _signs: Array[Dictionary] = []
var _center := Vector2(0.5, 0.5)
var sense := RadarSense.new()


static func chevron(dir: Vector2, length: float) -> PackedVector2Array:
	var side := Vector2(-dir.y, dir.x)
	return PackedVector2Array([
		dir * length,
		-dir * length * 0.62 + side * length * 0.5,
		-dir * length * 0.2,
		-dir * length * 0.62 - side * length * 0.5,
	])


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 24
	offset_top = -(24.0 + DIAMETER)
	offset_right = 24.0 + DIAMETER
	offset_bottom = -24
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://ui/map_relief.gdshader")
	_mat.set_shader_parameter("radar", true)
	_mat.set_shader_parameter("painted", false)
	_mat.set_shader_parameter("rect_size", Vector2.ONE * DIAMETER)
	_mat.set_shader_parameter("span", _span_px())
	_face = ColorRect.new()
	_face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.material = _mat
	add_child(_face)
	_chrome = Control.new()
	_chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chrome.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_chrome.draw.connect(_draw_chrome)
	add_child(_chrome)


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c + Vector2(1, 4), DIAMETER * 0.5 - 1.0, Color(0, 0, 0, 0.45))


func _process(delta: float) -> void:
	if player == null or player.world == null or size.x < 8.0:
		return
	_ensure_map()
	_center = MapData.to_uv(player.global_position.x, player.global_position.z)
	if _center.distance_squared_to(_sent_center) > 1.0e-12:
		_sent_center = _center
		_mat.set_shader_parameter("origin", Vector2.ONE * DIAMETER * 0.5 - _center * _span_px())
	if player.world.map_fog_rev != _fog_rev:
		_fog_rev = player.world.map_fog_rev
		var img := MapData.fog_image(player.world.map_fog)
		if _fog_tex == null:
			_fog_tex = ImageTexture.create_from_image(img)
			_mat.set_shader_parameter("fog_tex", _fog_tex)
		else:
			_fog_tex.update(img)
	_signs_t -= delta
	if _signs_t <= 0.0 and is_visible_in_tree():
		_signs_t = REFRESH
		_read_signs()
	if is_visible_in_tree():
		sense.update(player, delta)
	_chrome_t -= delta
	var yaw := player.global_rotation.y
	var turned := absf(wrapf(yaw - _sent_yaw, -PI, PI)) > 0.01
	var stepped := _center.distance_squared_to(_chrome_center) > 1.5e-9
	if turned or stepped or _chrome_t <= 0.0:
		_sent_yaw = yaw
		_chrome_center = _center
		_chrome_t = 0.1 if not sense.creatures.is_empty() else 0.4
		_chrome.queue_redraw()


func _ensure_map() -> void:
	if _painted:
		return
	var atlas := player.world.map_atlas
	atlas.request(player.world)
	if atlas.ready():
		atlas.dress(_mat)
		_mat.set_shader_parameter("painted", true)
		_painted = true


## The signs within reach of the dial. Landmarks stay on the big map: there is one every 300 m. An objective is
## kept however far it is, and drawn on the rim.
func _read_signs() -> void:
	_signs.clear()
	if not _painted:
		return  # nothing to place them on (the arena)
	var here := Vector2(player.global_position.x, player.global_position.z)
	for m in MapMarkers.collect(player):
		if m.kind == "objective" or (m.kind != "landmark" and here.distance_to(m.at) < SPAN_METRES):
			_signs.append(m)


## The whole valley in the dial's pixels: a circle on the dial is a circle on the ground.
func _span_px() -> Vector2:
	return 2.0 * Vector2(MapData.extent_x(), MapData.extent_z()) * DIAMETER / SPAN_METRES


func _to_local(x: float, z: float) -> Vector2:
	return size * 0.5 + (MapData.to_uv(x, z) - _center) * _span_px()


func _draw_chrome() -> void:
	if player == null:
		return
	var c := size * 0.5
	var rad := DIAMETER * 0.5 - 2.0
	_draw_marks(c, rad)
	_chrome.draw_arc(c, rad, 0, TAU, 80, Color(0.055, 0.04, 0.028, 0.96), 9.0, true)
	_chrome.draw_arc(c, rad - 4.5, 0, TAU, 80, Color(UITheme.PAINT, 0.75), 1.4, true)
	for i in 24:
		var dir := Vector2.UP.rotated(TAU * i / 24.0)
		var long := i % 6 == 0
		_chrome.draw_line(c + dir * (rad - 2.5), c + dir * (rad + (3.5 if long else 1.5)), Color(UITheme.BONE, 0.85 if long else 0.4), 1.6 if long else 1.1, true)
	var font := UITheme.display_font(600)
	var n := Loc.t("MAP_NORTH")
	var width := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var top := c - Vector2(0, rad)
	_chrome.draw_circle(top + Vector2(0, 2), 10.0, Color(0.055, 0.04, 0.028, 0.96))
	_chrome.draw_arc(top + Vector2(0, 2), 10.0, 0, TAU, 28, Color(UITheme.PAINT, 0.75), 1.3, true)
	_chrome.draw_string(font, top + Vector2(-width * 0.5, 7), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.GOLD_HI)
	_draw_arrow(c)


func _draw_marks(c: Vector2, rad: float) -> void:
	for m in _signs:
		var at := _to_local(m.at.x, m.at.y)
		var out := at.distance_to(c) > rad - RIM
		if out and m.kind != "objective":
			continue
		MapIcons.draw(_chrome, m.icon, _on_dial(at, c, rad), MapIcons.size_of(m.kind) * SIGN, m.color, 0.75 if out else 1.0)
	_draw_things(c, rad)
	_draw_creatures(c, rad)
	var waypoint := player.world.waypoint
	if waypoint == Vector3.INF:
		return
	var wp := _on_dial(_to_local(waypoint.x, waypoint.z), c, rad)
	_chrome.draw_dashed_line(c, wp, Color(UITheme.BONE_HI, 0.6), 1.3, 6.0, true, true)
	MapIcons.draw(_chrome, "waypoint", wp, MapIcons.size_of("waypoint") * SIGN)


## What can be gathered: its picture on a dark disc.
func _draw_things(c: Vector2, rad: float) -> void:
	for t: Array in sense.things:
		var at := _to_local(t[0].x, t[0].y)
		if at.distance_to(c) > rad - 11.0:
			continue
		_chrome.draw_circle(at, 7.6, Color(0.07, 0.05, 0.035, 0.78))
		_chrome.draw_arc(at, 7.6, 0, TAU, 20, Color(UITheme.BONE, 0.42), 1.0, true)
		var tex := AssetLib.item_icon(t[1])
		if tex:
			_chrome.draw_texture_rect(tex, Rect2(at - Vector2.ONE * 6.2, Vector2.ONE * 12.4), false)


const SIDES := {RadarSense.FOE: Color("e2402c"), RadarSense.STRANGER: Color("e9ddc2"), RadarSense.FRIEND: Color("8fc65a"),
	RadarSense.BEAST: Color("e39a35"), RadarSense.PREY: Color("cbb58d")}

func _draw_creatures(c: Vector2, rad: float) -> void:
	for e: Array in sense.creatures:
		if not is_instance_valid(e[0]) or not (e[0] as Node3D).is_inside_tree():
			continue
		var body := e[0] as Node3D
		var p := body.global_position
		var at := _to_local(p.x, p.z)
		var out := at.distance_to(c) > rad - 9.0
		if out and not e[2]:
			continue   # only who is after you is held on the rim
		at = c + (at - c).limit_length(rad - 9.0)
		var ink: Color = SIDES[e[1]]
		if e[2]:
			var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.009)
			_chrome.draw_arc(at, 7.0 + 2.5 * beat, 0, TAU, 22, Color(ink, 0.75 - 0.4 * beat), 1.6, true)
		if body is Animal:
			_paw(at, 1.0 if e[1] != RadarSense.PREY else 0.8, ink)
		else:   # a man: a spearhead turned the way he looks
			var fwd := body.global_transform.basis.z
			var dir := Vector2(fwd.x, fwd.z).normalized()
			var side := Vector2(-dir.y, dir.x)
			var blade := PackedVector2Array([at + dir * 6.4, at + side * 3.9 - dir * 1.0, at - dir * 4.2, at - side * 3.9 - dir * 1.0])
			_chrome.draw_colored_polygon(blade, ink)
			_chrome.draw_polyline(blade + PackedVector2Array([blade[0]]), Color(0.06, 0.04, 0.025), 1.3, true)


func _paw(at: Vector2, s: float, ink: Color) -> void:
	for pass_ink: Array in [[Color(0.06, 0.04, 0.025), 1.2], [ink, 0.0]]:
		_chrome.draw_circle(at + Vector2(0, 1.8) * s, 3.1 * s + pass_ink[1], pass_ink[0])
		for toe: Vector2 in [Vector2(-3.7, -1.5), Vector2(-1.3, -3.7), Vector2(1.3, -3.7), Vector2(3.7, -1.5)]:
			_chrome.draw_circle(at + toe * s, 1.3 * s + pass_ink[1], pass_ink[0])


static func _on_dial(at: Vector2, c: Vector2, rad: float) -> Vector2:
	return c + (at - c).limit_length(rad - RIM)


func _draw_arrow(c: Vector2) -> void:
	var fwd := -player.global_transform.basis.z
	var dir := Vector2(fwd.x, fwd.z)
	if dir.length_squared() < 0.01:
		dir = Vector2.UP
	dir = dir.normalized()
	var pts := chevron(dir, 11.0)
	for i in pts.size():
		pts[i] += c
	_chrome.draw_colored_polygon(pts, UITheme.BONE_HI)
	_chrome.draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.08, 0.05, 0.03), 1.6, true)
