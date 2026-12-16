class_name MapScreen
extends Control
## Full-screen world map: the valley painted on a torn hide. The ground is drawn by map_relief.gdshader from
## MapAtlas (this session's terrain), the signs come from MapMarkers, their look from MapIcons; this screen only
## keeps the view (zoom, centre), the selection and the waypoint.
## Wheel zooms about the cursor, drag pans, a click picks a sign or sets / clears the waypoint (shown in the HUD
## too), F centres on you, R shows the whole valley.

signal closed

const MIN_ZOOM := 1.0
const MAX_ZOOM := 7.0
## Width : depth of the hide. The valley is square; the map is drawn wide to fill the screen, like a hide pegged out.
const ASPECT := 1.65
const DRAG_SLOP := 6.0      # pixels the mouse may travel and still count as a click
const PICK_RADIUS := 19.0
const REFRESH := 0.75       # seconds between two readings of the markers while the map is open
const WARM_UP := 6.0        # seconds into the session when the atlas is prepared in the background
const REGION_LABEL_TO := 4.2  # zoom above which the land's names give way to the places

var player: Player
var _view: MapCanvas  # spans the whole valley at MIN_ZOOM; signs are drawn and clicks are read in its space
var _ground: ColorRect
var _relief: ShaderMaterial
var _atlas := MapAtlas.new()
var _fog_tex: ImageTexture
var _fog_rev := -1
var _zoom := MIN_ZOOM
var _center := Vector2(0.5, 0.5)  # map uv at the middle of the view
var _drag := false
var _dragged := 0.0
var _teleport_click := false
var _markers: Array[Dictionary] = []
var _refresh_t := 0.0
var _selected := ""
var _labels: Array[Rect2] = []
var _chrome: Control
var _info: Label
var _place: Label
var _loading: Label
var _card: PanelContainer
var _card_icon: TextureRect
var _card_name: Label
var _card_kind: Label
var _card_desc: Label
var _legend: VBoxContainer
var _legend_panel: PanelContainer
var _legend_kinds := PackedStringArray()


## The valley's rectangle. It takes the mouse beyond its own edges too: zoomed in, the land fills the screen.
class MapCanvas extends Control:
	func _has_point(_point: Vector2) -> bool:
		return true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	clip_contents = true
	_ground = ColorRect.new()
	_ground.color = Color(0.06, 0.045, 0.032)
	_ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ground.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_ground)
	_relief = ShaderMaterial.new()
	_relief.shader = preload("res://ui/map_relief.gdshader")
	_relief.set_shader_parameter("extent", Vector2(MapData.extent_x(), MapData.extent_z()))
	_relief.set_shader_parameter("world_size", ForestWorld.SIZE)
	_relief.set_shader_parameter("bake_n", float(ForestWorld.BAKE_N))
	_relief.set_shader_parameter("biome_a", load(ForestWorld.BIOME_A))
	_relief.set_shader_parameter("biome_b", load(ForestWorld.BIOME_B))
	_view = MapCanvas.new()
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_view.draw.connect(_draw_map)
	_view.gui_input.connect(_on_input)
	add_child(_view)
	_chrome = Control.new()
	_chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chrome.draw.connect(_draw_chrome)
	add_child(_chrome)
	_build_header()
	_build_card()
	_build_legend()
	_build_bar()
	_loading = UITheme.label(Loc.t("MAP_LOADING"), "HeadingLabel")
	_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_loading.visible = false
	add_child(_loading)
	resized.connect(_layout_map)
	_layout_map()
	var warm := Timer.new()
	warm.one_shot = true
	warm.wait_time = WARM_UP
	warm.autostart = true
	warm.timeout.connect(func() -> void: _atlas.request(player.world))
	add_child(warm)


func _exit_tree() -> void:
	_atlas.drop()


func _build_header() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	box.offset_top = 16
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_place = UITheme.label("", "HeadingLabel")
	_info = UITheme.caption("", 16, UITheme.BONE, 400)
	for l: Label in [_place, _info]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.02))
		l.add_theme_constant_override("outline_size", 7)
		box.add_child(l)


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", _plate(18.0))
	_card.position = Vector2(28, 96)
	_card.custom_minimum_size.x = 320
	_card.visible = false
	_card.resized.connect(func() -> void: _place_legend.call_deferred())
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	_card_icon = TextureRect.new()
	_card_icon.custom_minimum_size = Vector2(40, 40)
	_card_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_card_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	head.add_child(_card_icon)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", 0)
	head.add_child(titles)
	_card_name = UITheme.caption("", 20, UITheme.GOLD_HI, 600)
	_card_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_name.custom_minimum_size.x = 232
	titles.add_child(_card_name)
	_card_kind = UITheme.caption("", 14, UITheme.MUTED, 400)
	titles.add_child(_card_kind)
	_card_desc = UITheme.label("", "SmallLabel")
	_card_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_desc.custom_minimum_size.x = 284
	v.add_child(_card_desc)
	v.add_child(_small_button(Loc.t("MAP_SET_MARK"), _mark_selected))


func _build_legend() -> void:
	_legend_panel = PanelContainer.new()
	_legend_panel.add_theme_stylebox_override("panel", _plate(12.0))
	_legend_panel.resized.connect(_place_legend)
	_legend_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_legend_panel)
	_legend = VBoxContainer.new()
	_legend.add_theme_constant_override("separation", 1)
	_legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_panel.add_child(_legend)


func _build_bar() -> void:
	var bar := HBoxContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 28
	bar.offset_right = -28
	bar.offset_top = -50
	bar.offset_bottom = -12
	bar.add_theme_constant_override("separation", 18)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	bar.add_child(UITheme.hint("@mouse_w", Loc.t("MAP_ZOOM")))
	bar.add_child(UITheme.hint("@mouse_l", Loc.t("MAP_PICK")))
	bar.add_child(UITheme.hint("@mouse_r", Loc.t("MAP_UNMARK")))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(gap)
	for row: Array in [["R", "MAP_RESET", reset_view], ["F", "MAP_CENTER", centre_on_player],
			[InputSetup.label(&"map"), "MAP_CLOSE", close]]:
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 6)
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cap := UITheme.keycap(row[0])
		cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pair.add_child(cap)
		pair.add_child(_small_button(Loc.t(row[1]), row[2]))
		bar.add_child(pair)


static func _plate(pad: float) -> StyleBoxFlat:
	var s := UITheme.flat(Color(0.055, 0.04, 0.028, 0.86), Color(UITheme.PAINT, 0.4), 1, 2, pad)
	s.content_margin_top = pad * 0.7
	s.content_margin_bottom = pad * 0.7
	return s


static func _small_button(text: String, cb: Callable) -> Button:
	var b := UITheme.button(text, cb)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	for state: String in ["normal", "hover", "pressed"]:
		var s := UITheme.flat(Color(0.17, 0.115, 0.07, 0.9) if state == "normal" else Color(0.36, 0.22, 0.1, 0.95),
			Color(UITheme.PAINT, 0.45), 1, 2, 12.0)
		s.content_margin_top = 4
		s.content_margin_bottom = 4
		b.add_theme_stylebox_override(state, s)
	return b


# ---------------------------------------------------------------- opening

func open() -> void:
	_center = _clamp_center(MapData.to_uv(player.global_position.x, player.global_position.z))
	_select("")
	_read_markers()
	_sync_ground()
	UITheme.show_animated(self, true)
	if _ground.material == null:
		_loading.visible = true
		_atlas.request(player.world)
		while not _atlas.ready():
			await get_tree().process_frame
		for id: String in ["height", "water", "forest", "ink"]:
			_relief.set_shader_parameter(id + "_tex", _atlas.get(id))
		_ground.material = _relief
		_loading.visible = false


func close() -> void:
	_drag = false
	UITheme.show_animated(self, false)
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("map") or event.is_action_pressed("pause") or event.is_action_pressed("inventory"):
		close()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).physical_keycode:
			KEY_F: centre_on_player()
			KEY_R: reset_view()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_read_markers()
	if player.world.map_fog_rev != _fog_rev:
		_sync_ground()
	_write_header()
	_view.queue_redraw()  # the player's arrow is live


func reset_view() -> void:
	_zoom = MIN_ZOOM
	_center = Vector2(0.5, 0.5)
	_sync_ground()


func centre_on_player() -> void:
	_center = _clamp_center(MapData.to_uv(player.global_position.x, player.global_position.z))
	_sync_ground()


# ---------------------------------------------------------------- view maths

# Fit the whole valley at minimum zoom, even on tall displays.
func _layout_map() -> void:
	var height := maxf(minf(size.y - 160.0, (size.x - 156.0) / ASPECT), 120.0)
	_view.size = Vector2(height * ASPECT, height)
	_view.position = (size - _view.size) * 0.5 + Vector2(0, 6)
	_center = _clamp_center(_center)
	_place_legend()
	_sync_ground()


## Tells the painter where the valley lies on the screen and what has been walked.
func _sync_ground() -> void:
	_relief.set_shader_parameter("rect_size", size)
	_relief.set_shader_parameter("origin", _view.position + _uv_to_screen(Vector2.ZERO))
	_relief.set_shader_parameter("span", _map_px())
	_relief.set_shader_parameter("zoom", _zoom)
	if player and player.world and player.world.map_fog_rev != _fog_rev:
		_fog_rev = player.world.map_fog_rev
		var img := MapData.fog_image(player.world.map_fog)
		if _fog_tex == null:
			_fog_tex = ImageTexture.create_from_image(img)
			_relief.set_shader_parameter("fog_tex", _fog_tex)
		else:
			_fog_tex.update(img)
	_view.queue_redraw()
	_chrome.queue_redraw()


func _map_px() -> Vector2:
	return _view.size * _zoom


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


# ---------------------------------------------------------------- mouse

func _on_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var before := _screen_to_uv(mb.position)
			_zoom = clampf(_zoom * (1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), MIN_ZOOM, MAX_ZOOM)
			_center += before - _screen_to_uv(mb.position)  # zoom about the cursor
			_center = _clamp_center(_center)
			_sync_ground()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag = true
				_dragged = 0.0
				_teleport_click = mb.shift_pressed and OS.is_debug_build()
			elif _drag:
				_drag = false
				if _dragged < DRAG_SLOP:
					_click(mb.position)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			player.world.waypoint = Vector3.INF
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _drag:
			_dragged += mm.relative.length()
			if _dragged >= DRAG_SLOP:
				_center = _clamp_center(_center - mm.relative / _map_px())
				_sync_ground()


func _click(at: Vector2) -> void:
	var uv := _screen_to_uv(at)
	if _teleport_click:
		_teleport_on_map(uv)
		return
	var hit := _marker_at(at)
	if hit.is_empty():
		_select("")
		_toggle_waypoint(uv)
	else:
		_select(hit.id)
		Sfx.play(&"ui_click")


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


## Debug builds only (Shift+click): go and look at a distant site.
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


# ---------------------------------------------------------------- signs

func _read_markers() -> void:
	_refresh_t = REFRESH
	_markers = MapMarkers.collect(player)
	if _selected != "" and _find(_selected).is_empty():
		_select("")
	var kinds := PackedStringArray()
	for m in _markers:
		if not kinds.has(m.kind):
			kinds.append(m.kind)
	kinds.reverse()  # what matters most first
	if kinds != _legend_kinds or _legend.get_child_count() == 0:
		_legend_kinds = kinds
		_fill_legend()


func _find(id: String) -> Dictionary:
	for m in _markers:
		if m.id == id:
			return m
	return {}


func _shown(m: Dictionary) -> bool:
	return _zoom >= float(m.min_zoom) or m.id == _selected


## The sign under a point of the view. The nearest wins; of two as near, the one drawn on top.
func _marker_at(at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := PICK_RADIUS
	for m in _markers:
		var d := _world_to_screen(m.at.x, m.at.y).distance_to(at)
		if d <= best_d and _shown(m):
			best = m
			best_d = d
	return best


func _select(id: String) -> void:
	_selected = id
	var m := _find(id)
	_card.visible = not m.is_empty()
	_place_legend.call_deferred()
	if m.is_empty():
		return
	_card_icon.texture = MapIcons.texture(m.icon, m.color)
	_card_name.text = m.name
	var metres := roundi(Vector2(player.global_position.x, player.global_position.z).distance_to(m.at))
	_card_kind.text = "%s · %s" % [Loc.t("MAP_LEGEND_" + String(m.kind).to_upper()), Loc.t("HUD_DISTANCE", {"n": metres})]
	_card_desc.text = m.desc
	_card_desc.visible = m.desc != ""
	_card.reset_size.call_deferred()


func _mark_selected() -> void:
	var m := _find(_selected)
	if not m.is_empty():
		player.world.waypoint = player.world.ground_point(m.at.x, m.at.y)


func _fill_legend() -> void:
	for c in _legend.get_children():
		_legend.remove_child(c)
		c.queue_free()
	for kind: String in PackedStringArray(["you", "waypoint"]) + _legend_kinds:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 9)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sign := Control.new()
		sign.custom_minimum_size = Vector2(20, 20)
		sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sign.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		sign.draw.connect(func() -> void:
			if kind == "you":
				_paint_arrow(sign, Vector2(10, 11), Vector2.UP, 8.5)
			else:
				MapIcons.draw(sign, kind, Vector2(10, 10), 19.0))
		row.add_child(sign)
		row.add_child(UITheme.caption(Loc.t("MAP_LEGEND_MARK" if kind == "waypoint" else "MAP_LEGEND_" + kind.to_upper()), 14, UITheme.BONE, 400))
		_legend.add_child(row)
	_legend_panel.reset_size.call_deferred()


func _place_legend() -> void:
	_legend_panel.position = Vector2(28.0, size.y - 64.0 - _legend_panel.size.y)
	# on a small canvas (large UI scale) the open card takes the legend's place
	_legend_panel.visible = not _card.visible or _card.position.y + _card.size.y < _legend_panel.position.y


# ---------------------------------------------------------------- drawing

func _write_header() -> void:
	var w := player.world
	var at := player.global_position
	_place.text = Loc.t("REGION_%s" % String(w.region_at(at.x, at.z)).to_upper()) if MapData.explored(w.map_fog, at.x, at.z) \
		else Loc.t("MAP_UNEXPLORED")
	var lines := PackedStringArray()
	var story := HUD.story_line(w)
	if story != "":
		lines.append(story)
	if w.waypoint != Vector3.INF:
		lines.append(Loc.t("MAP_WAYPOINT_DIST", {"n": roundi(Vector2(w.waypoint.x - at.x, w.waypoint.z - at.z).length())}))
	_info.text = "   ·   ".join(lines)


func _draw_map() -> void:
	if player == null or player.world == null:
		return
	_labels.clear()
	var mouse := _view.get_local_mouse_position()
	var hover := {} if _drag else _marker_at(mouse)
	var here := _world_to_screen(player.global_position.x, player.global_position.z)
	_labels.append(Rect2(here - Vector2.ONE * 13.0, Vector2.ONE * 26.0))
	var on_screen := Rect2(-_view.position, size).grow(40.0)
	var named: Array[Dictionary] = []
	for m in _markers:
		var p := _world_to_screen(m.at.x, m.at.y)
		if not _shown(m) or not on_screen.has_point(p):
			continue
		var px := MapIcons.size_of(m.kind) * clampf(0.82 + 0.06 * _zoom, 0.85, 1.15)
		if float(m.area) > 0.0:
			_draw_search(p, m.area)
		if m.id == _selected:
			_view.draw_circle(p, px * 0.72, Color(UITheme.GOLD_HI, 0.22))
			_view.draw_arc(p, px * 0.72, 0.0, TAU, 40, Color(UITheme.GOLD_HI, 0.9), 2.0, true)
		MapIcons.draw(_view, m.icon, p, px * (1.12 if m.id == hover.get("id", "") else 1.0), m.color)
		_labels.append(Rect2(p - Vector2.ONE * px * 0.42, Vector2.ONE * px * 0.84))
		if _zoom >= float(m.label) or m.id == _selected or m.id == hover.get("id", ""):
			named.append(m)
	_draw_waypoint(here)
	# names: the sign under the mouse and the chosen one always, then the rest by weight wherever there is room
	named.reverse()
	for m in named:
		var p := _world_to_screen(m.at.x, m.at.y)
		var drop := MapIcons.size_of(m.kind) * 0.55
		var forced: bool = m.id == hover.get("id", "") or m.id == _selected
		var small: bool = m.kind == "landmark" and not forced
		var dims := [13, Color(UITheme.BONE, 0.85), 400] if small else [16, UITheme.BONE_HI, 600]
		if not _name(p + Vector2(0, drop + 18.0), m.name, dims[0], dims[1], dims[2], forced):
			_name(p - Vector2(0, drop + 6.0), m.name, dims[0], dims[1], dims[2], false)  # no room below: above
	_draw_regions()
	_draw_player(here)


## The names of the land, once any of it round their middle has been walked.
func _draw_regions() -> void:
	if _zoom > REGION_LABEL_TO:
		return
	var w := player.world
	for id: StringName in ForestWorld.REGIONS:
		var c: Vector2 = ForestWorld.REGIONS[id]
		if not _region_walked(w, id, c):
			continue
		_name(_world_to_screen(c.x, c.y) + Vector2(0, 34), Loc.t("REGION_%s" % String(id).to_upper()).to_upper(), 15,
			Color(0.93, 0.86, 0.68, 0.82), 400, false, 3)


static func _region_walked(w: ForestWorld, id: StringName, c: Vector2) -> bool:
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var p := c + Vector2(dx, dz) * 170.0
			if MapData.explored(w.map_fog, p.x, p.y) and w.region_at(p.x, p.y) == id:
				return true
	return false


func _name(at: Vector2, text: String, font_size: int, color: Color, weight: int, forced: bool, spacing := 0) -> bool:
	var font := UITheme.display_font(weight, spacing)
	var dims := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var box := Rect2(at - Vector2(dims.x * 0.5, font_size * 0.9), Vector2(dims.x, font_size * 1.2)).grow(2.0)
	if not forced:
		for used in _labels:
			if used.intersects(box):
				return false
	_labels.append(box)
	var pos := at - Vector2(dims.x * 0.5, 0.0)
	_view.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 6, Color(0.05, 0.035, 0.02, 0.85 * color.a))
	_view.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
	return true


## Ground to search: a broken ring, as long as it is wide in the valley (so drawn with the hide's own stretch).
func _draw_search(p: Vector2, metres: float) -> void:
	var r := _map_px() * metres / (2.0 * Vector2(MapData.extent_x(), MapData.extent_z()))
	r = r.max(Vector2(30, 20))
	for i in 18:
		var arc := PackedVector2Array()
		for k in 5:
			arc.append(p + Vector2.from_angle(TAU * (i + k * 0.15) / 18.0) * r)
		_view.draw_polyline(arc, Color(0.05, 0.03, 0.02, 0.6), 4.0, true)
		_view.draw_polyline(arc, Color(UITheme.GOLD_HI, 0.95), 2.0, true)


func _draw_waypoint(here: Vector2) -> void:
	var w := player.world
	if w.waypoint == Vector3.INF:
		return
	var p := _world_to_screen(w.waypoint.x, w.waypoint.z)
	_view.draw_dashed_line(here, p, Color(0.05, 0.03, 0.02, 0.5), 3.6, 9.0, true, true)
	_view.draw_dashed_line(here, p, Color(UITheme.BONE_HI, 0.75), 1.6, 9.0, true, true)
	MapIcons.draw(_view, "waypoint", p, MapIcons.size_of("waypoint"))


## The player: an arrow pointing where you look, on the spot of the valley you stand on.
func _draw_player(p: Vector2) -> void:
	var fwd3 := -player.global_transform.basis.z
	var dir := Vector2(fwd3.x, fwd3.z)
	if dir.length_squared() < 0.01:
		dir = Vector2.UP
	dir = (dir * _map_px() / Vector2(MapData.extent_x(), MapData.extent_z())).normalized()
	_view.draw_circle(p, 17.0, Color(0.05, 0.03, 0.02, 0.45))
	_view.draw_arc(p, 17.0, 0.0, TAU, 36, Color(UITheme.BONE_HI, 0.75), 1.6, true)
	_paint_arrow(_view, p, dir, 14.0)


static func _paint_arrow(canvas: CanvasItem, p: Vector2, dir: Vector2, length: float) -> void:
	var pts := Minimap.chevron(dir, length)
	for i in pts.size():
		pts[i] += p
	canvas.draw_colored_polygon(pts, UITheme.BONE_HI)
	canvas.draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.1, 0.06, 0.03), 1.8, true)


func _draw_chrome() -> void:
	# the land fades under the title and the key bar, so neither is ever read against signs
	var dark := Color(0.035, 0.026, 0.018, 0.9)
	for band: Array in [[0.0, 108.0], [size.y, size.y - 96.0]]:
		_chrome.draw_polygon(PackedVector2Array([Vector2(0, band[0]), Vector2(size.x, band[0]), Vector2(size.x, band[1]), Vector2(0, band[1])]),
			PackedColorArray([dark, dark, Color(dark, 0.0), Color(dark, 0.0)]))
	_draw_compass(Vector2(size.x - 66.0, 70.0))
	_draw_scale(Vector2(size.x - 44.0, size.y - 84.0))


func _draw_compass(c: Vector2) -> void:
	_chrome.draw_circle(c, 34.0, Color(0.055, 0.04, 0.028, 0.8))
	_chrome.draw_arc(c, 31.0, 0, TAU, 56, Color(UITheme.PAINT, 0.7), 1.4, true)
	for i in 8:
		var dir := Vector2.UP.rotated(TAU * i / 8.0)
		_chrome.draw_line(c + dir * 25.0, c + dir * 30.0, Color(UITheme.BONE, 0.6), 1.3, true)
	_chrome.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -12), c + Vector2(6, 4), c + Vector2(0, 1), c + Vector2(-6, 4)]), UITheme.GOLD)
	_chrome.draw_colored_polygon(PackedVector2Array([c + Vector2(0, 22), c + Vector2(4, 5), c + Vector2(-4, 5)]), Color(UITheme.BONE, 0.6))
	var font := UITheme.display_font(600)
	var n := Loc.t("MAP_NORTH")
	var width := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_chrome.draw_string(font, c + Vector2(-width * 0.5, -13), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.GOLD_HI)


## The same distance along both edges of the hide, since it is stretched wide. `corner` is the bottom right.
func _draw_scale(corner: Vector2) -> void:
	var metres := 1000.0 if _zoom < 2.0 else (500.0 if _zoom < 4.0 else 200.0)
	var px := _map_px() * metres / (2.0 * Vector2(MapData.extent_x(), MapData.extent_z()))
	var pts := PackedVector2Array([corner - Vector2(px.x, 0), corner, corner - Vector2(0, px.y)])
	_chrome.draw_polyline(pts, Color(0.05, 0.03, 0.02, 0.8), 5.0, true)
	_chrome.draw_polyline(pts, Color(UITheme.BONE_HI, 0.9), 2.0, true)
	for end: Array in [[pts[0], Vector2(0, 5)], [pts[2], Vector2(5, 0)]]:
		_chrome.draw_line(end[0] - end[1], end[0] + end[1], Color(UITheme.BONE_HI, 0.9), 2.0, true)
	var label := Loc.t("HUD_DISTANCE", {"n": int(metres)})
	var font := UITheme.display_font(500)
	var at := corner + Vector2(-px.x * 0.5 - font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x * 0.5, -8)
	_chrome.draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 6, Color(0.05, 0.03, 0.02, 0.85))
	_chrome.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.BONE_HI)
