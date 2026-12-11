class_name BuildMenu
extends Control
## Radial build menu (GDD §12 "Build radial menu"). Mouse, keyboard (Tab/arrows) and gamepad focus work.
## The centre shows a live, slowly turning 3D preview of the hovered piece (its own little world).

signal chosen(piece_id: StringName)
signal closed

## Hide board, one trade at a time: shelter, walls, camp, traps. The old ring no longer fits the pieces.
const GROUPS := [
	["BUILD_GROUP_SHELTER", ["hut", "house", "longhouse", "canopy", "lookout", "foundation"]],
	["BUILD_GROUP_WALLS", ["wall", "log_wall", "mud_wall", "bone_wall", "doorway", "window_wall", "half_wall", "door", "pillar", "roof", "leaf_roof", "log_roof", "platform", "stairs", "ladder", "gable", "fence", "palisade", "defensive_spikes"]],
	["BUILD_GROUP_CAMP", ["campfire", "bonfire", "leaf_bed", "storage", "chest", "drying_rack", "smoker", "rain_catcher", "garden_bed"]],
	["BUILD_GROUP_TRAPS", ["snare", "noose", "spike_trap", "deadfall"]],
]

var player: Player
var _buttons: Array[Button] = []
var _list: VBoxContainer
var _group_buttons: Array[Button] = []
var _shown := 0
var _title: Label
var _desc: Label
var _cost: RichTextLabel
var _pv_pivot: Node3D
var _pv_cam: Camera3D
var _pv_id: StringName = &""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.035, 0.025, 0.016, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var board := PanelContainer.new()
	board.set_anchors_preset(Control.PRESET_CENTER)
	board.custom_minimum_size = Vector2(980, 560)
	board.offset_left = -490
	board.offset_top = -280
	board.offset_right = 490
	board.offset_bottom = 280
	board.add_theme_stylebox_override("panel", UITheme.hide_box(28))
	add_child(board)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 16)
	board.add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	margin.add_child(cols)
	var groups := VBoxContainer.new()
	groups.custom_minimum_size = Vector2(168, 0)
	groups.add_theme_constant_override("separation", 8)
	cols.add_child(groups)
	var head := UITheme.caption(Loc.t("BUILD_MENU_TITLE"), 18, UITheme.GOLD, 600)
	groups.add_child(head)
	for i in GROUPS.size():
		var gb := UITheme.button(Loc.t(GROUPS[i][0]), _show_group.bind(i))
		gb.custom_minimum_size = Vector2(160, 42)
		gb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		groups.add_child(gb)
		_group_buttons.append(gb)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(280, 500)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cols.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	_list.custom_minimum_size = Vector2(260, 0)
	scroll.add_child(_list)
	var info := VBoxContainer.new()
	info.custom_minimum_size = Vector2(360, 0)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	cols.add_child(info)
	info.add_child(_build_preview())
	_title = UITheme.label("", "HeadingLabel")
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_child(_title)
	_desc = UITheme.label("", "SmallLabel")
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.custom_minimum_size = Vector2(340, 72)
	_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_child(_desc)
	_cost = RichTextLabel.new()
	_cost.bbcode_enabled = true
	_cost.fit_content = true
	_cost.scroll_active = false
	_cost.custom_minimum_size = Vector2(340, 80)
	_cost.add_theme_color_override("default_color", UITheme.BONE)
	_cost.add_theme_font_size_override("normal_font_size", 16)
	info.add_child(_cost)
	var body := VitalGauge.Plate.new()
	body.compact = true
	body.player = player
	info.add_child(body)
	var hint := UITheme.label(Loc.t("BUILD_MENU_HINT"), "MutedLabel")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_child(hint)
	_show_group(0)


## Little 3D stage for the piece preview: own world, soft daylight, transparent background.
func _build_preview() -> Control:
	var holder := SubViewportContainer.new()
	holder.custom_minimum_size = Vector2(330, 96)
	holder.stretch = true
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	holder.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.6, 0.56)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	vp.add_child(sun)
	_pv_cam = Camera3D.new()
	_pv_cam.fov = 32.0
	vp.add_child(_pv_cam)
	_pv_pivot = Node3D.new()
	vp.add_child(_pv_pivot)
	return holder


func _show_preview(id: StringName) -> void:
	if id == _pv_id or _pv_pivot == null or not _pv_pivot.is_inside_tree():
		return
	_pv_id = id
	for c in _pv_pivot.get_children():
		_pv_pivot.remove_child(c)
		c.queue_free()
	var v := BuildingVisuals.build(id, 0, 1)
	_pv_pivot.add_child(v)
	var box := AABB()
	var first := true
	var inv := _pv_pivot.global_transform.affine_inverse()
	for mi: MeshInstance3D in v.find_children("*", "MeshInstance3D", true, false):
		var b := (inv * mi.global_transform) * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var c := box.get_center()
	v.position = Vector3(-c.x, 0, -c.z)  # spin about the piece centre
	var dist := box.size.length() * 1.35 + 0.6
	_pv_cam.position = Vector3(0, c.y + dist * 0.42, dist)
	_pv_cam.look_at(Vector3(0, c.y, 0))


func _process(delta: float) -> void:
	if visible and _pv_pivot:
		_pv_pivot.rotate_y(delta * 0.5)


func _show_group(index: int) -> void:
	_shown = index
	for i in _group_buttons.size():
		_group_buttons[i].modulate = UITheme.GOLD if i == index else Color.WHITE
	for c in _list.get_children():
		c.queue_free()
	_buttons.clear()
	var ids := _visible_ids(index)
	for raw in ids:
		var id := StringName(str(raw))
		var b := UITheme.button(Loc.t("BUILD_%s" % String(id).to_upper()), _choose.bind(id))
		b.custom_minimum_size = Vector2(250, 40)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.icon = UITheme.icon(String(id) if PrimalIcons.SVG.has(String(id)) else "tent", UITheme.BONE, 20)
		b.mouse_entered.connect(_show_info.bind(id))
		b.focus_entered.connect(_show_info.bind(id))
		_list.add_child(b)
		_buttons.append(b)
	if not _buttons.is_empty():
		_show_info(StringName(str(ids[0])))


func open() -> void:
	UITheme.show_animated(self, true)
	if _visible_ids(_shown).is_empty():
		for i in GROUPS.size():
			if not _visible_ids(i).is_empty():
				_shown = i
				break
	_show_group(_shown)
	if not _buttons.is_empty():
		_buttons[0].grab_focus.call_deferred()


func close() -> void:
	UITheme.show_animated(self, false)
	closed.emit()


func _visible_ids(index: int) -> Array:
	var out: Array = []
	for raw in GROUPS[index][1]:
		var id := StringName(str(raw))
		if _piece_allowed(id):
			out.append(id)
	return out


## The evening kit is the campfire and the canopy until that night is won.
func _piece_allowed(id: StringName) -> bool:
	if player == null or not FirstNight.limits_lists(player):
		return true
	return FirstNightKit.new().allowed_piece(id)


func _choose(id: StringName) -> void:
	visible = false
	chosen.emit(id)


func _show_info(id: StringName) -> void:
	_show_preview(id)
	_title.text = Loc.t("BUILD_%s" % String(id).to_upper())
	_desc.text = Loc.t("BUILD_%s_DESC" % String(id).to_upper())
	var lines := PackedStringArray(["[center]" + Loc.t("BUILD_COST")])
	var cost := ItemDB.piece_cost(id)
	for item: StringName in cost.keys():
		var have := player.inventory.count_of(item) if player else 0
		var need := int(cost[item])
		lines.append("[color=%s]%s  %d / %d[/color]" % ["#B7C99A" if have >= need else "#D98B7A",
			ItemDB.get_item(item).display_name(), mini(have, need), need])
	_cost.text = "\n".join(lines) + "[/center]"


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("build_menu") or event.is_action_pressed("pause") or event.is_action_pressed("inventory"):
		close()
		get_viewport().set_input_as_handled()
