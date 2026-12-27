class_name FightRing
extends ArenaSession
## DEV — a palisade ring where you fight the people of the realm hand to hand (scenes/fight_ring.tscn; from the main
## menu: «Арена», then Enter). You carry every weapon; the menu picks who comes in, how many, and whether they attack.
##   Enter      the menu (choose an opponent)
##   Backspace  the same bout again, everyone whole
##   Z          slow motion
##   Esc        pause menu (→ main menu)

const Settlement := preload("res://world/settlement_detail.gd")
const RADIUS := 15.0
const CHIEF_HEALTH := 190.0  # as in the story
## [name key, faction, bodies]: the bodies are taken in turn when several come in.
const FOES := [
	["RING_GREY", &"varkai", ["GREY1", "GREY2", "GREY3"]],
	["RING_CHIEF", &"varkai", ["CHIEF"]],
	["RING_KHARUM_M", &"kharum", ["NM1", "NM2", "NM3"]],
	["RING_KHARUM_F", &"kharum", ["NF1", "NF2"]],
	["RING_NORTH_M", &"north", ["M1", "M2", "M3"]],
	["RING_NORTH_F", &"north", ["F1", "F2"]],
]
const KIT := {&"spear": 2, &"club": 1, &"stone_axe": 1, &"flint_knife": 1, &"copper_axe": 1, &"copper_spear": 1,
	&"bow": 1, &"arrow": 30, &"bandage": 5}
const COUNTS := [1, 2, 3]

var foes: Array[HumanNPC] = []
var pick := -1
var count := 1
var peaceful := false   # they only stand there, to be looked at up close
var immortal := false
var arms: StringName = &""  # what they all carry; "" = each his own
var throwing := true     # off: they carry no spare spear to throw
var _group: TribeGroup
var _menu: Control
var _title: Label
var _back: Button
var _status: Label
var _last_weapon: StringName = &"spear"
var _bout := 0
var _over := false


func _open_arena() -> void:
	_beast_keys(false)  # F9 would open the beasts' arena over the bout, even while paused
	_build_ring()
	_build_menu()
	player.global_position = _at(0.0, RADIUS * 0.55)
	player.respawn_point = player.global_position
	for f: StringName in world.factions.relations:
		world.factions.known[f] = true  # no journal pages about meeting them here
	hud._days_plate.modulate.a = 0.0    # nor the first days' errands
	_arm_player()
	open_menu()


func _beast_keys(on: bool) -> void:
	var arena := get_node_or_null("/root/BeastArena")
	if arena:
		arena.set_process_unhandled_input(on)


func _at(x: float, z: float) -> Vector3:
	var c := (world as ArenaWorld).center
	return c + Vector3(x, 0.1, z)


func _build_ring() -> void:
	var root := Node3D.new()
	root.name = "FightRing"
	world.add_child(root)
	var c := (world as ArenaWorld).center
	Settlement.ring_wall(world, root, Vector2(c.x, c.z), RADIUS, "Red", func(_a: float) -> bool: return false, 6)
	var sand := CylinderMesh.new()
	sand.top_radius = RADIUS - 0.3
	sand.bottom_radius = RADIUS - 0.3
	sand.height = 0.02
	sand.radial_segments = 64
	Graybox.part_mat(root, sand, Graybox.tex("Mud", Color(1.0, 0.94, 0.82), 0.35), c + Vector3.UP * 0.005)
	for i in 4:
		var a := TAU * (i + 0.5) / 4.0
		var fire := Campfire.new()
		fire.structure_type = &"bonfire"
		fire.eternal = true
		fire.position = c + Vector3(cos(a), 0.0, sin(a)) * (RADIUS - 2.2)
		root.add_child(fire)
	world.day_night.time_hours = 17.0  # a low warm sun: faces and furs read best


# ---------------------------------------------------------------- the bout

func begin(i: int) -> void:
	pick = i
	_over = false
	_bout += 1
	clear()
	_arm_player()
	var foe: Array = FOES[i]
	var faction: StringName = foe[1]
	var bodies: Array = foe[2]
	world.factions.relations[faction] = 60.0 if peaceful else -100.0
	player.teleport_to(_at(0.0, RADIUS * 0.55))
	player.rotation.y = 0.0
	player.head.rotation.x = 0.0
	_group = TribeGroup.new("ring", faction, _at(0, -4), _at(0, -4))
	_group.guards = true
	for k in count:
		var at := _at((float(k) - (count - 1) * 0.5) * 2.6, -RADIUS * 0.4 if not peaceful else RADIUS * 0.55 - 3.5)
		var n := HumanNPC.new()
		n.setup("ring_%d_%d" % [_bout, k], faction, str(bodies[k % bodies.size()]), world.factions, world, at, at, randi())
		n.armed = true
		n.spears = 2 if throwing else 1  # the last one is kept for the hand
		n.weapon = arms  # "" = a mixed band
		if str(foe[0]) == "RING_CHIEF":
			n.max_health = CHIEF_HEALTH
			n.health = CHIEF_HEALTH
			if arms == &"":
				n.weapon = &"club"
		n.group = _group
		_group.members.append(n)
		world.add_child(n)  # (people face +Z: towards the player)
		foes.append(n)
	_close_menu()


func clear() -> void:
	for n in foes:
		if is_instance_valid(n):
			for t: Node in n._thrown:
				if is_instance_valid(t):
					t.queue_free()
			n.queue_free()
	foes.clear()
	for p in world.pickups_root.get_children():
		p.queue_free()
	for part in get_tree().get_nodes_in_group("severed"):
		part.queue_free()
	_group = null


## Whole again, with every weapon new and the last one used back in hand.
func _arm_player() -> void:
	if player.inventory.hand != null:
		_last_weapon = player.inventory.hand.id
	if player.dead:
		player.revive(_at(0.0, RADIUS * 0.55))
	player.inventory.clear()
	for id: StringName in KIT:
		player.inventory.add_item(id, KIT[id])
	player.equip_id(_last_weapon if KIT.has(_last_weapon) else &"spear")
	_heal()


func _heal() -> void:
	var st := player.stats
	for c: StringName in st.conditions.keys():
		st.remove_condition(c)
	st.health = st.max_health()
	st.stamina = st.max_stamina()
	st.hunger = 100.0
	st.thirst = 100.0
	st.rest = 100.0


func _physics_process(_delta: float) -> void:
	if _status == null:
		return
	player.stats.body_temp = SurvivalStats.NORMAL_TEMP  # (four bonfires in a closed ring)
	if immortal and not player.dead:
		player.stats.health = player.stats.max_health()
	var alive := 0
	var text := ""
	for n in foes:
		if not is_instance_valid(n):
			continue
		if not n.is_dead():
			alive += 1
			_keep_fighting(n)
		text += "%s   %d / %d\n" % [Loc.t(FOES[pick][0]), maxi(0, ceili(n.health)), int(n.max_health)]
	_status.text = text
	if pick >= 0 and not foes.is_empty() and alive == 0 and not _over and not player.dead:
		_over = true
		Events.toast(Loc.t("RING_WON"), &"good")


## Nobody goes home from the ring: whoever lost interest, or ran and got his breath back, comes on again.
func _keep_fighting(n: HumanNPC) -> void:
	if peaceful or player.dead or n.state == HumanNPC.State.COMBAT:
		return
	if n.state == HumanNPC.State.FLEE and n.state_time < 5.0:
		return
	n._engage(player)


func _on_player_died(_cause: StringName) -> void:
	player.input_enabled = false
	weapon_wheel.close(false)
	for ui: Control in [inventory_screen, build_menu, storage_screen, map_screen]:
		ui.visible = false
	_title.text = Loc.t("RING_LOST")
	get_tree().create_timer(1.6).timeout.connect(func() -> void:
		if player.dead:
			open_menu(false))


# ---------------------------------------------------------------- the menu

func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RingUI"
	layer.layer = 40
	add_child(layer)
	_status = UITheme.caption("", 18)
	_status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_status.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_status.offset_top = 76.0
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(_status)
	var help := UITheme.caption(Loc.t("RING_KEYS"), 14, Color(UITheme.BONE, 0.7))
	help.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	help.offset_bottom = -14.0
	layer.add_child(help)

	_menu = CenterContainer.new()
	_menu.theme = UITheme.get_theme(bool(Settings.get_value("accessibility", "high_contrast")))
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.visible = false
	layer.add_child(_menu)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	panel.add_theme_stylebox_override("panel", UITheme.hide_box(36.0))
	_menu.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	_title = UITheme.caption(Loc.t("RING_TITLE"), 28, UITheme.GOLD_HI, 600)
	v.add_child(_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	row.add_child(UITheme.caption(Loc.t("RING_COUNT")))
	var grp := ButtonGroup.new()
	for c: int in COUNTS:
		var b := UITheme.button(str(c), func() -> void: count = c)
		b.toggle_mode = true
		b.button_group = grp
		b.button_pressed = c == count
		b.custom_minimum_size.x = 56
		row.add_child(b)
	var kinds := HBoxContainer.new()
	kinds.add_theme_constant_override("separation", 6)
	v.add_child(kinds)
	var kind_grp := ButtonGroup.new()
	for w: StringName in [&"", &"spear", &"club", &"bow"]:
		var b := UITheme.button(Loc.t("RING_ARMS_" + (String(w).to_upper() if w != &"" else "MIXED")), func() -> void: arms = w)
		b.toggle_mode = true
		b.button_group = kind_grp
		b.button_pressed = w == arms
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kinds.add_child(b)
	v.add_child(_check("RING_PEACE", func(on: bool) -> void: peaceful = on))
	v.add_child(_check("RING_IMMORTAL", func(on: bool) -> void: immortal = on))
	v.add_child(_check("RING_THROW", func(on: bool) -> void: throwing = on, true))
	for i in FOES.size():
		v.add_child(UITheme.button(Loc.t(FOES[i][0]), begin.bind(i)))
	_back = UITheme.button(Loc.t("RING_BACK"), _close_menu)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	_back.shortcut = Shortcut.new()  # (a shortcut: the session itself hears no keys while the menu pauses it)
	_back.shortcut.events = [esc]
	v.add_child(_back)
	v.add_child(UITheme.button(Loc.t("MENU_MAIN_MENU"), Game.to_main_menu))


## A switch that says its state in words (the game's theme draws no check mark).
func _check(key: String, cb: Callable, start := false) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = start
	b.text = Loc.t(key, {"on": Loc.t("RING_YES" if start else "RING_NO")})
	b.toggled.connect(func(on: bool) -> void:
		b.text = Loc.t(key, {"on": Loc.t("RING_YES" if on else "RING_NO")})
		cb.call(on))
	return b


func open_menu(reset_title := true) -> void:
	if reset_title:
		_title.text = Loc.t("RING_TITLE")
	_back.visible = pick >= 0 and not player.dead
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	_menu.visible = true


func _close_menu() -> void:
	_menu.visible = false
	get_tree().paused = false
	_on_ui_closed()


func is_ui_open() -> bool:
	return super() or (_menu != null and _menu.visible)


func _input(event: InputEvent) -> void:
	if _menu == null or not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k: Key = event.keycode
	if is_ui_open():
		return
	if k == KEY_ENTER or k == KEY_KP_ENTER:
		open_menu(not player.dead)
	elif k == KEY_BACKSPACE and pick >= 0:
		begin(pick)
	elif k == KEY_Z:
		Engine.time_scale = 1.0 if Engine.time_scale < 0.9 else 0.3  # (the weapon wheel resets it too)
	else:
		return
	get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	_beast_keys(true)
	Engine.time_scale = 1.0
	get_tree().paused = false
	super()
