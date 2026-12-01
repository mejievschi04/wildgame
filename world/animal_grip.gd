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
## On its back (a cat's leap): riding at this height above the ground, jaws in the nape. 0: not mounted.
var mount_h := 0.0
## Holding the throat of an animal it bore to the ground (it lies under it and does not get up while held).
var ground := false
const NECK_TEAR := 1.4     # a bite in the neck tears harder
const BUCK := 0.22         # each tear, the chance a beast over twice its weight throws it off its back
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
	ground = false
	if victim is Animal:
		var va := victim as Animal
		var down := va._tumble != Animal.Tumble.NONE or va._ragdoll != null
		if va.grip.on == a or va._air > 0.05 or (down and String(a._attack.get("target", "")) != "neck"):
			return false   # (jaws locked on each other: one holds, not both; a body in the air is mauled)
		ground = down   # borne down by the leap: it holds the throat on the ground until the animal is still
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
	mount_h = 0.0
	if _can_mount(victim):
		# up on its back: along its spine behind the shoulders, facing the way it faces, jaws in the nape
		var va2 := victim as Animal
		var nape := AnimalAnatomy.target_point(va2, "neck")
		var vf := Animal.facing_of(va2)
		var seat := nape - vf * float(a.def.get("length", 1.2)) * 0.55
		_spot = inv * nape
		_at = inv * Vector3(seat.x, va2.global_position.y, seat.z)
		_yaw = 0.0
		mount_h = AnimalAnatomy.back_height(va2) * 0.92
		time_left *= 2.0   # a cat on a back rides it until it goes down or throws it off
		if OS.get_environment("SHOT_" + "TRACE") != "":
			print("MOUNT ", a.species, " on ", va2.species, " at ", snappedf(mount_h, 0.01), " m, frame ", Engine.get_process_frames())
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
	if OS.get_environment("SHOT_" + "TRACE") != "" and mount_h > 0.0:
		print("DISMOUNT ", a.species, " age=", snappedf(age, 0.01), " left=", snappedf(time_left, 0.01), " stag=",
			snappedf(a._stagger_t, 0.01), " st=", Animal.State.keys()[a.state], " victim_dead=",
			not is_instance_valid(v) or v.call("is_dead"))
	on = null
	time_left = 0.0
	ground = false
	if mount_h > 0.0:
		# off its back: it drops (or is thrown) to the ground and lands on its feet
		a._air = maxf(mount_h, 0.05)
		a._air_v = 1.2
		mount_h = 0.0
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
		var down := va._tumble != Animal.Tumble.NONE or va._ragdoll != null
		lost = va._air > 0.05 or (down != ground)   # (it got up from under it / it was thrown)
	if not lost and ground:
		time_left -= delta
		if time_left <= 0.0:
			release(false)
			return false
		return _hold_down(v as Animal, delta)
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
	var settle := 0.5 if mount_h > 0.0 else 0.2   # (a cat climbing onto a back needs a moment to get its seat)
	if age > settle and vel.length() > (16.0 if mount_h > 0.0 else 10.0):   # (on a back it rides the bucking)
		# the body under it wheeled or lunged harder than it can hang on: shaken off, carried on a little
		release()
		a._push_v = vel.limit_length(4.0)
		return false
	vel = vel.limit_length(12.0 if mount_h > 0.0 and age < settle else 10.0)
	a.velocity.x = vel.x
	a.velocity.z = vel.z
	a._speed = 0.0
	a._push_v = Vector3.ZERO
	a.move_and_slide()
	if mount_h > 0.0:
		a._air = mount_h   # riding its back (the ballistic drop takes over when it lets go)
		a._air_v = 0.0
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
	if String(a._attack.get("target", "")) == "neck" or mount_h > 0.0:
		dmg *= NECK_TEAR
	if a._posture:
		a._posture.hit(Vector3(a.rng.randf_range(-1.0, 1.0), 0.0, a.rng.randf_range(-0.3, 0.3)), 0.45)   # a wrench of the head
	if v is Animal:
		var va := v as Animal
		if not va.is_prey():
			dmg = minf(dmg * Animal.BEAST_DAMAGE, va.max_health * Animal.BEAST_HIT_CAP * 0.5)
		va.take_damage(dmg, a, spot)
		if va.is_prey() and not va.is_dead() and age > 0.6 and _pulls_down(va):
			va.knock_down(1.6, a)   # dragged off its feet: the pack is on it
		elif mount_h > 0.0 and is_instance_valid(va) and not va.is_dead() and on == va:
			_buck(va)
	elif v is HumanNPC:
		(v as HumanNPC).take_damage(dmg, a, spot)


## A big beast with a cat on its back fights to throw it: it twists and heaves under it (a jerk of its whole body each
## time it is torn), and the heavier it is against the cat the sooner the cat goes flying — a mammoth throws a
## smilodon within a second or two, a bison may carry a lion a few seconds.
func _buck(va: Animal) -> void:
	var ratio := HitPhysics.species_mass(va.species) / HitPhysics.species_mass(a.species)
	var side := 1.0 if a.rng.randf() < 0.5 else -1.0
	va._recoil_v += side * deg_to_rad(170.0)   # a heave of the whole body
	if va._posture:
		va._posture.hit(Vector3(side, 0.6, 0.0), 1.0)
	va.voice(&"roar" if va.species == &"mammoth" else &"stamp", 1.0)
	if a.rng.randf() >= clampf(0.05 * ratio, BUCK, 0.6):
		return
	if OS.get_environment("SHOT_" + "TRACE") != "":
		print("BUCKED ", a.species, " off ", va.species)
	var h := mount_h
	release(false)
	# thrown: off the back sideways and up, limp in the air, landing however it lands
	var throw := Animal.facing_of(va).cross(Vector3.UP) * side * clampf(2.0 + ratio * 0.15, 3.0, 6.0) + Vector3.UP * 3.0
	if a.falls.ragdoll_fall(throw, 1.0, 3.0):
		a._air = 0.0
		a._air_v = 0.0
	else:
		a._air = h
		a._air_v = 3.0
		a._push_v = Vector3(throw.x, 0.0, throw.z)


## A cat's leap that lands on `victim`'s back: a move that mounts, on an animal big enough to ride (≥ 45 % of its
## weight) but not too tall to reach (≤ 2.2× its height: not a mammoth), reached from its side or rear.
func _can_mount(victim: Node3D) -> bool:
	if not a._attack.get("mount", false) or not victim is Animal:
		return false
	var va := victim as Animal
	if a.lion:
		if not a.lion.can_mount(va):
			return false   # the lion: a bison or a giant deer, never a mammoth or a rhino
	elif va.is_predator() or HitPhysics.species_mass(va.species) < HitPhysics.species_mass(a.species) * 2.0:
		return false   # (a deer is not ridden: the leap bears it to the ground; no cat rides another predator)
	var from := a.global_position - va.global_position
	from.y = 0.0
	return from.length() < 0.01 or Animal.facing_of(va).dot(from.normalized()) < 0.35


## Prey held long enough goes down: enough weight hanging on it (two wolves on a deer), or too hurt to keep its feet.
func _pulls_down(prey: Animal) -> bool:
	var weight_on := 0.0
	for g in prey.grip.held_by:
		if is_instance_valid(g):
			weight_on += HitPhysics.species_mass(g.species)
	return weight_on >= HitPhysics.species_mass(prey.species) * 0.7 or prey.health < prey.max_health * 0.4


## The animal it bore down lies under it: it stands over it with its jaws on the throat, keeps it down, and tears
## until it is still.
func _hold_down(va: Animal, delta: float) -> bool:
	var throat := AnimalAnatomy.target_point(va, "neck")
	var to_throat := throat - a.global_position
	to_throat.y = 0.0
	if to_throat.length() > 3.5:
		release(false)
		return false
	var dir := to_throat.normalized() if to_throat.length() > 0.05 else Animal.facing_of(a)
	var stand := throat - dir * maxf(float(a.def.get("length", 1.2)) * 0.45, 0.4)
	var vel := Vector3(stand.x - a.global_position.x, 0.0, stand.z - a.global_position.z) / maxf(delta, 0.001)
	a.velocity.x = vel.limit_length(6.0).x
	a.velocity.z = vel.limit_length(6.0).z
	a.rotation.y = lerp_angle(a.rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-10.0 * delta))
	a._speed = 0.0
	a._push_v = Vector3.ZERO
	a.move_and_slide()
	va._tumble_t = maxf(va._tumble_t, 0.6)   # pinned under it: it does not get up while held
	va._pinned_t = maxf(va._pinned_t, 0.6)
	_spot = va.global_transform.affine_inverse() * throat
	age += delta
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK * a.rng.randf_range(0.8, 1.25)
		_tear(va)
	return true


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
			or a._stagger_t > 0.0 or a._tumble != Animal.Tumble.NONE or ridden():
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


## A cat is on its back: it cannot reach it with teeth, horns or antlers — it can only run and buck.
func ridden() -> bool:
	for g in held_by:
		if is_instance_valid(g) and g.grip.on == a and g.grip.mount_h > 0.0:
			return true
	return false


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
