extends Node
## Short paired hold for the isolated wolf test. It never changes collision exceptions or teleports a body.

const DURATION := 0.7
const MAX_SEPARATION := 0.22
const MAX_CORRECTION := 0.12
const CORRECTION_SPEED := 0.35
const DRAG_SPEED := 0.25

var attacker: Animal
var victim: Animal
var anchor := Vector3.ZERO
var anchor_bone := -1
var turn_sign := 1.0
var contact_pose := {}
var stances := {}
var elapsed := 0.0
var correction_used := 0.0
var active := false
var attacker_was_processing := false
var victim_was_processing := false


func begin(a: Animal, v: Animal) -> bool:
	if a == v or a.has_meta("wolf_test_pair") or v.has_meta("wolf_test_pair"):
		return false
	if a.is_dead() or v.is_dead() or a._anim == null or v._anim == null:
		return false
	if not a._anim.has_animation("walk") or not v._anim.has_animation("walk"):
		return false
	var mouth := a.combat.wolf_jaw_point()
	var gap := AnimalAnatomy.contact_gap(mouth, v) if mouth != Vector3.INF else INF
	if gap > 0.04 or gap < -0.06:
		return false
	turn_sign = -1.0 if a.facing_of(a).cross(v.facing_of(v)).y < 0.0 else 1.0
	attacker = a
	victim = v
	var sk := victim._skeleton()
	if sk == null:
		return false
	anchor_bone = sk.find_bone(BodyRegions.bone_at(sk, mouth))
	if anchor_bone < 0:
		return false
	anchor = (sk.global_transform * sk.get_bone_global_pose(anchor_bone)).affine_inverse() * mouth
	attacker.set_meta("wolf_test_pair", self)
	victim.set_meta("wolf_test_pair", self)
	attacker_was_processing = attacker.is_physics_processing()
	victim_was_processing = victim.is_physics_processing()
	attacker.set_physics_process(false)
	victim.set_physics_process(false)
	attacker._live_t = 0.0
	attacker._windup = -1.0
	victim._live_t = 0.0
	victim._windup = -1.0
	# Keep the neck and torso exactly where contact happened. Blending into
	# a generic pose can pull the teeth clear in just a few frames.
	for wolf: Animal in [attacker, victim]:
		var rig := wolf._skeleton()
		var pose := {}
		for bone in ["spine", "chest", "neck", "neck2", "head", "jaw"]:
			var index := rig.find_bone(bone)
			pose[bone] = rig.get_bone_pose_rotation(index)
		contact_pose[wolf] = pose
		stances[wolf] = preload("res://game/wolf_hold_stance.gd").new(rig)
		wolf._play("walk")
		wolf._anim.speed_scale = 0.57 if wolf == attacker else -0.52
		wolf._anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	active = true
	if OS.get_environment("SHOT_TRACE") != "":
		print("WOLF HOLD start gap=", snappedf(AnimalAnatomy.contact_gap(mouth, victim), 0.001))
	return true


func _physics_process(delta: float) -> void:
	if not active:
		return
	if not is_instance_valid(attacker) or not is_instance_valid(victim) or attacker.is_dead() or victim.is_dead():
		finish()
		return
	elapsed += delta
	var brace := sin(PI * clampf(elapsed / DURATION, 0.0, 1.0))
	var pull := brace * sin(TAU * elapsed / DURATION)
	for wolf: Animal in [attacker, victim]:
		wolf._anim.advance(delta)
		var rig := wolf._skeleton()
		for bone: String in contact_pose[wolf]:
			var index := rig.find_bone(bone)
			var rotation: Quaternion = contact_pose[wolf][bone]
			if bone == "spine":
				rotation *= Quaternion(Vector3.RIGHT, -0.065 * brace)
			elif bone == "neck":
				rotation *= Quaternion(Vector3.RIGHT, 0.10 * pull)
			elif bone == "jaw" and wolf == attacker:
				rotation = rotation.slerp(rig.get_bone_rest(index).basis.get_rotation_quaternion(), smoothstep(0, 0.1, elapsed))
			rig.set_bone_pose_rotation(index, rotation)
	var mouth := attacker.combat.wolf_jaw_point()
	var sk := victim._skeleton()
	if sk == null:
		finish()
		return
	var error := (sk.global_transform * sk.get_bone_global_pose(anchor_bone)) * anchor - mouth
	if mouth == Vector3.INF or error.length() > MAX_SEPARATION or elapsed >= DURATION:
		finish()
		return
	# Both bodies move through normal collision resolution; correcting the jaws is slow and bounded.
	# Pull, brace and twist around the bite. The two velocities are tangents
	# about the same pivot so turning does not pull the teeth off the anchor.
	var phase := elapsed / DURATION
	var twist := turn_sign * 1.55 * sin(PI * phase)
	var pivot := mouth.lerp(mouth + error, 0.5)
	# The defender braces first, then follows the pull. Each tangent is
	# evaluated at the teeth, so their velocities still agree there.
	var resistance := smoothstep(0.22, 0.80, phase)
	var yield_rate := twist * lerpf(0.16, 0.70, resistance)
	var w := Vector3.UP * twist
	var drag := attacker.global_transform.basis.z.normalized() * DRAG_SPEED * (0.65 + sin(phase * TAU))
	drag.y = 0.0
	var correction := Vector3(error.x, 0.0, error.z).limit_length(CORRECTION_SPEED * delta)
	correction = correction.limit_length(maxf(MAX_CORRECTION - correction_used, 0.0))
	correction_used += correction.length()
	attacker.rotate_y(twist * delta)
	victim.rotate_y(yield_rate * delta)
	attacker.velocity = drag + w.cross(attacker.global_position - pivot) + correction / maxf(delta, 0.001)
	victim.velocity = drag + (Vector3.UP * yield_rate).cross(victim.global_position - pivot)
	attacker.move_and_slide()
	victim.move_and_slide()
	stances[attacker].step(elapsed, delta)
	stances[victim].step(elapsed, delta)


func finish() -> void:
	if not active:
		return
	if OS.get_environment("SHOT_TRACE") != "":
		print("WOLF HOLD end seconds=", snappedf(elapsed, 0.01), " correction=", snappedf(correction_used, 0.001))
	active = false
	for wolf in [attacker, victim]:
		if is_instance_valid(wolf):
			wolf.remove_meta("wolf_test_pair")
			wolf.velocity = Vector3.ZERO
			wolf._anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
			wolf._anim.speed_scale = 1.0
			wolf._cur_anim = ""
			wolf._wolf_reaction_t = 0.0
			if not wolf.is_dead() and wolf.state == Animal.State.ATTACK:
				wolf._set_state(Animal.State.CHASE)
			wolf._lunge.clear()
			wolf._speed = 0.0
			wolf._attack_cd = maxf(wolf._attack_cd, 0.7) if wolf == attacker else 0.22
			wolf.set_physics_process(attacker_was_processing if wolf == attacker else victim_was_processing)
	queue_free()


func _exit_tree() -> void:
	if active:
		finish()
