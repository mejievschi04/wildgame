extends TestCase
## A chop must leave wood in the cut, and a fallen trunk must stay solid along the wood you can see.


func test_chop_and_fallen_collision() -> void:
	for sp in [&"alder", &"spruce", &"pine", &"jungle", &"palm"]:
		await _one(sp)


func _one(sp: StringName) -> void:
	var t := TreeNode.new()
	t.species = sp
	var kind: StringName = &"tree_birch" if sp in [&"alder", &"jungle", &"palm"] else &"tree_pine"
	tree.root.add_child(t)
	t.setup("probe_%s" % sp, kind, 1.0, 0.0)
	var axe: ItemData = ItemDB.get_item(&"stone_axe")
	var fake := Node3D.new()
	tree.root.add_child(fake)
	fake.global_position = t.global_position + Vector3(2, 1, 0)
	t.on_hit(fake, axe)
	check(_holes(t) == 0, "%s: the first chop does not open a hole in the trunk" % sp)
	for i in t.fell_hits - 2:
		t.on_hit(fake, axe)
	check(_holes(t) == 0, "%s: a deep notch stays capped with wood" % sp)
	t.on_hit(fake, axe)
	t.complete_fall()
	await tree.physics_frame
	var cyl := t._log_shape.shape as CylinderShape3D
	var hits := _rays(t)
	var extent := _bark_extent(t)
	check(not t._log_shape.disabled, "%s: fallen trunk keeps its collider" % sp)
	check(cyl.height > extent * 0.85, "%s: collider covers the lying trunk (%.1f m of %.1f)" % [sp, cyl.height, extent])
	check(hits >= 4, "%s: an axe aimed along the fallen trunk hits it (%d/5)" % [sp, hits])
	var before := {}
	for v: Vector3 in t._upper_arrays[Mesh.ARRAY_VERTEX]:
		before[t._bark_mi.to_global(v).snapped(Vector3.ONE * 0.001)] = true
	for i in TreeNode.LIMB_HITS:
		t.on_hit(fake, axe)
	var unchanged := 0
	for v: Vector3 in t._cut_end.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if before.has(t._cut_end.to_global(v).snapped(Vector3.ONE * 0.001)):
			unchanged += 1
	check(unchanged > 12, "%s: original bark vertices stay in place after limbing" % sp)
	check(t._cut_end.mesh.surface_get_material(0) == t._bark_src, "%s: original bark material" % sp)
	check(t._log_shape.shape is ConcavePolygonShape3D, "%s: collider follows the stripped bark" % sp)
	t.queue_free()
	fake.queue_free()


## Cells of the notch whose first surface is the far side of the trunk: the cut is a hole.
func _holes(t: TreeNode) -> int:
	var origin := t.global_position + Vector3(1.6, t.cut_h + 0.05, 0)
	var holes := 0
	var centre := t.to_global(Vector3(t._trunk_c.x, t.cut_h, t._trunk_c.y))
	for iy in 5:
		for ix in 5:
			var lateral := (float(ix) - 2.0) * t._trunk_r * 0.35
			var up := (float(iy) - 1.0) * 0.06
			var side := t._toward().cross(Vector3.UP)
			var pt := centre + side * lateral + Vector3.UP * up - t.global_basis * t._toward() * t._trunk_r
			var gh: Array = _mesh_hits(t, origin, pt)
			if gh.is_empty():
				continue
			gh.sort_custom(func(a, b): return a[0] < b[0])
			var h0: Array = gh[0]
			var hit_at := origin.lerp(pt, float(h0[0]))
			if h0[1] != "cap" and (hit_at - centre).dot((pt - origin).normalized()) > 0.04:
				holes += 1
	return holes


func _bark_extent(t: TreeNode) -> float:
	var pos: PackedVector3Array = t._bark_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var axis := t.global_basis * (Basis(t._axis(), t.final_angle) * Vector3.UP)
	var base := t.to_global(t._log_base())
	var far := 0.0
	for v in pos:
		far = maxf(far, ((t._bark_mi.global_transform * v) - base).dot(axis))
	return far


func _rays(t: TreeNode) -> int:
	var space := t.get_world_3d().direct_space_state
	var n := 0
	var dir := t.fall_dir
	for k in 5:
		var along := t.cut_h + (t.height - t.cut_h) * (0.15 + 0.15 * k)
		var at := t.to_global(t._log_base() + Basis(t._axis(), t.final_angle) * Vector3(0, along - t.cut_h, 0))
		var from := at + Vector3(0, 2.0, 0)
		var q := PhysicsRayQueryParameters3D.create(from, at - Vector3(0, 1.0, 0), 1)
		var hit := space.intersect_ray(q)
		if hit.has("collider") and hit.collider == t:
			n += 1
		else:
			# also try from the side, chest height, the way a chop is aimed
			var side := at - dir * 2.0 + Vector3(0, 0.4, 0)
			q = PhysicsRayQueryParameters3D.create(side, at, 1)
			hit = space.intersect_ray(q)
			if hit.has("collider") and hit.collider == t:
				n += 1
	return n


func _mesh_hits(t: TreeNode, from: Vector3, to: Vector3) -> Array:
	var out: Array = []
	var dir := to - from
	var named := [["bark", t._bark_mi], ["cap", t._cut_upper], ["stump", t._cut_lower]]
	for pair in named:
		var mi: MeshInstance3D = pair[1]
		if mi == null or mi.mesh == null:
			continue
		var inv := mi.global_transform.affine_inverse()
		var a := inv * from
		var d := inv * to - a
		for s in mi.mesh.get_surface_count():
			var pos: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for i in range(0, pos.size() - 2, 3):
				var tt := _tri_t(a, d, pos[i], pos[i + 1], pos[i + 2])
				if tt >= 0.0:
					out.append([tt, pair[0]])
	return out


func _tri_t(orig: Vector3, dir: Vector3, v0: Vector3, v1: Vector3, v2: Vector3) -> float:
	var e1 := v1 - v0
	var e2 := v2 - v0
	var p := dir.cross(e2)
	var det := e1.dot(p)
	if absf(det) < 1e-8:
		return -1.0
	var inv := 1.0 / det
	var s := orig - v0
	var u := s.dot(p) * inv
	if u < 0.0 or u > 1.0:
		return -1.0
	var q := s.cross(e1)
	var v := dir.dot(q) * inv
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var tt := e2.dot(q) * inv
	return tt if tt > 0.02 and tt < 1.2 else -1.0
