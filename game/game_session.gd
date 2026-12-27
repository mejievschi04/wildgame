class_name GameSession
extends Node
## Root of a play session: world + player + UI. Handles new/load, saving, UI modality, death.

const AUTOSAVE_INTERVAL := 300.0
const RESPAWN_HOURS := 4.0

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
	if save.is_empty():
		save = AutoShot.requested_save()
	var fresh := save.is_empty()
	if fresh:
		_start_new()
	else:
		_apply_save(save)
	_build_ui()
	var amb := Ambience.new()
	amb.day_night = world.day_night
	amb.world = world
	add_child(amb)
	var music := Music.new()
	music.name = "Music"
	music.world = world
	add_child(music)
	player.died.connect(_on_player_died)
	player.slept.connect(func(_h: float) -> void: save_to("autosave"))
	if world.story:
		world.story.finished.connect(func() -> void: save_to("autosave"))
	player.capture_mouse()
	if OS.get_environment("SHOT_TOUR") == "" or OS.get_environment("SHOT_DYNRES") == "1":
		add_child(DynamicResolution.new())  # (off in benchmark tours, so their numbers compare at a fixed resolution)
	AutoShot.attach_if_requested(self)
	if fresh and Game.opening:
		add_child(Opening.new())
	Game.opening = false


## The world this session plays in (the Beast Arena session gives an empty one).
func _make_world() -> ForestWorld:
	return ForestWorld.new()


func _start_new() -> void:
	player.global_position = world.spawn_position()
	player.respawn_point = player.global_position
	player.rotation.y = -PI * 0.5  # face east, towards the river
	player.head.rotation.x = deg_to_rad(-2.0)
	world.day_night.day = 1
	world.day_night.time_hours = FirstNight.START_HOUR
	world.add_journal("JOURNAL_START")
	FirstNight.start(self)
	if world.story:
		world.story.begin()


func _apply_save(d: Dictionary) -> void:
	if int((d.get("world", {}) as Dictionary).get("relief", 0)) == 0:
		ForestWorld.Relief.raise_save(d)  # made when the towns stood on level ground
	var saved_world: Dictionary = d.get("world", {})
	world.apply_save(saved_world)
	player.from_dict(d.get("player", {}))
	FirstNight.resume(self, d.get("first_night", {}))
	if not world.uses_current_layout(saved_world):
		player.global_position = world.spawn_position()
		player.respawn_point = player.global_position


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
	craft_screen = inventory_screen.craft_page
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
	death_screen.respawn_requested.connect(respawn)


func build_save() -> Dictionary:
	var out := {"world": world.collect_save(), "player": player.to_dict()}
	var night := get_node_or_null("FirstNight") as FirstNight
	if night:
		out["first_night"] = night.to_dict()
	return out


func save_to(slot: String) -> bool:
	if player.dead or has_node("Opening"):
		return false  # (the night of the raid is not a place to come back to)
	if AutoShot.active():
		return false  # screenshot / benchmark runs (often from a copy of a real save) never write the player's slots
	return SaveManager.save_game(slot, build_save())


func _process(delta: float) -> void:
	_autosave_t += delta
	if _autosave_t >= AUTOSAVE_INTERVAL:
		_autosave_t = 0.0
		save_to("autosave")


func is_ui_open() -> bool:
	if inventory_screen == null:
		return true
	return inventory_screen.visible or pause_menu.visible or death_screen.visible \
		or build_menu.visible or storage_screen.visible or map_screen.visible or weapon_wheel.visible \
		or (world != null and world.story != null and world.story.card_open())


func open_inventory(tab: int = 0) -> void:
	player.placement.cancel()
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.suppressed = true
	inventory_screen.open(tab)


func open_craft() -> void:
	open_inventory(InventoryScreen.CRAFT_PAGE)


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
	hud.suppressed = true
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
	for ui: Control in [inventory_screen, build_menu, storage_screen, map_screen]:
		ui.visible = false
	death_screen.show_death(cause)


## After a death: he comes to at the last bed he owns, or else at a freed outpost he still holds, or else at
## the bed he slept in (or by his fire, or where the valley first took him in) some hours later. The pack's
## materials and food stay where he fell, marked on the map; tools and weapons stay with him.
func respawn() -> void:
	if not player.dead:
		return
	var fell_at := player.global_position
	if world.raids:
		world.raids.call_off()
	if world.bands:
		world.bands.clear()
	var left := player.revive(respawn_spot())
	for i in left.size():
		var a := TAU * i / maxf(left.size(), 1.0)
		var at := world.ground_point(fell_at.x + cos(a) * 0.6, fell_at.z + sin(a) * 0.6)
		world.spawn_pickup(left[i], Vector3(at.x, maxf(at.y, fell_at.y) + 0.4, at.z))
	if not left.is_empty():
		world.waypoint = fell_at
	# the hours he lay senseless pass without a war party finding him (one due later tonight still comes)
	var raids_on := world.raids != null and world.raids.enabled
	if world.raids:
		world.raids.enabled = false
	world.advance_time(world.day_night.day_length_sec * RESPAWN_HOURS / 24.0)
	if world.raids:
		world.raids.enabled = raids_on
		world.raids.wake_player = false
	death_screen.visible = false
	_on_ui_closed()
	world.add_journal("JOURNAL_CAME_TO")
	Events.notify.emit(Loc.t("MSG_CAME_TO") if not left.is_empty() else Loc.t("MSG_CAME_TO_EMPTY"), &"warn")
	save_to("autosave")


## Where he comes to: the last bed he placed himself, then the last bed he slept in, then his own fire or
## shelter, then the start.
func respawn_spot() -> Vector3:
	var owned := _last_owned_bed()
	if owned != Vector3.INF:
		return owned
	var p := player.respawn_point
	var start := world.spawn_position()
	if p == Vector3.ZERO or p.distance_to(start) < 2.0:
		var home := world.player_home()
		if home != Vector3.INF:
			var g := world.ground_point(home.x + 1.6, home.z + 1.6)
			return g + Vector3.UP * 0.3
		return start
	return p


## The newest leaf bed carrying a player id. Story beds and clan beds are not his. A blueprint is not a bed yet.
func _last_owned_bed() -> Vector3:
	if world == null or world.structures_root == null:
		return Vector3.INF
	var best: Node3D = null
	var best_n := -1
	for n: Node in world.structures_root.get_children():
		if n.is_queued_for_deletion() or str(n.get("structure_type")) != "bed":
			continue
		var id := str(n.get("structure_id"))
		if not ForestWorld.is_player_structure(id) or not n is Node3D:
			continue
		var num := int(id.substr(2))
		if num >= best_n:
			best_n = num
			best = n as Node3D
	if best == null:
		return Vector3.INF
	return best.global_position + Vector3(0, 0.4, 0)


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
	elif has_node("Opening"):
		return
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
		if player.is_carrying_logs():
			Events.toast(Loc.t("ACT_HANDS_FULL"), &"info")
		else:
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
