class_name CraftScreen
extends Control
## Crafting on its own screen (K). Pick a recipe, press once, it is made immediately.
## Same hide-and-stone look as the inventory, without the wait bar or the empty locked cells.

signal closed
signal inventory_requested

const GROUPS: Array[StringName] = [&"arms", &"ranged", &"tools", &"materials", &"shelter", &"fire", &"food", &"other"]

var player: Player
var _group: StringName = &"arms"
var _selected: RecipeData
var _dirty := true
var _group_buttons: Array[Button] = []
var _list: VBoxContainer
var _title: Label
var _cat: Label
var _desc: Label
var _icon: TextureRect
var _needs: VBoxContainer
var _extra: RichTextLabel
var _can: Label
var _make: Button
var _swatches: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.035, 0.025, 0.016, 0.78)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 36
	root.offset_top = 18
	root.offset_right = -36
	root.offset_bottom = -16
	root.add_theme_constant_override("separation", 14)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.add_child(_header())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)
	body.add_child(_categories())
	body.add_child(_recipe_list())
	body.add_child(_detail())
	root.add_child(_bar())


func bind(p: Player) -> void:
	player = p
	p.inventory.changed.connect(func() -> void: _dirty = true)


func open() -> void:
	if player and not _group_has_any(_group):
		for g: StringName in GROUPS:
			if _group_has_any(g):
				_group = g
				break
	_dirty = true
	UITheme.show_animated(self, true)


func close() -> void:
	UITheme.show_animated(self, false)
	closed.emit()


func _header() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var title := UITheme.caption(Loc.t("TAB_CRAFT").to_upper(), 32, UITheme.GOLD_HI, 600, 2)
	h.add_child(title)
	var sub := UITheme.caption(Loc.t("CRAFT_INSTANT"), 16, Color(UITheme.BONE, 0.7), 400)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(sub)
	var pad := Control.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(pad)
	h.add_child(UITheme.hint(InputSetup.label(&"craft"), Loc.t("INV_BAR_CLOSE")))
	return h


func _categories() -> Control:
	var banner := PanelContainer.new()
	banner.custom_minimum_size.x = 248
	banner.add_theme_stylebox_override("panel", UITheme.hide_box(22.0))
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 2)
	banner.add_child(left)
	for g: StringName in GROUPS:
		var tb := Button.new()
		tb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size.y = 48
		tb.add_theme_constant_override("h_separation", 12)
		tb.add_theme_font_override("font", UITheme.display_font(500, 1))
		tb.add_theme_font_size_override("font_size", 18)
		tb.set_meta("group", g)
		tb.pressed.connect(_pick_group.bind(g))
		tb.pressed.connect(Sfx.ui_click)
		left.add_child(tb)
		_group_buttons.append(tb)
	return banner


func _recipe_list() -> Control:
	var wrap := PanelContainer.new()
	wrap.custom_minimum_size.x = 520
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_theme_stylebox_override("panel", UITheme.slab_box(16.0, Color(1, 1, 1, 0.9)))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	return wrap


func _detail() -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 420
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.slab_box(28.0))
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 10)
	card.add_child(detail)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	detail.add_child(top)
	var textcol := VBoxContainer.new()
	textcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	textcol.add_theme_constant_override("separation", 6)
	top.add_child(textcol)
	_title = UITheme.caption("", 30, UITheme.BONE_HI, 600, 1)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	textcol.add_child(_title)
	_cat = UITheme.caption("", 16, UITheme.GOLD, 400, 1)
	textcol.add_child(_cat)
	_desc = UITheme.label("", "SmallLabel")
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.add_theme_color_override("font_color", Color(UITheme.BONE, 0.88))
	textcol.add_child(_desc)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(148, 148)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_icon)
	detail.add_child(UITheme.caption(Loc.t("CRAFT_NEED").to_upper(), 15, UITheme.GOLD, 500, 1))
	_needs = VBoxContainer.new()
	_needs.add_theme_constant_override("separation", 6)
	_needs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.add_child(_needs)
	_extra = RichTextLabel.new()
	_extra.bbcode_enabled = true
	_extra.fit_content = true
	_extra.scroll_active = false
	_extra.add_theme_color_override("default_color", UITheme.BONE)
	_extra.add_theme_font_size_override("normal_font_size", 16)
	detail.add_child(_extra)
	_can = UITheme.caption("", 18, UITheme.GOOD, 600)
	detail.add_child(_can)
	_make = Button.new()
	_make.custom_minimum_size = Vector2(0, 72)
	_make.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_make.focus_mode = Control.FOCUS_ALL
	var bone := Color("#E6D7B8")
	_make.add_theme_stylebox_override("normal", UITheme.stroke_box(bone, 24.0, 10.0))
	_make.add_theme_stylebox_override("hover", UITheme.stroke_box(Color("#F6EBD2"), 24.0, 10.0))
	_make.add_theme_stylebox_override("pressed", UITheme.stroke_box(UITheme.GOLD, 24.0, 10.0))
	_make.add_theme_stylebox_override("hover_pressed", UITheme.stroke_box(UITheme.GOLD, 24.0, 10.0))
	_make.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_make.add_theme_stylebox_override("disabled", UITheme.stroke_box(Color(0.42, 0.36, 0.28, 0.75), 24.0, 10.0))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		_make.add_theme_color_override(c, UITheme.INK)
	_make.add_theme_color_override("font_disabled_color", Color(UITheme.INK, 0.55))
	_make.add_theme_font_override("font", UITheme.display_font(600, 2))
	_make.add_theme_font_size_override("font_size", 24)
	_make.pressed.connect(_craft_now)
	detail.add_child(_make)
	return card


func _bar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.custom_minimum_size.y = 36
	bar.add_theme_constant_override("separation", 28)
	var lead := Control.new()
	lead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(lead)
	bar.add_child(UITheme.hint("@mouse_l", Loc.t("HINT_SELECT")))
	bar.add_child(UITheme.hint("Enter", Loc.t("CRAFT_DO")))
	bar.add_child(UITheme.hint(InputSetup.label(&"inventory"), Loc.t("TAB_INVENTORY")))
	var mid := Control.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(mid)
	bar.add_child(UITheme.hint("Esc", Loc.t("INV_BAR_CLOSE")))
	return bar


func _process(_delta: float) -> void:
	if not visible or player == null or not _dirty:
		return
	_dirty = false
	_refresh()


func _pick_group(g: StringName) -> void:
	_group = g
	_selected = null
	_dirty = true


func _refresh() -> void:
	var shown: Array[RecipeData] = []
	for r: RecipeData in ItemDB.all_recipes():
		if _cat_of(r) == _group:
			shown.append(r)
	shown.sort_custom(func(a: RecipeData, b: RecipeData) -> bool:
		var ca := _can_make(a)
		var cb := _can_make(b)
		if (ca > 0) != (cb > 0):
			return ca > 0
		return ItemDB.get_item(a.result).display_name() < ItemDB.get_item(b.result).display_name())
	for b in _group_buttons:
		_paint_group(b, b.get_meta("group") == _group)
	if _selected == null or _cat_of(_selected) != _group:
		_selected = null
		for r in shown:
			if _can_make(r) > 0:
				_selected = r
				break
		if _selected == null and not shown.is_empty():
			_selected = shown[0]
	for c in _list.get_children():
		c.queue_free()
	if shown.is_empty():
		var empty := UITheme.caption(Loc.t("CRAFT_EMPTY"), 18, Color(UITheme.BONE, 0.6), 400)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(empty)
	for r in shown:
		_list.add_child(_row(r))
	_refresh_detail()


func _row(r: RecipeData) -> Button:
	var d := ItemDB.get_item(r.result)
	var n := _can_make(r)
	var on := _selected == r
	var b := Button.new()
	b.custom_minimum_size.y = 76
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var box := UITheme.stroke_box(UITheme.GOLD_HI if on else Color(0, 0, 0, 0.0), 12.0, 8.0)
	var idle := UITheme.cell_box(Color(1, 1, 1, 0.72 if n > 0 else 0.4), 8.0)
	b.add_theme_stylebox_override("normal", box if on else idle)
	b.add_theme_stylebox_override("hover", UITheme.stroke_box(UITheme.GOLD if on else Color(UITheme.BONE, 0.35), 12.0, 8.0))
	b.add_theme_stylebox_override("pressed", UITheme.stroke_box(UITheme.GOLD, 12.0, 8.0))
	b.add_theme_stylebox_override("hover_pressed", UITheme.stroke_box(UITheme.GOLD, 12.0, 8.0))
	b.add_theme_stylebox_override("focus", UITheme.rim_box(Color(UITheme.GOLD_HI, 0.6)))
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 10
	h.offset_right = -12
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(58, 58)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = _item_tex(d.id)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if n <= 0:
		icon.modulate = Color(0.75, 0.7, 0.62, 0.55)
	h.add_child(icon)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var name := d.display_name()
	if r.result_count > 1:
		name += "  ×%d" % r.result_count
	var nl := UITheme.caption(name, 18, UITheme.BONE_HI if n > 0 else Color(UITheme.BONE, 0.55), 600)
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nl)
	var sub := UITheme.caption(_need_line(r), 14, UITheme.GOOD if n > 0 else UITheme.BAD, 400)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sub)
	if n > 0:
		var badge := UITheme.caption("×%d" % n, 20, UITheme.GOLD_HI, 600)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(badge)
	b.pressed.connect(_pick.bind(r))
	b.pressed.connect(Sfx.ui_click)
	b.gui_input.connect(_on_row_click.bind(r))
	return b


func _on_row_click(ev: InputEvent, r: RecipeData) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.double_click and ev.button_index == MOUSE_BUTTON_LEFT:
		_selected = r
		_craft_now()


func _need_line(r: RecipeData) -> String:
	var parts: PackedStringArray = []
	for id: StringName in r.ingredients.keys():
		var need := int(r.ingredients[id])
		var have := player.inventory.count_of(id)
		parts.append("%s %d/%d" % [ItemDB.get_item(id).display_name(), have, need])
	return " · ".join(parts)


func _refresh_detail() -> void:
	for c in _needs.get_children():
		c.queue_free()
	var r := _selected
	if r == null:
		_title.text = ""
		_cat.text = ""
		_desc.text = Loc.t("HINT_SELECT_RECIPE")
		_icon.texture = null
		_extra.text = ""
		_can.text = ""
		_make.text = Loc.t("CRAFT_DO").to_upper()
		_make.disabled = true
		return
	var d := ItemDB.get_item(r.result)
	var name := d.display_name().to_upper()
	if r.result_count > 1:
		name += "  ×%d" % r.result_count
	_title.text = name
	_cat.text = _first_up(Loc.t("CAT_%s" % String(d.category).to_upper()))
	_desc.text = d.description()
	_icon.texture = _item_tex(d.id)
	for id: StringName in r.ingredients.keys():
		_needs.add_child(_need_row(id, int(r.ingredients[id])))
	var check := Crafting.check(r, player.inventory, _stations())
	var lines := PackedStringArray()
	if r.required_tag != &"":
		lines.append("[color=%s]%s[/color]" % [UITheme.GOOD.to_html(false) if check.tool_ok else UITheme.BAD.to_html(false),
			Loc.t("REQ_TOOL", {"tool": Loc.t("TAG_%s" % String(r.required_tag).to_upper())})])
	if r.station != &"":
		lines.append("[color=%s]%s[/color]" % [UITheme.GOOD.to_html(false) if check.station_ok else UITheme.BAD.to_html(false),
			Loc.t("REQ_STATION_%s" % String(r.station).to_upper())])
	_extra.text = "\n".join(lines)
	var n := _can_make(r)
	_can.text = Loc.t("CRAFT_CAN", {"n": n}) if n > 0 else ""
	_make.text = Loc.t("CRAFT_DO").to_upper()
	_make.disabled = n <= 0


func _need_row(id: StringName, need: int) -> Control:
	var have := player.inventory.count_of(id)
	var d := ItemDB.get_item(id)
	var ok := have >= need
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(36, 36)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = _item_tex(id)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var name := UITheme.caption(d.display_name(), 16, UITheme.BONE if ok else UITheme.BAD, 500)
	name.custom_minimum_size.x = 140
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name)
	var bar := UITheme.bar(UITheme.GOOD if ok else UITheme.BAD, 8.0)
	bar.max_value = maxi(need, 1)
	bar.value = mini(have, need)
	bar.show_percentage = false
	bar.custom_minimum_size.x = 90
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	var count := UITheme.caption("%d / %d" % [have, need], 16, UITheme.GOOD if ok else UITheme.BAD, 600)
	count.custom_minimum_size.x = 64
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(count)
	return row


func _craft_now() -> void:
	var r := _selected
	if r == null or _can_make(r) <= 0 or player == null:
		return
	var res := Crafting.craft(r, player.inventory, _stations())
	if not res.ok:
		return
	Sfx.play(&"craft", null, -3.0)
	Events.crafted.emit(r.id)
	Events.item_gained.emit(r.result, r.result_count - int(res.leftover))
	if int(res.leftover) > 0:
		player.world.spawn_pickup(ItemStack.new(r.result, int(res.leftover)), player.global_position + Vector3(0, 0.5, 0))
		Events.toast(Loc.t("MSG_INVENTORY_FULL"), &"warn")
	_dirty = true


func _pick(r: RecipeData) -> void:
	_selected = r
	_dirty = true


func _paint_group(b: Button, on: bool) -> void:
	var g: StringName = b.get_meta("group")
	var n := 0
	for r: RecipeData in ItemDB.all_recipes():
		if _cat_of(r) == g and _can_make(r) > 0:
			n += 1
	b.text = Loc.t("CRAFT_CAT_%s" % String(g).to_upper()).to_upper()
	if n > 0:
		b.text += "   %d" % n
	var idle := StyleBoxEmpty.new()
	idle.content_margin_left = 16
	idle.content_margin_right = 10
	var sel := UITheme.stroke_box(UITheme.GOLD, 16.0, 6.0)
	var hov := UITheme.stroke_box(Color(0, 0, 0, 0.45), 16.0, 6.0)
	for state in ["normal", "pressed", "focus", "disabled", "hover_pressed"]:
		b.add_theme_stylebox_override(state, sel if on else idle)
	b.add_theme_stylebox_override("hover", sel if on else hov)
	var ink := UITheme.INK if on else UITheme.BONE
	b.add_theme_color_override("font_color", ink)
	b.add_theme_color_override("font_hover_color", ink if on else UITheme.GOLD_HI)
	b.add_theme_color_override("font_pressed_color", ink)
	b.add_theme_color_override("font_focus_color", ink)
	b.icon = UITheme.icon(str(g), ink, 22)


func _group_has_any(g: StringName) -> bool:
	for r: RecipeData in ItemDB.all_recipes():
		if _cat_of(r) == g and _can_make(r) > 0:
			return true
	return false


func _can_make(r: RecipeData) -> int:
	if player == null or not Crafting.check(r, player.inventory, _stations()).ok:
		return 0
	var n := 999
	for id: StringName in r.ingredients.keys():
		var need := int(r.ingredients[id])
		if need > 0:
			n = mini(n, player.inventory.count_of(id) / need)
	return n if n < 999 else 0


func _stations() -> Array:
	if player == null or player.world == null:
		return []
	return player.world.get_stations_near(player.global_position)


func _cat_of(r: RecipeData) -> StringName:
	var d := ItemDB.get_item(r.result)
	if r.result in [&"bow", &"arrow"]:
		return &"ranged"
	if r.result in [&"torch", &"campfire_kit"]:
		return &"fire"
	if r.result in [&"leaf_bed_kit", &"waterskin", &"waterskin_empty"]:
		return &"shelter"
	if r.group == &"food":
		return &"food"
	if r.group == &"materials":
		return &"materials"
	if r.group == &"medical":
		return &"other"
	if d.has_tag(&"weapon") or r.group == &"weapons":
		return &"arms"
	if r.group == &"tools":
		return &"tools"
	return &"other"


func _item_tex(id: StringName) -> Texture2D:
	var t := AssetLib.item_icon(id)
	return t if t else _swatch(ItemDB.get_item(id).icon_color)


func _swatch(c: Color) -> Texture2D:
	if not _swatches.has(c):
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(c)
		_swatches[c] = ImageTexture.create_from_image(img)
	return _swatches[c]


func _first_up(t: String) -> String:
	return t.left(1).to_upper() + t.substr(1)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("craft") or event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		visible = false
		inventory_requested.emit()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		_craft_now()
		get_viewport().set_input_as_handled()
