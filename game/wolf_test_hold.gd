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
	if not a._anim.has_animation("x/hold_drag") or not v._anim.has_animation("x/held_struggle"):
		return false
	var mouth := a.combat.wolf_jaw_point()
	var gap := AnimalAnatomy.contact_gap(mouth, v) if mouth != Vector3.INF else INF
	if gap > 0.04 or gap < -0.06:
		return false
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
	attacker._cur_anim = ""
	victim._cur_anim = ""
	attacker._play("x/hold_drag")
	victim._play("x/held_struggle")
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
	var drag := attacker.global_transform.basis.z.normalized() * DRAG_SPEED
	drag.y = 0.0
	var correction := Vector3(error.x, 0.0, error.z).limit_length(CORRECTION_SPEED * delta)
	correction = correction.limit_length(maxf(MAX_CORRECTION - correction_used, 0.0))
	correction_used += correction.length()
	attacker.velocity = drag + correction / maxf(delta, 0.001)
	victim.velocity = drag
	attacker.move_and_slide()
	victim.move_and_slide()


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
			wolf._cur_anim = ""
			wolf._wolf_reaction_t = 0.0
			if not wolf.is_dead() and wolf.state == Animal.State.ATTACK:
				wolf._set_state(Animal.State.CHASE)
			wolf._attack_cd = maxf(wolf._attack_cd, 0.7)
			wolf.set_physics_process(attacker_was_processing if wolf == attacker else victim_was_processing)
	queue_free()


func _exit_tree() -> void:
	if active:
		finish()
