class_name CraftScreen
extends Control
## The craft page of the inventory screen. On the hide: the kinds of work, and the recipes as cards that show with small
## pictures what goes in and what is short. On the stone: the chosen one, everything it needs in one list (things, tool,
## place), how many to make, and the button. A click starts it; the bar runs for craft_time, then one batch is made,
## and the next until the number asked for is done.

const MARKS := {
	&"tools": "tools", &"weapons": "arms", &"food": "food",
	&"medical": "health", &"camp": "fire", &"materials": "materials",
}
const COLUMNS := 2

var player: Player
var _group: StringName = &"tools"
var _selected: RecipeData
var _dirty := true
var _crafting := false
var _craft_t := 0.0
var _batches := 1  # how many times over the button makes the recipe
var _left := 0     # of those, still to do
var _craft_bar: VitalGauge
var _kit := FirstNightKit.new()
var _group_buttons: Array[Button] = []
var _list: VBoxContainer
var _title: Label
var _cat: Label
var _desc: Label
var _icon: TextureRect
var _needs: VBoxContainer
var _make: Button
var _effects: VBoxContainer
var _less: Button
var _more: Button
var _count: Label
var _swatches: Dictionary = {}
var _stations_sig := ""
var _look_t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.add_theme_constant_override("separation", 26)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(h)
	var sheet := PanelContainer.new()
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.add_theme_stylebox_override("panel", UITheme.hide_box(28.0))
	h.add_child(sheet)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.add_child(v)
	v.add_child(_categories())
	v.add_child(_recipe_list())
	h.add_child(_detail())


func bind(p: Player) -> void:
	player = p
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
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 8)
	for g: StringName in RecipeData.GROUPS:
		var tb := Button.new()
		tb.custom_minimum_size.y = 46
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.set_meta("group", g)
		tb.pressed.connect(_pick_group.bind(g))
		tb.pressed.connect(Sfx.ui_click)
		strip.add_child(tb)
		_group_buttons.append(tb)
	return strip


func _recipe_list() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)
	return scroll


func _detail() -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 452
	card.add_theme_stylebox_override("panel", UITheme.slab_box(24.0))
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 9)
	card.add_child(detail)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 18)
	detail.add_child(top)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.cell_box(Color.WHITE, 10.0))
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_icon = UITheme.picture(null, 112)
	frame.add_child(_icon)
	top.add_child(frame)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 4)
	top.add_child(words)
	_title = UITheme.caption("", 27, UITheme.BONE_HI, 600, 1)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(_title)
	_cat = UITheme.caption("", 15, UITheme.GOLD, 400, 1)
	words.add_child(_cat)
	_desc = UITheme.label("", "SmallLabel")
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.add_theme_color_override("font_color", Color(UITheme.BONE, 0.85))
	detail.add_child(_desc)
	_effects = VBoxContainer.new()
	_effects.add_theme_constant_override("separation", 6)
	detail.add_child(_effects)
	detail.add_child(UITheme.paint_rule())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail.add_child(scroll)
	_needs = VBoxContainer.new()
	_needs.add_theme_constant_override("separation", 6)
	_needs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_needs)
	_craft_bar = VitalGauge.new()
	_craft_bar.show_icon = false
	_craft_bar.fill = UITheme.GOLD
	_craft_bar.custom_minimum_size = Vector2(0, 10)
	_craft_bar.modulate.a = 0.0  # keeps its place, so nothing jumps when the work begins
	detail.add_child(_craft_bar)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	detail.add_child(foot)
	_less = _step_button("−", -1)
	foot.add_child(_less)
	_count = UITheme.caption("1", 22, UITheme.BONE_HI, 600)
	_count.custom_minimum_size.x = 34
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_child(_count)
	_more = _step_button("+", 1)
	foot.add_child(_more)
	_make = UITheme.main_button("")
	_make.button_down.connect(_start_craft)
	foot.add_child(_make)
	return card


func _step_button(text: String, by: int) -> Button:
	var b := UITheme.button(text, func() -> void:
		_batches = clampi(_batches + by, 1, maxi(_can_make(_selected), 1) if _selected else 1)
		_paint_make())
	b.custom_minimum_size = Vector2(42, 50)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 24)
	return b


func _process(delta: float) -> void:
	if not is_visible_in_tree() or player == null:
		_reset_craft()
		return
	_advance_craft(delta)
	_look_t -= delta
	if _look_t <= 0.0:  # a fire that caught or went out beside him while the page is open
		_look_t = 0.5
		var near := str(_stations())
		if near != _stations_sig:
			_stations_sig = near
			_dirty = true
	if not _dirty:
		return
	_dirty = false
	_refresh()


func _pick_group(g: StringName) -> void:
	_group = g
	_selected = null
	_batches = 1
	_cancel_craft()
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
		_cancel_craft()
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
	var ready := shown.filter(func(r: RecipeData) -> bool: return _can_make(r) > 0)
	var short := shown.filter(func(r: RecipeData) -> bool: return _can_make(r) <= 0)
	_section("CRAFT_READY", ready, UITheme.GOOD)
	_section("CRAFT_SHORT", short, Color(UITheme.BONE, 0.6))
	_refresh_detail()


func _section(key: String, rows: Array, color: Color) -> void:
	if rows.is_empty():
		return
	_list.add_child(UITheme.caption(Loc.t(key).to_upper(), 14, color, 500, 2))
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(grid)
	for r: RecipeData in rows:
		grid.add_child(_row(r))
	if rows.size() == 1:  # a lone card keeps the width of the others
		var hole := Control.new()
		hole.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(hole)


## A recipe card: what comes out, and under its name what goes in, each with a mark of how much there is.
func _row(r: RecipeData) -> Button:
	var d := ItemDB.get_item(r.result)
	var n := _can_make(r)
	var on := _selected == r
	var b := Button.new()
	b.custom_minimum_size.y = 92
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	var box := UITheme.chosen_box()
	b.add_theme_stylebox_override("normal", box if on else UITheme.cell_box(Color(1, 1, 1, 1.0 if n > 0 else 0.6)))
	for state in ["hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(state, box if on else UITheme.cell_box(Color(1.2, 1.15, 1.0)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -10
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	var icon := UITheme.picture(_item_tex(d.id), 70)
	if n <= 0:
		icon.modulate = Color(0.8, 0.76, 0.7, 0.6)
	h.add_child(icon)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var name := d.display_name()
	if r.result_count > 1:
		name += "  ×%d" % r.result_count
	var nl := UITheme.caption(name, 18, UITheme.BONE_HI if n > 0 or on else Color(UITheme.BONE, 0.75), 600)
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nl)
	var parts := HBoxContainer.new()
	parts.add_theme_constant_override("separation", 10)
	parts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(parts)
	for id: StringName in r.ingredients:
		parts.add_child(_part(_item_tex(id), "%d/%d" % [player.inventory.count_of(id), int(r.ingredients[id])],
			player.inventory.count_of(id) >= int(r.ingredients[id])))
	var check := Crafting.check(r, player.inventory, _stations())
	if r.required_tag != &"" and not check.tool_ok:
		parts.add_child(_part(UITheme.icon("tools", UITheme.BAD, 20), "", false))
	if r.station != &"" and not check.station_ok:
		parts.add_child(_part(UITheme.icon(_station_mark(r.station), UITheme.BAD, 20), "", false))
	b.pressed.connect(_pick.bind(r))
	b.pressed.connect(Sfx.ui_click)
	b.gui_input.connect(_on_row_click.bind(r))
	return b


func _part(tex: Texture2D, text: String, ok: bool) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 3)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(UITheme.picture(tex, 26 if text != "" else 20))
	if text != "":
		var l := UITheme.caption(text, 14, UITheme.GOOD if ok else UITheme.BAD, 500)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(l)
	return h


func _station_mark(station: StringName) -> String:
	return "fire" if station in [&"campfire", &"kiln"] else ("drying_rack" if station in [&"drying_rack", &"tanning_rack"] else "bench")


func _on_row_click(ev: InputEvent, r: RecipeData) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.double_click and ev.button_index == MOUSE_BUTTON_LEFT:
		if _selected != r:
			_cancel_craft()
		_selected = r
		_dirty = true
		_start_craft()


func _refresh_detail() -> void:
	for c in _needs.get_children():
		c.queue_free()
	var r := _selected
	if r == null:
		_title.text = ""
		_cat.text = ""
		_desc.text = Loc.t("HINT_SELECT_RECIPE")
		_icon.texture = null
		_paint_make()
		_fill_effects(null)
		return
	var d := ItemDB.get_item(r.result)
	var name := d.display_name().to_upper()
	if r.result_count > 1:
		name += "  ×%d" % r.result_count
	_title.text = name
	_cat.text = "%s  ·  %s" % [_first_up(Loc.t("CAT_%s" % String(d.category).to_upper())), Loc.t("CRAFT_TIME", {"s": String.num(r.craft_time, 1).trim_suffix(".0")})]
	_desc.text = d.description()
	_icon.texture = _item_tex(d.id)
	_needs.add_child(UITheme.caption(Loc.t("CRAFT_NEED").to_upper(), 14, UITheme.GOLD, 500, 2))
	for id: StringName in r.ingredients.keys():
		_needs.add_child(_need_row(id, int(r.ingredients[id])))
	var check := Crafting.check(r, player.inventory, _stations())
	if r.required_tag != &"" or r.station != &"":
		_needs.add_child(UITheme.caption(Loc.t("CRAFT_WITH").to_upper(), 14, UITheme.GOLD, 500, 2))
	if r.required_tag != &"":
		var held := r.required_tag != &"tool_knife"
		_needs.add_child(_condition_row("tools", _first_up(Loc.t("TAG_%s" % String(r.required_tag).to_upper())),
			Loc.t("CRAFT_IN_HAND" if held else "CRAFT_IN_BAG"), check.tool_ok))
	if r.station != &"":
		_needs.add_child(_condition_row(_station_mark(r.station), Loc.t("REQ_STATION_%s" % String(r.station).to_upper()), "", check.station_ok))
	_fill_effects(d)
	_paint_make()


func _mark(ok: bool) -> Control:
	return UITheme.picture(UITheme.icon("check" if ok else "cross", UITheme.GOOD if ok else UITheme.BAD, 20), 22, true)


## A tool to have or a place to stand at.
func _condition_row(icon_name: String, text: String, sub: String, ok: bool) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.cell_box(Color(1, 1, 1, 0.7), 8.0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	p.add_child(row)
	row.add_child(UITheme.picture(UITheme.icon(icon_name, UITheme.BONE if ok else UITheme.BAD, 26), 40, true))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	row.add_child(v)
	var l := UITheme.caption(text, 16, UITheme.BONE if ok else UITheme.BAD, 500)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)
	if sub != "":
		v.add_child(UITheme.caption(sub, 13, Color(UITheme.BONE, 0.6), 400))
	row.add_child(_mark(ok))
	return p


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


## One thing that goes in. If it can be made itself, a click opens its recipe.
func _need_row(id: StringName, need: int) -> Control:
	var have := player.inventory.count_of(id)
	var ok := have >= need
	var own := _recipe_for(id)
	var b := Button.new()
	b.custom_minimum_size.y = 54
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", UITheme.cell_box(Color(1, 1, 1, 0.9)))
	for state in ["hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(state, UITheme.cell_box(Color(1.5, 1.3, 1.1) if own else Color(1, 1, 1, 0.9)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.tooltip_text = ItemDB.get_item(id).description()
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -8
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	row.add_child(UITheme.picture(_item_tex(id), 42))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	var name := UITheme.caption(ItemDB.get_item(id).display_name(), 16, UITheme.BONE if ok else UITheme.BAD, 500)
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name)
	if own:
		var hint := UITheme.caption(Loc.t("CRAFT_OPEN"), 13, Color(UITheme.GOLD, 0.9), 400)
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(hint)
		b.pressed.connect(_open_recipe.bind(own))
		b.pressed.connect(Sfx.ui_click)
	var count := UITheme.caption("%d / %d" % [have, need], 18, UITheme.GOOD if ok else UITheme.BAD, 600)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(count)
	row.add_child(_mark(ok))
	return b


func _recipe_for(id: StringName) -> RecipeData:
	for r: RecipeData in ItemDB.all_recipes():
		if r.result == id and _listed(r):
			return r
	return null


func _open_recipe(r: RecipeData) -> void:
	_group = _cat_of(r)
	_pick(r)


func _start_craft() -> void:
	if _crafting or _selected == null or player == null:
		return
	if _can_make(_selected) <= 0:
		return
	_crafting = true
	_craft_t = 0.0
	_left = _batches
	_paint_make()


func _advance_craft(delta: float) -> void:
	if not _crafting:
		_paint_make()
		return
	if _selected == null or _can_make(_selected) <= 0:
		_cancel_craft()
		_paint_make()
		return
	_craft_t += delta
	var need := maxf(_selected.craft_time, 0.05)
	if _craft_t >= need:
		_complete_one()
		_left -= 1
		_craft_t = 0.0
		_crafting = _left > 0 and _can_make(_selected) > 0
		if not _crafting:
			_batches = 1
	_paint_make()


## What the work sounds like: the hardest or loudest stuff in the recipe decides.
static func _work_sound(r: RecipeData) -> StringName:
	for kind: Array in [[&"craft_stone", ["stone", "flint", "obsidian", "bone", "copper"]], [&"craft_hide", ["hide", "leather", "fur"]],
			[&"craft", ["wood", "stick", "plank", "bark"]]]:
		for id: StringName in r.ingredients:
			for part: String in kind[1]:
				if String(id).contains(part):
					return kind[0]
	return &"craft_fiber"


func _complete_one() -> void:
	var r := _selected
	if r == null or _can_make(r) <= 0 or player == null:
		_cancel_craft()
		return
	var res := Crafting.craft(r, player.inventory, _stations())
	if not res.ok:
		_cancel_craft()
		return
	Sfx.play(_work_sound(r), null, -2.0)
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


func _cancel_craft() -> void:
	_crafting = false
	_craft_t = 0.0
	_left = 0


func _reset_craft() -> void:
	_cancel_craft()
	if _craft_bar:
		_craft_bar.modulate.a = 0.0
		_craft_bar.ratio = 0.0


func _paint_make() -> void:
	if _make == null:
		return
	var n := _can_make(_selected) if _selected != null else 0
	_batches = clampi(_batches, 1, maxi(n, 1))
	_make.disabled = n <= 0 and not _crafting
	_less.disabled = _crafting or _batches <= 1
	_more.disabled = _crafting or _batches >= n
	_count.text = str(_left if _crafting else _batches)
	_count.modulate.a = 1.0 if n > 0 else 0.4
	var label := Loc.t("CRAFT_DO" if n > 0 or _crafting else "CRAFT_CANT").to_upper()
	var p := 0.0
	if _crafting and _selected != null:
		p = clampf(_craft_t / maxf(_selected.craft_time, 0.05), 0.0, 1.0)
		label = "%d%%" % roundi(p * 100.0)
	_craft_bar.modulate.a = 1.0 if _crafting else 0.0
	_craft_bar.ratio = p
	_make.text = label


func _pick(r: RecipeData) -> void:
	if _selected != r:
		_cancel_craft()
		_batches = 1
	_selected = r
	_dirty = true


func _paint_group(b: Button, on: bool) -> void:
	var g: StringName = b.get_meta("group")
	var n := 0
	for r: RecipeData in ItemDB.all_recipes():
		if _listed(r) and _cat_of(r) == g and _can_make(r) > 0:
			n += 1
	UITheme.paint_tab(b, str(MARKS.get(g, "dots")), Loc.t("CRAFT_CAT_%s" % String(g).to_upper()), on, n)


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
	if event.is_action_pressed("ui_accept"):
		_start_craft()
		get_viewport().set_input_as_handled()
	elif event.is_action_released("ui_accept"):
		get_viewport().set_input_as_handled()
