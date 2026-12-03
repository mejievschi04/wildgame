class_name Minimap
extends Control
## Circular radar, north-up like Red Dead: the land stays put, the arrow turns with you.
## The face is the same hide as the world map; the ring is bone and leather, Far Cry Primal's material.

const SPAN := 0.12  # uv across the circle; about a kilometre, so the valley reads
const DIAMETER := 188.0

var player: Player
var _face: ColorRect
var _chrome: Control
var _mat: ShaderMaterial
var _map_tex: Texture2D
var _fog_tex: ImageTexture
var _fog_wait := 0.0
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
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D map_tex : repeat_disable, filter_linear;
uniform sampler2D fog_tex : repeat_disable, filter_linear;
uniform vec2 center_uv = vec2(0.5);
uniform float span = 0.12;
uniform bool has_map = false;
void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p) * 2.0;
	if (r > 1.0) {
		discard;
	}
	vec3 col = vec3(0.22, 0.18, 0.12);
	vec2 uv = center_uv + p * span;
	if (has_map && uv.x > 0.0 && uv.y > 0.0 && uv.x < 1.0 && uv.y < 1.0) {
		col = texture(map_tex, uv).rgb;
		float l = dot(col, vec3(0.25, 0.55, 0.2));
		col = clamp(mix(vec3(l), col, 1.35) * 1.08, vec3(0.0), vec3(1.0));
		float unexplored = texture(fog_tex, uv).a;
		col = mix(col, col * vec3(0.72, 0.68, 0.58), unexplored * 0.45);
	}
	col *= mix(1.0, 0.82, smoothstep(0.86, 1.0, r));
	COLOR = vec4(col, 1.0);
}
"""
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	var blank := Image.create(2, 2, false, Image.FORMAT_LA8)
	blank.fill(Color(1, 1, 1, 1))
	_fog_tex = ImageTexture.create_from_image(blank)
	_mat.set_shader_parameter("fog_tex", _fog_tex)
	_mat.set_shader_parameter("span", SPAN)
	_face = ColorRect.new()
	_face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.material = _mat
	add_child(_face)
	_chrome = Control.new()
	_chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	_mat.set_shader_parameter("center_uv", _center)
	_fog_wait -= delta
	if _fog_wait <= 0.0:
		_fog_wait = 1.2
		var img := MapData.fog_image(player.world.map_fog)
		if _fog_tex.get_width() != img.get_width():
			_fog_tex = ImageTexture.create_from_image(img)
			_mat.set_shader_parameter("fog_tex", _fog_tex)
		else:
			_fog_tex.update(img)
	_chrome.queue_redraw()


func _ensure_map() -> void:
	if _map_tex != null:
		return
	var img := player.world.get_map_image()
	if img == null:
		return
	_map_tex = ImageTexture.create_from_image(img)
	_mat.set_shader_parameter("map_tex", _map_tex)
	_mat.set_shader_parameter("has_map", true)


func _to_local(x: float, z: float) -> Vector2:
	var uv := MapData.to_uv(x, z)
	return size * 0.5 + (uv - _center) / SPAN * size


func _draw_chrome() -> void:
	if player == null:
		return
	var c := size * 0.5
	var rad := DIAMETER * 0.5 - 2.0
	_chrome.draw_arc(c, rad, 0, TAU, 72, Color(0.11, 0.08, 0.05, 0.96), 6.0, true)
	_chrome.draw_arc(c, rad - 4.0, 0, TAU, 72, Color(UITheme.OCHRE, 0.92), 1.4, true)
	var font := UITheme.display_font(600, 1)
	for i in 4:
		var dir := Vector2.UP.rotated(i * TAU / 4.0)
		var ink := UITheme.GOLD if i == 0 else Color(UITheme.BONE, 0.75)
		var inner := rad - (12.0 if i == 0 else 8.0)
		_chrome.draw_line(c + dir * inner, c + dir * (rad - 2.0), ink, 2.0 if i == 0 else 1.4, true)
	var n := Loc.t("MAP_NORTH")
	var ns := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	_chrome.draw_string(font, c + Vector2(-ns.x * 0.5, -rad + 30.0), n,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UITheme.GOLD)
	_draw_marks(c, rad)
	_draw_arrow(c)


func _draw_marks(c: Vector2, rad: float) -> void:
	var world := player.world
	if world == null:
		return
	for f: Campfire in get_tree().get_nodes_in_group("campfire"):
		if f.eternal or f.structure_id == "player_camp_fire":
			continue
		var at := _to_local(f.global_position.x, f.global_position.z)
		if at.distance_to(c) > rad - 12.0:
			continue
		var col := Color(0.95, 0.55, 0.16) if f.is_lit() else Color(0.45, 0.4, 0.34)
		_chrome.draw_circle(at, 3.4, col)
	if world.waypoint == Vector3.INF:
		return
	var wp := _to_local(world.waypoint.x, world.waypoint.z)
	var delta := wp - c
	var outside := delta.length() > rad - 14.0
	if outside and delta.length() > 0.5:
		wp = c + delta.normalized() * (rad - 13.0)
	_chrome.draw_line(c, wp, Color(UITheme.OCHRE, 0.55), 1.5, true)
	var d := 5.5
	var gem := PackedVector2Array([wp + Vector2(0, -d), wp + Vector2(d, 0), wp + Vector2(0, d), wp + Vector2(-d, 0)])
	_chrome.draw_colored_polygon(gem, UITheme.DANGER)
	_chrome.draw_polyline(gem + PackedVector2Array([gem[0]]), UITheme.BONE_HI, 1.2, true)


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
