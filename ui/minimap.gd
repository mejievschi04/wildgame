class_name Minimap
extends Control
## Circular radar, north-up like Red Dead: the land stays put, the arrow turns with you.
## The face is a round cut of the world map: the same painter (map_relief.gdshader) on the same atlas, with the
## same signs (MapMarkers, MapIcons), so what is learnt on one is read on the other.

const SPAN_METRES := 960.0  # diameter of the radar; about a kilometre, so the valley reads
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
	_chrome_t -= delta
	var yaw := player.global_rotation.y
	var turned := absf(wrapf(yaw - _sent_yaw, -PI, PI)) > 0.01
	var stepped := _center.distance_squared_to(_chrome_center) > 6.0e-8
	if turned or stepped or _chrome_t <= 0.0:
		_sent_yaw = yaw
		_chrome_center = _center
		_chrome_t = 0.4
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
	var waypoint := player.world.waypoint
	if waypoint == Vector3.INF:
		return
	var wp := _on_dial(_to_local(waypoint.x, waypoint.z), c, rad)
	_chrome.draw_dashed_line(c, wp, Color(UITheme.BONE_HI, 0.6), 1.3, 6.0, true, true)
	MapIcons.draw(_chrome, "waypoint", wp, MapIcons.size_of("waypoint") * SIGN)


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
