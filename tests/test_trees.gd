extends TestCase
## Tree felling: notch progress, physical fall, landing, damage under the trunk, bucking, regrowth, saves.


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _axe(p: Player) -> ItemData:
	p.inventory.add_item(&"stone_axe")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"stone_axe"))
	return p.inventory.hand.get_data()


## Stand the player 1.5 m from the tree, opposite to where it will fall.
func _stand_at(p: Player, t: TreeNode, side: Vector3) -> void:
	p.global_position = t.global_position + side.normalized() * 1.5 + Vector3.UP * 0.2


func _sticks() -> int:
	return tree.get_nodes_in_group("pickup").filter(func(n: Node) -> bool:
		return n is WorldPickup and (n as WorldPickup).stack.id == &"stick").size()


func test_fall_is_physical_and_lands() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var t: TreeNode = s.world.get_node_by_save_id("tree_pine_010")
	_stand_at(p, t, Vector3(1, 0, 0))
	check(not t.is_physics_processing() and not t.is_in_group("slow_sim"), "untouched tree sleeps")
	var axe := _axe(p)
	for i in t.fell_hits - 1:
		t.on_hit(p, axe)
	eq(t.stage, TreeNode.Stage.STANDING, "still standing before the last hit")
	check(t.get_status_text() != "", "notch progress shown")
	var sticks_before := _sticks()
	t.on_hit(p, axe)
	eq(t.stage, TreeNode.Stage.FALLING, "falling")
	check(t.is_physics_processing() and t.is_in_group("time_sim"), "falling tree advances in physics and time skips")
	check(t.fall_dir.dot(Vector3(-1, 0, 0)) > 0.9, "falls away from the chopper")
	var max_angle := 0.0
	var frames := 0
	while t.stage == TreeNode.Stage.FALLING and frames < 600:
		await tree.physics_frame
		max_angle = maxf(max_angle, t.fall_angle)
		frames += 1
	eq(t.stage, TreeNode.Stage.FALLEN, "landed")
	check(not t.is_physics_processing() and not t.is_in_group("slow_sim"), "landed tree sleeps")
	var shed := _sticks() - sticks_before
	check(shed >= TreeNode.TWIGS_MIN and shed <= TreeNode.TWIGS_MAX,
		"the crown sheds %d-%d twigs when it hits the ground (%d)" % [TreeNode.TWIGS_MIN, TreeNode.TWIGS_MAX, shed])
	check(frames > 90 and frames < 480, "fall takes a realistic 1.5–8 s (%d frames)" % frames)
	near(t.fall_angle, t.final_angle, 0.01, "rests at the landing angle")
	check(t.final_angle > deg_to_rad(50.0), "lands near horizontal (%.0f°)" % rad_to_deg(t.final_angle))
	check(not t.limbed() and t._bark_mi.mesh.get_surface_count() > 1, "the crown stays on the felled tree")
	var before := tree.get_nodes_in_group("pickup").size()
	for i in TreeNode.LIMB_HITS:
		t.on_hit(p, axe)
	check(t.limbed(), "limbing takes %d blows" % TreeNode.LIMB_HITS)
	check(tree.get_nodes_in_group("pickup").size() >= before + 2, "the branches drop as sticks")
	check(not t._bark_mi.visible and t._cut_end.mesh != null, "leaving a bare trunk")
	var ghost := t.find_child("LoppedCrown", true, false) as MeshInstance3D
	check(ghost != null, "the lopped crown fades where it lies")
	if ghost:
		check(ghost.mesh.get_surface_count() < t._bark_orig.get_surface_count() + 1 and ghost.mesh.get_aabb().size.y > 0.0, "only the crown and twigs, not a copy of the tree")
		var at := ghost.global_position
		for i in 30:
			await tree.physics_frame
		check(not is_instance_valid(ghost) or ghost.global_position.distance_to(at) < 0.01, "the crown does not sink into the ground")
	check(t._stump_bark.mesh != null and t._stump_bark.visible, "the stump is the model's own base")
	await _teardown(s)


func test_trunk_hurts_whoever_is_under_it() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var above: TreeNode = s.world.get_node_by_save_id("tree_pine_009")
	_stand_at(p, above, Vector3(1, 0, 0))
	var axe := _axe(p)
	for i in above.fell_hits:
		above.on_hit(p, axe)
	p.global_position = above.global_position + Vector3.UP * (above.height + 4.0)
	p.set_physics_process(false)
	var safe := p.stats.health
	var frames := 0
	while above.stage == TreeNode.Stage.FALLING and frames < 600:
		await tree.physics_frame
		frames += 1
	near(p.stats.health, safe, 0.01, "someone above the whole fall is not hit")
	var t: TreeNode = s.world.get_node_by_save_id("tree_pine_011")
	_stand_at(p, t, Vector3(0, 0, 1))
	for i in t.fell_hits:
		t.on_hit(p, axe)
	# Walk under the falling trunk.
	p.global_position = t.global_position + t.fall_dir * 5.0 + Vector3.UP * 0.5
	p.set_physics_process(false)
	var hp := p.stats.health
	frames = 0
	while t.stage == TreeNode.Stage.FALLING and frames < 600:
		await tree.physics_frame
		frames += 1
	check(p.stats.health < hp - 30.0, "falling trunk hits the player (%.0f → %.0f)" % [hp, p.stats.health])
	await _teardown(s)


func test_buck_clear_regrow_and_save() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var t: TreeNode = s.world.get_node_by_save_id("tree_birch_005")
	_stand_at(p, t, Vector3(0, 0, -1))
	var axe := _axe(p)
	for i in t.fell_hits:
		t.on_hit(p, axe)
	t.complete_fall()
	for i in TreeNode.LIMB_HITS:
		t.on_hit(p, axe)
	check(not t._bark_mi.visible, "limbed: the crown is gone, a bare trunk lies there")
	check(t._cut_upper.visible, "limbing preserves the bevel at the stump")
	check(t._cut_end.mesh.surface_get_material(0) == t._bark_src, "original bark survives limbing")
	check(t._cut_end.mesh.get_surface_count() > 1, "fresh wood closes the new cut")
	eq(t.capacity, TreeNode.logs_for_height(t.height), "log count follows the tree's height")
	var full := t._cut_end.mesh.get_aabb().size.y
	near(full, t.capacity * TreeNode.LOG_LEN, 0.05, "the bare trunk is exactly its logs laid end to end")
	t.on_hit(p, axe)
	near(t._cut_end.mesh.get_aabb().size.y, full - TreeNode.LOG_LEN, 0.05, "bucking takes exactly one log off")
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))
	var left := t.remaining
	for i in left:
		t.on_hit(p, axe)
	eq(t.stage, TreeNode.Stage.CLEARED, "trunk fully bucked → stump")
	var logs := tree.get_nodes_in_group("pickup").filter(func(n: Node) -> bool: return n is LogPiece)
	eq(logs.size(), t.capacity, "one physical log per bucking hit")
	await _run_frames(90)
	for l: LogPiece in logs:
		near(l._log_length, TreeNode.LOG_LEN, 0.001, "every log is the same length")
		var piece := l.get_child(0) as MeshInstance3D
		check(piece.mesh.surface_get_material(0) == t._bark_src, "pickup keeps the original bark")
		near(piece.mesh.get_aabb().size.y, TreeNode.LOG_LEN, 0.01, "pickup matches the removed section")
	for l: LogPiece in logs:
		var g := s.world.height_at(l.global_position.x, l.global_position.z)
		check(l.global_position.y - g < 1.2, "the log rests on the ground, not thrown up (%.1f m)" % (l.global_position.y - g))
		check(l.global_position.distance_to(t.global_position) < t.height + 4.0, "and stays by the trunk")
	for l: LogPiece in logs:
		eq(l.stack.id, &"log", "a bucked log is a whole log, not pack wood")
	for l: LogPiece in logs:
		l.perform_interaction(p, &"interact")
	eq(int(p.get("carried_logs")), mini(t.capacity, 2), "logs go on the shoulder, two at most")
	eq(p.inventory.count_of(&"wood") + p.inventory.count_of(&"log"), 0, "and never into the pack")
	t.simulate(t.regrow_seconds + 1.0)
	eq(t.stage, TreeNode.Stage.STANDING, "tree regrows")
	await _teardown(s)
	Game.pending_save = data
	var s2: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s2)
	await tree.physics_frame
	var t2: TreeNode = s2.world.get_node_by_save_id("tree_birch_005")
	eq(t2.stage, TreeNode.Stage.FALLEN, "fallen state restored")
	eq(t2.remaining, left, "remaining logs restored")
	check(t2._cut_end.mesh.surface_get_material(0) == t2._bark_src, "original bark restored")
	await _teardown(s2)


func test_player_swing_resolves_at_impact() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	# a tree with a straight trunk on level ground near the start (the swing aims at the node's axis)
	var t: TreeNode = null
	var best := INF
	for n: TreeNode in tree.get_nodes_in_group("resource_node").filter(func(x: Node) -> bool: return x is TreeNode):
		var tr := n._trunk_at(1.0)
		var d := n.global_position.distance_to(p.global_position)
		if Vector2(tr.x, tr.y).length() < 0.05 and s.world.normal_at(n.global_position.x, n.global_position.z).y > 0.97 and d < best:
			best = d
			t = n
	p.global_position = t.global_position + Vector3(t._trunk_at(1.2).z + 0.9, 0.2, 0)   # an arm's length from the bark
	p.look_at(Vector3(t.global_position.x, p.global_position.y, t.global_position.z))
	p.head.rotation.x = -0.35
	_axe(p)
	for i in 3:
		await tree.physics_frame
	p.swing()
	eq(t.chop, 0, "no hit on the click itself (wind-up first)")
	for i in 40:
		await tree.physics_frame
	eq(t.chop, 1, "hit lands at the end of the strike")
	await _teardown(s)


## The notch, chips and collision sit on this tree's real bark (measured from the model), whatever its scale.
func test_chop_effects_sit_on_the_real_bark() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var checked := 0
	for t: TreeNode in tree.get_nodes_in_group("resource_node").filter(func(n: Node) -> bool: return n is TreeNode):
		var tr := t._trunk_at(t.cut_h)
		check(tr.z > 0.12 and tr.z < 0.6, "%s: plausible bark radius %.2f" % [t.node_id, tr.z])
		check(Vector2(tr.x, tr.y).length() < 0.2, "%s: trunk centre near the node origin" % t.node_id)
		check(absf((t._shape.shape as CylinderShape3D).radius - t._trunk_at(1.0).z) < 0.001, "%s: collision follows the bark" % t.node_id)
		checked += 1
		if checked >= 12:
			break
	check(checked > 0, "trees found")
	var t: TreeNode = s.world.get_node_by_save_id("tree_pine_010")
	_stand_at(p, t, Vector3(1, 0, 0))
	var axe := _axe(p)
	t.on_hit(p, axe)
	t.on_hit(p, axe)
	# The cut is carved into the model's own bark: nothing of it is left inside the notch wedge, the rest is intact.
	check(t._cut_mode and t._cut_upper.mesh.get_surface_count() == 1, "fresh-wood faces close the notch")
	var d2 := t.notch_depth()
	check(d2 > 0.0 and d2 < t._trunk_r, "notch bites into the trunk (%.2f of r %.2f)" % [d2, t._trunk_r])
	var root := Vector3(t._trunk_c.x, t.cut_h, t._trunk_c.y) + t._toward() * t._notch_off(d2)
	var inside := 0
	var above := 0
	var bark: PackedVector3Array = t._bark_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v: Vector3 in bark:
		var q := t._mesh_xf * v
		if q.y > t.cut_h + 0.005 and (q - root).dot(t._slope_normal()) > 0.005 and q.y < t.cut_h + d2 * TreeNode.NOTCH_SLOPE:
			inside += 1
		if q.y > t.cut_h + 1.0:
			above += 1
	eq(inside, 0, "no bark left inside the notch")
	check(above > 0 and t._bark_mi.mesh.get_surface_count() == t._bark_orig.get_surface_count(), "the rest of the tree is the original model")
	var lowest := INF
	for v: Vector3 in bark:
		lowest = minf(lowest, (t._mesh_xf * v).y)
	check(lowest < t.cut_h - 0.2, "the trunk below the cut is still the model's own (no seam above the notch)")
	t.on_hit(p, axe)
	check(t.notch_depth() > d2, "each blow deepens the notch")
	check(t._debris.get_child_count() == 9, "chips pile up at the foot of the tree (%d)" % t._debris.get_child_count())
	for c: Node3D in t._debris.get_children():
		var g := c.global_position
		check(absf(g.y - s.world.height_at(g.x, g.z)) < 0.05, "debris chip lies on the ground")
		check(Vector2(g.x - t.global_position.x, g.z - t.global_position.z).dot(Vector2(-t.fall_dir.x, -t.fall_dir.z)) > 0.0, "debris on the chopper's side")
	await _teardown(s)


func _run_frames(n: int) -> void:
	for i in n:
		await tree.physics_frame


## Blows after the first count only in the notch: one on the far side or a metre above leaves a scar, not progress.
func test_only_blows_in_the_notch_deepen_it() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var t: TreeNode = s.world.get_node_by_save_id("tree_pine_010")
	_stand_at(p, t, Vector3(1, 0, 0))
	var axe := _axe(p)
	t.on_hit(p, axe)
	var c := Vector3(t._trunk_c.x, t.cut_h, t._trunk_c.y)
	check(t._in_notch(t.to_global(c + t._toward() * t._trunk_r)), "a blow on the notch counts")
	check(not t._in_notch(t.to_global(c - t._toward() * t._trunk_r)), "the far side does not")
	check(not t._in_notch(t.to_global(c + t._toward() * t._trunk_r + Vector3.UP * 1.0)), "a metre higher does not")
	var before := t.chop
	t._glancing_blow(t.to_global(c - t._toward() * t._trunk_r))
	eq(t.chop, before, "a glancing blow leaves the notch as it was")
	eq(t._scars, 1, "it leaves a scar where it struck")
	await _teardown(s)
