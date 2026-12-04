class_name SaveSlotsPanel
extends PanelContainer
## Lists save slots. mode "save" writes the chosen slot; "load" loads it.

signal slot_chosen(slot: String)
signal closed

var mode := "load"
var _list: VBoxContainer
var _title: Label


func _ready() -> void:
	custom_minimum_size = Vector2(520, 0)
	add_theme_stylebox_override("panel", UITheme.hide_box(36.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	add_child(v)
	_title = UITheme.caption("", 30, UITheme.GOLD_HI, 600, 1)
	v.add_child(_title)
	v.add_child(_rule())
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	v.add_child(_list)
	var back := UITheme.Row.new()
	back.icon_name = "play"
	back.row_title = Loc.t("BTN_BACK")
	back.pressed.connect(func() -> void: closed.emit())
	back.pressed.connect(Sfx.ui_click)
	v.add_child(back)


func refresh() -> void:
	_title.text = Loc.t("MENU_SAVE" if mode == "save" else "MENU_LOAD").to_upper()
	for c in _list.get_children():
		c.queue_free()
	var first: Button = null
	for info: Dictionary in SaveManager.list_slots():
		var slot: String = info.slot
		if mode == "save" and slot == "autosave":
			continue
		var b := UITheme.Row.new()
		b.icon_name = "load" if info.exists else "book"
		b.row_title = Loc.t("SLOT_%s" % slot.to_upper())
		if info.exists:
			var dt := Time.get_datetime_string_from_unix_time(int(info.saved_at), true)
			b.subtitle = Loc.t("SLOT_INFO", {"day": info.day, "date": dt})
		else:
			b.subtitle = Loc.t("SLOT_EMPTY")
		b.disabled = mode == "load" and not info.exists
		b.pressed.connect(func() -> void: slot_chosen.emit(slot))
		b.pressed.connect(Sfx.ui_click)
		_list.add_child(b)
		if first == null and not b.disabled:
			first = b
	if first:
		first.grab_focus.call_deferred()


func _rule() -> TextureRect:
	var r := TextureRect.new()
	r.texture = UITheme.tex("Stroke")
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.custom_minimum_size.y = 8
	r.modulate = UITheme.GOLD
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
