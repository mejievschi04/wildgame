extends CanvasLayer
## DEV TOOL — Viewmodel Editor (debug builds only): calibrate how each held item sits in the hands, live, and save it
## into the item's ViewmodelProfile (data/viewmodel/<id>.tres).
##
##   F8   open / close (in the game, or in scenes/viewmodel_test_lab.tscn)
##   F7   while open: capture the mouse to look around and walk (F7 again frees it for the panel)
##
## Pick any item; move the fist (grip X/Y/Z); aim the handle and the forearm (yaw / pitch, degrees); turn the item
## round its handle (roll); bend the wrist; slide the fist along the handle; scale. Edit the rest hold or the aiming
## hold. Tune mass / sway / bob / sprint / breath / clearance. Try a FOV. Play a light or heavy blow, the guard, the
## aim, the equip. Gizmos show the grip point, the handle (green), the forearm (blue), the item's X (red) and the
## elbow the blows turn about (yellow). Reset goes back to the profile as it was when the editor first touched it;
## Save writes the .tres (ResourceSaver), so nothing has to be typed into code.

const PANEL_W := 430

var _panel: PanelContainer
var _box: VBoxContainer
var _item_pick: OptionButton
var _finger_pick: OptionButton
var _mode_aim: CheckBox
var _gizmo_box: CheckBox
var _status: Label
var _rows: Dictionary = {}       # key -> [HSlider, Label]
var _items: Array[StringName] = []
var _host: Node
var _id: StringName = &""
var _originals: Dictionary = {}  # id -> ViewmodelProfile (as first loaded this session), for Reset
var _gizmo: MeshInstance3D
var _gizmo_mesh: ImmediateMesh
var _syncing := false
var _blocking := false
var _aiming := false

# slider definitions: key, label, min, max, step
const HOLD_ROWS := [
	["gx", "Grip X", -0.8, 0.8, 0.005], ["gy", "Grip Y", -0.6, 0.8, 0.005], ["gz", "Grip Z", -0.6, 0.6, 0.005],
	["hyaw", "Handle yaw °", -180.0, 180.0, 1.0], ["hpitch", "Handle pitch °", -89.0, 89.0, 1.0],
	["fyaw", "Forearm yaw °", -180.0, 180.0, 1.0], ["fpitch", "Forearm pitch °", -89.0, 89.0, 1.0],
	["roll", "Handle roll °", -180.0, 180.0, 1.0], ["bend", "Wrist bend °", -80.0, 80.0, 1.0],
	["offset", "Fist along handle", -0.3, 0.3, 0.005], ["px", "Fist on item X", -0.2, 0.2, 0.002],
	["pz", "Fist on item Z", -0.2, 0.2, 0.002], ["scale", "Item scale", 0.3, 2.0, 0.01],
]
const FINGER_ROWS := [
	["f0", "Thumb curl °", -60.0, 60.0, 1.0], ["f1", "Index curl °", -60.0, 60.0, 1.0],
	["f2", "Middle curl °", -60.0, 60.0, 1.0], ["f3", "Ring curl °", -60.0, 60.0, 1.0],
	["f4", "Pinky curl °", -60.0, 60.0, 1.0],
]
const FEEL_ROWS := [
	["mass", "Mass", 0.2, 1.6, 0.01], ["sway", "Sway", 0.0, 2.0, 0.01], ["bob", "Bob", 0.0, 2.0, 0.01],
	["sprint", "Sprint drop", 0.0, 2.0, 0.01], ["breath", "Breath", 0.0, 2.0, 0.01],
	["length", "Clearance (m)", 0.1, 2.0, 0.01],
]


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not OS.is_debug_build():
		set_process(false)
		set_process_unhandled_input(false)
		return
	visible = false
	_build_ui()


func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	var k := (e as InputEventKey).keycode
	if k == KEY_F8:
		_toggle()
		get_viewport().set_input_as_handled()
	elif k == KEY_F7 and visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


func _toggle() -> void:
	_host = _find_host()
	if _host == null and not visible:
		return
	visible = not visible
	if visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_fill_items()
		_select(_host.current_item_id() if _host.has_method("current_item_id") else &"")
	else:
		_clear_gizmo()
		if _host and is_instance_valid(_host) and "fov_override" in _host:
			_host.fov_override = 0.0


func _find_host() -> Node:
	var t := get_tree()
	var h := t.get_first_node_in_group("viewmodel_host")
	if h == null:
		h = t.get_first_node_in_group("player")
	return h if h and h.has_method("rebuild_viewmodel") else null


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	_panel = PanelContainer.new()
	# on the left: the held items and hands are on the right of the view
	_panel.anchor_bottom = 1.0
	_panel.offset_right = PANEL_W
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.06, 0.07, 0.88)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_box)
	_title("Viewmodel Editor   (F8 close · F7 mouse)")
	_item_pick = OptionButton.new()
	_item_pick.item_selected.connect(func(i: int) -> void: _pick(_items[i]))
	_box.add_child(_item_pick)
	_mode_aim = CheckBox.new()
	_mode_aim.text = "Edit the AIM hold (right mouse button pose)"
	_mode_aim.toggled.connect(func(on: bool) -> void:
		var p := _prof()
		if p and on and not p.has_aim:
			_copy_rest_to_aim(p)
		_set_aim_preview(on)
		_sync_from_profile())
	_box.add_child(_mode_aim)
	_title("Hold")
	for r: Array in HOLD_ROWS:
		_row(r)
	_title("Fingers")
	_finger_pick = OptionButton.new()
	for f in ["Grip", "Partial", "Open", "Fist"]:
		_finger_pick.add_item(f)
	_finger_pick.item_selected.connect(func(i: int) -> void:
		var p := _prof()
		if p == null:
			return
		p.finger_pose = StringName(_finger_pick.get_item_text(i))
		var hand := _hand()
		if hand:
			HandModels.set_fingers(hand, p.finger_pose, 0.15))
	_box.add_child(_finger_pick)
	for k in FINGER_ROWS.size():
		_row(FINGER_ROWS[k])
	_title("Feel")
	for r: Array in FEEL_ROWS:
		_row(r)
	_title("View")
	_row(["fov", "FOV", 50.0, 110.0, 1.0])
	_gizmo_box = CheckBox.new()
	_gizmo_box.text = "Gizmos: grip, handle, forearm, elbow"
	_gizmo_box.button_pressed = true
	_gizmo_box.toggled.connect(func(_on: bool) -> void: _clear_gizmo())
	_box.add_child(_gizmo_box)
	_title("Preview")
	var row1 := HBoxContainer.new()
	_box.add_child(row1)
	_button(row1, "Blow", func() -> void: _preview("strike"))
	_button(row1, "Heavy", func() -> void: _preview("heavy_strike"))
	_button(row1, "Guard", func() -> void: _preview("block"))
	_button(row1, "Aim", func() -> void: _preview("aim"))
	_button(row1, "Equip", func() -> void: _preview("equip"))
	_title("Profile")
	var row2 := HBoxContainer.new()
	_box.add_child(row2)
	_button(row2, "Save", _save)
	_button(row2, "Reset", _reset)
	_button(row2, "Reload file", _reload)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 13)
	_box.add_child(_status)


func _title(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(1.0, 0.82, 0.5))
	_box.add_child(l)


func _row(r: Array) -> void:
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = r[1]
	l.custom_minimum_size.x = 140
	l.add_theme_font_size_override("font_size", 13)
	h.add_child(l)
	var s := HSlider.new()
	s.min_value = r[2]
	s.max_value = r[3]
	s.step = r[4]
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size.x = 170
	h.add_child(s)
	var v := Label.new()
	v.custom_minimum_size.x = 64
	v.add_theme_font_size_override("font_size", 13)
	h.add_child(v)
	_box.add_child(h)
	_rows[r[0]] = [s, v]
	s.value_changed.connect(func(x: float) -> void:
		v.text = ("%.3f" % x) if r[4] < 0.01 else ("%.2f" % x) if r[4] < 1.0 else ("%d" % x)
		if not _syncing:
			_changed(r[0], x))


func _button(parent: Control, t: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = t
	b.pressed.connect(cb)
	parent.add_child(b)


func _fill_items() -> void:
	_items.clear()
	_item_pick.clear()
	for item: ItemData in ItemDB.items.values():
		if item.is_equippable() and item.id != &"bow":
			_items.append(item.id)
	_items.sort()
	for id in _items:
		_item_pick.add_item(String(id))


func _select(id: StringName) -> void:
	if not id in _items:
		id = _items[0] if not _items.is_empty() else &""
	_item_pick.select(_items.find(id))
	_pick(id)


func _pick(id: StringName) -> void:
	_id = id
	_mode_aim.set_pressed_no_signal(false)
	_set_aim_preview(false)
	if _host.has_method("preview_equip"):
		_host.preview_equip(id)
	_sync_from_profile()
	_say("%s · %s" % [id, _prof().resource_path if _prof() and _prof().resource_path != "" else "(no profile file yet: Save creates it)"])


# ---------------------------------------------------------------- profile <-> sliders

func _prof() -> ViewmodelProfile:
	if _id == &"":
		return null
	var p := HandModels.profile(_id)
	if not _originals.has(_id):
		_originals[_id] = p.duplicate()
	return p


static func _angles(d: Vector3) -> Vector2:
	var n := d.normalized() if d.length() > 0.0001 else Vector3.FORWARD
	return Vector2(rad_to_deg(atan2(n.x, -n.z)), rad_to_deg(asin(clampf(n.y, -1.0, 1.0))))


static func _dir(yaw_deg: float, pitch_deg: float) -> Vector3:
	var y := deg_to_rad(yaw_deg)
	var p := deg_to_rad(pitch_deg)
	return Vector3(sin(y) * cos(p), sin(p), -cos(y) * cos(p))


func _sync_from_profile() -> void:
	var p := _prof()
	if p == null:
		return
	var aim := _mode_aim.button_pressed
	var g := p.aim_grip_position if aim else p.grip_position
	var h := _angles(p.aim_handle_direction if aim else p.handle_direction)
	var f := _angles(p.aim_forearm_direction if aim else p.forearm_direction)
	_syncing = true
	var vals := {"gx": g.x, "gy": g.y, "gz": g.z, "hyaw": h.x, "hpitch": h.y, "fyaw": f.x, "fpitch": f.y,
		"roll": p.aim_handle_roll if aim else p.handle_roll, "bend": p.aim_wrist_bend if aim else p.wrist_bend,
		"offset": p.grip_offset, "px": p.grip_point.x, "pz": p.grip_point.z, "scale": p.item_scale, "mass": p.mass, "sway": p.sway, "bob": p.bob,
		"sprint": p.sprint, "breath": p.breath, "length": p.length, "fov": _fov()}
	var fc := p.finger_curl.duplicate()
	fc.resize(5)
	for k in 5:
		vals["f%d" % k] = fc[k]
	_finger_pick.select(maxi(["Grip", "Partial", "Open", "Fist"].find(String(p.finger_pose)), 0))
	for k: String in vals:
		var s: HSlider = _rows[k][0]
		s.value = vals[k]
		s.value_changed.emit(s.value)  # refresh the value label
	_syncing = false


func _changed(key: String, x: float) -> void:
	var p := _prof()
	if key == "fov":
		_set_fov(x)
		return
	if p == null:
		return
	var aim := _mode_aim.button_pressed
	var v := func(k: String) -> float: return (_rows[k][0] as HSlider).value
	match key:
		"gx", "gy", "gz":
			var g := Vector3(v.call("gx"), v.call("gy"), v.call("gz"))
			if aim:
				p.aim_grip_position = g
			else:
				p.grip_position = g
		"hyaw", "hpitch":
			var d := _dir(v.call("hyaw"), v.call("hpitch"))
			if aim:
				p.aim_handle_direction = d
			else:
				p.handle_direction = d
		"fyaw", "fpitch":
			var d := _dir(v.call("fyaw"), v.call("fpitch"))
			if aim:
				p.aim_forearm_direction = d
			else:
				p.forearm_direction = d
		"roll":
			if aim:
				p.aim_handle_roll = x
			else:
				p.handle_roll = x
		"bend":
			if aim:
				p.aim_wrist_bend = x
			else:
				p.wrist_bend = x
		"f0", "f1", "f2", "f3", "f4":
			var fc := p.finger_curl.duplicate()
			fc.resize(5)
			fc[int(key.substr(1))] = x
			p.finger_curl = fc
			var hand := _hand()
			if hand:
				FingerAdjust.attach(hand, fc)
		"offset":
			p.grip_offset = x
		"px":
			p.grip_point.x = x
		"pz":
			p.grip_point.z = x
		"scale":
			p.item_scale = x
		_:
			p.set(key, x)  # feel values (the motion reads them every frame)
	if key in ["gx", "gy", "gz", "hyaw", "hpitch", "fyaw", "fpitch", "roll", "bend", "offset", "px", "pz", "scale"]:
		_apply_hold()


## The visual re-posed from the profile: cheap enough to do on every slider step.
func _apply_hold() -> void:
	var vis: Node3D = _host.current_visual() if _host.has_method("current_visual") else null
	if vis and is_instance_valid(vis):
		HandModels.apply_hold(_id, vis, 1.0 if _mode_aim.button_pressed else 0.0)


## The right hand model of the item now in hand.
func _hand() -> Node:
	var vis: Node3D = _host.current_visual() if _host.has_method("current_visual") else null
	if vis == null or not is_instance_valid(vis):
		return null
	return vis.get_node_or_null("Model/Hand")


func _copy_rest_to_aim(p: ViewmodelProfile) -> void:
	p.has_aim = true
	p.aim_grip_position = p.grip_position
	p.aim_handle_direction = p.handle_direction
	p.aim_forearm_direction = p.forearm_direction
	p.aim_handle_roll = p.handle_roll
	p.aim_wrist_bend = p.wrist_bend
	_host.rebuild_viewmodel(_id)  # the hand gets its aim rotation meta


# ---------------------------------------------------------------- preview, FOV

func _set_aim_preview(on: bool) -> void:
	_aiming = on
	if _host is Player:
		(_host as Player).aiming = on
	elif _host.has_method("preview"):
		_host.preview("aim" if on else "rest")
	_apply_hold()


func _preview(kind: String) -> void:
	if _host is Player:
		var pl := _host as Player
		match kind:
			"strike":
				pl.stats.stamina = 100.0
				pl.swing(false)
			"heavy_strike":
				pl.stats.stamina = 100.0
				pl.swing(true)
			"block":
				_blocking = not _blocking
				pl._set_blocking(_blocking)
			"aim":
				_mode_aim.button_pressed = not _mode_aim.button_pressed
			"equip":
				pl.rebuild_viewmodel(_id)
	elif _host.has_method("preview"):
		match kind:
			"aim":
				_mode_aim.button_pressed = not _mode_aim.button_pressed
			"equip":
				_host.rebuild_viewmodel(_id)
			_:
				_host.preview(kind)


func _fov() -> float:
	if "fov_override" in _host and float(_host.fov_override) > 0.0:
		return _host.fov_override
	var cam := get_viewport().get_camera_3d()
	return cam.fov if cam else 80.0


func _set_fov(x: float) -> void:
	if "fov_override" in _host:
		_host.fov_override = x
	else:
		var cam := get_viewport().get_camera_3d()
		if cam:
			cam.fov = x


# ---------------------------------------------------------------- save / reset

func _save() -> void:
	var p := _prof()
	if p == null:
		return
	var path := p.resource_path if p.resource_path != "" else "%s/%s.tres" % [HandModels.PROFILE_DIR, _id]
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := ResourceSaver.save(p, path)
	if err == OK:
		p.take_over_path(path)
		_originals[_id] = p.duplicate()
		_host.rebuild_viewmodel(_id)
		_say("Saved %s" % path)
	else:
		_say("Could not save %s (error %d). An exported build cannot write res://: run from the project." % [path, err])


func _reset() -> void:
	var p := _prof()
	var o: ViewmodelProfile = _originals.get(_id)
	if p == null or o == null:
		return
	for prop in o.get_property_list():
		if prop.usage & PROPERTY_USAGE_STORAGE and prop.name != "script" and prop.name != "resource_path":
			p.set(prop.name, o.get(prop.name))
	_host.rebuild_viewmodel(_id)
	_sync_from_profile()
	_say("Reset %s to how it was when the editor first opened it" % _id)


func _reload() -> void:
	HandModels.reload_profiles()
	_originals.erase(_id)
	var path := "%s/%s.tres" % [HandModels.PROFILE_DIR, _id]
	if ResourceLoader.exists(path):
		ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	_host.rebuild_viewmodel(_id)
	_sync_from_profile()
	_say("Reloaded %s from disk" % path)


func _say(t: String) -> void:
	if _status:
		_status.text = t


# ---------------------------------------------------------------- gizmos

func _process(_delta: float) -> void:
	if not visible or _host == null or not is_instance_valid(_host):
		return
	if not _gizmo_box.button_pressed:
		return
	var vis: Node3D = _host.current_visual() if _host.has_method("current_visual") else null
	if vis == null or not is_instance_valid(vis) or _id == &"":
		_clear_gizmo()
		return
	if _gizmo == null or not is_instance_valid(_gizmo) or _gizmo.get_parent() != vis.get_parent():
		_clear_gizmo()
		_gizmo = MeshInstance3D.new()
		_gizmo.name = "ViewmodelGizmo"
		_gizmo_mesh = ImmediateMesh.new()
		_gizmo.mesh = _gizmo_mesh
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.no_depth_test = true
		m.render_priority = 100
		_gizmo.material_override = m
		_gizmo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vis.get_parent().add_child(_gizmo)  # hand anchor space, like the profile
	_draw_gizmo(vis)


func _draw_gizmo(vis: Node3D) -> void:
	var p := _prof()
	var aim := _mode_aim.button_pressed
	_gizmo_mesh.clear_surfaces()
	_gizmo_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	# the blow pose turns the whole item root: draw through its transform so the gizmo follows swings
	var xf := vis.transform
	var g := p.position(aim)
	var b := p.item_basis(aim)
	_line(xf * g, xf * (g + b.y * 0.25), Color.GREEN)
	_line(xf * g, xf * (g + p.forearm(aim) * 0.3), Color(0.3, 0.5, 1.0))
	_line(xf * g, xf * (g + b.x * 0.12), Color.RED)
	_cross(xf * g, 0.02, Color.WHITE)
	_cross(xf * HandModels.swing_pivot(_id), 0.03, Color.YELLOW)
	_gizmo_mesh.surface_end()


func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_gizmo_mesh.surface_set_color(c)
	_gizmo_mesh.surface_add_vertex(a)
	_gizmo_mesh.surface_set_color(c)
	_gizmo_mesh.surface_add_vertex(b)


func _cross(p: Vector3, s: float, c: Color) -> void:
	for ax: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		_line(p - ax * s, p + ax * s, c)


func _clear_gizmo() -> void:
	if _gizmo and is_instance_valid(_gizmo):
		_gizmo.queue_free()
	_gizmo = null
