class_name AnimalFalls
extends RefCounted
## How one Animal goes down and gets up (Animal.falls). Thrown by horns or a trunk, borne down by a pounce or a slam:
## a jointed rig goes limp as a ragdoll (core/ragdoll.gd, Ragdoll.beast_spec) carrying the blow's momentum and spin,
## lies where it came to rest, then the body is stood where the ragdoll lies, turned along its spine, and the lying
## pose fades into the getting-up clip (PoseHold). Rigs without joints (bison, rhino) fly a short arc and roll.
## The fall state (`_tumble`, `_tumble_t`, `_air`, the ragdoll) stays on the Animal; Animal.knock_down / toss /
## stagger are the entry points other code calls.

var a: Animal
var _before: Array = []   # [position, rotation] per bone, as it stood when it went limp
var _pose_lock: SkeletonModifier3D = null   # holds bone lengths (and the jiggle bones) while a fall clip plays


func _init(owner: Animal) -> void:
	a = owner


## Goes limp, carried by `v` (m/s) and turning over at `spin` rad/s about its long axis; lies at least `down` s.
## False for a rig that cannot be made a ragdoll.
func ragdoll_fall(v: Vector3, down: float, spin: float) -> bool:
	var sk := a._skeleton()
	if sk == null or a.world == null:
		return false
	if a._rag_spec.is_empty():
		a._rag_spec = Ragdoll.beast_spec(sk, HitPhysics.species_mass(a.species), float(a.def.get("radius", 0.4)))
		if a.species == &"wolf" and not a._rag_spec.is_empty():
			# The generic leg ends at the wrist/hock. Support the paw pads
			# against terrain, including the long hind metatarsals.
			for side: String in [".L", ".R"]:
				for limb: String in ["hoof_f", "hoof_h"]:
					a._rag_spec.append([limb + side, limb + "_toe" + side, 0.043, 0.45, 42.0, 10.0])
		if a._rag_spec.is_empty():
			a._rag_spec = [null]   # remembered: this rig has no joints
	if a._rag_spec[0] == null:
		return false
	end_hold()
	if a._flinch_tw and a._flinch_tw.is_valid():
		a._flinch_tw.kill()
	if a._ragdoll == null:
		_before.clear()   # the skeleton as it stood: bones no clip moves (the root) go back to it when it is up
		for i in sk.get_bone_count():
			_before.append([sk.get_bone_pose_position(i), sk.get_bone_pose_rotation(i)])
		a._ragdoll = Ragdoll.go_limp(sk, a._rag_spec, PackedStringArray(), v, not a.is_dead(), a._anim, "death", true)
		if a._anim:
			a._anim.pause()   # the ragdoll owns the pose until it gets up: the clip under it (a run, a bite) froze too
		if a.lion and a.lion.body:
			a.lion.body.active = false   # its back, tail and shoulder layer is for a lion on its feet (it twisted the
			# limp hips and turned the rump's skin inside out)
		_spin_as_one(v, spin)
	else:
		for b in a._ragdoll.bones:
			b.linear_velocity += v
	a._tumble = Animal.Tumble.LIMP
	thud(0.35)   # (when the limp body reaches the ground)
	a._tumble_t = down
	a._stagger_t = maxf(a._stagger_t, 0.1)
	a._pinned_t = maxf(a._pinned_t, down)
	a._push_v = Vector3.ZERO
	a._speed = 0.0
	a.collision_layer = 0   # the empty body stays behind: nothing should bump into it
	if a._posture:
		a._posture.active = false
	return true


## One angular velocity for the whole body, and each bone's linear velocity to match, so the joints are not asked to
## spin every limb about its own middle (that tore a heavy hide apart and left it wobbling).
func _spin_as_one(v: Vector3, spin: float) -> void:
	var axis := a.facing_of(a) * (1.0 if a.rng.randf() < 0.5 else -1.0)
	var w := axis * spin
	var center := a._ragdoll.pelvis_position()
	for b in a._ragdoll.bones:
		b.angular_velocity = w
		b.linear_velocity = v + w.cross(b.global_position - center)


## Ends the ragdoll and moves the body to where it lies (turned along its spine), the pose kept exactly in place.
func _settle_body() -> void:
	var sk := a._skeleton()
	var pel := a._ragdoll.pelvis_position()
	var fwd := _ragdoll_forward()
	var old_xf := sk.global_transform
	a._ragdoll.freeze()   # the pose it came to rest in, kept on the skeleton
	a._ragdoll = null
	var ground := a.world.height_at(pel.x, pel.z) if a._off_heightmap else a.global_position.y
	a.global_position = Vector3(pel.x, ground, pel.z)
	a.rotation.y = atan2(-fwd.x, -fwd.z)
	if a._model:
		a._model.position = Vector3.ZERO
		a._model.basis = Basis().scaled(a._model.basis.get_scale())
	# the skeleton moved with the body: the root bones take the difference, so the lying pose stays where it lies
	var new_xf := sk.global_transform
	for i in sk.get_bone_count():
		if sk.get_bone_parent(i) == -1:
			var local := new_xf.affine_inverse() * old_xf * sk.get_bone_pose(i)
			sk.set_bone_pose_position(i, local.origin)
			sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())


## The dead body has come to rest: it stays as it lies (the clips no longer move it).
func lay_corpse() -> void:
	_settle_body()
	a.collision_layer = 4  # soft again: the settled carcass can be butchered
	a._tumble = Animal.Tumble.NONE
	if a._anim:
		a._anim.stop(true)
		a._anim.active = false
	var sk := a._skeleton()
	a._hold = PoseHold.new()
	a._hold.name = "CorpsePose"
	sk.add_child(a._hold)
	a._hold.capture(sk)


## Stands up out of the ragdoll: the body is set where the ragdoll lies, turned along its spine, and the lying pose
## is held and faded into the getting-up clip.
func get_up() -> void:
	var sk := a._skeleton()
	_settle_body()
	a._hold = PoseHold.new()
	a._hold.name = "GetUpBlend"
	sk.add_child(a._hold)
	a._hold.capture(sk)
	a._hold.influence = 1.0
	if _before.size() == sk.get_bone_count():
		# under the held lying pose, every bone goes back to how it stood before the fall: the clip takes the bones it
		# moves, and the ones it does not (the root, shifted to keep the lying body in place) come home as the hold
		# fades — left shifted, a risen bear trailed its tail and hind paws metres behind it
		for i in _before.size():
			sk.set_bone_pose_position(i, _before[i][0])
			sk.set_bone_pose_rotation(i, _before[i][1])
	var length := a._anim.get_animation("death").length if a._anim and a._anim.has_animation("death") else 1.0
	var rise := clampf(length / 1.6, 0.6, 1.4)
	a.create_tween().tween_property(a._hold, "influence", 0.0, rise * 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var own := a.lion.get_up_clip() if a.lion else ""
	if a._anim:
		a._anim.stop(true)   # paused while limp: a paused clip played again resumes where it was, not from its end
	if own != "" and a._anim.has_animation(own):
		a._anim.play(own, 0.0)   # the lion gets up from the side it lies on (its own clip)
		a._anim.speed_scale = 1.0
	elif a._anim and a._anim.has_animation("death"):
		a._anim.play("death", 0.0, -1.6, true)   # its fall, backwards: legs gathered under it, up
		a._anim.speed_scale = 1.0
	a._cur_anim = "death_up"
	a._tumble = Animal.Tumble.RISING
	a._tumble_t = rise
	a.collision_layer = Animal.LAYER_CREATURE
	a.grip.unpile()
	if a._posture:
		a._posture.active = true
	if a.lion and a.lion.body:
		a.lion.body.active = true


## Which way the lying body points (pelvis toward the chest), flat.
func _ragdoll_forward() -> Vector3:
	var pel := a._ragdoll.pelvis_position()
	var front := pel
	for b in a._ragdoll.bones:
		if b.bone_name == "head" or b.bone_name == "neck":
			front = b.global_position
			break
	var f := front - pel
	f.y = 0.0
	return f.normalized() if f.length() > 0.05 else a.facing_of(a)


func ragdoll_resting() -> bool:
	for b in a._ragdoll.bones:
		if b.linear_velocity.length_squared() > 0.5:
			return false
	return true


func end_hold() -> void:
	if a._hold and is_instance_valid(a._hold):
		a._hold.queue_free()
	a._hold = null


## Starts a clip-driven fall (rigs without joints): the clip reaches the lying pose in `drop` s, then it lies `lie` s.
func fall(drop: float, lie: float) -> void:
	if a.is_dead() or a._anim == null or not a._anim.has_animation("death"):
		a._stagger_t = maxf(a._stagger_t, drop + lie)
		a._pinned_t = maxf(a._pinned_t, drop + lie)
		return
	if a._flinch_tw and a._flinch_tw.is_valid():
		a._flinch_tw.kill()
	if a._model:
		a._model.position = Vector3.ZERO
	_lock_fall_pose()
	a._tumble = Animal.Tumble.DOWN
	thud(drop)
	a._tumble_t = drop + lie
	a._lie_for = lie
	a._stagger_t = maxf(a._stagger_t, 0.1)
	a._pinned_t = maxf(a._pinned_t, drop + lie)
	var length := a._anim.get_animation("death").length
	a._cur_anim = "death"
	a._anim.play("death", 0.08)
	a._anim.speed_scale = clampf(length / maxf(drop, 0.2), 0.6, 4.0)
	if a._posture:
		a._posture.menace = 0.0
		a._posture.snarl = 0.0
		a._posture.lift = 0.0
		a._posture.watch = Vector3.INF


## Runs the fall each frame while it is down (in place of the usual animation). False once it stands again.
func update_tumble(delta: float) -> bool:
	if a._tumble == Animal.Tumble.NONE:
		return false
	a._stagger_t = maxf(a._stagger_t, 0.05)   # no thinking, steering or striking until it is up
	match a._tumble:
		Animal.Tumble.LIMP:
			a._tumble_t -= delta
			a._pinned_t = maxf(a._pinned_t, 0.1)
			if a._ragdoll == null:
				a._tumble = Animal.Tumble.NONE
				return false
			if a._tumble_t <= -4.0 or (a._tumble_t <= 0.0 and ragdoll_resting()):
				get_up()
		Animal.Tumble.FLYING:
			a._air_time += delta
			a._tumble_t -= delta
			_roll(a._spin * a._spin_side * clampf(a._air_time / a._air_total, 0.0, 1.0))
			if a._air <= 0.0 and a._air_time > 0.05:
				_roll(0.0)
				thud(0.0)
				a._tumble = Animal.Tumble.DOWN
				a._tumble_t = 0.2 + a._lie_for   # the clip settles just after it hits the ground
				a._pinned_t = maxf(a._pinned_t, a._tumble_t)
				Gore.burst(a.world, a.global_position + Vector3.UP * 0.3, Vector3.UP, 6)   # thrown down hard
		Animal.Tumble.DOWN:
			a._tumble_t -= delta
			a._pinned_t = maxf(a._pinned_t, 0.1)
			if a._tumble_t <= 0.0:
				var length := a._anim.get_animation("death").length
				a._anim.play("death", 0.05, -1.8, true)   # the fall in reverse: it scrambles up
				a._anim.speed_scale = 1.0
				a._cur_anim = "death_up"
				a._tumble = Animal.Tumble.RISING
				a._tumble_t = length / 1.8
		Animal.Tumble.RISING:
			a._tumble_t -= delta
			if a._tumble_t <= 0.0:
				a._tumble = Animal.Tumble.NONE
				a._stagger_t = 0.0
				a._pinned_t = 0.0
				end_hold()
				_unlock_fall_pose()
				a._cur_anim = ""   # back to its own clips, blended
				return false
	return true


## Rolls the body about its long axis through its middle (not its feet), keeping the model's scale.
func _roll(angle: float) -> void:
	if a._model == null:
		return
	var s := a._model.basis.get_scale()
	var r := Basis(Vector3(0, 0, 1), angle)
	var mid := Vector3.UP * float(a.def.get("height", 1.0)) * 0.5
	a._model.basis = r.scaled(s)
	a._model.position = mid - r * mid


## The hide keeps the shape it had on its feet. A fall clip may still rotate the spine and the legs; it may not slide
## those bones apart, and the jiggle and fur bones stay where they were instead of whipping into a blob.
func _lock_fall_pose() -> void:
	var sk := a._skeleton()
	if sk == null or _pose_lock != null:
		return
	var lock := preload("res://core/ragdoll_bone_lengths.gd").new()
	lock.name = "FallPoseLock"
	for i in sk.get_bone_count():
		lock.local_positions.append(sk.get_bone_pose_position(i))
		lock.local_rotations.append(sk.get_bone_pose_rotation(i))
		var bone := sk.get_bone_name(i)
		lock.pin_rotation.append(1 if ("Jiggle" in bone or "Fur" in bone or "Vfx" in bone) else 0)
	sk.add_child(lock)
	_pose_lock = lock


var tipped := false


## The death of a rig without joints (the bison, the rhino: every bone hangs off the root, so a clip can only slide
## them apart): it stiffens as it stands and goes over on its side, all its weight at once.
func tip_over() -> void:
	tipped = true
	if a._anim:
		a._anim.pause()
	thud(0.55)
	if a._model == null:
		return
	var size := a._model.basis.get_scale()
	var side := 1.0 if a.rng.randf() < 0.5 else -1.0
	var girth := float(a.def.get("radius", 0.7)) * 0.8
	var from := a._model.position
	var n := a.world.normal_at(a.global_position.x, a.global_position.z) if a.world else Vector3.UP
	var lie := Quaternion(Vector3.UP, (a.global_basis.inverse() * n).normalized())
	var over := func(k: float) -> void:
		var roll := Quaternion(Vector3.BACK, side * k * deg_to_rad(84.0))
		a._model.basis = Basis(Quaternion.IDENTITY.slerp(lie, k) * roll).scaled(size)
		# the flank comes to the ground, and the middle of the body stays over the spot it died on
		a._model.position = from.lerp(lie * Vector3(side * girth * 1.6, girth, 0), k)
	var tw := a.create_tween()
	tw.tween_method(over, 0.0, 1.0, 0.75).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_method(over, 1.0, 0.96, 0.12)
	tw.tween_method(over, 0.96, 1.0, 0.14)


func _unlock_fall_pose() -> void:
	if _pose_lock and is_instance_valid(_pose_lock):
		_pose_lock.queue_free()
	_pose_lock = null


## The body hits the ground in `delay` s: a puff of dust (a splash in water) and the thump, both by its weight.
func thud(delay: float) -> void:
	if not a.is_inside_tree():
		return
	if delay > 0.0:
		a.get_tree().create_timer(delay).timeout.connect(func() -> void:
			if is_instance_valid(a):
				thud(0.0))
		return
	var at := a._ragdoll.pelvis_position() if a._ragdoll else a.global_position
	if a.world:
		at.y = a.world.height_at(at.x, at.z)
	DustFx.puff(a.world, at, 0.6 + HitPhysics.species_mass(a.species) / 1500.0)
	Sfx.play_animal(a.species, &"fall", at)
