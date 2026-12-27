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
	var initial_yaw := attacker.rotation.y
	var initial_victim_yaw := victim.rotation.y
	check(pair.begin(attacker, victim), "surface contact can start the paired hold")
	for i in 20:
		await tree.physics_frame
		if not is_instance_valid(pair) or not pair.active:
			break
		guards.update(attacker)
		guards.update(victim)
	if is_instance_valid(pair) and pair.active:
		var turn := absf(angle_difference(initial_yaw, attacker.rotation.y))
		var brace := absf(angle_difference(initial_victim_yaw, victim.rotation.y))
		check(turn > 0.15 and brace < turn, "defender resists the turn around the bite")
		check(pair.correction_used <= pair.MAX_CORRECTION + 0.001, "position correction stays within its limit")
		var first_head: CollisionShape3D = attacker.get_node("WolfHeadGuard")
		var second_head: CollisionShape3D = victim.get_node("WolfHeadGuard")
		check(first_head.global_position.distance_to(second_head.global_position) >= guards.HEAD_RADIUS * 2.0 - 0.02,
			"head guard volumes do not interpenetrate during the hold")
		pair.finish()
		check(attacker._anim.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE,
			"normal animation resumes after the hold")
		check(victim._attack_cd < attacker._attack_cd, "defender can counter during attacker recovery")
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
	var nose: CollisionShape3D = first.get_node("WolfNoseGuard")
	var sk := first._skeleton()
	var snout := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("snout"))
	check(nose.global_position.distance_to(snout * Vector3(0, 0.16, 0)) < 0.001,
		"the nose guard follows the animated snout during a snap")
	var surface := nose.global_position + snout.basis.y.normalized() * guards.NOSE_RADIUS
	check(absf(AnimalAnatomy.contact_gap(surface, first)) < 0.001,
		"the nose collision surface matches bite contact")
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


func test_wolf_stride_and_ground_contact() -> void:
	var wolf := Animal.new()
	wolf.setup(&"wolf", null, Vector3.ZERO, 80)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	var sk := wolf._skeleton()
	var paws := ["hoof_h_toe.L", "hoof_h_toe.R", "hoof_f_toe.L", "hoof_f_toe.R"]
	for gait in [["walk", 1.7, 0.61, [0.0, 0.5, 0.25, 0.75]],
			["trot", 3.6, 0.39, [0.0, 0.5, 0.5, 0.0]],
			["run", 8.2, 0.205, [0.0, 0.085, 0.53, 0.435]]]:
		wolf._speed = gait[1]
		wolf._animate()
		eq(wolf._cur_anim, gait[0], "gait matches travel speed")
		var anim := wolf._anim
		anim.play(gait[0], 0.0)
		var duration := anim.current_animation_length
		for i in paws.size():
			var bone := sk.find_bone(paws[i])
			var start := Vector3.ZERO
			var drift := 0.0
			for sample in 9:
				var elapsed := duration * float(gait[2]) * (0.1 + sample * 0.1)
				anim.seek(fposmod(duration * float(gait[3][i]) + elapsed, duration), true)
				var p := sk.get_bone_global_pose(bone).origin + Vector3.FORWARD * wolf._speed * elapsed
				if sample == 0:
					start = p
				drift = maxf(drift, start.distance_to(p))
			check(drift < 0.018, "%s %s stance drift %.3f m" % [gait[0], paws[i], drift])
			near(start.y, 0.045, 0.01, "paw pad rests on the ground")
	wolf.queue_free()
	await tree.process_frame


func test_wolf_clamps_jaw_and_collapses() -> void:
	var wolf := Animal.new()
	wolf.setup(&"wolf", null, Vector3.ZERO, 81)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	var sk := wolf._skeleton()
	var anim := wolf._anim
	for attack: Dictionary in wolf.def.attacks:
		anim.play(attack.clip, 0.0)
		anim.seek(attack.windup, true)
		var head := sk.find_bone("head")
		var open := sk.get_bone_global_pose(head).affine_inverse() * wolf.combat.wolf_jaw_point()
		anim.seek(attack.windup + 0.058, true)
		var shut := sk.get_bone_global_pose(head).affine_inverse() * wolf.combat.wolf_jaw_point()
		check(open.distance_to(shut) > 0.06, "%s closes on contact" % attack.clip)
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	wolf.die(&"test")
	eq(anim.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE, "off-camera death still advances")
	anim.advance(0.1)
	for i in 51:
		anim.seek(anim.current_animation_length * i / 50.0, true)
		for paw in ["hoof_h_toe.L", "hoof_h_toe.R", "hoof_f_toe.L", "hoof_f_toe.R"]:
			check(sk.get_bone_global_pose(sk.find_bone(paw)).origin.y > 0.025, "paw above ground during collapse")
	check(sk.get_bone_global_pose(sk.find_bone("head")).origin.y < 0.25, "head settles with torso")
	wolf.queue_free()
	await tree.process_frame


## A carcass lies on the ground: it used to hang at the height the animal stood at, its bones held to their old places.
func test_the_dead_lie_on_the_ground() -> void:
	var world := FlatTestWorld.new()
	var floor_body := StaticBody3D.new()
	var surface := CollisionShape3D.new()
	surface.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(surface)
	tree.root.add_child(floor_body)
	for row: Array in [[&"deer", "RigPelvis_02"], [&"bear", "RigPelvis_02"], [&"bison", "Bone_Spine002_052"], [&"rhino", ""]]:
		var beast := Animal.new()
		beast.setup(row[0], world, Vector3.ZERO, 83)
		tree.root.add_child(beast)
		await tree.physics_frame
		var sk := beast._skeleton()
		var bone := sk.find_bone(row[1]) if row[1] != "" else -1
		var stood := (sk.global_transform * sk.get_bone_global_pose(bone)).origin.y if bone >= 0 else 0.0
		beast._push_v = Vector3(1.5, 0, 0)
		beast.die(&"test")
		for i in 480:
			await tree.physics_frame
		check(beast._ragdoll == null, "%s has come to rest" % row[0])
		if bone >= 0:
			var lies := (sk.global_transform * sk.get_bone_global_pose(bone)).origin.y
			check(lies < stood * 0.72, "%s lies down (stood %.2f, lies %.2f)" % [row[0], stood, lies])
		else:
			check(beast._model.basis.y.normalized().y < 0.3, "%s is on its side" % row[0])
		beast.queue_free()
		await tree.process_frame
	floor_body.queue_free()
	world.free()


func test_wolf_dies_while_falling() -> void:
	var world := FlatTestWorld.new()
	var wolf := Animal.new()
	wolf.setup(&"wolf", world, Vector3(0, 0.4, 0), 82)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	var floor_body := StaticBody3D.new()
	var surface := CollisionShape3D.new()
	surface.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(surface)
	tree.root.add_child(floor_body)
	await tree.physics_frame
	wolf.knock_down(2.0)
	var rag := wolf._ragdoll
	var paws := 0
	for bone in rag.bones:
		if String(bone.bone_name).begins_with("hoof_"):
			paws += 1
	eq(paws, 4, "all four paws have physical support")
	wolf.die(&"test")
	check(wolf._ragdoll == rag and not rag.sim.get_node("Tone").alive, "death releases existing muscle tone")
	for i in 150:
		await tree.physics_frame
	var pelvis := rag.pelvis_position()
	check(pelvis.y > 0.05 and pelvis.y < 0.45, "body rests on floor at %.3f m" % pelvis.y)
	wolf.falls.lay_corpse()
	check(not wolf._anim.active and wolf._ragdoll == null, "corpse never starts getting up")
	wolf.queue_free()
	floor_body.queue_free()
	await tree.process_frame
	world.free()


func test_wolf_running_death_carries_momentum() -> void:
	var world := FlatTestWorld.new()
	var wolf := Animal.new()
	wolf.setup(&"wolf", world, Vector3(0, 2, 0), 83)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	await tree.physics_frame
	wolf._speed = 6.0
	wolf._animate()
	wolf._anim.advance(0.15)
	var forward := -wolf.global_basis.z
	wolf.die(&"test")
	var rag := wolf._ragdoll
	var start := rag.pelvis_position()
	for i in 10:
		await tree.physics_frame
	var travel := forward.dot(rag.pelvis_position() - start)
	check(travel > 0.45 and travel < 1.4, "the falling wolf continues along its run (%.2f m)" % travel)
	wolf.queue_free()
	await tree.process_frame
	world.free()


func test_duel_sidestep_reserves_time_for_the_turn() -> void:
	var duel := preload("res://game/wolf_combat_test.gd").new()
	var defender := Animal.new()
	var rival := Animal.new()
	defender.setup(&"wolf", null, Vector3.ZERO, 61)
	rival.setup(&"wolf", null, Vector3(0, 0, -1.8), 62)
	for wolf: Animal in [defender, rival]:
		tree.root.add_child(wolf)
		wolf.set_physics_process(false)
		duel._fighters.append(wolf)
	defender.state = Animal.State.CHASE
	defender.threat = rival
	rival.state = Animal.State.ATTACK
	rival._windup = 0.35
	duel._physics_process(0.01)
	var normal := {"dir": Vector3.FORWARD, "speed": 1.0}
	check(duel.pressure_step(defender, normal) == normal, "no dodge during initial cooldown")
	duel._sidestep = -2.5
	duel._physics_process(0.01)
	var step := duel.pressure_step(defender, normal)
	check(absf(step.dir.x) > 0.8 and step.speed > 0, "defender moves around a winding-up rival")
	check(defender._attack_cd >= duel._sidestep, "defender cannot attack mid-turn")
	duel._physics_process(0.6)
	check(duel.pressure_step(defender, normal) == normal, "normal chase resumes after the dodge")
	duel.free()
	defender.queue_free()
	rival.queue_free()
	await tree.process_frame


func test_hold_stance_keeps_support_paws_planted() -> void:
	var wolf := Animal.new()
	wolf.setup(&"wolf", null, Vector3.ZERO, 81)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	var sk := wolf._skeleton()
	var stance := preload("res://game/wolf_hold_stance.gd").new(sk)
	eq(stance.paws.size(), 4, "all four paws take part in the turn")
	stance.step(0.01, 0.01)
	var planted := {}
	for paw in stance.paws:
		if paw.offset > 0.0:
			planted[paw.toe] = sk.to_global(sk.get_bone_global_pose(paw.toe).origin)
	wolf.position.x += 0.06
	wolf.rotate_y(0.06)
	stance.step(0.08, 0.07)
	for paw in stance.paws:
		var pos := sk.to_global(sk.get_bone_global_pose(paw.toe).origin)
		if planted.has(paw.toe):
			check(pos.distance_to(planted[paw.toe]) < 0.025, "support paw stays planted through a pivot")
		else:
			check(pos.y > 0.085, "the stepping pair clears the ground")
		for index in [paw.hip, paw.knee, paw.ankle, paw.toe]:
			near(sk.get_bone_pose_position(index).length(), sk.get_bone_rest(index).origin.length(), 0.001,
				"the stance solver preserves limb lengths")
	wolf.queue_free()
	await tree.process_frame
