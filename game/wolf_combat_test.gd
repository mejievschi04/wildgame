extends ArenaSession
## Wolf duel. H switches between automatic framing and the arena debug camera.
const WolfTestHold := preload("res://game/wolf_test_hold.gd")
const WolfTestCollision := preload("res://game/wolf_test_collision.gd")

var _fighters: Array[Animal] = []
var _center := Vector3.ZERO
var _distance := 0.0
var _angle := 0.0
var _debug_view := false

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
		process_priority = 1 # frame the pair after the general spectator camera
		arena.start(0)
		_configure_wolves()


func _configure_wolves() -> void:
	var arena := get_node_or_null("/root/BeastArena")
	if not arena or not arena.active:
		return
	if not _fighters.is_empty() and (not is_instance_valid(_fighters[0]) or _fighters[0].is_queued_for_deletion()):
		_fighters.clear()
		_distance = 0.0
		_angle = 0.0
	for node in arena._cast:
		var wolf := node as Animal
		if wolf == null or wolf.species != &"wolf" or wolf._anim == null or wolf.has_meta("wolf_test_configured"):
			continue
		_fighters.append(wolf)
		# Different display durations keep both wolves from launching in sync.
		wolf.fight = wolf.fight.duplicate()
		wolf.fight["faceoff"] = 1.35 if _fighters.size() == 1 else 2.45
		if _fighters.size() == 2:
			_darken_coat(wolf)
		wolf.set_meta("wolf_test_configured", true)
		wolf.set_meta("wolf_test_session", self)
		WolfTestCollision.install(wolf)
		wolf.def = wolf.def.duplicate(true)
		var moves: Array = wolf.def.get("attacks", []).duplicate(true)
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


func _darken_coat(wolf: Animal) -> void:
	for mesh: MeshInstance3D in wolf._model.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(surface) as BaseMaterial3D
			if source:
				var coat := source.duplicate() as BaseMaterial3D
				coat.albedo_color *= Color(0.49, 0.55, 0.62)
				mesh.set_surface_override_material(surface, coat)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H:
		_debug_view = not _debug_view
		get_viewport().set_input_as_handled()
	else:
		super(event)


func _process(delta: float) -> void:
	_configure_wolves()
	var arena := get_node_or_null("/root/BeastArena")
	if not arena or not arena.active:
		return
	arena._label.visible = _debug_view
	if _debug_view or _fighters.size() != 2:
		return
	var a := _fighters[0]
	var b := _fighters[1]
	if not is_instance_valid(a) or not is_instance_valid(b):
		return
	var cam := arena._cam as Camera3D
	var offset := b.global_position - a.global_position
	var target := a.global_position + offset * 0.5
	var separation := offset.length()
	# Stay on the same side of the action when the rivals cross.
	var broadside := atan2(-offset.z, offset.x)
	if cos(broadside - _angle) < 0.0:
		broadside += PI
	var desired := 0.0 if _distance == 0.0 else broadside
	_angle = rotate_toward(_angle, desired, delta * 0.85)
	if separation > 7.0 and (a.state == Animal.State.FLEE or b.state == Animal.State.FLEE):
		var winner := b if a.state == Animal.State.FLEE else a
		target = target.lerp(winner.global_position, smoothstep(7.0, 14.0, separation))
		separation = minf(separation, 7.0)
	target.y = (world as ArenaWorld).center.y + 0.56
	var radius := (separation * 0.5 + 1.22) / (tan(deg_to_rad(cam.fov * 0.5)) * cam.get_viewport().get_visible_rect().size.aspect())
	radius = maxf(radius, 2.65)
	if _distance == 0.0:
		_center = target
		_distance = radius
	_center = _center.lerp(target, 1.0 - exp(-delta * 9.0))
	_distance = lerpf(_distance, radius, 1.0 - exp(-delta * (12.0 if radius > _distance else 5.0)))
	var eye := Vector3(sin(_angle), 0.32, cos(_angle)) * _distance
	cam.global_position = _center + eye
	cam.look_at(_center)


func _physics_process(_delta: float) -> void:
	for wolf in _fighters:
		if is_instance_valid(wolf):
			WolfTestCollision.update(wolf)
			# A short move may request a closer approach than the head guards
			# permit. Let the AI choose a reachable bite instead of pushing forever.
			if wolf.state == Animal.State.CHASE and wolf.threat in _fighters:
				wolf._engage_d = maxf(wolf._engage_d, 1.38)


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
		arena._label.visible = true
		arena.matches = _previous_matches
	if _previous_strikes.is_empty():
		AnimalAnatomy.STRIKES.erase(&"wolf")
	else:
		AnimalAnatomy.STRIKES[&"wolf"] = _previous_strikes
