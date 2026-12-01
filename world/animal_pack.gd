class_name AnimalPack
extends RefCounted
## Pack coordinator: the members of a pack after the same foe each get a role and a place round it, re-planned every
## REPLAN_MS (nearest free place to each, keeping its last role if it is still close to it, so the pack does not
## reshuffle every step). Each member keeps its own AI: the role only says where it runs and whether it goes in.
##
## On running prey (a hunt): LEAD on its heels; FLANK_L / FLANK_R alongside its haunches, where the bites go in;
## CUTOFF out ahead on its line to turn it back into the others; extra members CHASE behind.
## On a beast that stands and fights: LEAD in front, holding its eye; the flanks at its sides; CHASER at its rear.
## A member spent or badly hurt is RECOVER: it hangs back out of the fight until it has its breath again.

enum Role { LEAD, FLANK_L, FLANK_R, CUTOFF, CHASER, RECOVER }
const NAMES := ["lead", "flank L", "flank R", "cut-off", "chaser", "recover"]
const REPLAN_MS := 400
const KEEP_BONUS := 2.5   # m: a member keeps its last role unless another place is this much nearer
const RUNNING := 2.5      # m/s: the foe is running (a hunt), not standing to fight

## foe instance id → {"t": msec, "roles": {member instance id: Role}}
static var _plans := {}


## The role `a` has in its pack's work on its foe (LEAD when it is alone on it).
static func role_of(a: Animal) -> int:
	var foe := a.threat
	if foe == null or not is_instance_valid(foe):
		return Role.LEAD
	var members := _members(a, foe)
	if members.size() <= 1:
		return Role.LEAD
	var key := foe.get_instance_id()
	var now := Time.get_ticks_msec()
	var plan: Dictionary = _plans.get(key, {})
	if plan.is_empty() or now - int(plan.t) > REPLAN_MS or not (plan.roles as Dictionary).has(a.get_instance_id()):
		plan = {"t": now, "roles": _plan(foe, members, plan.get("roles", {}))}
		_plans[key] = plan
		if _plans.size() > 64:   # forget foes no pack has planned round for a while
			for k in _plans.keys():
				if now - int(_plans[k].t) > 5000:
					_plans.erase(k)
	return int(plan.roles.get(a.get_instance_id(), Role.CHASER))


## Where `role` is now, round `foe` (world point on the ground).
static func place(role: int, foe: Node3D, reach: float) -> Vector3:
	var v := _velocity(foe)
	var fwd := v.normalized() if v.length() > RUNNING else Animal.facing_of(foe)
	var right := fwd.cross(Vector3.UP)
	var p := foe.global_position
	if v.length() > RUNNING:   # a hunt: places along its run
		match role:
			Role.LEAD:
				return p - fwd * (reach + 0.5)
			Role.FLANK_L:
				return p - right * 2.2 - fwd * 0.6
			Role.FLANK_R:
				return p + right * 2.2 - fwd * 0.6
			Role.CUTOFF:
				return p + fwd * 12.0 + right * 4.0 * (1.0 if int(foe.get_instance_id()) % 2 == 0 else -1.0)
			Role.RECOVER:
				return p - fwd * 12.0
			_:
				return p - fwd * (reach + 3.0)
	var ring := reach + 0.4
	match role:   # a stand-up fight: places round its body
		Role.LEAD:
			return p + fwd * ring
		Role.FLANK_L:
			return p - right * ring - fwd * 0.3
		Role.FLANK_R:
			return p + right * ring - fwd * 0.3
		Role.RECOVER:
			return p - fwd * 9.0
		_:
			return p - fwd * ring


## The prey the pack runs down together: its leader's, when the leader is on one within 40 m (a pack that splits
## over a herd catches nothing). null: no shared prey.
static func pack_prey(a: Animal) -> Animal:
	var lead := a.leader()
	if lead == null or lead == a or lead.is_dead() or lead.state not in [Animal.State.HUNT_PREY, Animal.State.ATTACK]:
		return null
	var prey := lead.threat as Animal
	if prey == null or not is_instance_valid(prey) or prey.is_dead() or not prey.is_prey():
		return null
	return prey if prey.global_position.distance_to(a.global_position) < 40.0 else null


## Where a member running to `role` heads now from `from`: its place, swung out to its own side the further back it
## still is, so the pack fans out in a V behind the runner instead of running in a bunch.
static func approach(role: int, foe: Node3D, from: Vector3, reach: float) -> Vector3:
	var goal := place(role, foe, reach)
	var side := -1.0 if role == Role.FLANK_L else (1.0 if role == Role.FLANK_R else 0.0)
	if role == Role.CUTOFF:
		side = 1.0 if int(foe.get_instance_id()) % 2 == 0 else -1.0
	if side == 0.0:
		return goal
	var v := _velocity(foe)
	var fwd := v.normalized() if v.length() > RUNNING else Animal.facing_of(foe)
	var right := fwd.cross(Vector3.UP)
	var back := maxf(-(from - foe.global_position).dot(fwd), 0.0)   # how far behind the runner it still is
	return goal + right * side * clampf(back * 0.35, 0.0, 5.0)


static func is_hunt(foe: Node3D) -> bool:
	return _velocity(foe).length() > RUNNING


static func _members(a: Animal, foe: Node3D) -> Array[Animal]:
	var out: Array[Animal] = []
	for m: Animal in a._herd_members():
		if is_instance_valid(m) and not m.is_dead() and m.threat == foe \
				and m.state in [Animal.State.CHASE, Animal.State.ATTACK, Animal.State.HUNT_PREY]:
			out.append(m)
	if not a in out:
		out.append(a)
	return out


static func _plan(foe: Node3D, members: Array[Animal], last: Dictionary) -> Dictionary:
	var roles := {}
	var free: Array[Animal] = []
	for m in members:
		if m.stamina.winded() or m.health < m.max_health * 0.35:
			roles[m.get_instance_id()] = Role.RECOVER
		else:
			free.append(m)
	var order: Array = [Role.LEAD, Role.FLANK_L, Role.FLANK_R, Role.CUTOFF] if is_hunt(foe) \
		else [Role.LEAD, Role.FLANK_L, Role.FLANK_R, Role.CHASER]
	for role: int in order:
		if free.is_empty():
			break
		var best: Animal = null
		var best_cost := INF
		for m in free:
			var cost := m.global_position.distance_to(place(role, foe, m.combat.max_reach()))
			if int(last.get(m.get_instance_id(), -1)) == role:
				cost -= KEEP_BONUS
			if role == Role.LEAD and not is_hunt(foe) and m.leader() == m:
				cost -= KEEP_BONUS   # in a stand-up fight the pack's leader holds the foe's eye
			if cost < best_cost:
				best_cost = cost
				best = m
		roles[best.get_instance_id()] = role
		free.erase(best)
	for m in free:
		roles[m.get_instance_id()] = Role.CHASER
	return roles


static func _velocity(n: Node3D) -> Vector3:
	if n is CharacterBody3D:
		var v := (n as CharacterBody3D).velocity
		return Vector3(v.x, 0.0, v.z)
	return Vector3.ZERO
