class_name CraftScreen
extends Control
## The craft page of the inventory screen. Same hide and the same vitals ring, with the recipe on a stone card.
## Hold the make button for the recipe's craft time. Keep holding to make as many as the badge shows.

const MARKS := {
	&"tools": "tools", &"weapons": "arms", &"food": "food",
	&"medical": "hand", &"camp": "fire", &"materials": "materials",
}

var player: Player
var _group: StringName = &"tools"
var _selected: RecipeData
var _dirty := true
var _holding := false
var _hold_t := 0.0
var _hold_latch := false
var _row_down := false
var _hold_bar: VitalGauge
var _kit := FirstNightKit.new()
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
var _effects: VBoxContainer
var _ring: VitalGauge.Ring
var _state: Label
var _swatches: Dictionary = {}
var _state_sig := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.add_theme_constant_override("separation", 18)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(h)
	var sheet := PanelContainer.new()
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.add_theme_stylebox_override("panel", UITheme.hide_box(36.0))
	h.add_child(sheet)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 18)
	sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.add_child(sh)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 210
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sh.add_child(left)
	_ring = VitalGauge.Ring.new()
	_ring.custom_minimum_size = Vector2(196, 168)
	left.add_child(_ring)
	_state = UITheme.caption("", 14, Color(UITheme.BONE, 0.78), 400)
	_state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_state)
	left.add_child(_categories())
	sh.add_child(_recipe_list())
	h.add_child(_detail())


func bind(p: Player) -> void:
	player = p
	_ring.stats = p.stats
	p.inventory.changed.connect(func() -> void: _dirty = true)


## Called when this page is shown. Stays on a section that can actually be made.
func shown() -> void:
	if player and not _group_has_any(_group):
		for g: StringName in RecipeData.GROUPS:
			if _group_has_any(g):
				_group = g
				break
	_dirty = true


func _categories() -> Control:
	var left := VBoxContainer.new()
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 0)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for g: StringName in RecipeData.GROUPS:
		var tb := Button.new()
		tb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size.y = 36
		tb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		tb.add_theme_constant_override("h_separation", 10)
		tb.add_theme_font_override("font", UITheme.display_font(500, 1))
		tb.add_theme_font_size_override("font_size", 16)
		tb.set_meta("group", g)
		tb.pressed.connect(_pick_group.bind(g))
		tb.pressed.connect(Sfx.ui_click)
		left.add_child(tb)
		_group_buttons.append(tb)
	return left


func _recipe_list() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	return scroll


func _detail() -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 400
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
	_icon.custom_minimum_size = Vector2(112, 112)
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
	_effects = VBoxContainer.new()
	_effects.add_theme_constant_override("separation", 6)
	detail.add_child(_effects)
	_can = UITheme.caption("", 18, UITheme.GOOD, 600)
	detail.add_child(_can)
	_make = Button.new()
	_make.custom_minimum_size = Vector2(0, 56)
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
	_hold_bar = VitalGauge.new()
	_hold_bar.show_icon = false
	_hold_bar.fill = UITheme.GOLD
	_hold_bar.custom_minimum_size = Vector2(0, 10)
	_hold_bar.visible = false
	detail.add_child(_hold_bar)
	detail.add_child(_make)
	return card


func _process(delta: float) -> void:
	if not is_visible_in_tree() or player == null:
		_reset_hold()
		return
	_paint_state()
	_advance_hold(delta)
	if not _dirty:
		return
	_dirty = false
	_refresh()


func _paint_state() -> void:
	var s := player.stats
	var bits := 0
	for i in HUD.CONDITION_KEYS.size():
		if s.has_condition(HUD.CONDITION_KEYS[i]):
			bits |= 1 << i
	var sig := "%d|%d|%d|%d" % [roundi(s.rest), int(s.body_temp * 10.0), int(s.last_effective_temp), bits]
	if sig == _state_sig:
		return
	_state_sig = sig
	var parts := PackedStringArray(["%s %d" % [Loc.t("STAT_REST"), roundi(s.rest)]])
	var feels_cold := s.last_effective_temp < 8.0
	if s.body_temp < 36.5 or s.body_temp > 37.6 or feels_cold:
		var temp_key := "HUD_COLD" if (s.body_temp < 37.0 or feels_cold) else "HUD_HOT"
		parts.append(Loc.t(temp_key, {"t": "%.1f" % s.body_temp}))
	var hurt := false
	for c: StringName in HUD.CONDITION_KEYS:
		if s.has_condition(c):
			hurt = true
			parts.append(Loc.t("COND_%s" % String(c).to_upper()))
	_state.text = " · ".join(parts)
	_state.add_theme_color_override("font_color", UITheme.BAD if hurt else Color(UITheme.BONE, 0.78))


func _pick_group(g: StringName) -> void:
	_group = g
	_selected = null
	_dirty = true


func _refresh() -> void:
	var shown: Array[RecipeData] = []
	for r: RecipeData in ItemDB.all_recipes():
		if _listed(r) and _cat_of(r) == _group:
			shown.append(r)
	shown.sort_custom(func(a: RecipeData, b: RecipeData) -> bool:
		var ca := _can_make(a)
		var cb := _can_make(b)
		if (ca > 0) != (cb > 0):
			return ca > 0
		return ItemDB.get_item(a.result).display_name() < ItemDB.get_item(b.result).display_name())
	for b in _group_buttons:
		_paint_group(b, b.get_meta("group") == _group)
	if _selected == null or _cat_of(_selected) != _group or not _listed(_selected):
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
		_row_down = true
		_dirty = true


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
		_paint_make()
		_fill_effects(null)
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
	lines.append(Loc.t("CRAFT_TIME", {"s": r.craft_time}))
	_extra.text = "\n".join(lines)
	_fill_effects(d)
	var n := _can_make(r)
	_can.text = Loc.t("CRAFT_CAN", {"n": n}) if n > 0 else ""
	_paint_make()


## What the finished thing does to the body: a meal, a drink, a bandage.
func _fill_effects(d: ItemData) -> void:
	for c in _effects.get_children():
		c.queue_free()
	if d == null:
		return
	if d.food > 0.0:
		_effects.add_child(_effect_row("hunger", Loc.t("STAT_HUNGER"), d.food, UITheme.OCHRE))
	if d.water > 0.0:
		_effects.add_child(_effect_row("thirst", Loc.t("STAT_THIRST"), d.water, UITheme.WATER))
	if d.health > 0.0:
		_effects.add_child(_effect_row("health", Loc.t("STAT_HEALTH"), d.health, UITheme.DANGER))
	if not d.cures.is_empty():
		var names := PackedStringArray()
		for c: String in d.cures:
			names.append(Loc.t("COND_%s" % c.to_upper()))
		_effects.add_child(UITheme.caption("−  " + " · ".join(names), 15, UITheme.GOOD, 500))
	if d.sickness_chance > 0.0:
		_effects.add_child(UITheme.caption("%s  %d%%" % [Loc.t("COND_FOOD_POISONING"), roundi(d.sickness_chance * 100.0)],
			15, UITheme.BAD, 500))


func _effect_row(icon_name: String, caption: String, amount: float, color: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(18, 22)
	ic.texture = UITheme.icon(icon_name, color, 18)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic)
	var l := UITheme.caption(caption.to_upper(), 15, UITheme.BONE, 500, 1)
	l.custom_minimum_size.x = 118
	row.add_child(l)
	var g := VitalGauge.new()
	g.show_icon = false
	g.fill = color
	g.ratio = amount / SurvivalStats.MAX
	g.readout = "+%d" % roundi(amount)
	g.custom_minimum_size = Vector2(0, 16)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	return row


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
	var gauge := VitalGauge.new()
	gauge.show_icon = false
	gauge.fill = UITheme.GOOD if ok else UITheme.BAD
	gauge.ratio = float(mini(have, need)) / float(maxi(need, 1))
	gauge.custom_minimum_size = Vector2(110, 14)
	gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(gauge)
	var count := UITheme.caption("%d / %d" % [have, need], 16, UITheme.GOOD if ok else UITheme.BAD, 600)
	count.custom_minimum_size.x = 64
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(count)
	return row


func _advance_hold(delta: float) -> void:
	var down := _wants_hold()
	if not down:
		_hold_latch = false
		if _holding:
			_holding = false
			_hold_t = 0.0
		_paint_make()
		return
	if _hold_latch or _selected == null or _can_make(_selected) <= 0:
		_holding = false
		_hold_t = 0.0
		_paint_make()
		return
	_holding = true
	_hold_t += delta
	var need := maxf(_selected.craft_time, 0.05)
	while _holding and _hold_t >= need:
		_hold_t -= need
		_complete_one()
		if _selected == null:
			break
		need = maxf(_selected.craft_time, 0.05)
	_paint_make()


func _wants_hold() -> bool:
	if _row_down and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_row_down = false
	if _make != null and _make.button_pressed:
		return true
	if Input.is_action_pressed("ui_accept"):
		return true
	return _row_down


func _complete_one() -> void:
	var r := _selected
	if r == null or _can_make(r) <= 0 or player == null:
		_stop_hold()
		return
	var res := Crafting.craft(r, player.inventory, _stations())
	if not res.ok:
		_stop_hold()
		return
	Sfx.play(&"craft", null, -3.0)
	Events.crafted.emit(r.id)
	Events.item_gained.emit(r.result, r.result_count - int(res.leftover))
	var extra := player.skills.craft_extra(r)
	if extra > 0:
		var left := player.inventory.add_item(r.result, extra)
		if left > 0:
			player.world.spawn_pickup(ItemStack.new(r.result, left), player.global_position + Vector3(0, 0.5, 0))
	player.award_xp(&"craft")
	if int(res.leftover) > 0:
		player.world.spawn_pickup(ItemStack.new(r.result, int(res.leftover)), player.global_position + Vector3(0, 0.5, 0))
		Events.toast(Loc.t("MSG_INVENTORY_FULL"), &"warn")
	_dirty = true
	if int(res.leftover) > 0 or _can_make(r) <= 0:
		_stop_hold()


func _stop_hold() -> void:
	_holding = false
	_hold_t = 0.0
	_hold_latch = true


func _reset_hold() -> void:
	_holding = false
	_hold_t = 0.0
	_hold_latch = false
	_row_down = false
	if _hold_bar:
		_hold_bar.visible = false
		_hold_bar.ratio = 0.0


func _paint_make() -> void:
	if _make == null:
		return
	var n := _can_make(_selected) if _selected != null else 0
	_make.disabled = n <= 0 and not _holding
	var label := Loc.t("CRAFT_DO").to_upper()
	if _holding and _selected != null:
		var p := clampf(_hold_t / maxf(_selected.craft_time, 0.05), 0.0, 1.0)
		label = "%s  %d%%" % [label, roundi(p * 100.0)]
		if _hold_bar:
			_hold_bar.visible = true
			_hold_bar.ratio = p
	elif _hold_bar:
		_hold_bar.visible = false
		_hold_bar.ratio = 0.0
	_make.text = label


func _pick(r: RecipeData) -> void:
	if _selected != r:
		_hold_t = 0.0
	_selected = r
	_dirty = true


func _paint_group(b: Button, on: bool) -> void:
	var g: StringName = b.get_meta("group")
	var n := 0
	for r: RecipeData in ItemDB.all_recipes():
		if _listed(r) and _cat_of(r) == g and _can_make(r) > 0:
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
	b.icon = UITheme.icon(str(MARKS.get(g, "dots")), ink, 22)


func _group_has_any(g: StringName) -> bool:
	for r: RecipeData in ItemDB.all_recipes():
		if _listed(r) and _cat_of(r) == g and _can_make(r) > 0:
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
	return r.group if r.group in RecipeData.GROUPS else &"materials"


## The evening kit is the only list until that night is won.
func _listed(r: RecipeData) -> bool:
	if player == null or not FirstNight.limits_lists(player):
		return true
	return _kit.allowed_recipe(r.id)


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
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_accept") or event.is_action_released("ui_accept"):
		get_viewport().set_input_as_handled()
