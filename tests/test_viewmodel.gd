extends TestCase
## Viewmodel motion: mass changes the lag, the return does not bounce, a wall tucks the tip back.

const Motion := preload("res://player/viewmodel_motion.gd")


class MeleeTestPlayer extends Player:
	func _ready() -> void:
		pass


func test_heavy_tool_lags_a_light_one() -> void:
	var knife = Motion.new()
	var club = Motion.new()
	var look := Vector2(0.08, 0.0)
	knife.add_look(look, 0.35)
	club.add_look(look, 1.3)
	for _i in 10:
		_idle(knife, 0.35)
		_idle(club, 1.3)
	check(absf(club.lag.x) > absf(knife.lag.x), "after a turn the club is still further behind the knife")


func test_offset_settles_without_crossing_zero() -> void:
	var m = Motion.new()
	m.lag = Vector2(0.08, 0.0)
	var prev: float = m.lag.x
	for _i in 40:
		_idle(m, 1.15)
		check(m.lag.x > 0.0, "a resting offset does not swing past centre")
		check(m.lag.x < prev + 0.0001, "the offset only shrinks")
		prev = m.lag.x
	check(m.lag.x < 0.01, "the axe has settled")


func test_a_hard_look_stays_on_screen() -> void:
	var m = Motion.new()
	m.add_look(Vector2(4.0, -3.0), 1.3)
	for _i in 8:
		_idle(m, 1.3)
	check(m.pos.length() < 0.05, "position stays a few centimetres (%s)" % m.pos)
	check(m.rot.length() < 8.0, "rotation stays a few degrees (%s)" % m.rot)


func test_wall_tucks_the_tip_back() -> void:
	var clear = Motion.new()
	var blocked = Motion.new()
	for _i in 20:
		_step(clear, 0.8, 1.0)
		_step(blocked, 0.8, 0.2)
	check(clear.pos.z < 0.01, "open ground leaves the item where the pose put it")
	check(blocked.pos.z > 0.12, "a wall pulls the item back toward the camera")
	check(blocked.tuck > clear.tuck, "the tuck only comes up when the ray hits")


func test_each_held_item_has_its_own_weight() -> void:
	var knife: Dictionary = HandModels.feel(&"flint_knife")
	var axe: Dictionary = HandModels.feel(&"stone_axe")
	var spear: Dictionary = HandModels.feel(&"spear")
	check(float(knife.mass) < float(axe.mass), "a knife is lighter than an axe")
	check(float(spear.length) > float(axe.length), "a spear reaches further than an axe")
	check(float(knife.sprint) < float(axe.sprint), "a knife does not drop like an axe at a run")


func test_melee_refreshes_aim_at_contact() -> void:
	var p := MeleeTestPlayer.new()
	tree.root.add_child(p)
	p.set_process(false)
	p.set_physics_process(false)
	p.ray = RayCast3D.new()
	p.ray.collision_mask = 1
	p.add_child(p.ray)
	var target := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	target.add_child(shape)
	tree.root.add_child(target)
	target.global_position = Vector3(0, 0, -1.5)
	await tree.physics_frame
	p.ray.target_position = Vector3(2.7, 0, 0)
	p.ray.force_raycast_update()
	check(not p.ray.is_colliding(), "the previous aim does not hit the target")
	p.ray.target_position = Vector3(0, 0, -2.7)
	check(p._resolve_swing(), "the strike uses the current aim rather than the previous ray result")
	p.queue_free()
	target.queue_free()
	await tree.process_frame


func _idle(m, mass: float) -> void:
	_step(m, mass, 1.0)


func _step(m, mass: float, hit_ratio: float) -> void:
	m.step(1.0 / 60.0, mass, 1.0, 1.0, 1.0, 1.0, 1.0, false, false, 0.0, false, false, false, false, 0.0, 0.0, hit_ratio)


class ChopTarget extends StaticBody3D:
	var contacts := PackedFloat32Array()
	var directions := PackedVector3Array()

	func on_hit(player: Player, _item: ItemData) -> bool:
		var model := player._hand_visual.get_node("Model") as Node3D
		directions.append(player.camera.global_basis.inverse() * (model.global_basis * Vector3.LEFT).normalized())
		contacts.append(model.to_global(Player.AXE_EDGE[player._hand_item_id]).distance_to(player.ray.get_collision_point()))
		return true


func test_chop_contacts_object_before_it_reacts() -> void:
	var target := ChopTarget.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	target.add_child(shape)
	tree.root.add_child(target)
	for id: StringName in [&"stone_axe", &"copper_axe"]:
		var p := MeleeTestPlayer.new()
		tree.root.add_child(p)
		p.set_process(false)
		p.set_physics_process(false)
		p.camera = Camera3D.new()
		p.add_child(p.camera)
		p.ray = RayCast3D.new()
		p.camera.add_child(p.ray)
		p.ray.target_position = Vector3.FORWARD * Player.INTERACT_RANGE
		p.ray.add_exception(p)
		p.inventory.add_item(id)
		p.inventory.equip_slot(p.inventory.first_slot_of(id))
		p.hand_root = Node3D.new()
		p.camera.add_child(p.hand_root)
		p.hand_root.position = Player.HAND_REST
		p.hand_root.rotation_degrees = Vector3(-8, -12, 0)
		p.hand_root.scale = Vector3.ONE * 0.75
		p._hand_item_id = id
		p._hand_visual = HandModels.build(id)
		p.hand_root.add_child(p._hand_visual)
		target.position = Vector3.FORWARD * 2.5
		await tree.physics_frame
		target.contacts.clear()
		target.directions.clear()
		p.swing()
		await tree.create_timer(0.85).timeout
		check(target.contacts.is_empty(), "interaction range alone cannot chop")
		for heavy in [false, true]:
			if heavy:
				target.set_meta(&"wood", true)
			else:
				target.remove_meta(&"wood")
			target.position = Vector3.FORWARD * (1.8 if heavy else 1.25)
			await tree.physics_frame
			var mv: Dictionary = Player.MOVES[Player.move_for(id, heavy)]
			HandModels.apply_hold(id, p._hand_visual, 0.0, 1.0, mv.get("roll", 0.0))
			p._swing_cd = 0.0
			p.swing(heavy)
			await tree.create_timer(0.85).timeout
			check(p._chop_weight == 0.0, "the hand releases after chopping")
		eq(target.contacts.size(), 2, "one contact per animation")
		for direction in target.directions:
			check(direction.z < -0.8, "%s blade leads into the target %s" % [id, direction])
		if target.directions.size() == 2:
			check(target.directions[0].x < 0.0, "side cut leads to the left")
			check(target.directions[1].y < 0.0, "overhead cut leads down")
		for gap in target.contacts:
			check(gap < 0.001, "%s edge touches before object reacts (gap %.3f)" % [id, gap])
		p.queue_free()
		await tree.process_frame
	target.queue_free()
	await tree.process_frame
