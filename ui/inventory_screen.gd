class_name InventoryScreen
extends Control
## Inventory, crafting and the journal in one tabbed screen: a tab strip with a painted underline,
## a scraped hide (cave paintings and the vitals ring on its left), stone-slab cards on the right.
## Build opens the build menu. Craft, skills and the tribe are pages of their own (craft_screen, skill_screen, tribe_screen).

signal closed
signal build_requested


var player: Player
var _tab := 0
var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
## Visual tab order. Page index, or -1 to open the build menu. Craft is a page of this screen, not its own.
const CRAFT_PAGE := 4
var _tab_pages: Array[int] = [0, CRAFT_PAGE, -1, 2, 3, 1]
var craft_page: CraftScreen
var skill_page: SkillScreen
var tribe_page: TribeScreen
const SECTIONS := [["POUCH_WEAPONS", [&"weapon", &"tool", &"clothing"]], ["POUCH_FOOD", [&"food", &"drink"]],
	["POUCH_MEDICAL", [&"medical"]], ["POUCH_CAMP", [&"placeable"]], ["POUCH_MATERIALS", [&"resource"]]]
const CELL := 96.0
## Pouch cell size, fitted to the sheet width (6 columns).
var _cell_px := CELL

var _pouch: GridContainer
var _space_label: Label
## What is selected: a slot of the bag, or one of HAND, WORN, NOTHING.
const HAND := -1
const WORN := -2
const NOTHING := -3
var _sel := NOTHING
## The filled slots in the order they are shown, and where the selection was among them: when a stack is gone the
## next one takes its place, so several can be thrown out in a row.
var _order: Array[int] = []
var _sel_pos := 0
var _on_him: HBoxContainer
var _sleep_btn: Button
var _sleep_note: Label
var _sleep_t := 0.0
var _bag_box: HBoxContainer
var _detail_title: Label
var _detail_cat: Label
var _detail_text: Label
var _detail_icon: TextureRect
var _detail_bars: VBoxContainer
var _detail_buttons: HBoxContainer
var _count_label: Label
var _vitals: VitalGauge.Ring
var _journal_head: Label
var _journal_list: GridContainer
var _swatches: Dictionary = {}
var _bar_inv: HBoxContainer
var _bar_craft: HBoxContainer
var _craft_hint: Control
var _bar_close: Button
var _dirty := true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	visible = false
	var shade := _Shade.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var canvas := Control.new()
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	resized.connect(func() -> void: UITheme.fit_canvas(canvas, size))
	UITheme.fit_canvas(canvas, size)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 32
	root.offset_top = 10
	root.offset_right = -32
	root.offset_bottom = -12
	root.add_theme_constant_override("separation", 14)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	root.add_child(_build_tabs())
	var pages := Control.new()
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pages)
	_pages.append(_build_inventory_page())
	_pages.append(_build_journal_page())
	skill_page = SkillScreen.new()
	_pages.append(skill_page)
	tribe_page = TribeScreen.new()
	_pages.append(tribe_page)
	craft_page = CraftScreen.new()
	_pages.append(craft_page)
	for p in _pages:
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pages.add_child(p)
	root.add_child(_build_bar())
	_set_tab(0)
	Events.journal_added.connect(func(_k: String) -> void: _dirty = true)


func bind(p: Player) -> void:
	player = p
	craft_page.bind(p)
	skill_page.bind(p)
	tribe_page.bind(p)
	p.skills.changed.connect(func() -> void: _dirty = true)
	p.inventory.changed.connect(func() -> void: _dirty = true)


func open(tab: int = 0) -> void:
	_set_tab(tab)
	_dirty = true
	UITheme.show_animated(self, true)
	Sfx.play(&"ui_open", null, -4.0)
	await get_tree().process_frame
	if _tab == 0:
		var first := _pouch.find_children("*", "Button", true, false)
		if not first.is_empty():
			(first[0] as Button).grab_focus()


func close() -> void:
	UITheme.show_animated(self, false)
	closed.emit()


func _set_tab(i: int) -> void:
	if i < 0:
		close()
		build_requested.emit()
		return
	_tab = i
	for j in _pages.size():
		_pages[j].visible = j == i
	for b in _tab_buttons:
		(b as _Tab).active = int(b.get_meta("page")) == i
	if _bar_inv:
		_bar_inv.visible = i == 0
		_bar_craft.visible = i == CRAFT_PAGE
		_craft_hint.visible = i != CRAFT_PAGE
		_bar_close.text = Loc.t("INV_BAR_CLOSE")
	if i == CRAFT_PAGE and craft_page:
		craft_page.shown()
	if i == 2 and skill_page:
		skill_page.shown()
	if i == 3 and tribe_page:
		tribe_page.shown()
	_dirty = true


func _cycle_tab(step: int) -> void:
	var at := _tab_pages.find(_tab)
	if at < 0:
		at = 0
	_set_tab(_tab_pages[posmod(at + step, _tab_pages.size())])


# ---------------------------------------------------------------- layout: frame

func _build_tabs() -> Control:
	var strip := HBoxContainer.new()
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	strip.add_theme_constant_override("separation", 6)
	strip.custom_minimum_size.y = 58
	strip.add_child(_centered(UITheme.keycap(InputSetup.label(&"weapon_wheel"))))
	var keys := ["TAB_INVENTORY", "TAB_CRAFT", "TAB_BUILD", "TAB_SKILLS", "TAB_TRIBE", "TAB_JOURNAL"]
	var icons := ["bag", "tools", "tent", "skills", "tribe", "book"]
	for i in keys.size():
		var page: int = _tab_pages[i]
		var b := _Tab.new()
		b.title = Loc.t(keys[i]).to_upper()
		b.icon_name = icons[i]
		b.set_meta("page", page)
		b.pressed.connect(_set_tab.bind(page))
		b.pressed.connect(Sfx.ui_click)
		strip.add_child(b)
		_tab_buttons.append(b)
	strip.add_child(_centered(UITheme.keycap(InputSetup.label(&"interact"))))
	return strip


func _centered(c: Control) -> Control:
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c


func _build_bar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.custom_minimum_size.y = 40
	bar.add_theme_constant_override("separation", 40)
	var lead := Control.new()
	lead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(lead)
	_bar_inv = HBoxContainer.new()
	_bar_inv.add_theme_constant_override("separation", 40)
	_bar_inv.add_child(UITheme.hint("@mouse_l", Loc.t("HINT_SELECT")))
	_bar_inv.add_child(_bar_button("@mouse_r", Loc.t("INV_BAR_USE"), _primary_use))
	_bar_inv.add_child(_bar_button(InputSetup.label(&"drop_item"), Loc.t("INV_BAR_DROP"), _drop_selected))
	bar.add_child(_bar_inv)
	_bar_craft = HBoxContainer.new()
	_bar_craft.add_theme_constant_override("separation", 40)
	_bar_craft.visible = false
	_bar_craft.add_child(UITheme.hint("@mouse_l", Loc.t("HINT_SELECT")))
	_bar_craft.add_child(UITheme.hint("Enter", Loc.t("CRAFT_DO")))
	bar.add_child(_bar_craft)
	_craft_hint = UITheme.hint(InputSetup.label(&"craft"), Loc.t("TAB_CRAFT"))
	bar.add_child(_craft_hint)
	bar.add_child(UITheme.hint(InputSetup.label(&"weapon_wheel") + " " + InputSetup.label(&"interact"), Loc.t("HINT_TAB")))
	var mid := Control.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(mid)
	_bar_close = _bar_button("Esc", Loc.t("INV_BAR_CLOSE"), close)
	bar.add_child(_bar_close)
	var tail := Control.new()
	tail.custom_minimum_size.x = 8
	bar.add_child(tail)
	return bar


## A clickable key hint: keycap or icon, then the action name; hover paints a dark stroke.
func _bar_button(key: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_font_override("font", UITheme.display_font(400))
	var plain := StyleBoxEmpty.new()
	plain.content_margin_left = 10
	plain.content_margin_right = 12
	for st in ["normal", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(st, plain)
	b.add_theme_stylebox_override("hover", UITheme.stroke_box(Color(0, 0, 0, 0.6), 10.0, 4.0))
	b.add_theme_color_override("font_color", UITheme.BONE)
	b.add_theme_color_override("font_pressed_color", UITheme.GOLD)
	if key.begins_with("@"):
		b.icon = UITheme.icon(key.substr(1), UITheme.BONE, 22)
		b.add_theme_constant_override("h_separation", 10)
	elif key != "":
		var cap := UITheme.keycap(key)
		cap.position = Vector2(-cap.get_combined_minimum_size().x - 6, 6)
		b.add_child(cap)
	b.pressed.connect(cb)
	b.pressed.connect(Sfx.ui_click)
	return b


## Throws out the selected stack, `count` pieces of it, or (every) all stacks of that kind.
func _drop_selected(count := -1, every := false) -> void:
	match _sel:
		HAND: player.drop_hand()
		WORN: player.drop_worn()
		NOTHING: pass
		_:
			var st := player.inventory.get_slot(_sel)
			if st == null:
				return
			var id := st.id
			player.drop_slot(_sel, count)
			while every and player.inventory.count_of(id) > 0:
				player.drop_slot(player.inventory.first_slot_of(id))


func _select(what: int) -> void:
	_sel = what
	_sel_pos = maxi(_order.find(what), 0)
	_dirty = true


## The cell under the mouse, or NOTHING.
func _hovered() -> int:
	for box: Container in [_pouch, _on_him]:
		for c: Control in box.get_children():
			if c.has_meta("slot") and not c.is_queued_for_deletion() and Rect2(Vector2.ZERO, c.size).has_point(c.get_local_mouse_position()):
				return int(c.get_meta("slot"))
	return NOTHING


# ---------------------------------------------------------------- layout: inventory

func _build_inventory_page() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 26)
	var sheet := PanelContainer.new()
	sheet.add_theme_stylebox_override("panel", UITheme.hide_box(30.0))
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sheet)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 22)
	sheet.add_child(sh)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 196
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sh.add_child(left)
	var art := _CaveArt.new()
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(art)
	_on_him = HBoxContainer.new()
	_on_him.add_theme_constant_override("separation", 8)
	left.add_child(_on_him)
	_sleep_btn = UITheme.button(Loc.t("ACT_SLEEP"), _sleep)
	_sleep_btn.focus_mode = Control.FOCUS_NONE
	left.add_child(_sleep_btn)
	_sleep_note = UITheme.caption("", 14, Color(UITheme.BONE, 0.8), 400)
	_sleep_note.custom_minimum_size = Vector2(196, 40)
	_sleep_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_sleep_note)
	_vitals = VitalGauge.Ring.new()
	_vitals.custom_minimum_size = Vector2(196, 196)
	left.add_child(_vitals)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 10)
	sh.add_child(mid)
	var pscroll := ScrollContainer.new()
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pscroll.resized.connect(func() -> void:
		var px := clampf(floorf((pscroll.size.x - 5 * 10 - 30) / 6.0), 84.0, 132.0)
		if absf(px - _cell_px) > 0.5:
			_cell_px = px
			_dirty = true)
	mid.add_child(pscroll)
	_pouch = GridContainer.new()
	_pouch.columns = 6
	_pouch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pouch.add_theme_constant_override("h_separation", 10)
	_pouch.add_theme_constant_override("v_separation", 10)
	pscroll.add_child(_pouch)
	_space_label = UITheme.caption("", 17, Color(UITheme.BONE, 0.88), 400, 1)
	var foot := HBoxContainer.new()
	foot.custom_minimum_size.y = 48
	foot.add_theme_constant_override("separation", 28)
	mid.add_child(foot)
	_space_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_space_label)
	_bag_box = HBoxContainer.new()
	_bag_box.add_theme_constant_override("separation", 12)
	foot.add_child(_bag_box)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(452, 0)
	card.add_theme_stylebox_override("panel", UITheme.slab_box(26.0))
	h.add_child(card)
	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 10)
	card.add_child(detail)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.cell_box(Color.WHITE, 8.0))
	detail.add_child(frame)
	_detail_icon = UITheme.picture(null, 190)
	frame.add_child(_detail_icon)
	_detail_title = UITheme.caption("", 29, UITheme.BONE_HI, 600, 1)
	_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(_detail_title)
	var under := HBoxContainer.new()
	detail.add_child(under)
	_detail_cat = UITheme.caption("", 16, UITheme.GOLD, 400, 1)
	_detail_cat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	under.add_child(_detail_cat)
	_count_label = UITheme.caption("", 16, Color(UITheme.BONE, 0.75), 400)
	under.add_child(_count_label)
	_detail_text = UITheme.label("", "SmallLabel")
	_detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_text.add_theme_color_override("font_color", Color(UITheme.BONE, 0.88))
	detail.add_child(_detail_text)
	detail.add_child(UITheme.paint_rule())
	_detail_bars = VBoxContainer.new()
	_detail_bars.add_theme_constant_override("separation", 10)
	detail.add_child(_detail_bars)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.add_child(fill)
	_detail_buttons = HBoxContainer.new()
	_detail_buttons.add_theme_constant_override("separation", 10)
	detail.add_child(_detail_buttons)
	return h


func _build_journal_page() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.hide_box(34.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	var head := UITheme.page_head(v, Loc.t("TAB_JOURNAL"))
	_journal_head = UITheme.caption("", 18, Color(UITheme.BONE, 0.8), 400)
	_journal_head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_journal_head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_journal_list = GridContainer.new()
	_journal_list.columns = 2
	_journal_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_journal_list.add_theme_constant_override("h_separation", 14)
	_journal_list.add_theme_constant_override("v_separation", 14)
	scroll.add_child(_journal_list)
	return panel


# ---------------------------------------------------------------- refresh

func _process(_delta: float) -> void:
	if not visible or player == null:
		return
	if _dirty:
		_dirty = false
		_refresh_all()
	_sleep_t -= _delta
	if _tab == 0 and _sleep_t <= 0.0:
		_sleep_t = 0.5
		_refresh_sleep()


## Taken out at once, not at the end of the frame: old and new buttons side by side widened the card, the bag beside it
## shrank, its cells changed size and asked for another refresh, and so on every frame. No click ever landed.
static func _empty(box: Container) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _refresh_all() -> void:
	_vitals.stats = player.stats
	_refresh_pouch()
	_refresh_detail()
	_refresh_journal()
	if skill_page:
		skill_page.shown()


func _item_tex(id: StringName) -> Texture2D:
	var t := AssetLib.item_icon(id)
	return t if t else _swatch(ItemDB.get_item(id).icon_color)


func _swatch(c: Color) -> Texture2D:
	if not _swatches.has(c):
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(c)
		_swatches[c] = ImageTexture.create_from_image(img)
	return _swatches[c]


## Whether he can lie down here, and if not, why.
func _refresh_sleep() -> void:
	var check := player.can_sleep()
	_sleep_btn.disabled = not check.ok
	_sleep_note.text = Loc.t("SLEEP_HERE", {"n": roundi(player.stats.rest)}) if check.ok else str(check.reason)
	_sleep_note.add_theme_color_override("font_color", Color(UITheme.BONE, 0.8) if check.ok else UITheme.GOLD)


func _sleep() -> void:
	if player.can_sleep().ok:
		close()
		player.sleep_at(player)


## One cell for every slot of the bag, so what is left of it is plain to see: the filled ones first, by category,
## then the free ones, then a locked row for the next bag. The hand and the clothes have cells of their own.
func _refresh_pouch() -> void:
	var inv := player.inventory
	for box: Container in [_pouch, _on_him, _bag_box]:
		_empty(box)
	_order.clear()
	for sec: Array in SECTIONS:
		var part: Array[int] = []
		for i in inv.size:
			if inv.get_slot(i) != null and inv.get_slot(i).get_data().category in sec[1]:
				part.append(i)
		part.sort_custom(func(a: int, b: int) -> bool:
			var x := inv.get_slot(a)
			var y := inv.get_slot(b)
			return a < b if x.id == y.id else String(x.id) < String(y.id))
		_order.append_array(part)
	if (_sel == HAND and inv.hand == null) or (_sel == WORN and inv.worn == null) or (_sel >= 0 and inv.get_slot(_sel) == null):
		_sel = NOTHING
	if _sel == NOTHING:
		if not _order.is_empty():
			_sel = _order[mini(_sel_pos, _order.size() - 1)]
		elif inv.hand:
			_sel = HAND
	if _sel >= 0:
		_sel_pos = maxi(_order.find(_sel), 0)
	var used := _order.size()
	_space_label.text = Loc.t("POUCH_SPACE", {"n": used, "max": inv.size})
	_space_label.add_theme_color_override("font_color", UITheme.BAD if used >= inv.size else Color(UITheme.BONE, 0.88))
	for what: int in [HAND, WORN]:
		var on_him := inv.hand if what == HAND else inv.worn
		_on_him.add_child(_item_cell(on_him, what, 94.0) if on_him else _bare_cell("SLOT_HAND" if what == HAND else "SLOT_WORN"))
	for i in _order:
		_pouch.add_child(_item_cell(inv.get_slot(i), i, _cell_px))
	for i in inv.size - used:
		_pouch.add_child(_empty_cell(_cell_px, false))
	var next := inv.next_bag()
	if next.is_empty():
		return
	for i in int(next.size) - inv.size:
		_pouch.add_child(_empty_cell(_cell_px, true))
	_bag_box.add_child(UITheme.caption(Loc.t("BAG_NEXT", {"n": int(next.size)}), 16, UITheme.GOLD, 500))
	for id: StringName in next.cost:
		var have := inv.count_of(id)
		var pic := UITheme.picture(_item_tex(id), 34)
		pic.mouse_filter = Control.MOUSE_FILTER_STOP
		pic.tooltip_text = ItemDB.get_item(id).display_name()
		_bag_box.add_child(pic)
		_bag_box.add_child(UITheme.caption("%d/%d" % [have, int(next.cost[id])], 16,
			UITheme.GOOD if have >= int(next.cost[id]) else UITheme.BAD, 500))
	var sew := UITheme.button(Loc.t("BAG_SEW"), func() -> void:
		if player.inventory.enlarge():
			Sfx.play(&"ui_craft", null, -4.0)
			Events.toast(Loc.t("MSG_BAG", {"n": player.inventory.size}), &"good"))
	sew.disabled = not inv.can_enlarge()
	sew.focus_mode = Control.FOCUS_NONE
	_bag_box.add_child(sew)


## An empty place on the body, with its name.
func _bare_cell(key: String) -> Control:
	var c := _empty_cell(94.0, false)
	var l := UITheme.caption(Loc.t(key), 14, Color(UITheme.BONE, 0.45), 400)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c.add_child(l)
	return c


func _item_cell(st: ItemStack, what: int, px: float) -> Button:
	var d := st.get_data()
	var dur := st.durability
	var tag := ""
	if what == HAND:
		tag = Loc.t("SLOT_HAND")
	elif what == WORN:
		tag = Loc.t("SLOT_WORN")
	elif st.count > 1:
		tag = "x%d" % st.count
	var b := _cell_button(_item_tex(st.id), px, what == _sel, tag)
	b.set_meta("slot", what)
	if d.has_durability() and d.max_durability > 0:
		b.tooltip_text = "%s  %d%%" % [d.display_name(), roundi(100.0 * dur / d.max_durability)]
		var wear := _Wear.new()
		wear.frac = float(dur) / float(d.max_durability)
		wear.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		wear.offset_left = 10
		wear.offset_right = -10
		wear.offset_top = -7
		wear.offset_bottom = -4
		b.add_child(wear)
	else:
		b.tooltip_text = d.display_name()
	b.pressed.connect(func() -> void:
		_select(what)
		Sfx.ui_click())
	b.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_RIGHT or ev.double_click):
			_select(what)
			_primary_use())
	return b


## A square item cell: worn inset, icon, count tag, gold rim when selected.
func _cell_button(icon: Texture2D, px: float, on: bool, tag: String, dim := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(px, px)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", UITheme.cell_box())
	b.add_theme_stylebox_override("hover", UITheme.cell_box(Color(1.45, 1.3, 1.1)))
	b.add_theme_stylebox_override("pressed", UITheme.cell_box(Color(1.6, 1.4, 1.1)))
	b.add_theme_stylebox_override("hover_pressed", UITheme.cell_box(Color(1.6, 1.4, 1.1)))
	b.add_theme_stylebox_override("focus", UITheme.rim_box(Color(UITheme.GOLD_HI, 0.6)))
	var art := TextureRect.new()
	art.texture = icon
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var inset := px * 0.09
	art.offset_left = inset
	art.offset_top = inset
	art.offset_right = -inset
	art.offset_bottom = -inset
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if dim:
		art.modulate = Color(0.75, 0.7, 0.65, 0.55)
	b.add_child(art)
	if on:
		var rim := Panel.new()
		rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rim.offset_left = -3
		rim.offset_top = -3
		rim.offset_right = 3
		rim.offset_bottom = 3
		rim.add_theme_stylebox_override("panel", UITheme.rim_box(UITheme.GOLD_HI))
		rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(rim)
		var glow := _Glow.new()
		glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b.add_child(glow)
		b.move_child(glow, 0)
	if tag != "":
		var l := UITheme.caption(tag, 15, UITheme.BONE_HI, 500)
		l.add_theme_constant_override("outline_size", 5)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		l.grow_vertical = Control.GROW_DIRECTION_BEGIN
		l.offset_right = -8
		l.offset_bottom = -6
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
	return b


func _empty_cell(px: float, locked: bool) -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(px, px)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", UITheme.cell_box(Color(1, 1, 1, 0.55)))
	if locked:
		var ic := TextureRect.new()
		ic.texture = UITheme.icon("lock", Color(UITheme.BONE, 0.22), 26)
		ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(ic)
	return p


func _clear_bars() -> void:
	_empty(_detail_bars)


func _fill_bars(st: ItemStack) -> void:
	_clear_bars()
	var d := st.get_data()
	if d.damage > 0.0:
		_meter("damage", Loc.t("TIP_DAMAGE"), "", d.damage / 40.0)
	if d.spoil_days > 0.0 and player.world and player.world.day_night:
		var f := player.inventory.freshness(d.id, player.world.day_night.day_length_sec)
		_meter("hunger", Loc.t("TIP_FRESH"), "%d%%" % roundi(f * 100.0), f)
	if d.armor > 0.0:
		_meter("durability", Loc.t("TIP_ARMOR"), "%d%%" % roundi(d.armor * 100.0), d.armor / 0.6)
	if d.insulation > 0.0:
		_meter("health", Loc.t("TIP_WARMTH"), "+%d °C" % roundi(d.insulation), d.insulation / 12.0)
	if d.has_durability():
		_meter("durability", Loc.t("TIP_DURABILITY_SHORT"), "%d / %d" % [st.durability, d.max_durability],
			float(st.durability) / float(d.max_durability))
	if d.food > 0.0:
		_meter("hunger", Loc.t("STAT_HUNGER"), "+%d" % roundi(d.food), d.food / 50.0)
	if d.water > 0.0:
		_meter("thirst", Loc.t("STAT_THIRST"), "+%d" % roundi(d.water), d.water / 50.0)
	if d.health > 0.0:
		_meter("health", Loc.t("STAT_HEALTH"), "+%d" % roundi(d.health), d.health / 50.0)


func _meter(icon_name: String, caption: String, value: String, frac: float) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var ic := TextureRect.new()
	ic.texture = UITheme.icon(icon_name, UITheme.GOLD, 20)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	h.add_child(ic)
	var l := UITheme.caption(caption.to_upper(), 15, UITheme.BONE, 500, 1)
	l.custom_minimum_size.x = 118
	h.add_child(l)
	var bar := _Meter.new()
	bar.frac = clampf(frac, 0.0, 1.0)
	bar.custom_minimum_size = Vector2(0, 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(bar)
	if value != "":
		var v := UITheme.caption(value, 14, Color(UITheme.BONE, 0.75), 400)
		v.custom_minimum_size.x = 64
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(v)
	_detail_bars.add_child(h)


func _primary_use() -> void:
	match _sel:
		WORN: player.inventory.take_off()
		HAND: player.inventory.unequip()
		_:
			var st := player.inventory.get_slot(_sel)
			if st == null:
				return
			player.use_slot(_sel)
			if st.get_data().category == &"placeable":
				close()


func _refresh_detail() -> void:
	_empty(_detail_buttons)
	var st: ItemStack = player.inventory.get_slot(_sel)
	if _sel == WORN:
		st = player.inventory.worn
	elif _sel == HAND:
		st = player.inventory.hand
	if st == null:
		_detail_title.text = ""
		_detail_cat.text = ""
		_detail_text.text = Loc.t("HINT_SELECT_ITEM", {"key": InputSetup.label(&"weapon_wheel")})
		_detail_icon.texture = null
		_count_label.text = ""
		_clear_bars()
		return
	var d := st.get_data()
	_detail_title.text = d.display_name().to_upper()
	_detail_cat.text = _first_up(Loc.t("CAT_%s" % String(d.category).to_upper()))
	_detail_text.text = d.description()
	_detail_icon.texture = _item_tex(d.id)
	_fill_bars(st)
	_count_label.text = "%d / %d" % [st.count, d.stack_limit()] if d.stack_limit() > 1 else ""
	if _sel == WORN:
		_detail_buttons.add_child(_act(Loc.t("BTN_TAKE_OFF"), func() -> void: player.inventory.take_off()))
		_detail_buttons.add_child(UITheme.button(Loc.t("BTN_DROP"), func() -> void: player.drop_worn()))
		return
	if _sel == HAND:
		_detail_buttons.add_child(_act(Loc.t("BTN_UNEQUIP"), func() -> void: player.inventory.unequip()))
		_detail_buttons.add_child(UITheme.button(Loc.t("BTN_DROP"), func() -> void: player.drop_hand()))
		return
	if d.is_consumable():
		_detail_buttons.add_child(_act(Loc.t("BTN_USE_%s" % String(d.category).to_upper()), _primary_use))
	elif d.is_wearable():
		_detail_buttons.add_child(_act(Loc.t("BTN_WEAR"), _primary_use))
	elif d.is_equippable():
		_detail_buttons.add_child(_act(Loc.t("BTN_EQUIP"), _primary_use))
	elif d.category == &"placeable":
		_detail_buttons.add_child(_act(Loc.t("BTN_PLACE"), _primary_use))
	if st.count > 1:
		_detail_buttons.add_child(UITheme.button(Loc.t("BTN_DROP_ONE"), func() -> void: _drop_selected(1)))
	_detail_buttons.add_child(UITheme.button(Loc.t("BTN_DROP"), func() -> void: _drop_selected()))


## What a right click would do, as the one big button of the card.
func _act(text: String, cb: Callable) -> Button:
	var b := UITheme.main_button(text)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(cb)
	b.pressed.connect(Sfx.ui_click)
	return b


func _first_up(t: String) -> String:
	return t.left(1).to_upper() + t.substr(1)



func _refresh_journal() -> void:
	var dn := player.world.day_night
	var part := "TIME_NIGHT"
	if dn.time_hours >= 5.0 and dn.time_hours < 10.0:
		part = "TIME_MORNING"
	elif dn.time_hours >= 10.0 and dn.time_hours < 17.0:
		part = "TIME_DAY"
	elif dn.time_hours >= 17.0 and dn.time_hours < 21.0:
		part = "TIME_EVENING"
	var head := Loc.t("JOURNAL_HEADER", {"day": dn.day, "part": Loc.t(part)})
	_journal_head.text = head.replace("[b]", "").replace("[/b]", "")
	for c in _journal_list.get_children():
		c.queue_free()
	var entries := player.world.journal.duplicate()
	entries.reverse()
	for key: String in entries:
		var page := PanelContainer.new()
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.add_theme_stylebox_override("panel", UITheme.cell_box(Color.WHITE, 16.0))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		page.add_child(v)
		v.add_child(UITheme.caption(Loc.t(key + "_TITLE"), 20, UITheme.GOLD_HI, 600, 1))
		var body := UITheme.label(Loc.t(key), "SmallLabel")
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(body)
		_journal_list.add_child(page)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("inventory") or event.is_action_pressed("pause") or (event.is_action_pressed("journal") and _tab == 1):
		close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("craft"):
		if _tab == CRAFT_PAGE:
			close()
		else:
			_set_tab(CRAFT_PAGE)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("journal"):
		_set_tab(1)
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("weapon_wheel"):
		_cycle_tab(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact"):
		_cycle_tab(1)
		get_viewport().set_input_as_handled()
	elif _tab == 0 and event.is_action_pressed("drop_item"):  # what the mouse points at, or else what is selected
		var at := _hovered()
		if at != NOTHING:
			_select(at)
		_drop_selected(-1, event is InputEventWithModifiers and (event as InputEventWithModifiers).shift_pressed)
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- drawn pieces

## Darkens the game behind the screen: warm dim, a darker strip under the tabs and the key bar, vignette.
class _Shade extends Control:
	var _top: GradientTexture2D
	var _bot: GradientTexture2D

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_STOP
		_top = _ramp(Vector2(0.5, 0), Vector2(0.5, 0.12))
		_bot = _ramp(Vector2(0.5, 1), Vector2(0.5, 0.9))

	func _ramp(a: Vector2, b: Vector2) -> GradientTexture2D:
		var t := GradientTexture2D.new()
		t.fill_from = a
		t.fill_to = b
		var g := Gradient.new()
		g.set_color(0, Color(0.02, 0.014, 0.01, 0.9))
		g.set_color(1, Color(0.02, 0.014, 0.01, 0.0))
		t.gradient = g
		return t

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(UITheme.INK, 0.8))
		draw_texture_rect(_top, r, false)
		draw_texture_rect(_bot, r, false)
		draw_texture_rect(UITheme.tex("Grain"), r, true, Color(1, 1, 1, 0.025))


## A tab: icon + title; the active one is gold with a painted stroke under it.
class _Tab extends Button:
	var title := ""
	var icon_name := ""
	var active := false:
		set(v):
			active = v
			if is_inside_tree():
				_paint()

	func _ready() -> void:
		text = title
		focus_mode = FOCUS_NONE
		add_theme_font_override("font", UITheme.display_font(500, 1))
		add_theme_font_size_override("font_size", 21)
		add_theme_constant_override("h_separation", 10)
		var s := StyleBoxEmpty.new()
		s.content_margin_left = 18
		s.content_margin_right = 18
		s.content_margin_top = 8
		s.content_margin_bottom = 14
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			add_theme_stylebox_override(st, s)
		mouse_entered.connect(_paint)
		mouse_exited.connect(_paint)
		_paint()

	func _paint() -> void:
		var ink := UITheme.GOLD_HI if active else (UITheme.BONE_HI if is_hovered() else Color(UITheme.BONE, 0.82))
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			add_theme_color_override(c, ink)
		icon = UITheme.icon(icon_name, ink, 26)
		queue_redraw()

	func _draw() -> void:
		if active:
			var y := size.y - 6
			var x := size.x * 0.5
			draw_line(Vector2(5, y), Vector2(size.x - 5, y), UITheme.GOLD, 2, true)
			draw_colored_polygon(PackedVector2Array([Vector2(x - 7, y), Vector2(x, y - 6), Vector2(x + 7, y), Vector2(x, y + 6)]), UITheme.GOLD_HI)


## Cave paintings on the hide: the mammoth and the hunters (compact = one line, for the craft card).
class _CaveArt extends Control:
	var compact := false

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var paint := Color("#C98A4B", 0.5 if compact else 0.62)
		var mam := UITheme.tex("Mammoth")
		var hun := UITheme.tex("Hunters")
		if compact:
			var h := size.y
			var ms := mam.get_size() * (h / mam.get_size().y)
			draw_texture_rect(mam, Rect2(Vector2(0, 0), ms), false, paint)
			var hs := hun.get_size() * (h * 0.6 / hun.get_size().y)
			draw_texture_rect(hun, Rect2(Vector2(ms.x + 8, h - hs.y), hs), false, paint)
			return
		var w := size.x
		var ms2 := mam.get_size() * (w * 0.92 / mam.get_size().x)
		draw_texture_rect(mam, Rect2(Vector2(w * 0.04, 24), ms2), false, paint)
		var hs2 := hun.get_size() * (w * 0.9 / hun.get_size().x)
		draw_texture_rect(hun, Rect2(Vector2(w * 0.05, 24 + ms2.y + 18), hs2), false, paint)


## Durability strip at the bottom of a cell.
class _Wear extends Control:
	var frac := 1.0

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
		var col := UITheme.GOOD if frac > 0.5 else (UITheme.GOLD if frac > 0.2 else UITheme.BAD)
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * clampf(frac, 0.0, 1.0), size.y)), col)


## Stat bar on the item card: dark groove, bone-gold fill with a lit top edge.
class _Meter extends Control:
	var frac := 0.0

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		VitalGauge.capsule(self, Rect2(Vector2.ZERO, size), frac, Color("#E7C88A"))


## Warm glow inside the selected cell.
class _Glow extends Control:
	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		for i in 6:
			draw_circle(c, size.x * (0.48 - i * 0.06), Color(1.0, 0.7, 0.3, 0.035))
