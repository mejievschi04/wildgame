class_name BuildMenu
extends Control
## The building page: the trades as tabs, their pieces as cards, and on the stone the hovered one: a live, slowly turning
## model (its own little world) and what it costs. Mouse, arrows and gamepad focus work. A click takes the blueprint.

signal chosen(piece_id: StringName)
signal closed

const MARKS := ["hut", "log_wall", "fire", "snare"]
const GROUPS := [
	["BUILD_GROUP_SHELTER", ["hut", "house", "longhouse", "canopy", "lookout", "foundation"]],
	["BUILD_GROUP_WALLS", ["wall", "log_wall", "mud_wall", "bone_wall", "doorway", "window_wall", "half_wall", "door", "pillar", "roof", "leaf_roof", "log_roof", "platform", "stairs", "ladder", "gable", "fence", "palisade", "defensive_spikes"]],
	["BUILD_GROUP_CAMP", ["campfire", "bonfire", "leaf_bed", "storage", "chest", "drying_rack", "smoker", "rain_catcher", "garden_bed"]],
	["BUILD_GROUP_TRAPS", ["snare", "noose", "spike_trap", "deadfall"]],
]

var player: Player
var _buttons: Array[Button] = []
var _list: GridContainer
var _group_buttons: Array[Button] = []
var _shown := 0
var _title: Label
var _desc: Label
var _cost: VBoxContainer
var _pv_pivot: Node3D
var _pv_cam: Camera3D
var _pv_id: StringName = &""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(UITheme.INK, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var canvas := Control.new()
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	resized.connect(func() -> void: UITheme.fit_canvas(canvas, size))
	UITheme.fit_canvas(canvas, size)
	var cols := HBoxContainer.new()
	cols.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 90
	cols.offset_right = -90
	cols.offset_top = 64
	cols.offset_bottom = -70
	cols.add_theme_constant_override("separation", 26)
	canvas.add_child(cols)
	var sheet := PanelContainer.new()
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.add_theme_stylebox_override("panel", UITheme.hide_box(32.0))
	cols.add_child(sheet)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	sheet.add_child(v)
	UITheme.page_head(v, Loc.t("BUILD_MENU_TITLE"))
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 8)
	v.add_child(strip)
	for i in GROUPS.size():
		var gb := Button.new()
		gb.custom_minimum_size.y = 46
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gb.pressed.connect(_show_group.bind(i))
		gb.pressed.connect(Sfx.ui_click)
		strip.add_child(gb)
		_group_buttons.append(gb)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_list = GridContainer.new()
	_list.columns = 2
	_list.add_theme_constant_override("h_separation", 10)
	_list.add_theme_constant_override("v_separation", 10)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	var hint := UITheme.caption(Loc.t("BUILD_MENU_HINT"), 15, Color(UITheme.BONE, 0.65), 400)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 500
	card.add_theme_stylebox_override("panel", UITheme.slab_box(26.0))
	cols.add_child(card)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 10)
	card.add_child(info)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.cell_box(Color.WHITE, 4.0))
	frame.add_child(_build_preview())
	info.add_child(frame)
	_title = UITheme.caption("", 29, UITheme.BONE_HI, 600, 1)
	info.add_child(_title)
	_desc = UITheme.label("", "SmallLabel")
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.add_theme_color_override("font_color", Color(UITheme.BONE, 0.85))
	info.add_child(_desc)
	info.add_child(UITheme.paint_rule())
	info.add_child(UITheme.caption(Loc.t("BUILD_COST").to_upper(), 14, UITheme.GOLD, 500, 2))
	_cost = VBoxContainer.new()
	_cost.add_theme_constant_override("separation", 6)
	info.add_child(_cost)
	var bar := HBoxContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.offset_top = -50
	bar.offset_bottom = -14
	bar.add_theme_constant_override("separation", 40)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(bar)
	bar.add_child(UITheme.hint("@mouse_l", Loc.t("BUILD_TAKE")))
	bar.add_child(UITheme.hint("Esc", Loc.t("INV_BAR_CLOSE")))
	_show_group(0)


## Little 3D stage for the piece preview: own world, soft daylight, transparent background.
func _build_preview() -> Control:
	var holder := SubViewportContainer.new()
	holder.custom_minimum_size = Vector2(440, 300)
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
	var dist := box.size.length() * 1.5 + 0.6
	_pv_cam.position = Vector3(0, c.y + dist * 0.42, dist)
	_pv_cam.look_at(Vector3(0, c.y, 0))


func _process(delta: float) -> void:
	if visible and _pv_pivot:
		_pv_pivot.rotate_y(delta * 0.5)


func _show_group(index: int) -> void:
	_shown = index
	for i in _group_buttons.size():
		UITheme.paint_tab(_group_buttons[i], MARKS[i], Loc.t(GROUPS[i][0]), i == index)
	for c in _list.get_children():
		c.queue_free()
	_buttons.clear()
	var ids := _visible_ids(index)
	for raw in ids:
		var id := StringName(str(raw))
		var b := _card(id)
		b.mouse_entered.connect(b.grab_focus)  # one lit card, whether by mouse or by arrows
		b.focus_entered.connect(_show_info.bind(id))
		_list.add_child(b)
		_buttons.append(b)
	if not _buttons.is_empty():
		_show_info(StringName(str(ids[0])))


## Enough on him, or at least begun: brighter. The blueprint can be laid with nothing at all.
func _card(id: StringName) -> Button:
	var cost := ItemDB.piece_cost(id)
	var b := UITheme.button("", _choose.bind(id))
	b.custom_minimum_size.y = 74
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override("focus", UITheme.chosen_box())
	b.add_theme_stylebox_override("hover", UITheme.chosen_box())
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 14
	h.offset_right = -10
	h.add_theme_constant_override("separation", 14)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	h.add_child(UITheme.picture(UITheme.icon(String(id) if PrimalIcons.SVG.has(String(id)) else "tent", UITheme.GOLD_HI, 32), 38, true))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var name := UITheme.caption(Loc.t("BUILD_%s" % String(id).to_upper()), 18, UITheme.BONE_HI, 600)
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name)
	var parts := HBoxContainer.new()
	parts.add_theme_constant_override("separation", 12)
	parts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(parts)
	for item: StringName in cost:
		var part := HBoxContainer.new()
		part.add_theme_constant_override("separation", 3)
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.add_child(UITheme.picture(AssetLib.item_icon(item), 24))
		var l := UITheme.caption(str(int(cost[item])), 14, UITheme.GOOD if _have(item) >= int(cost[item]) else Color(UITheme.BONE, 0.65), 500)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.add_child(l)
		parts.add_child(part)
	return b


func _have(item: StringName) -> int:
	return player.inventory.count_of(item) if player else 0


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
	for c in _cost.get_children():
		c.queue_free()
	var cost := ItemDB.piece_cost(id)
	for item: StringName in cost:
		var need := int(cost[item])
		var ok := _have(item) >= need
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UITheme.cell_box(Color(1, 1, 1, 0.9), 5.0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		p.add_child(row)
		row.add_child(UITheme.picture(AssetLib.item_icon(item), 38))
		var l := UITheme.caption(ItemDB.get_item(item).display_name(), 16, UITheme.BONE, 500)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UITheme.caption("%d / %d" % [_have(item), need], 18, UITheme.GOOD if ok else UITheme.BAD, 600))
		row.add_child(UITheme.picture(UITheme.icon("check" if ok else "cross", UITheme.GOOD if ok else UITheme.BAD, 20), 22, true))
		_cost.add_child(p)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("build_menu") or event.is_action_pressed("pause") or event.is_action_pressed("inventory"):
		close()
		get_viewport().set_input_as_handled()
