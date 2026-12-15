class_name Minimap
extends Control
## Circular radar, north-up like Red Dead: the land stays put, the arrow turns with you.
## The face is the same hide as the world map; the ring is bone and leather, Far Cry Primal's material.

const SPAN_METRES := 960.0  # diameter of the radar; about a kilometre, so the valley reads
const DIAMETER := 168.0
const CLAN_COLOR := {
	"north": Color("224a73"),
	"kharum": Color("813f31"),
	"varkai": Color("a34323"),
	"aruun": Color("90765b"),
}


## The same pin on the radar and on the hide: a fire, a clan, a hunting ground, a waypoint.
static func mark(canvas: CanvasItem, at: Vector2, fill: Color, kind: String, scale := 1.0) -> void:
	var s := scale
	match kind:
		"fire":
			canvas.draw_circle(at, 7.0 * s, Color(0.08, 0.05, 0.03, 0.85))
			canvas.draw_circle(at, 3.6 * s, fill)
		"clan":
			var d := 7.0 * s
			var gem := PackedVector2Array([at + Vector2(0, -d), at + Vector2(d, 0), at + Vector2(0, d), at + Vector2(-d, 0)])
			canvas.draw_colored_polygon(gem, fill)
			canvas.draw_polyline(gem + PackedVector2Array([gem[0]]), UITheme.BONE_HI, 1.3 * s, true)
		"ground":
			canvas.draw_circle(at, 5.5 * s, Color(UITheme.BONE, 0.85))
			canvas.draw_circle(at, 3.4 * s, fill)
		"waypoint":
			var w := 8.0 * s
			var pin := PackedVector2Array([at + Vector2(0, -w), at + Vector2(w, 0), at + Vector2(0, w), at + Vector2(-w, 0)])
			canvas.draw_colored_polygon(pin, fill)
			canvas.draw_polyline(pin + PackedVector2Array([pin[0]]), UITheme.BONE_HI, 1.4 * s, true)
		"camp":
			canvas.draw_circle(at, 8.0 * s, Color(UITheme.BONE_HI, 0.95))
			canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-5, 2) * s, at + Vector2(5, 2) * s, at + Vector2(0, -6) * s]), fill)
		_:
			canvas.draw_circle(at, 4.0 * s, fill)

var player: Player
var _face: ColorRect
var _chrome: Control
var _mat: ShaderMaterial
var _map_tex: Texture2D
var _fog_tex: ImageTexture
var _fog_rev := -1
var _sent_center := Vector2(INF, INF)
var _chrome_center := Vector2(INF, INF)
var _sent_yaw := INF
var _chrome_t := 0.0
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
uniform vec2 span = vec2(0.12, 0.24);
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
	_mat.set_shader_parameter("span", _span_uv())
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
	if _center.distance_squared_to(_sent_center) > 1.0e-12:
		_sent_center = _center
		_mat.set_shader_parameter("center_uv", _center)
	if player.world.map_fog_rev != _fog_rev:
		_fog_rev = player.world.map_fog_rev
		var img := MapData.fog_image(player.world.map_fog)
		if _fog_tex.get_width() != img.get_width():
			_fog_tex = ImageTexture.create_from_image(img)
			_mat.set_shader_parameter("fog_tex", _fog_tex)
		else:
			_fog_tex.update(img)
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
	if _map_tex != null:
		return
	var img := player.world.get_map_image()
	if img == null:
		return
	_map_tex = ImageTexture.create_from_image(img)
	_mat.set_shader_parameter("map_tex", _map_tex)
	_mat.set_shader_parameter("has_map", true)


## Uv span of the radar so a circle on the dial is a circle on the ground.
func _span_uv() -> Vector2:
	return Vector2(SPAN_METRES / (2.0 * ForestWorld.PLAYABLE_X), SPAN_METRES / (2.0 * ForestWorld.PLAYABLE_Z))


func _to_local(x: float, z: float) -> Vector2:
	var uv := MapData.to_uv(x, z)
	var span := _span_uv()
	return size * 0.5 + Vector2((uv.x - _center.x) / span.x, (uv.y - _center.y) / span.y) * size


func _draw_chrome() -> void:
	if player == null:
		return
	var c := size * 0.5
	var rad := DIAMETER * 0.5 - 2.0
	_chrome.draw_arc(c, rad, 0, TAU, 80, Color(UITheme.INK, 0.95), 11.0, true)
	_chrome.draw_arc(c, rad - 5.5, 0, TAU, 80, Color(UITheme.GOLD_HI, 0.62), 1.6, true)
	for quadrant in 4:
		var a0 := quadrant * PI * 0.5
		_chrome.draw_arc(c, rad + 5.0, a0 + 0.08, a0 + PI * 0.5 - 0.08, 32, Color(UITheme.BONE, 0.72), 1.6, true)
	for i in 24:
		var a := TAU * i / 24.0
		var dir := Vector2(sin(a), -cos(a))
		var long := i % 6 == 0
		var ink := UITheme.GOLD if i == 0 else Color(UITheme.BONE, 0.72 if long else 0.4)
		var inner := rad - (14.0 if i == 0 else (9.0 if long else 6.0))
		_chrome.draw_line(c + dir * inner, c + dir * (rad - 2.0), ink, 2.2 if i == 0 else 1.2, true)
	var north := PackedVector2Array([c + Vector2(0, -rad + 16.0), c + Vector2(5.5, -rad + 26.0), c + Vector2(-5.5, -rad + 26.0)])
	_chrome.draw_colored_polygon(north, UITheme.GOLD)
	var font := UITheme.display_font(600, 1)
	var n := Loc.t("MAP_NORTH")
	var ns := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	_chrome.draw_string(font, c + Vector2(-ns.x * 0.5, -rad + 42.0), n,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.GOLD)
	_draw_marks(c, rad)
	_draw_arrow(c)


func _draw_marks(c: Vector2, rad: float) -> void:
	var world := player.world
	if world == null:
		return
	var home := ForestWorld.SPAWN
	var home_at := _to_local(home.x, home.y)
	if home_at.distance_to(c) <= rad - 10.0:
		mark(_chrome, home_at, UITheme.OCHRE, "camp", 0.7)
	for f: Campfire in get_tree().get_nodes_in_group("campfire"):
		if f.eternal or f.structure_id == "player_camp_fire":
			continue
		var at := _to_local(f.global_position.x, f.global_position.z)
		if at.distance_to(c) > rad - 14.0:
			continue
		var col := Color(0.95, 0.55, 0.16) if f.is_lit() else Color(0.45, 0.4, 0.34)
		mark(_chrome, at, col, "fire", 0.62)
	for id: String in Camps.REGIONAL_BASES:
		var site := Camps.site(Camps.REGIONAL_BASES[id])
		if not MapData.explored(world.map_fog, site.x, site.y):
			continue
		var camp_at := _to_local(site.x, site.y)
		if camp_at.distance_to(c) > rad - 14.0:
			continue
		mark(_chrome, camp_at, CLAN_COLOR.get(id, UITheme.OCHRE), "clan", 0.62)
	if world.waypoint == Vector3.INF:
		return
	var wp := _to_local(world.waypoint.x, world.waypoint.z)
	var delta := wp - c
	var outside := delta.length() > rad - 14.0
	if outside and delta.length() > 0.5:
		wp = c + delta.normalized() * (rad - 13.0)
	_chrome.draw_line(c, wp, Color(UITheme.OCHRE, 0.55), 1.5, true)
	mark(_chrome, wp, UITheme.DANGER, "waypoint", 0.7)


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
