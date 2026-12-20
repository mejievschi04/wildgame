extends ArenaSession
## Wolf duel. H switches between automatic framing and the arena debug camera.
const WolfTestHold := preload("res://game/wolf_test_hold.gd")
const WolfTestCollision := preload("res://game/wolf_test_collision.gd")

var _fighters: Array[Animal] = []
var _center := Vector3.ZERO
var _distance := 0.0
var _angle := 0.0
var _debug_view := false
var _exchange := 0
# Positive during the dodge, negative during recovery.
var _sidestep := 0.0
var _flanker: Animal
var _side := 1.0
var _pressing: Animal
var _pressure_time := 0.0
var _last_hold := -10.0
var _impact := 0.0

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
		preload("res://game/wolf_clearing.gd").build(world as ArenaWorld, arena._cam)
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
		_pressing = null
		_pressure_time = 0.0
		_last_hold = -10.0
		_exchange = 0
		_sidestep = 0.0
		_flanker = null
		_impact = 0.0
	for node in arena._cast:
		var wolf := node as Animal
		if wolf == null or wolf.species != &"wolf" or wolf._anim == null or wolf.has_meta("wolf_test_configured"):
			continue
		_fighters.append(wolf)
		# Different display durations keep both wolves from launching in sync.
		wolf.fight = wolf.fight.duplicate()
		wolf.fight["faceoff"] = 0.96 if _fighters.size() == 1 else 1.55
		if _fighters.size() == 2:
			wolf._engage_d = 1.65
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
		wolf.def["attack_cooldown"] = 1.24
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
				coat.albedo_color *= Color(0.60, 0.65, 0.72)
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
	# During a knockdown the character controller stays at the point of
	# impact. Track the falling body until the controller catches up.
	var first := a._ragdoll.pelvis_position() if a._ragdoll else a.global_position
	var second := b._ragdoll.pelvis_position() if b._ragdoll else b.global_position
	var offset := (second - first).slide(Vector3.UP)
	var target := first + offset * 0.5
	var separation := offset.length()
	# Stay on the same side of the action when the rivals cross.
	var broadside := atan2(-offset.z, offset.x)
	if cos(broadside - _angle) < 0.0:
		broadside += PI
	var desired := 0.0 if _distance == 0.0 else broadside
	_angle = rotate_toward(_angle, desired, delta * 0.54)
	if separation > 7.0 and (a.state == Animal.State.FLEE or b.state == Animal.State.FLEE):
		var winner := b if a.state == Animal.State.FLEE else a
		target = target.lerp(winner.global_position, smoothstep(7.0, 14.0, separation))
		separation = minf(separation, 7.0)
	target.y = (world as ArenaWorld).center.y + 0.54
	var margin := 1.72 if a._ragdoll or b._ragdoll else 1.46
	var radius := (separation * 0.5 + margin) / (tan(deg_to_rad(cam.fov * 0.5)) * cam.get_viewport().get_visible_rect().size.aspect())
	radius = maxf(radius, 2.26)
	if _distance == 0.0:
		_center = target
		_distance = radius
	_center = _center.lerp(target, 1.0 - exp(-delta * 9.0))
	_distance = lerpf(_distance, radius, 1.0 - exp(-delta * (18.0 if radius > _distance else 5.0)))
	_impact = maxf(0.0, _impact - delta)
	var rise := 0.27 + 0.09 * sin(_angle * 2.0)
	var eye := Vector3(sin(_angle), rise, cos(_angle)) * _distance
	eye.y += 0.022 * sin(_impact * 35.0) * (_impact / 0.18)
	cam.global_position = _center + eye
	cam.look_at(_center)


func _physics_process(delta: float) -> void:
	if _pressure_time >= 0.86 and _pressure_time - delta < 0.86 and is_instance_valid(_pressing) and _pressing.threat in _fighters:
		_pressing = _pressing.threat
	_pressure_time = maxf(0.0, _pressure_time - delta)
	_sidestep -= delta
	for wolf in _fighters:
		if is_instance_valid(wolf):
			WolfTestCollision.update(wolf)
			# A short move may request a closer approach than the head guards
			# permit. Let the AI choose a reachable bite instead of pushing forever.
			if wolf.state == Animal.State.CHASE and wolf.threat in _fighters:
				wolf._engage_d = maxf(wolf._engage_d, 1.45)
				var rival := wolf.threat as Animal
				# A visible windup leaves time to go around the shoulder.
				if (_sidestep < -2.45 and wolf._wolf_reaction_t <= 0.0
						and rival.state == Animal.State.ATTACK and rival._windup > 0.2
						and wolf.global_position.distance_to(rival.global_position) < 2.25):
					_flanker = wolf
					_side = -_side
					_sidestep = 0.55
					wolf._attack_cd = maxf(wolf._attack_cd, _sidestep)


## Only the wolf with the initiative closes. The opponent yields, plants,
## then tries to bite back. Both still use the normal turn and collision limits.
func pressure_step(wolf: Animal, normal: Dictionary) -> Dictionary:
	if wolf.threat in _fighters and wolf.threat.state == Animal.State.FLEE and wolf._attack_cd > 0.0:
		return {"dir": (wolf.threat.global_position - wolf.global_position).normalized(), "speed": 0.0}
	if wolf.threat not in _fighters:
		return normal
	var rival := wolf.threat as Animal
	if rival.is_dead() or rival.state == Animal.State.FLEE:
		return normal
	var offset := (rival.global_position - wolf.global_position).slide(Vector3.UP)
	var forward := offset.normalized()
	var distance := offset.length()
	if wolf == _flanker and _sidestep > 0.0:
		var arc := 1.32 * smoothstep(0.0, 0.26, _sidestep)
		return {"dir": forward.rotated(Vector3.UP, arc * _side), "speed": 2.1}
	if _pressure_time <= 0.0 or not is_instance_valid(_pressing):
		return normal
	if wolf == _pressing:
		var side := 1.0 if _exchange % 2 else -1.0
		if _pressure_time > 1.12 and _exchange % 2 == 0 and wolf._wolf_reaction_t <= 0.0:
			# Step around the shoulder after a snap instead of backing straight out.
			return {"dir": (forward.cross(Vector3.UP) * wolf._orbit + forward * 0.22).normalized(), "speed": 1.8}
		var flank := forward.cross(Vector3.UP) * side * smoothstep(1.3, 2.1, distance)
		return {"dir": (forward + flank * 0.58).normalized(), "speed": clampf((distance - 1.34) * 3.0, 0, 3.2)}
	var retreat := -1.25 if distance < 1.56 and _pressure_time > 0.55 else 0.0
	return {"dir": forward.rotated(Vector3.UP, 0.54 * _side), "speed": retreat}


func duel_contact(attacker: Animal, victim: Node3D) -> void:
	if victim not in _fighters or attacker not in _fighters:
		return
	var held := victim as Animal
	_impact = 0.18
	if held.is_dead():
		return
	_exchange += 1
	attacker._backstep_in = -1.0
	attacker._backstep_t = 0.0
	held._backstep_in = -1.0
	held._backstep_t = 0.0
	held._regroup_t = 0.0
	if held.state == Animal.State.FLEE:
		# A beaten wolf loses its footing before it can escape.
		held.knock_down(1.05, attacker)
		attacker._attack_cd = 3.5
		attacker._faceoff_t = 2.5
		_pressure_time = 0.0
		return
	# Recovery hands the initiative to the defender once its recoil ends.
	attacker._attack_cd = maxf(1.45, attacker._attack_cd)
	held._attack_cd = minf(held._attack_cd, 0.45)
	_pressing = attacker
	_pressure_time = 1.55
	var clip := String(attacker._attack.clip)
	if clip == "attack_snap" or attacker._uptime - _last_hold < 2.2:
		return
	var pair := WolfTestHold.new()
	add_child(pair)
	if pair.begin(attacker, held):
		_last_hold = attacker._uptime
		_pressure_time += pair.DURATION
	else:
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
