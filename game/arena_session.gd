class_name ArenaSession
extends GameSession
## DEV — the Beast Arena as its own scene (scenes/arena.tscn, main menu → «Арена»): an empty flat world
## (ArenaWorld), the player as a spectator and the arena open from the start. No saving, no autosave, no map.
##   F9   leave the spectator camera and step into the fight yourself (the fighters stay); F9 again to watch
##   Enter  the fight ring (scenes/fight_ring.tscn): you against people
##   Esc  pause menu (→ main menu)


func _make_world() -> ForestWorld:
	return ArenaWorld.new()


func _ready() -> void:
	super()
	_open_arena.call_deferred()


func _open_arena() -> void:
	var arena := get_node_or_null("/root/BeastArena")
	if arena and not arena.active:
		arena.open()


func _start_new() -> void:
	player.global_position = world.spawn_position()
	player.respawn_point = player.global_position
	player.rotation.y = 0.0  # standing south of the centre, facing -Z: looking into the arena
	world.day_night.time_hours = 11.0


func _exit_tree() -> void:
	var arena := get_node_or_null("/root/BeastArena")
	if arena:
		arena.close(true)


func _process(_delta: float) -> void:
	pass  # no autosave, no journal


func save_to(_slot: String) -> bool:
	return false


func open_map() -> void:
	pass


func _on_ui_closed() -> void:
	super()
	var arena := get_node_or_null("/root/BeastArena")
	if arena and arena.active:  # back from the pause menu to the spectator camera
		player.input_enabled = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if hud:
			hud.suppressed = true


func _unhandled_input(event: InputEvent) -> void:
	if scene_file_path == Game.ARENA_SCENE and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ENTER and not is_ui_open():
		get_viewport().set_input_as_handled()
		Game.enter_ring()
		return
	var arena := get_node_or_null("/root/BeastArena")
	if arena and arena.active:
		if event.is_action_pressed("pause") and not is_ui_open():
			open_pause()
			get_viewport().set_input_as_handled()
		return  # spectating: no inventory, no grabbing the mouse
	super(event)
