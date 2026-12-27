extends Node
## Scene flow between the main menu and a game session.

const MENU_SCENE := "res://scenes/main_menu.tscn"
const GAME_SCENE := "res://scenes/game.tscn"
const ARENA_SCENE := "res://scenes/arena.tscn"
const RING_SCENE := "res://scenes/fight_ring.tscn"

## Save data the next GameSession applies on _ready (empty = new game).
var pending_save: Dictionary = {}
## The new game begins with the night of the raid (game/opening.gd). Scenes run straight from tests begin after it.
var opening := false
var current_slot := "slot1"
var _loading: LoadingScreen


func new_game() -> void:
	if _loading:
		return
	pending_save = {}
	opening = true
	_enter_game()


## DEV: the Beast Arena on empty flat ground (no world to build or draw).
func enter_arena() -> void:
	if _loading:
		return
	pending_save = {}
	_enter_game(ARENA_SCENE)


## DEV: the palisade ring, where the player fights people (from the arena: Enter).
func enter_ring() -> void:
	if _loading:
		return
	pending_save = {}
	_enter_game(RING_SCENE)


func continue_game() -> bool:
	var slot := SaveManager.latest_slot()
	return load_slot(slot) if slot != "" else false


func load_slot(slot: String) -> bool:
	if _loading:
		return false
	var data := SaveManager.load_game(slot)
	if data.is_empty():
		Events.toast(TranslationServer.translate("MSG_LOAD_FAILED"), &"danger")
		return false
	pending_save = data
	if slot != "autosave":
		current_slot = slot
	_enter_game()
	return true


func is_loading() -> bool:
	return _loading != null


func to_main_menu() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)


func quit() -> void:
	get_tree().quit()


## Loads the session behind a LoadingScreen. Building the world blocks the main thread for a few seconds, so each
## stage is shown on the bar before the next blocking step starts.
func _enter_game(scene_path := GAME_SCENE) -> void:
	get_tree().paused = false
	if _loading:
		return
	var tree := get_tree()
	_loading = LoadingScreen.new()
	tree.root.add_child(_loading)
	await _loading.opened
	_loading.set_stage("LOAD_STAGE_SCENE", 0.08)
	var scene_request := ResourceLoader.load_threaded_request(scene_path)
	await HandModels.warm_assets(tree)
	if scene_request != OK:
		tree.change_scene_to_file(scene_path)
	else:
		var prog := []
		while ResourceLoader.load_threaded_get_status(scene_path, prog) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_loading.set_stage("LOAD_STAGE_SCENE", 0.08 + 0.2 * float(prog[0]))
			await tree.process_frame
		var packed := ResourceLoader.load_threaded_get(scene_path) as PackedScene
		_loading.set_stage("LOAD_STAGE_WORLD", 0.42)
		while not _loading.caught_up():
			await tree.process_frame
		await tree.process_frame
		tree.change_scene_to_packed(packed)
	await tree.process_frame
	await tree.process_frame
	_loading.set_stage("LOAD_STAGE_LIFE", 0.9)
	var session := tree.current_scene as GameSession
	if session:
		await session.player.warm_hand_rendering()
	# Let the first frames stream the nearby region and compile shaders behind the curtain.
	for i in 40:
		await tree.process_frame
	_loading.set_stage("LOAD_STAGE_READY", 1.0)
	while not _loading.caught_up():
		await tree.process_frame
	_loading.finish()
	await _loading.finished
	_loading = null
