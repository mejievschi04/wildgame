extends Node
## One-shot: stone-axe head at the strike, against an alder trunk.


func _ready() -> void:
	call_deferred("_run")


func _log(line: String) -> void:
	print(line)


func _run() -> void:
	_log("start")
	var p := Player.new()
	get_tree().root.add_child(p)
	await get_tree().process_frame
	await get_tree().process_frame
	p.inventory.add_item(&"stone_axe")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"stone_axe"))
	await get_tree().process_frame
	if p._hand_visual == null:
		_log("no visual")
		get_tree().quit()
		return
	p._combat_w = 1.0
	p._edge_roll = 0.0
	HandModels.apply_hold(&"stone_axe", p._hand_visual, 0.0, 1.0, 0.0)
	var trunk := TreeNode.new()
	trunk.species = &"alder"
	get_tree().root.add_child(trunk)
	trunk.setup("probe_alder", &"tree_birch", 1.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var centre := trunk.to_global(Vector3(trunk._trunk_c.x, 0.9, trunk._trunk_c.y))
	_log("TRUNK r=%.3f centre=%s" % [trunk._trunk_r, centre])
	for move_name in [&"side", &"overhead"]:
		for dist in [0.85, 1.2, 1.5, 2.2]:
			p.global_position = trunk.global_position + Vector3(dist, 0.2, 0)
			p.rotation.y = PI * 0.5
			var eye := p.global_position + Vector3(0, Player.EYE_STAND, 0)
			var flat := Vector2(centre.x - eye.x, centre.z - eye.z).length()
			p.head.rotation.x = atan2(eye.y - centre.y, maxf(flat, 0.05))
			var pose: Array = Player.MOVES[move_name].strike
			p.swing_rot = pose[0]
			p.swing_pos = pose[1]
			p.swing_twist = pose[2]
			p._swinging = true
			p._apply_swing_pose()
			HandModels.apply_hold(&"stone_axe", p._hand_visual, 0.0, 1.0, float(Player.MOVES[move_name].get("roll", 0.0)))
			await get_tree().physics_frame
			var cam := p.camera.global_transform
			var fwd := -cam.basis.z
			var head := _head(p, fwd)
			var head_along := (head - cam.origin).dot(fwd)
			var to_centre := centre - cam.origin
			var aim_dist := to_centre.dot(fwd)
			var off := to_centre - fwd * aim_dist
			var lateral := off.length()
			var bark := aim_dist - trunk._trunk_r
			if lateral < trunk._trunk_r:
				bark = aim_dist - sqrt(trunk._trunk_r * trunk._trunk_r - lateral * lateral)
			var axis := centre - Vector3(0, centre.y, 0)
			var head_flat := Vector2(head.x - axis.x, head.z - axis.z)
			var radial := head_flat.length() - trunk._trunk_r
			p.ray.target_position = Vector3(0, 0, -Player.INTERACT_RANGE)
			p.ray.force_raycast_update()
			var ray_d := -1.0
			var who := "none"
			if p.ray.is_colliding():
				ray_d = cam.origin.distance_to(p.ray.get_collision_point())
				who = str(p.ray.get_collider().name)
			var resolved := p._resolve_swing()
			_log("%s dist %.2f head_fwd %.3f bark %.3f gap %.3f radial %.3f ray %s %.3f hit %s" % [
				move_name, dist, head_along, bark, bark - head_along, radial, who, ray_d, resolved])
	get_tree().quit()


func _head(p: Player, fwd: Vector3) -> Vector3:
	var cam := p.camera.global_position
	var best := cam
	var best_d := -INF
	var model := p._hand_visual.get_node("Model") as Node3D
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var inst := mi as MeshInstance3D
		if str(inst.name).begins_with("Hand"):
			continue
		var mesh: Mesh = inst.mesh
		if mesh == null:
			continue
		var aabb: AABB = mesh.get_aabb()
		for i in 8:
			var c := aabb.position
			if i & 1:
				c.x += aabb.size.x
			if i & 2:
				c.y += aabb.size.y
			if i & 4:
				c.z += aabb.size.z
			var w: Vector3 = inst.global_transform * c
			var d := (w - cam).dot(fwd)
			if d > best_d:
				best_d = d
				best = w
	return best
