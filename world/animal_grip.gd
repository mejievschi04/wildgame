class_name AnimalGrip
extends RefCounted
## The grip, one per Animal (Animal.grip). A bite that takes hold (moves with "grip": [min s, max s]): the jaws stay
## locked on the spot they took, and the biter hangs on — dragged and swung round with the body under it, worrying it
## (the clip held at the bite, the head shaking) and tearing a little every half second. The two bodies stop shoving
## each other apart while it holds. It lets go when its time is up, when it is struck hard, thrown or knocked off its
## feet, or the body under it falls, dies or wheels harder than it can hang on. A held beast is slowed by the weight
## on it (a wolf on a bear's flank, a cat on a bison's neck), does not spring away, and turns on whoever holds it.
##
## Also keeps bodies that ended up inside each other (letting go of a hold, getting up where a ragdoll lay) passing
## through each other until they are clear, instead of the physics prising them apart in one frame.

const TICK := 0.5    # s between tears
const TEAR := 0.22   # each tear: this × the bite's damage
const SHAKE := 0.05  # s either side of the bite the held clip swings through (worrying the hold)

var a: Animal
## The body its jaws are locked on (null: not holding).
var on: Node3D = null
var time_left := 0.0
var age := 0.0
var _spot := Vector3.ZERO  # the bite, in the frame of the body it holds
var _at := Vector3.ZERO    # where it stands, in that frame
var _yaw := 0.0            # which way it faces, against that body
var _tick := 0.0
## Beasts hanging on it now.
var held_by: Array[Animal] = []
## Bodies kept passing through it until clear: other → seconds.
var apart: Dictionary = {}


func _init(owner: Animal) -> void:
	a = owner


## Takes hold of `victim` with the blow that just landed, if the move grips. false: no hold.
func take(victim: Node3D) -> bool:
	var g: Array = a._attack.get("grip", [])
	if g.size() < 2 or on != null or not is_instance_valid(victim) or victim.call("is_dead"):
		return false
	if victim is Animal:
		var va := victim as Animal
		if va.grip.on == a or va._tumble != Animal.Tumble.NONE or va._ragdoll != null or va._air > 0.05:
			return false   # (jaws locked on each other: one holds, not both; a body in the air or down is mauled)
	elif not (victim is HumanNPC):
		return false
	on = victim
	time_left = a.rng.randf_range(float(g[0]), float(g[1]))
	var inv := victim.global_transform.affine_inverse()
	var jaws := a.combat.strike_point()
	var f := Animal.facing_of(a)
	var sunk := clampf(-Animal.contact_gap(jaws, victim), 0.0, 0.8)   # the run-in may have sunk the jaws: back to the skin
	_spot = inv * (jaws - f * sunk)
	_at = inv * (a.global_position - f * sunk)
	_yaw = wrapf(a.rotation.y - victim.rotation.y, -PI, PI)
	_tick = TICK * 0.6
	age = 0.0
	a.add_collision_exception_with(victim)
	(victim as CollisionObject3D).add_collision_exception_with(a)
	if victim is Animal:
		var held := victim as Animal
		held.grip.held_by.append(a)
		held._backstep_t = 0.0   # held: it cannot spring away
		held._backstep_in = -1.0
	a._backstep_in = -1.0
	a._backstep_t = 0.0
	a._combo_left = 0
	a._lunge = {}
	a._speed = 0.0
	a._push_v = Vector3.ZERO
	a.tally.grips += 1
	a.voice(&"growl", 1.0)
	return true


## Lets go (`spring`: a wolf or a cat springs back out of reach as it does).
func release(spring := true) -> void:
	var v := on
	on = null
	time_left = 0.0
	if is_instance_valid(v):
		apart[v] = 0.0   # the bodies part when they are clear (update_apart), not with a jolt now
		if v is Animal:
			(v as Animal).grip.held_by.erase(a)
	if a._anim:
		a._anim.speed_scale = 1.0
	a._cur_anim = ""
	if spring and not a.is_dead() and a.circles() and a._stagger_t <= 0.0:
		a._backstep_t = 0.35
		a._engage_d = a.combat.pick_engage()


## Hanging on: kept on the bite as the body under it moves and turns, worrying it and tearing. false: not holding
## (the animal moves on its own this frame).
func hold(delta: float) -> bool:
	var v := on
	if v == null:
		return false
	var lost: bool = not is_instance_valid(v) or v.call("is_dead") or a.is_dead() or a.state != Animal.State.ATTACK \
		or a._stagger_t > 0.0 or a._tumble != Animal.Tumble.NONE
	if not lost and v is Animal:
		var va := v as Animal
		lost = va._tumble != Animal.Tumble.NONE or va._ragdoll != null or va._air > 0.05
	time_left -= delta
	if lost or time_left <= 0.0:
		release()
		return false
	var to := v.global_transform * _at - a.global_position
	to.y = 0.0
	if to.length() > 2.5:   # torn loose
		release()
		return false
	a.rotation.y = lerp_angle(a.rotation.y, v.rotation.y + _yaw, 1.0 - exp(-14.0 * delta))
	var vel := to / maxf(delta, 0.001)
	if age > 0.2 and vel.length() > 10.0:
		# the body under it wheeled or lunged harder than it can hang on: shaken off, carried on a little
		release()
		a._push_v = vel.limit_length(4.0)
		return false
	vel = vel.limit_length(10.0)
	a.velocity.x = vel.x
	a.velocity.z = vel.z
	a._speed = 0.0
	a._push_v = Vector3.ZERO
	a.move_and_slide()
	age += delta
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK * a.rng.randf_range(0.8, 1.25)
		_tear(v)
	return true


func _tear(v: Node3D) -> void:
	var spot := v.global_transform * _spot
	Sfx.play_animal(a.species, &"bite", spot, -4.0)
	var dmg := float(a.def.get("damage", 10.0)) * float(a._attack.get("damage", 1.0)) * TEAR
	if a._posture:
		a._posture.hit(Vector3(a.rng.randf_range(-1.0, 1.0), 0.0, a.rng.randf_range(-0.3, 0.3)), 0.45)   # a wrench of the head
	if v is Animal:
		var va := v as Animal
		if not va.is_prey():
			dmg = minf(dmg * Animal.BEAST_DAMAGE, va.max_health * Animal.BEAST_HIT_CAP * 0.5)
		va.take_damage(dmg, a, spot)
		if va.is_prey() and not va.is_dead() and age > 0.6 and _pulls_down(va):
			va.knock_down(1.6, a)   # dragged off its feet: the pack is on it
	elif v is HumanNPC:
		(v as HumanNPC).take_damage(dmg, a, spot)


## Prey held long enough goes down: enough weight hanging on it (two wolves on a deer), or too hurt to keep its feet.
func _pulls_down(prey: Animal) -> bool:
	var weight_on := 0.0
	for g in prey.grip.held_by:
		if is_instance_valid(g):
			weight_on += HitPhysics.species_mass(g.species)
	return weight_on >= HitPhysics.species_mass(prey.species) * 0.7 or prey.health < prey.max_health * 0.4


## Held in the bite: the clip stays on the instant its jaws met the body, swinging a little either side.
func animate() -> void:
	var clip := String(a._attack.get("clip", "attack"))
	var anim := a._anim
	if not anim.has_animation(clip):
		return
	if a._cur_anim != clip:
		a._play(clip, false)
	var t := float(a._attack.get("windup", 0.4)) + SHAKE * sin(age * 17.0) * minf(age * 4.0, 1.0)
	anim.speed_scale = 0.0
	anim.seek(clampf(t, 0.0, anim.get_animation(clip).length), true)


## Held in a bite: after a moment it wheels on the one holding it — a swat, a bite back, a hook of the horns. A blow
## from it that lands breaks the hold (Animal.take_damage).
func answer() -> void:
	if held_by.is_empty() or a.is_prey() or a.is_dead() or a.state == Animal.State.ATTACK or on != null \
			or a._stagger_t > 0.0 or a._tumble != Animal.Tumble.NONE:
		return
	var g: Animal = held_by[0]
	if not is_instance_valid(g) or g.grip.on != a or g.grip.age < 0.35 or a._attack_cd > 0.3:
		return
	a.threat = g
	a.last_known = g.global_position
	a._faceoff_t = 0.0
	a._regroup_t = 0.0
	a._backstep_t = 0.0
	a._waiting = false
	a._set_state(Animal.State.ATTACK)


## How much the beasts hanging on it hold it back (1: free).
func drag() -> float:
	if held_by.is_empty():
		return 1.0
	var weight_on := 0.0
	for g in held_by.duplicate():
		if not is_instance_valid(g) or g.grip.on != a:
			held_by.erase(g)
			continue
		weight_on += HitPhysics.species_mass(g.species)
	return clampf(1.0 - 1.5 * weight_on / HitPhysics.species_mass(a.species), 0.25, 1.0)


# ---------------------------------------------------------------- bodies inside each other

func keep_apart(other: Node3D) -> void:
	if other == a or not is_instance_valid(other) or not other is CollisionObject3D:
		return
	a.add_collision_exception_with(other)
	(other as CollisionObject3D).add_collision_exception_with(a)
	apart[other] = 0.0


## Starts keeping apart from every body it overlaps (on getting up).
func unpile() -> void:
	for group: StringName in [&"animal", &"npc"]:
		for n: Node in a.get_tree().get_nodes_in_group(group):
			if n != a and n is Node3D and not n.call("is_dead") and not clear_of(n as Node3D):
				keep_apart(n as Node3D)


func clear_of(n: Node3D) -> bool:
	var other_len := float((n as Animal).def.get("length", 1.2)) if n is Animal else 0.5
	var to := n.global_position - a.global_position
	# (the capsules sit off the body's origin: half lengths and both radii is clear whichever way they lie)
	return Vector2(to.x, to.z).length() > (float(a.def.get("length", 1.2)) + other_len) * 0.5 \
		+ float(a.def.get("radius", 0.4)) + AnimalAnatomy.body_radius(n) + 0.1


func update_apart(delta: float) -> void:
	for n: Node3D in apart.keys():
		apart[n] = float(apart[n]) + delta
		if not is_instance_valid(n):
			apart.erase(n)
		elif n == on:
			continue
		elif clear_of(n):
			a.remove_collision_exception_with(n)
			(n as CollisionObject3D).remove_collision_exception_with(a)
			apart.erase(n)
