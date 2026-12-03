extends TestCase


class TestVictim extends Animal:
	var received_hits := 0

	func take_damage(_amount: float, _source: Node3D = null, _hit_pos: Vector3 = Vector3.INF,
			_weapon: ItemData = null, _heavy: bool = false) -> void:
		received_hits += 1

	func hit_impulse(_j: float, _dir: Vector3) -> void:
		pass


class BoneLengthMonitor extends SkeletonModifier3D:
	var expected: Array[Vector3] = []
	var max_error := 0.0
	var samples := 0

	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk == null or sk.get_bone_count() != expected.size():
			return
		for i in sk.get_bone_count():
			if sk.get_bone_parent(i) >= 0:
				max_error = maxf(max_error, sk.get_bone_pose_position(i).distance_to(expected[i]))
		samples += 1


class FlatTestWorld extends ForestWorld:
	func height_at(_x: float, _z: float) -> float:
		return 0.0

	func submersion_depth(_p: Vector3) -> float:
		return 0.0


func test_animated_jaw_contact_and_miss() -> void:
	var attacker := Animal.new()
	attacker.setup(&"wolf", null, Vector3.ZERO, 11)
	tree.root.add_child(attacker)
	attacker.set_physics_process(false)
	var victim := Animal.new()
	victim.setup(&"wolf", null, Vector3(0, 0, -10), 12)
	tree.root.add_child(victim)
	victim.set_physics_process(false)
	await tree.process_frame
	var jaw := attacker.combat.wolf_jaw_point()
	check(jaw != Vector3.INF, "wolf has an animated lower-jaw contact point")
	check(attacker.combat.touching(victim) == Vector3.INF, "distant opponent cannot be bitten")
	# Put the victim's torso capsule around the current jaw point, without moving the attacker.
	var body := AnimalAnatomy.body_of(victim)
	var center: Vector3 = ((body[0] as Vector3) + (body[1] as Vector3)) * 0.5
	victim.global_position += jaw - center
	check(attacker.combat.touching(victim) == Vector3.INF, "jaw deep inside the target is not accepted as surface contact")
	victim.global_position = Vector3(0, 0, -1.5)
	victim.rotation.y = PI
	victim.global_position.z += AnimalAnatomy.contact_gap(jaw, victim)
	check(attacker.combat.touching(victim) != Vector3.INF, "jaw at the target surface registers contact")
	victim.global_position.z += 0.14
	attacker.state = Animal.State.ATTACK
	attacker.combat._wolf_jaw_previous = jaw + Vector3(0, 0, 0.25)
	check(attacker.combat.touching(victim) != Vector3.INF, "swept jaw catches a surface crossed between ticks")
	attacker.state = Animal.State.CHASE
	victim.global_position += Vector3(4, 0, 0)
	check(attacker.combat.touching(victim) == Vector3.INF, "moving the target away removes contact")
	attacker.queue_free()
	victim.queue_free()
	await tree.process_frame


func test_experimental_clips_and_attack_gating() -> void:
	var wolf := Animal.new()
	wolf.setup(&"wolf", null, Vector3.ZERO, 13)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	await tree.process_frame
	for clip in ["x/bite_left", "x/bite_right", "x/running_bite", "x/leap_bite", "x/react_front", "x/react_left", "x/react_right", "x/react_stumble"]:
		check(wolf._anim.has_animation(clip), "experimental clip exists: " + clip)
	var running := {"clip": "x/running_bite", "weight": 1.0, "windup": 0.34}
	wolf._speed = 0.0
	near(wolf.combat._situation(running), 0.0, 0.001, "running bite is excluded from a standstill")
	wolf._wolf_reaction_t = 0.3
	check(not wolf.combat.ready_to_strike(), "a reaction cannot start a new strike")
	wolf.queue_free()
	await tree.process_frame


func test_live_bite_misses_and_hits_only_once() -> void:
	var wolf := Animal.new()
	wolf.setup(&"wolf", null, Vector3.ZERO, 21)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	var target := TestVictim.new()
	target.setup(&"wolf", null, Vector3(0, 0, -10), 22)
	tree.root.add_child(target)
	target.set_physics_process(false)
	await tree.physics_frame
	wolf.state = Animal.State.ATTACK
	wolf._attack = {"clip": "attack", "damage": 1.0}
	wolf._live_on = target
	wolf._live_dmg = 10.0
	wolf._live_hit = []
	wolf._live_t = 0.2
	wolf.combat._live_blow(0.1)
	eq(target.received_hits, 0, "bite in the air does no damage")
	target.global_position = Vector3(0, 0, -1.5)
	target.rotation.y = PI
	target.global_position.z += AnimalAnatomy.contact_gap(wolf.combat.wolf_jaw_point(), target)
	wolf.combat._live_blow(0.02)
	eq(target.received_hits, 1, "jaw contact during the active window lands")
	eq(wolf._live_t, 0.0, "contact ends the active window")
	for i in 4:
		if wolf._live_t > 0.0:
			wolf.combat._live_blow(0.02)
	eq(target.received_hits, 1, "the same attack cannot apply damage again")
	wolf.queue_free()
	target.queue_free()
	await tree.process_frame


func test_paired_hold_requires_contact_and_releases_when_separated() -> void:
	var attacker := Animal.new()
	attacker.setup(&"wolf", null, Vector3.ZERO, 31)
	tree.root.add_child(attacker)
	attacker.set_physics_process(false)
	var victim := Animal.new()
	victim.setup(&"wolf", null, Vector3(0, 0, -10), 32)
	tree.root.add_child(victim)
	victim.set_physics_process(false)
	var pair := preload("res://game/wolf_test_hold.gd").new()
	tree.root.add_child(pair)
	await tree.physics_frame
	check(not pair.begin(attacker, victim), "a hold cannot start without mouth contact")
	var body := AnimalAnatomy.body_of(victim)
	var center: Vector3 = ((body[0] as Vector3) + (body[1] as Vector3)) * 0.5
	victim.global_position += attacker.combat.wolf_jaw_point() - center
	check(not pair.begin(attacker, victim), "a hold cannot start deep inside the target")
	victim.global_position = Vector3(0, 0, -1.5)
	victim.rotation.y = PI
	var gap := AnimalAnatomy.contact_gap(attacker.combat.wolf_jaw_point(), victim)
	victim.global_position.z += gap
	var attacker_before := attacker.global_position
	var victim_before := victim.global_position
	check(pair.begin(attacker, victim), "a hold can start on contact")
	check(attacker.global_position == attacker_before and victim.global_position == victim_before, "starting the hold does not teleport either wolf")
	check(attacker.has_meta("wolf_test_pair") and victim.has_meta("wolf_test_pair"), "both wolves are in the same pair")
	victim.global_position += Vector3(1, 0, 0)
	pair._physics_process(0.016)
	check(not attacker.has_meta("wolf_test_pair") and not victim.has_meta("wolf_test_pair"), "excess separation releases both wolves")
	check(not attacker.is_physics_processing() and not victim.is_physics_processing(), "release restores their original processing state")
	attacker.queue_free()
	victim.queue_free()
	await tree.process_frame


func test_paired_hold_runs_with_bounded_correction() -> void:
	var attacker := Animal.new()
	attacker.setup(&"wolf", null, Vector3.ZERO, 41)
	tree.root.add_child(attacker)
	attacker.set_physics_process(false)
	var victim := Animal.new()
	victim.setup(&"wolf", null, Vector3(0, 0, -1.5), 42)
	tree.root.add_child(victim)
	victim.set_physics_process(false)
	victim.rotation.y = PI
	var guards := preload("res://game/wolf_test_collision.gd")
	guards.install(attacker)
	guards.install(victim)
	await tree.physics_frame
	var mouth := attacker.combat.wolf_jaw_point()
	var gap := AnimalAnatomy.contact_gap(mouth, victim)
	victim.global_position.z += gap
	guards.update(attacker)
	guards.update(victim)
	var pair := preload("res://game/wolf_test_hold.gd").new()
	tree.root.add_child(pair)
	check(pair.begin(attacker, victim), "surface contact can start the paired hold")
	for i in 20:
		await tree.physics_frame
		if not is_instance_valid(pair) or not pair.active:
			break
		guards.update(attacker)
		guards.update(victim)
	if is_instance_valid(pair) and pair.active:
		check(pair.correction_used <= pair.MAX_CORRECTION + 0.001, "position correction stays within its limit")
		var first_head: CollisionShape3D = attacker.get_node("WolfHeadGuard")
		var second_head: CollisionShape3D = victim.get_node("WolfHeadGuard")
		check(first_head.global_position.distance_to(second_head.global_position) >= guards.HEAD_RADIUS * 2.0 - 0.02,
			"head guard volumes do not interpenetrate during the hold")
		pair.finish()
	else:
		check(false, "hold stays attached during the first third of a second")
	attacker.queue_free()
	victim.queue_free()
	await tree.process_frame


func test_wolf_head_guards_stop_head_on_approach() -> void:
	var first := Animal.new()
	first.setup(&"wolf", null, Vector3.ZERO, 51)
	tree.root.add_child(first)
	first.set_physics_process(false)
	var second := Animal.new()
	second.setup(&"wolf", null, Vector3(0, 0, -2.4), 52)
	tree.root.add_child(second)
	second.set_physics_process(false)
	second.rotation.y = PI
	var guards := preload("res://game/wolf_test_collision.gd")
	guards.install(first)
	guards.install(second)
	await tree.physics_frame
	var blocked := false
	for i in 30:
		guards.update(first)
		guards.update(second)
		var hit_a := first.move_and_collide(Vector3(0, 0, -0.08))
		var hit_b := second.move_and_collide(Vector3(0, 0, 0.08))
		blocked = blocked or hit_a != null or hit_b != null
		await tree.physics_frame
	var first_head: CollisionShape3D = first.get_node("WolfHeadGuard")
	var second_head: CollisionShape3D = second.get_node("WolfHeadGuard")
	check(blocked, "the wolves' collision shapes block a head-on approach")
	check(first_head.global_position.distance_to(second_head.global_position) >= guards.HEAD_RADIUS * 2.0 - 0.02,
		"head guard volumes do not interpenetrate during approach")
	first._anim.play("attack_snap")
	first._anim.seek(0.2, true)
	guards.update(first)
	check(first_head.global_position.distance_to(first.part_pos("head")) < 0.001,
		"the head guard follows the animated head")
	first.queue_free()
	second.queue_free()
	await tree.process_frame


func test_wolf_ragdoll_preserves_bone_offsets_through_freeze() -> void:
	for model_scale in [1.0, 1.35]:
		var wolf := Animal.new()
		wolf.setup(&"wolf", null, Vector3(0, 2, 0), 61)
		tree.root.add_child(wolf)
		wolf.set_physics_process(false)
		wolf._model.scale *= model_scale
		await tree.physics_frame
		var sk := wolf._skeleton()
		var expected: Array[Vector3] = []
		for i in sk.get_bone_count():
			expected.append(sk.get_bone_pose_position(i))
		var spec := Ragdoll.beast_spec(sk, 40.0, 0.3)
		var rag := Ragdoll.go_limp(sk, spec, PackedStringArray(), Vector3(0.6, 0.0, 0.0), true, wolf._anim, "death", true)
		wolf._anim.pause()
		var initial_pelvis := rag.pelvis_position()
		var monitor := BoneLengthMonitor.new()
		monitor.expected = expected
		sk.add_child(monitor)
		for i in 60:
			await tree.physics_frame
		check(monitor.samples > 0, "the live ragdoll skeleton was evaluated")
		check(rag.pelvis_position().distance_to(initial_pelvis) > 0.02, "ragdoll physics still moves the body")
		check(monitor.max_error < 0.001, "ragdoll preserves local bone offsets at model scale %.2f (error %.4f)" % [model_scale, monitor.max_error])
		rag.freeze()
		for i in sk.get_bone_count():
			if sk.get_bone_parent(i) >= 0:
				check(sk.get_bone_pose_position(i).distance_to(expected[i]) < 0.001,
					"freezing preserves the %s bone offset" % sk.get_bone_name(i))
		wolf.queue_free()
		await tree.process_frame


func test_wolf_fall_pauses_animation_and_resumes_recovery() -> void:
	var world := FlatTestWorld.new()
	var wolf := Animal.new()
	wolf.setup(&"wolf", world, Vector3(0, 2, 0), 71)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	await tree.physics_frame
	wolf._play("run")
	wolf.knock_down(2.0)
	check(wolf._ragdoll != null, "knockdown starts a ragdoll")
	check(not wolf._anim.is_playing(), "ordinary animation is paused while the ragdoll is active")
	check(wolf._ragdoll.length_modifier != null, "wolf ragdoll enables bone length preservation")
	for i in 30:
		await tree.physics_frame
	wolf.falls.get_up()
	check(wolf._ragdoll == null and wolf._tumble == Animal.Tumble.RISING, "the wolf transitions from ragdoll to recovery")
	check(wolf._anim.is_playing(), "the recovery animation resumes")
	wolf.queue_free()
	await tree.process_frame
	world.free()


func test_heavy_fall_keeps_the_hide_in_shape() -> void:
	var world := FlatTestWorld.new()
	var bear := Animal.new()
	bear.setup(&"bear", world, Vector3(0, 2, 0), 81)
	tree.root.add_child(bear)
	bear.set_physics_process(false)
	await tree.physics_frame
	bear.knock_down(1.5)
	check(bear._ragdoll != null and bear._ragdoll.length_modifier != null, "a bear's fall keeps every bone at its length")
	bear.queue_free()
	var bison := Animal.new()
	bison.setup(&"bison", world, Vector3(4, 2, 0), 82)
	tree.root.add_child(bison)
	bison.set_physics_process(false)
	await tree.physics_frame
	var sk := bison._skeleton()
	var spine := sk.find_bone("Bone_Spine003_053")
	var belly := sk.find_bone("Bone_Jiggle_Belly_034")
	var spine_at := sk.get_bone_pose_position(spine)
	var belly_rot := sk.get_bone_pose_rotation(belly)
	bison.knock_down(2.0)
	check(bison._ragdoll == null, "a bison falls on its clip")
	for i in 25:
		await tree.physics_frame
	check(sk.get_bone_pose_position(spine).distance_to(spine_at) < 0.02, "the spine stays put instead of sliding apart")
	check(belly_rot.angle_to(sk.get_bone_pose_rotation(belly)) < 0.05, "the belly does not whip into jelly")
	bison.queue_free()
	await tree.process_frame
	world.free()
