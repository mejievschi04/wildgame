class_name GameSession
extends Node
## Root of a play session: world + player + UI. Handles new/load, saving, UI modality, death.

const AUTOSAVE_INTERVAL := 300.0
const Opening := preload("res://game/opening.gd")
const OPENING_ENTRY := "JOURNAL_ARUUN_ESCAPE"

var world: ForestWorld
var player: Player
var hud: HUD
var inventory_screen: InventoryScreen
var craft_screen: CraftScreen
var map_screen: MapScreen
var weapon_wheel: WeaponWheel
var pause_menu: PauseMenu
var death_screen: DeathScreen
var build_menu: BuildMenu
var storage_screen: StorageScreen
var _autosave_t := 0.0
var _opening_pending := false
var _opening: CanvasLayer


func _ready() -> void:
	world = _make_world()
	world.name = "World"
	add_child(world)
	player = Player.new()
	player.name = "Player"
	player.world = world
	world.add_child(player)
	world.player = player
	var save := Game.pending_save
	Game.pending_save = {}
	_opening_pending = Game.pending_opening and save.is_empty()
	Game.pending_opening = false
	if save.is_empty():
		_start_new()
	else:
		_apply_save(save)
	_build_ui()
	var amb := Ambience.new()
	amb.day_night = world.day_night
	add_child(amb)
	player.died.connect(_on_player_died)
	player.slept.connect(func(_h: float) -> void: save_to("autosave"))
	player.input_enabled = not _opening_pending
	if not _opening_pending:
		_guide_to_cache()
		player.capture_mouse()
	AutoShot.attach_if_requested(self)


## The world this session plays in (the Beast Arena session gives an empty one).
func _make_world() -> ForestWorld:
	return ForestWorld.new()


func _start_new() -> void:
	player.global_position = world.spawn_position()
	player.respawn_point = player.global_position
	player.rotation.y = -PI * 0.5  # face east, towards the river
	player.head.rotation.x = deg_to_rad(-18.0)
	world.day_night.time_hours = 10.0
	world.add_journal("JOURNAL_START")


func _apply_save(d: Dictionary) -> void:
	var saved_world: Dictionary = d.get("world", {})
	world.apply_save(saved_world)
	player.from_dict(d.get("player", {}))
	if not world.uses_current_layout(saved_world):
		player.global_position = world.spawn_position()
		player.respawn_point = player.global_position


func play_opening() -> void:
	if not _opening_pending:
		return
	_opening_pending = false
	var scene := Opening.new()
	scene.world = world
	scene.player = player
	scene.finished.connect(_finish_opening)
	_opening = scene
	hud.suppressed = true
	add_child(scene)


func _finish_opening() -> void:
	_opening = null
	world.add_journal(OPENING_ENTRY)
	_guide_to_cache()
	_on_ui_closed()


func _guide_to_cache() -> void:
	if OPENING_ENTRY in world.journal and "JOURNAL_OLD_CAMP" not in world.journal:
		hud.opening_cache = world.get_node_by_save_id("poi_stash") as Stash


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UI"
	add_child(layer)
	hud = HUD.new()
	layer.add_child(hud)
	hud.bind(player)
	inventory_screen = InventoryScreen.new()
	layer.add_child(inventory_screen)
	inventory_screen.bind(player)
	inventory_screen.closed.connect(_on_ui_closed)
	inventory_screen.build_requested.connect(open_build_menu)
	inventory_screen.craft_requested.connect(open_craft)
	craft_screen = CraftScreen.new()
	craft_screen.player = player
	layer.add_child(craft_screen)
	craft_screen.bind(player)
	craft_screen.closed.connect(_on_ui_closed)
	craft_screen.inventory_requested.connect(func() -> void: open_inventory(0))
	weapon_wheel = WeaponWheel.new()
	weapon_wheel.player = player
	layer.add_child(weapon_wheel)
	weapon_wheel.closed.connect(func() -> void: player.input_enabled = not player.dead)
	map_screen = MapScreen.new()
	map_screen.player = player
	layer.add_child(map_screen)
	map_screen.closed.connect(_on_ui_closed)
	pause_menu = PauseMenu.new()
	pause_menu.day_text_provider = func() -> String: return Loc.t("PAUSE_DAY", {"day": world.day_night.day})
	layer.add_child(pause_menu)
	pause_menu.resumed.connect(_on_ui_closed)
	pause_menu.save_requested.connect(save_to)
	build_menu = BuildMenu.new()
	build_menu.player = player
	layer.add_child(build_menu)
	build_menu.closed.connect(_on_ui_closed)
	build_menu.chosen.connect(func(id: StringName) -> void:
		_on_ui_closed()
		player.build.begin(id))
	storage_screen = StorageScreen.new()
	layer.add_child(storage_screen)
	storage_screen.closed.connect(_on_ui_closed)
	Events.open_storage.connect(open_storage)
	world.weather.state_changed.connect(func(s: StringName) -> void:
		if s in [&"rain", &"storm"]:
			world.add_journal("JOURNAL_RAIN"))
	Events.building_placed.connect(func(p: Node) -> void: Sfx.play(&"place", (p as Node3D).global_position))
	Events.building_completed.connect(func(p: Node) -> void: Sfx.play(&"build", (p as Node3D).global_position + Vector3.UP))
	Events.building_removed.connect(func(p: Node, dismantled: bool) -> void:
		Sfx.play(&"dismantle" if dismantled else &"collapse", (p as Node3D).global_position + Vector3.UP))
	Events.building_completed.connect(func(p: Node) -> void:
		if (p as BuildingPiece).piece_class() in ["roof", "shelter"]:
			world.add_journal("JOURNAL_SHELTER"))
	death_screen = DeathScreen.new()
	layer.add_child(death_screen)


func build_save() -> Dictionary:
	return {"world": world.collect_save(), "player": player.to_dict()}


func save_to(slot: String) -> bool:
	if player.dead or _opening_pending or _opening != null:
		return false
	return SaveManager.save_game(slot, build_save())


func _process(delta: float) -> void:
	if _opening_pending or _opening != null:
		return
	var dn := world.day_night
	if dn.day >= 2 and dn.time_hours >= 6.0 and not player.dead:
		world.add_journal("JOURNAL_FIRST_NIGHT")
	_autosave_t += delta
	if _autosave_t >= AUTOSAVE_INTERVAL:
		_autosave_t = 0.0
		save_to("autosave")


func is_ui_open() -> bool:
	if inventory_screen == null or _opening_pending or _opening != null:
		return true
	return inventory_screen.visible or craft_screen.visible or pause_menu.visible or death_screen.visible \
		or build_menu.visible or storage_screen.visible or map_screen.visible or weapon_wheel.visible


func open_inventory(tab: int = 0) -> void:
	if craft_screen and craft_screen.visible:
		craft_screen.visible = false
	player.placement.cancel()
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.suppressed = true
	inventory_screen.open(tab)


func open_craft() -> void:
	if inventory_screen.visible:
		inventory_screen.visible = false
	player.placement.cancel()
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.suppressed = true
	craft_screen.open()


func open_map() -> void:
	player.placement.cancel()
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	map_screen.open()


func open_build_menu() -> void:
	player.placement.cancel()
	player.build.cancel()
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	build_menu.open()


func open_storage(piece: Node) -> void:
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	storage_screen.open(player, piece as BuildingPiece)


func open_pause() -> void:
	player.input_enabled = false
	pause_menu.open()


func _on_ui_closed() -> void:
	if player.dead:
		return
	hud.suppressed = false
	player.input_enabled = true
	player.capture_mouse()


func _on_player_died(cause: StringName) -> void:
	player.input_enabled = false
	weapon_wheel.close(false)
	for ui: Control in [inventory_screen, craft_screen, build_menu, storage_screen, map_screen]:
		ui.visible = false
	death_screen.show_death(cause)


func _unhandled_input(event: InputEvent) -> void:
	if player.dead or is_ui_open():
		return
	if event.is_action_pressed("pause"):
		if player.build.active:
			player.build.cancel()
		elif player.placement.active:
			player.placement.cancel()
		else:
			open_pause()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		open_inventory(0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("journal"):
		open_inventory(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("craft"):
		open_craft()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("weapon_wheel") and not player.build.active and not player.placement.active:
		player.input_enabled = false
		weapon_wheel.open()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("map"):
		open_map()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("build_menu"):
		open_build_menu()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		player.capture_mouse()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not has_meta("no_focus_pause") and not is_ui_open() and player and not player.dead:
		open_pause.call_deferred()
