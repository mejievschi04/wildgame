extends ArenaSession
## Isolated wolf duel using the arena's spectator camera and slow motion.
const WolfTestHold := preload("res://game/wolf_test_hold.gd")
const WolfTestCollision := preload("res://game/wolf_test_collision.gd")

var _previous_matches: Array = []
var _previous_strikes: Dictionary = {}

func _open_arena() -> void:
	var arena := get_node_or_null("/root/BeastArena")
	if arena:
		_previous_matches = arena.matches
		_previous_strikes = AnimalAnatomy.STRIKES.get(&"wolf", {}).duplicate(true)
		arena.matches = [{"name": "Wolf vs Wolf", "a": [["wolf", 1]], "b": [["wolf", 1]], "mode": "fight"}]
		if not arena.active:
			arena.open()
		arena.start(0)
		_configure_wolves()


func _configure_wolves() -> void:
	for node in get_tree().get_nodes_in_group("animal"):
		var wolf := node as Animal
		if wolf == null or wolf.species != &"wolf" or wolf._anim == null or wolf.has_meta("wolf_test_configured"):
			continue
		wolf.set_meta("wolf_test_configured", true)
		wolf.set_meta("wolf_test_session", self)
		WolfTestCollision.install(wolf)
		wolf.def = wolf.def.duplicate(true)
		var moves: Array = wolf.def.get("attacks", []).duplicate(true)
		for move: Dictionary in moves:
			if move.get("clip") == "attack_leap":
				move["clip"] = "x/leap_bite"
				move["windup"] = 0.58
		moves.append_array([
			{"clip": "x/grab_bite", "windup": 0.45, "damage": 0.65, "range": 1.6, "arc": 0.5, "weight": 1.2, "hold": 0.8, "lunge": [0.15, 0.45, 0.35, 0.0]},
			{"clip": "x/bite_left", "windup": 0.4, "damage": 0.8, "range": 1.6, "arc": 0.2, "weight": 2.0, "hold": 0.7, "lunge": [0.18, 0.4, 0.35, 0.0]},
			{"clip": "x/bite_right", "windup": 0.4, "damage": 0.8, "range": 1.6, "arc": 0.2, "weight": 2.0, "hold": 0.7, "lunge": [0.18, 0.4, 0.35, 0.0]},
			{"clip": "x/running_bite", "windup": 0.34, "damage": 0.9, "range": 2.0, "arc": 0.4, "weight": 1.5, "hold": 0.65, "lunge": [0.0, 0.34, 0.8, 0.0]}
		])
		if OS.get_environment("WOLF_ONLY_GRAB") == "1":
			moves = moves.filter(func(move: Dictionary) -> bool: return move.get("clip") == "x/grab_bite")
		wolf.def["attacks"] = moves
		var sk := wolf._skeleton()
		if sk:
			AnimalAnatomy.STRIKES[&"wolf"] = AnimalAnatomy.sample_strikes(wolf, wolf._anim, sk, wolf.def)
			wolf._cur_anim = ""


func _process(_delta: float) -> void:
	_configure_wolves() # also configure fighters created by the arena's restart key


func _physics_process(_delta: float) -> void:
	for node in get_tree().get_nodes_in_group("animal"):
		if node is Animal and node.has_meta("wolf_test_configured"):
			WolfTestCollision.update(node as Animal)


func try_paired_hold(attacker: Animal, victim: Node3D) -> void:
	if not victim is Animal or (victim as Animal).species != &"wolf":
		return
	var held := victim as Animal
	if not held.has_meta("wolf_test_configured") or held.is_dead() or held.state == Animal.State.FLEE:
		return
	var pair := WolfTestHold.new()
	add_child(pair)
	if not pair.begin(attacker, held):
		pair.queue_free()


func _exit_tree() -> void:
	super()
	var arena := get_node_or_null("/root/BeastArena")
	if arena and not _previous_matches.is_empty():
		arena.matches = _previous_matches
	if _previous_strikes.is_empty():
		AnimalAnatomy.STRIKES.erase(&"wolf")
	else:
		AnimalAnatomy.STRIKES[&"wolf"] = _previous_strikes
