extends TestCase
## The shovel and the picks in the hand: their own moves, the scoop at the contact, and where a blow landed.


class Boulders extends StaticBody3D:
	var struck: Array[int] = []
	var points: Array[Vector3] = []

	func on_hit(player: Node, _item: ItemData) -> bool:
		struck.append(player.blow_shape)
		points.append(player.blow_point)
		return true


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	return s


func _teardown(s: GameSession) -> void:
	Engine.time_scale = 1.0
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _hold(p: Player, id: StringName) -> void:
	p.inventory.add_item(id)
	p.equip_id(id)


func _settle(p: Player) -> void:
	for i in 240:
		if not p._swinging and p._swing_cd <= 0.0:
			return
		await tree.physics_frame


func _open_ground(w: ForestWorld) -> Vector2:
	for r in range(6, 60, 3):
		for k in 12:
			var at := ForestWorld.SPAWN + Vector2.from_angle(TAU * k / 12.0) * r
			if w.water_distance(at.x, at.y) > 6.0 and w.height_at(at.x, at.y) > ForestWorld.WATER_LEVEL + 0.6 \
					and w.pieces_near(w.ground_point(at.x, at.y), 5.0).is_empty():
				return at
	return ForestWorld.SPAWN


func test_every_new_tool_has_its_own_move() -> void:
	for id: StringName in [&"stone_pick", &"copper_pick"]:
		eq(Player.move_for(id, false), &"pick", "%s comes down on a click" % id)
		eq(Player.move_for(id, true), &"pick_heavy", "%s comes down harder when held" % id)
	eq(Player.move_for(&"shovel", false), &"dig", "the shovel digs")
	check(HandModels.profile(&"shovel").left_hand, "the shovel is held in both hands")
	for name: StringName in [&"pick", &"pick_heavy"]:
		var mv: Dictionary = Player.MOVES[name]
		check((mv.windup[0] as Vector3).x > (mv.strike[0] as Vector3).x, "%s falls from above" % name)


func test_the_copper_pick_takes_the_stone_shape() -> void:
	eq(HandModels.COPPER_OF[&"copper_pick"], &"stone_pick", "the copper pick copies the stone one")
	for id: StringName in [&"shovel", &"stone_pick", &"copper_pick"]:
		var held := HandModels.build(id)
		check(held != null, "%s can be held" % id)
		held.free()
	if AssetLib.item_model_path(&"stone_pick") == "":
		return
	var pick := HandModels.build(&"copper_pick")
	var metal := 0
	for mi: MeshInstance3D in pick.get_node("Model").find_children("SM_*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i) as BaseMaterial3D
			if mat != null and mat.metallic_texture != null:
				metal += 1
	check(metal > 0, "its head is copper")
	pick.free()


func test_the_shovel_takes_the_scoop_at_the_contact() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var at := _open_ground(s.world)
	p.teleport_to(Vector3(at.x, s.world.height_at(at.x, at.y) + 0.1, at.y))
	p.input_enabled = true
	p.head.rotation.x = deg_to_rad(-60.0)
	_hold(p, &"shovel")
	for i in 20:
		await tree.physics_frame
	check(not GroundDig._terrain_hit(p).is_empty(), "he looks at open ground")
	check(p._dig(), "a click on the ground digs")
	eq(p._move, &"dig", "with the digging move")
	near(_dug(s), 0.0, 0.001, "nothing is lifted on the click itself")
	check(p._dig(), "a second click during the move is swallowed")
	await _settle(p)
	near(_dug(s), GroundDig.BITE, 0.001, "one scoop comes up")
	eq(p.inventory.count_of(GroundDig.SOIL), 0, "and stays out of the pack")
	check(not p._swinging, "the arm is free again")
	check(p._dig(), "he digs again")
	p.inventory.unequip()
	await _settle(p)
	near(_dug(s), GroundDig.BITE, 0.001, "a shovel put away mid-move lifts nothing")
	_hold(p, &"stone_pick")
	check(not p._dig(), "a pick does not dig soil")
	await _teardown(s)


func test_a_blow_knows_which_boulder_it_struck() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	_hold(p, &"stone_pick")
	p.set_physics_process(false)
	var body := Boulders.new()
	for i in 3:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.position = Vector3((i - 1) * 2.0, 0, 0)
		body.add_child(shape)
	s.world.add_child(body)
	body.global_transform = Transform3D(p.camera.global_transform.basis, p.camera.global_position - p.camera.global_transform.basis.z * 1.4 \
		+ p.camera.global_transform.basis.x * 2.0)
	await tree.physics_frame
	var worn := p.inventory.hand.durability
	check(p._resolve_swing(), "the pick lands")
	eq(body.struck, [0] as Array[int], "on the first boulder of the three")
	if not body.points.is_empty():
		check(body.points[0].distance_to(p.camera.global_position) < 1.2, "at its near face")
	eq(p._hit_on, &"stone", "and bounces off stone")
	eq(p.inventory.hand.durability, worn - 1, "the pick wears")
	await _teardown(s)


func _dug(s: GameSession) -> float:
	var sum := 0.0
	for site: Dictionary in (s.world.get_node("GroundDig") as GroundDig)._sites:
		sum += float(site["dig"])
	return sum
