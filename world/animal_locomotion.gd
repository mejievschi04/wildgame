class_name AnimalLocomotion
extends RefCounted
## How one Animal moves (Animal.locomotion): where it wants to go and how fast this frame (`desired`: by its state —
## grazing, fleeing, the chase, the circle round a foe, a lunge, springing back, a hold dragging it), then the move
## itself (`move`: turning at its species' rate, moving where it faces, braking for a strike, carried by a shove),
## steering round obstacles and herd mates, and keeping its feet on the ground.

var a: Animal
var _ground_n := Vector3.UP
var _ground_at := Vector2(INF, INF)
var _snap_at := Vector2(INF, INF)
var _snap_y := 0.0


func _init(owner: Animal) -> void:
	a = owner


## Keeps a little space from herd mates (running herds don't pile into one another).
func separation() -> Vector3:
	var push := Vector3.ZERO
	for o: Animal in a._herd_members():
		if o == a:
			continue
		var off := a.global_position - o.global_position
		off.y = 0.0
		var d := off.length()
		var r := float(a.def.get("radius", 0.4)) * 4.0 + 1.0
		if d > 0.01 and d < r:
			push += off / d * (1.0 - d / r)
	return push


func desired() -> Dictionary:
	var dir := Vector3.ZERO
	var speed := 0.0
	var walk := float(a.def.walk)
	var run := float(a.def.run)
	match a.state:
		Animal.State.WANDER, Animal.State.PATROL:
			dir = a._goal - a.global_position
			speed = walk
		Animal.State.FLEE:
			var from := a.threat.global_position if a.threat and is_instance_valid(a.threat) else a.last_known
			var away := a.global_position - from
			away.y = 0.0
			if a.is_prey():
				away = _away_from_hunters(a, away)   # every wolf on it counts: one out ahead turns it back
			away = away.normalized() if away.length() > 0.01 else -a.global_transform.basis.z
			dir = away if a._flee_dir == Vector3.ZERO else a._flee_dir * 0.6 + away * 0.4
			dir += separation() * 0.8
			if a.is_prey():
				var lead := a.leader()
				if lead != a:
					var back := lead.global_position - a.global_position
					back.y = 0.0
					if back.length() > 16.0:
						dir = dir.normalized() * 0.75 + back / back.length() * 0.25
			# it can't sprint for long: as its stamina runs down it slows (a deer is spent in a dozen seconds,
			# a wolf lasts twice as long; a wounded animal tires faster — AnimalStamina)
			speed = run * a.stamina.speed_factor() * a.wound_factor() * a.mind.stamina()
		Animal.State.RECOVER:
			dir = -a.global_transform.basis.z
			speed = walk * 0.8
		Animal.State.INVESTIGATE:
			dir = a.last_known - a.global_position
			speed = walk * 1.3
		Animal.State.DRINK:
			if not a._arrived(2.0):
				dir = a._goal - a.global_position
				speed = walk
		Animal.State.REST:
			var lead := a.leader()
			if lead != a and a.global_position.distance_to(lead.global_position) > Animal.HERD_RADIUS * 0.8:
				dir = lead.global_position - a.global_position
				speed = walk
		Animal.State.FEED:
			if a._carcass and is_instance_valid(a._carcass):
				dir = a._carcass.global_position - a.global_position
				var dc := dir.length()
				speed = 0.0 if dc < float(a.def.get("length", 1.2)) * 0.6 + 1.0 else (walk * 2.0 if dc > 20.0 else walk)
		Animal.State.STALK:
			if a.threat and is_instance_valid(a.threat):
				dir = _stalk_line(a.threat)
				# pack mates spread out to come at it from the sides, once their scent is not blowing onto it
				var lead := a.leader()
				if lead != a and not a.gives_scent_to(a.threat):
					dir = dir.rotated(Vector3.UP, 0.5 * a._orbit)
				speed = walk * 0.8
		Animal.State.THREAT:
			if a.threat and is_instance_valid(a.threat):
				dir = a.threat.global_position - a.global_position
				# bluff: a short step forward every second or so
				speed = walk * 0.9 if fmod(a.state_time, 1.3) < 0.35 else 0.0
		Animal.State.CHASE:
			if a.threat and is_instance_valid(a.threat):
				# at the nearest part of its body (a mammoth's flank, not through it to its centre), and how far that
				# is in move-range terms (to a man the plain distance)
				var near := a.near_spot(a.threat)
				dir = near - a.global_position
				var d := Vector2(dir.x, dir.z).length() + 0.3 - AnimalAnatomy.body_radius(a.threat)
				var strike_at := minf(a.combat.max_reach(), a._engage_d)   # (where its blows reach, as its clips have them)
				speed = run * a.mind.stamina() if d > strike_at else 0.0
				if a.circles() and d < strike_at + 3.0:
					speed *= clampf((d - strike_at) / 3.0, 0.35, 1.0)  # gathers itself for the strike, no overrun
				# between bites a wolf or a cat does not stand in reach: it circles its target just outside it (a
				# pack further out, so they do not all bite at once), and closes again when it is ready to strike
				var pack := a._herd_members().size() > 1
				var hold := a._attack_cd > 0.25 or a._waiting or a._regroup_t > 0.0
				if pack and not hold and d > strike_at + 0.8 and d < 12.0:
					# each to its place round the foe (AnimalPack): the lead in front holding its eye, the flanks
					# at its sides, the chaser at its rear
					var spot := AnimalPack.place(AnimalPack.role_of(a), a.threat, strike_at)
					var to_spot := spot - a.global_position
					to_spot.y = 0.0
					if to_spot.length() > 0.8:
						dir = to_spot
				if (pack or a.circles()) and hold and d < 9.0:
					var ring := 5.5 if pack else float(a.def.get("attack_range", 1.8)) + 1.7
					if a._regroup_t > 0.0:
						ring = 8.0   # bitten hard: falls back wide, licks its wounds, comes again
					var flat := Vector3(dir.x, 0.0, dir.z).normalized()
					dir = flat.cross(Vector3.UP) * a._orbit + flat * clampf((d - ring) * 0.6, -0.9, 0.9)
					speed = walk * (2.4 if pack else 1.5)
				elif not pack and not a.circles() and a._attack_cd > 0.35 and d < float(a.def.get("attack_range", 1.8)) + 1.5:
					# a bear or a bull does not back off between blows: it sways and paces side to side in front
					# of you, head low, and comes again
					var flat2 := Vector3(dir.x, 0.0, dir.z).normalized()
					var side := 1.0 if fmod(a.state_time + float(a.animal_id.hash() % 7), 2.6) < 1.3 else -1.0
					dir = flat2.cross(Vector3.UP) * side + flat2 * 0.15
					speed = walk * 0.55
				if a._faceoff_t > 0.0:
					# squaring up: closes to ~6 m, stops for its display, then paces across the rival's front, eyes
					# locked on it (BeastPosture), sizing it up before the rush
					var flat3 := Vector3(dir.x, 0.0, dir.z).normalized()
					var ring3 := 4.0 + float(a.def.get("length", 1.2)) + 1.0
					if d > ring3 + 3.0:
						dir = flat3
						speed = walk * 1.6
					elif a.state_time < 1.1:
						dir = flat3
						speed = 0.0
					else:
						dir = flat3.cross(Vector3.UP) * a._orbit + flat3 * clampf((d - ring3) * 0.4, -0.5, 0.5)
						speed = walk * 0.75
				if a._open_t > 0.0:
					speed = 0.0  # the lunge missed: it stays where it landed, open for one blow
		Animal.State.HUNT_PREY:
			if a.threat and is_instance_valid(a.threat):
				dir = a.threat.global_position - a.global_position
				var dp := dir.length()
				speed = run if dp > minf(a.combat.max_reach() * 0.8, a._engage_d) else walk
				if dp < 12.0 and dp > 3.0:
					speed = run * 1.1   # the final rush: a hunter closes faster than it can keep up for long
				var role := AnimalPack.role_of(a)
				if role in [AnimalPack.Role.FLANK_L, AnimalPack.Role.FLANK_R, AnimalPack.Role.CUTOFF, AnimalPack.Role.RECOVER] \
						and AnimalPack.is_hunt(a.threat):
					# its place in the pack's run: alongside a haunch, out ahead to turn it, or hanging back
					var to := AnimalPack.approach(role, a.threat, a.global_position, a.combat.max_reach()) - a.global_position
					to.y = 0.0
					if to.length() > 1.0 or role == AnimalPack.Role.RECOVER:
						dir = to
						speed = walk * 1.8 if role == AnimalPack.Role.RECOVER else run * (1.1 if to.length() > 3.0 else 1.0)
		Animal.State.ALERT, Animal.State.SUSPICIOUS, Animal.State.ATTACK:
			var look := a.last_known if a.state != Animal.State.ATTACK or a.threat == null or not is_instance_valid(a.threat) else a.near_spot(a.threat)   # (at the nearest part of it)
			if a.state == Animal.State.ATTACK and a.threat and is_instance_valid(a.threat):
				var part := AnimalAnatomy.target_point(a.threat, String(a._attack.get("target", "")))
				if part != Vector3.INF:
					look = Vector3(part.x, a.global_position.y, part.z)   # the part it goes for (the neck, a haunch)
			dir = look - a.global_position
			speed = 0.0
			if a._backstep_t > 0.0:
				speed = -float(a.def.walk) * 1.8  # backs off still facing it
			if a.state == Animal.State.ATTACK and not a._lunge.is_empty() \
					and a.state_time >= float(a._lunge.start) and a.state_time <= float(a._lunge.end):
				dir = dir.rotated(Vector3.UP, deg_to_rad(float(a._lunge.side)))
				speed = float(a._lunge.speed)   # the lunge or leap carries it in (it lands where it jumped)
				var pace := maxf(_fleeing_velocity(a.threat).dot(dir.normalized()), 0.0)   # (it keeps pace with a runner…)
				speed = minf(speed + pace, maxf(speed, run * 1.4))   # (…but no leap is faster than its body can go)
				if a.threat and is_instance_valid(a.threat) and a.contact_gap(a.combat.strike_point(), a.threat) <= a.combat.approach_gap():
					speed = 0.0   # landed on it: no further, whatever the run-in left of the planned distance
					if not a._halt and a._speed > 4.0:
						DustFx.puff(a.world, a.global_position, 0.35)   # the feet planted hard at the end of the leap
					a._halt = true
			elif a.state == Animal.State.ATTACK and a._backstep_t <= 0.0 and a.threat and is_instance_valid(a.threat) \
					and (a._windup > 0.0 or a._live_t > 0.0) and _fleeing_velocity(a.threat).length() <= 2.5:
				# winding up on a foe that shifts, and through the blow itself: it steps in so the blow lands where the
				# foe is (follow-through), not where it was
				var gap := a.contact_gap(a.combat.strike_landing(String(a._attack.get("clip", "")), a.facing_of(a), 0.0, null), a.threat) \
					if a._windup > 0.0 else a.contact_gap(a.combat.strike_point(), a.threat)
				if gap > 0.1:
					speed = clampf(gap / maxf(a._windup if a._windup > 0.0 else a._live_t, 0.12), 0.0, run * 1.1)
			elif a.state == Animal.State.ATTACK and a._backstep_t <= 0.0 and a.threat and is_instance_valid(a.threat):
				var tv := _fleeing_velocity(a.threat)
				if tv.length() > 2.5:
					# a running bite: it does not stop for the blow (the prey would be metres off by then) but runs
					# with it, aimed where the body will be when the teeth land
					var lead := maxf(a._windup, 0.0)
					var part2 := AnimalAnatomy.target_point(a.threat, String(a._attack.get("target", "")))
					dir = (part2 if part2 != Vector3.INF else a.near_spot(a.threat)) + tv * lead - a.global_position
					speed = clampf(tv.length() + a.nose_gap(a.threat) * 3.0, 0.0, run * 1.2)
	if a._open_t > 0.0 and a.state in [Animal.State.CHASE, Animal.State.ATTACK]:
		speed = 0.0  # the lunge missed: it stays where it landed, open for one blow
	elif a._backstep_t > 0.0 and a.state in [Animal.State.CHASE, Animal.State.ATTACK] and a.threat and is_instance_valid(a.threat):
		dir = a.threat.global_position - a.global_position
		speed = -float(a.def.walk) * 1.8
	if a._limp_t > 0.0 and speed > 0.0:
		speed *= 0.6   # bitten in the legs
	if speed > walk * 1.6 and a.state not in [Animal.State.FLEE, Animal.State.ATTACK]:
		speed *= a.stamina.speed_factor() * a.wound_factor()   # winded or hurt, it cannot keep up the pace
	if not a.grip.held_by.is_empty():
		speed *= a.grip.drag()   # dragging the ones hanging on it (pulling back against a hold, too)
	dir.y = 0.0
	return a.behavior.desired(a, {"dir": dir.normalized() if dir.length() > 0.01 else Vector3.ZERO, "speed": speed})


func move(delta: float) -> void:
	if a.lion and a.lion.move(delta):
		return   # the lion's fighting movement (LionFighter): leap, circling, dodges, warp
	var want := desired()
	if a.state == Animal.State.CHASE and a.has_meta("wolf_test_session"):
		var duel := a.get_meta("wolf_test_session") as Node
		if is_instance_valid(duel) and duel.has_method("pressure_step"):
			want = duel.call("pressure_step", a, want)
	var dir: Vector3 = want.dir
	var speed: float = want.speed
	if dir != Vector3.ZERO and speed > 0.0:
		a._avoid_t -= delta
		if a._avoid_t <= 0.0:
			a._avoid_dir = _avoid(dir)
			a._avoid_t = 0.12
		dir = a._avoid_dir if a._avoid_dir != Vector3.ZERO else dir
	else:
		a._avoid_t = 0.0
	if dir != Vector3.ZERO:
		var target_yaw := atan2(-dir.x, -dir.z)
		# winding up a blow it keeps its body on the target (motion warping): a foe that steps aside is followed
		var turn := float(a.def.turn) * (3.0 if a.state == Animal.State.ATTACK and a._windup > 0.0 else 1.0)
		a.rotation.y = rotate_toward(a.rotation.y, target_yaw, turn * delta)
	if absf(a._recoil_v) > 0.01:
		a.rotation.y += a._recoil_v * delta   # twisted away from a blow
		a._recoil_v *= exp(-10.0 * delta)
	var facing := -a.global_transform.basis.z
	# Animals move where they face (no sliding sideways); slow down while turning hard.
	var align := clampf(facing.dot(dir), 0.2, 1.0) if dir != Vector3.ZERO else 1.0
	var wolf_limit := INF
	if a.species == &"wolf" and a.has_meta("wolf_test_configured") and a.threat is Animal and is_instance_valid(a.threat):
		var rival := a.threat as Animal
		if rival.species == &"wolf" and rival.has_meta("wolf_test_configured") and (speed > 0.0 or a._speed > 0.0):
			var toward := rival.global_position - a.global_position
			toward.y = 0.0
			var distance := toward.length()
			if distance > 0.01:
				toward /= distance
				var closing := facing.dot(toward)
				if closing > 0.1:
					# Both wolves may approach in this tick. Leave room for their heads, not only their trunk capsules.
					wolf_limit = maxf(distance - 1.1, 0.0) * 0.5 / maxf(delta * closing, 0.001)
					speed = minf(speed, wolf_limit)
	if a._halt:
		a._halt = false
		a._speed = 0.0
	elif speed < 0.0:
		a._speed = speed   # springing back, facing the target
	elif a.state == Animal.State.ATTACK and speed > 0.0:
		a._speed = speed * align   # a lunge starts at full speed
	else:
		# braking for a strike it plants its feet (a run carried into the bite slid it into its target)
		var brake := 24.0 if a.state == Animal.State.ATTACK else 10.0
		var heft := inertia(a.species)
		a._speed = move_toward(a._speed, speed * align, (8.0 * heft if speed > a._speed else brake * heft) * delta)
	if wolf_limit < INF and a._speed > 0.0:
		a._speed = minf(a._speed, wolf_limit)
	a._push_v = HitPhysics.brake(a._push_v, HitPhysics.FEET_BRAKE, delta)
	a.velocity.x = facing.x * a._speed + a._push_v.x
	a.velocity.z = facing.z * a._speed + a._push_v.z
	var t_slide := Time.get_ticks_usec()
	a.move_and_slide()
	PerfMonitor.add_usec(&"a_slide", int(Time.get_ticks_usec() - t_slide))
	if a.world and a._model:
		HitPhysics.align_to_ground(a._model, a, sampled_normal(), 0.45, delta)
	if a._speed > 0.5:
		if a.global_position.distance_to(a._last_pos) < a._speed * delta * 0.2:
			a._stuck_t += delta
			if a._stuck_t > 1.2:
				a.rotation.y += PI * 0.5 * (1.0 if a.rng.randf() < 0.5 else -1.0)
				a._stuck_t = 0.0
				if a.state in [Animal.State.WANDER, Animal.State.PATROL]:
					a._set_state(a.state)
		else:
			a._stuck_t = 0.0
	a._last_pos = a.global_position


## While its scent still blows onto the prey, it crabs across the wind instead of walking straight up it.
## Straight on, the prey smells it coming. From the side, the wind takes the scent away and then it closes.
func _stalk_line(prey: Node3D) -> Vector3:
	var to := prey.global_position - a.global_position
	to.y = 0.0
	if not a.gives_scent_to(prey) or a.world == null or a.world.weather == null:
		return to
	var wind := a.world.weather.wind_dir
	if wind.length() < 0.01:
		return to
	var side := Vector3(-wind.y, 0.0, wind.x).normalized()
	if to.dot(side) < 0.0:
		side = -side
	return side * 10.0 + to * 0.08


## Steers around obstacles, water and the map edge using a few probes.
func _avoid(dir: Vector3) -> Vector3:
	var options := [0.0, 0.6, -0.6, 1.2, -1.2, 2.0, -2.0]
	for ang: float in options:
		var cand := dir.rotated(Vector3.UP, ang)
		if _clear(cand):
			return cand
	return dir.rotated(Vector3.UP, PI)


func _clear(dir: Vector3) -> bool:
	var ahead := a.global_position + dir * 3.0
	if a.world == null:
		return true
	if not ForestWorld.in_playable(ahead.x, ahead.z, 2.0):
		return false
	var cs := a.world.cave_system
	if cs and cs.cave_at(a.global_position + Vector3.UP * 0.5):
		# under the hill: a floor ahead, not far above or below, and room for the body to pass
		var probe := Vector3(ahead.x, a.global_position.y + 0.5, ahead.z)
		var cave := cs.cave_at(probe)
		if cave == null:
			return false
		var f := cave.floor_at(probe)
		if is_nan(f) or absf(f - a.global_position.y) > 1.2:
			return false
		var room := cave.clearance_at(probe)
		return is_nan(room) or room > float(a.def.get("height", 1.0)) * 0.9
	var h := a.world.height_at(ahead.x, ahead.z)
	if h < ForestWorld.WATER_LEVEL + 0.25:
		return false
	return h <= a.world.height_at(a.global_position.x, a.global_position.z) + 1.4


## The terrain is one heightmap over the whole bake. Walking on it from physics is what drops the
## frame to a handful of FPS once the herd moves, so animals stand on height_at instead.
func leave_heightmap() -> void:
	if a._off_heightmap or a.world == null:
		return
	var body := a.world.get_node_or_null("TerrainBody") as CollisionObject3D
	if body == null:
		return
	a.add_collision_exception_with(body)
	a._off_heightmap = true


## Slope under the feet. Resampled only after the body has moved, so a herd at rest does not re-read the bake.
func sampled_normal() -> Vector3:
	if a.world == null:
		return _ground_n
	var feet := Vector2(a.global_position.x, a.global_position.z)
	if feet.distance_squared_to(_ground_at) > 0.16:
		var in_cave := a.world.cave_system != null and a.world.cave_system.cave_at(a.global_position + Vector3.UP * 0.5) != null
		_ground_n = Vector3.UP if in_cave else HitPhysics.ground_normal(a.world, feet.x, feet.y)
		_ground_at = feet
	return _ground_n


func snap_ground() -> void:
	if not a._off_heightmap or a.world == null:
		return
	var feet := Vector2(a.global_position.x, a.global_position.z)
	if feet.distance_squared_to(_snap_at) > 0.0004:  # still feet stay on the height they already have
		_snap_y = a.world.ground_y(Vector3(feet.x, a.global_position.y + 0.6 - a._air, feet.y))
		_snap_at = feet
	a.global_position.y = _snap_y + a._air + (a.lion.height if a.lion else 0.0)
	a.velocity.y = 0.0


## How fast `n` is running (flat), zero for anything without a body speed.
static func _fleeing_velocity(n: Node3D) -> Vector3:
	if n is CharacterBody3D and is_instance_valid(n):
		var v := (n as CharacterBody3D).velocity
		return Vector3(v.x, 0.0, v.z)
	return Vector3.ZERO


## How quickly a body gets up to speed and stops, 0.45..1 of a light animal's (a deer, a wolf: 8 m/s² up, 10 down).
## By mass: a mammoth (6 t) takes about two seconds to reach a run and leans into its stop; a bison or a bear
## gathers itself; the cats are burst hunters and start like the light ones. (Turning is the species' own "turn".)
static func inertia(species: StringName) -> float:
	var f := pow(90.0 / maxf(HitPhysics.species_mass(species), 1.0), 0.2)
	if species in [&"lion", &"smilodon"]:
		f *= 1.3
	return clampf(f, 0.45, 1.0)


## Prey runs from all the hunters on it, the nearest most (a wolf cutting it off ahead turns it back into the others).
static func _away_from_hunters(a: Animal, fallback: Vector3) -> Vector3:
	var push := Vector3.ZERO
	for n: Node in a.get_tree().get_nodes_in_group("animal"):
		var h := n as Animal
		if h == null or h == a or h.is_dead() or h.threat != a:
			continue
		var off := a.global_position - h.global_position
		off.y = 0.0
		var d := off.length()
		if d > 0.1 and d < 25.0:
			push += off / d * (1.0 / maxf(d, 2.0))
	return push if push.length() > 0.001 else fallback
