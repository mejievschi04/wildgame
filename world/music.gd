class_name Music
extends Node
## The music (tools/blender/gen_music.py). Sparse on purpose: a piece, then minutes of only the wood. What it plays
## follows the hour; skin drums come up when something hunts the player and die away once it is over.
## Bus "Music": the slider in the settings sets it.

const DIR := "res://assets/audio/music/MUS_%s.ogg"
const DAY: Array[String] = ["Day_1", "Day_2", "Theme"]
const NIGHT: Array[String] = ["Night_1", "Night_2"]
## Seconds of silence between two pieces.
const REST := Vector2(110.0, 240.0)
const PIECE_DB := -7.0
const DANGER_DB := -9.0
const RISE := 1.6     # s, the drums coming up
const FADE := 7.0     # s, and dying away
const HOLD := 6.0     # s after the last sign of danger
const LOOK := 0.4     # s between two looks round
const NEAR := 45.0    # m, a man further off than this is no danger yet

var world: ForestWorld
var _piece: AudioStreamPlayer
var _drums: AudioStreamPlayer
var _rest := 14.0
var _last := ""
var _danger := 0.0    # 0..1, how far up the drums are
var _hold := 0.0
var _look := 0.0
var _duck := 1.0      # the piece gives way to the drums


func _ready() -> void:
	_piece = _voice()
	_drums = _voice()
	var loop := (load(DIR % "Danger") as AudioStreamOggVorbis).duplicate() as AudioStreamOggVorbis
	loop.loop = true
	_drums.stream = loop


func _voice() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = &"Music"
	add_child(p)
	return p


## Plays the theme now (a menu, a title).
func play_theme() -> void:
	_start("Theme")


func _process(delta: float) -> void:
	_look -= delta
	if _look <= 0.0:
		_look = LOOK
		_hold = HOLD if in_danger() else _hold - LOOK
	_danger = move_toward(_danger, 1.0 if _hold > 0.0 else 0.0, delta / (RISE if _hold > 0.0 else FADE))
	if _danger > 0.0 and not _drums.playing:
		_drums.play()
	elif _danger <= 0.0 and _drums.playing:
		_drums.stop()
	_drums.volume_db = DANGER_DB + linear_to_db(maxf(_danger * _danger, 0.0001))
	if _piece.playing:
		_duck = move_toward(_duck, 0.0 if _danger > 0.2 else 1.0, delta / 2.5)
		_piece.volume_db = PIECE_DB + linear_to_db(maxf(_duck, 0.0001))
		if _duck <= 0.0:
			_piece.stop()
			_rest = randf_range(REST.x, REST.y)
		return
	if _danger > 0.0:
		return
	_rest -= delta
	if _rest <= 0.0:
		_start(_choose())


func _start(piece: String) -> void:
	_last = piece
	_duck = 1.0
	_rest = randf_range(REST.x, REST.y)
	_piece.stream = load(DIR % piece)
	_piece.volume_db = PIECE_DB
	_piece.play()


func _choose() -> String:
	var night: bool = world != null and world.day_night != null and (world.day_night.is_night() or world.day_night.underground > 0.5)
	var from := (NIGHT if night else DAY).filter(func(n: String) -> bool: return n != _last)
	return from[randi() % from.size()]


## Something is after the player: a beast at them, or a man who has chosen them.
func in_danger() -> bool:
	if world == null or world.player == null or bool(world.player.get("dead")):
		return false
	if world.wildlife and bool(world.wildlife.max_awareness().get("hostile", false)):
		return true
	var here: Vector3 = (world.player as Node3D).global_position
	for n: Node in get_tree().get_nodes_in_group("npc"):
		var man := n as HumanNPC
		if man and man.state == HumanNPC.State.COMBAT and man.foe == world.player and man.global_position.distance_to(here) < NEAR:
			return true
	return false
