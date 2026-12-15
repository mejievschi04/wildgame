extends Waterfall
## A spring on the east bank of the western ford. The river-source falls and
## this tributary share their water volumes, collision mesh and spray.

func place(w: ForestWorld) -> void:
	world = w
	var camp := ForestWorld.SPAWN
	var river: Dictionary = ForestWorld.Layout.data.rivers[0]
	for candidate: Dictionary in ForestWorld.Layout.data.rivers:
		if absf(ForestWorld.Layout.river_x(candidate, camp.y) - camp.x) < absf(ForestWorld.Layout.river_x(river, camp.y) - camp.x):
			river = candidate
	var z := camp.y - 16.0
	var x := ForestWorld.Layout.river_x(river, z)
	for i in 80:
		if w.height_at(x, z) > 0.08:
			break
		x += 0.5
	var slope := (ForestWorld.Layout.river_x(river, z + 4.0) - ForestWorld.Layout.river_x(river, z - 4.0)) / 8.0
	_n = Vector2(1.0, -slope).normalized()
	_t = Vector2(_n.y, -_n.x)
	_c = Vector2(x, z) - _n * (LIP_D - 0.7)
	_lip_bed = 13.8
	_grade = 0.09
	_noise.seed = ForestWorld.SEED + 874
	_noise.frequency = 0.128
	_noise.fractal_octaves = 4
	_build_outcrop()
	_build_water()
	_breaking_water()
	_build_spray()
	# Keep the seeded resources and their save ids. Lift anything already
	# placed on the shelf, then keep streamed trunks out of the creek bed.
	for node in w.nodes_root.get_children():
		if node is ResourceNode:
			node.position.y += surface_lift(node.position)
	for a in range(-22, 23, 3):
		for d in range(7, 52, 3):
			if _add(a, d) > 0.3:
				var p := _world_xz(a, d)
				w._occupy(p.x, p.y, 2.1)
	_crags()
	_grow_pines()


func _grow_pines() -> void:
	# Roots sit on the shelf itself, with room for the spring down its axis.
	for entry: Vector3 in [Vector3(8, 19, 0.61), Vector3(11, 22, 0.85), Vector3(-6, 18, 0.54),
			Vector3(-9, 22, 0.67), Vector3(6, 32, 0.77), Vector3(-5, 38, 0.88)]:
		var p := _vertex(entry.x, entry.y)
		var at := Vector2(p.x, p.z)
		var id := "crossing_pine_%d" % int(entry.y)
		if not world.spawn_region_resource(self, id, &"tree_pine", at, entry.z, entry.x * 1.32, &"spruce"):
			continue
		var tree := world.get_node_by_save_id(id) as TreeNode
		tree.position = p - Vector3.UP * 0.32


func _breaking_water() -> void:
	var across := Vector3(_t.x, 0.0, _t.y)
	var out := Vector3(-_n.x, 0.0, -_n.y)
	for j in 4:
		var path := PackedVector3Array()
		var widths := PackedFloat32Array()
		var lane := (j - 1.5) * 0.82
		for i in 21:
			var t := i / 20.0
			var dx := t * (5.25 + 0.58 * sin(j * 3.52))
			var dy := t * t * (lip.y + 0.16)
			path.append(lip + across * lane * (1.0 + 0.55 * t * t) + out * dx - Vector3.UP * dy)
			widths.append(0.6 + 0.9 * t * t + 0.18 * cos(t * 12.0 + j * 4.0))
		_water_mesh(_ribbon(path, widths, across), 4.2 + j * 0.47, 1.0, lip.y, "Jet%d" % j)


func surface_lift(at: Vector3) -> float:
	var p := Vector2(at.x, at.z) - _c
	var d := p.dot(_n)
	var a := p.dot(_t)
	if d < D_MIN or d > D_MAX or absf(a) > ALONG:
		return 0.0
	return _add(a, d)


func _add(a: float, d: float) -> float:
	var p := _world_xz(a, d)
	var stone := _noise.get_noise_2d(a, d)
	var bank := smoothstep(1.25, 4.0, absf(a))
	var top := _lip_bed + (d - LIP_D) * _grade
	var spur := 4.5 * smoothstep(3.0, 13.0, a) + 1.42 * sin(a * 0.71 + d * 0.17)
	top += bank * (2.2 + spur + stone * 2.7)
	var toe := 8.6 + bank * (stone * 2.4 + sin(a * 0.56) * 1.4)
	var wall := smoothstep(toe, toe + 3.3 + bank * 2.4, d)
	var sides := 1.0 - smoothstep(6.5, 19.0, absf(a - 2.0) + 2.2 * stone)
	var rear := 1.0 - smoothstep(SPRING_D, D_MAX - 0.5, d)
	return maxf(0.0, top - world.height_at(p.x, p.y)) * wall * sides * rear


func _crags() -> void:
	# Fractured buttresses on both sides of the plunge, then loose boulders
	# below the spray line. The scans' open backs are embedded in the outcrop.
	var rng := RandomNumberGenerator.new()
	rng.seed = 921
	var yaw := atan2(-_n.x, -_n.y)
	for spec: Array in [[6.2, 10.7, 1.15, 0.13], [12.6, 12.5, 1.68, -0.23], [-7.1, 10.7, 1.04, -0.28], [10.1, 15.1, 1.1, 0.2], [-10.8, 12.5, 0.72, 0.74]]:
		var p := _world_xz(spec[0], spec[1])
		var at := Vector3(p.x, 8.0 if spec[1] > 14.0 else -1.2, p.y)
		_stone(AssetLib.mesh(Cliffs.GREY[0][0]), at, yaw + spec[3], spec[2])
	for i in 30:
		var side := -1.0 if i % 2 == 0 else 1.0
		var a := side * rng.randf_range(3.3, 16.0)
		var p := _world_xz(a, rng.randf_range(4.2, 10.0))
		var mesh := AssetLib.mesh("res://assets/models/rocks/SM_RockMoss_A0%d.gltf" % (1 + i % 6))
		var scale_factor := rng.randf_range(1.0, 4.4) / mesh.get_aabb().size.length()
		var at := Vector3(p.x, -mesh.get_aabb().get_center().y * scale_factor - rng.randf_range(0.05, 0.65), p.y)
		_stone(mesh, at, rng.randf() * TAU, scale_factor)


func _stone(mesh: Mesh, at: Vector3, yaw: float, sc: float) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), at)
	m.visibility_range_end = 460.0 if sc * mesh.get_aabb().size.y > 4.0 else 125.0
	add_child(m)
	var body := StaticBody3D.new()
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = Vegetation._simple_hull(mesh)
	body.transform = m.transform
	body.add_child(shape)
	add_child(body)
