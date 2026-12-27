extends RefCounted
## Dresses the shelves settlement_relief.gd cuts under a town: scanned rock faces against every step, log treads up
## the streets that climb, sharpened stakes along the outer rims, painted stones and torches where the streets
## enter. Everything is read from the relief itself, so it follows any change of the shapes there.

const Relief := preload("res://world/settlement_relief.gd")
const Layout := preload("res://world/settlement_layout.gd")
const Detail := preload("res://world/settlement_detail.gd")

const FACES := {   # lowest step it is used for -> scans (their face is +Z)
	5.2: ["res://assets/models/cliffs/SM_Cliff_Namaqua01.gltf", "res://assets/models/cliffs/SM_Cliff_Mountainside.gltf"],
	2.3: ["res://assets/models/cliffs/SM_Cliff_RockFace01.gltf", "res://assets/models/cliffs/SM_Cliff_Namaqua01.gltf"],
	1.1: ["res://assets/models/cliffs/SM_Cliff_RockFace02.gltf"],
}
const PAINTINGS: Array[String] = ["herd", "hands", "claws", "arrow", "flight"]
const VIEW := 620.0
const BLOCK := 44.0
const RISER := 0.24        # height of one log tread
const GATE_OUT := 13.0     # painted stones stand this far outside the town's edge


static func dress(world: ForestWorld, city: Node3D, id: String, style: String) -> void:
	var c := Relief.center_of(id)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id) + 77
	var houses: Array = []   # [x, z, clear radius]
	for b: Node in city.find_children("*", "StaticBody3D", true, false):
		if b.has_meta("flora_half"):
			var half: Vector2 = b.get_meta("flora_half")
			houses.append(Vector3(b.position.x, b.position.z, maxf(half.x, half.y)))
	var batches := {}
	var stakes: Array[Transform3D] = []
	_ledges(world, id, c, houses, rng, batches, stakes)
	var logs: Array[Transform3D] = []
	_treads(world, id, c, rng, logs)
	for path: String in batches:
		# by blocks: a MultiMesh has one level of detail for all it holds
		var blocks := {}
		for t: Transform3D in batches[path]:
			var k := Vector2i((Vector2(t.origin.x, t.origin.z) / BLOCK).floor())
			if not blocks.has(k):
				blocks[k] = []
			(blocks[k] as Array).append(t)
		for k: Vector2i in blocks:
			var mm := _batch(city, "Ledge_" + path.get_file().get_basename(), AssetLib.mesh(path), blocks[k])
			if path.contains("/cliffs/"):
				mm.material_override = _toned(path, id == "north")
	_batch(city, "LogTreads", _log_mesh(), logs)
	_batch(city, "RimStakes", _stake_mesh(), stakes)
	_entrances(world, city, id, c, style, rng)


# ---------------------------------------------------------------- rock against the steps

static func _ledges(world: ForestWorld, id: String, c: Vector2, houses: Array, rng: RandomNumberGenerator,
		batches: Dictionary, stakes: Array[Transform3D]) -> void:
	var cell := ForestWorld.BAKE_CELL
	var n := int((Layout.radius(id) + 24.0) / cell)
	var taken: Array[Vector3] = []
	var hash_grid := {}
	var staked := {}
	for iz in range(-n, n + 1):
		for ix in range(-n, n + 1):
			var p := c + Vector2(ix, iz) * cell
			if _far_side(id, p - c):
				continue
			var g := Vector2(Relief.lift_at(p.x + 1.0, p.y) - Relief.lift_at(p.x - 1.0, p.y),
					Relief.lift_at(p.x, p.y + 1.0) - Relief.lift_at(p.x, p.y - 1.0)) * 0.5
			if g.length() < 0.34:
				continue
			var down := -g.normalized()
			var foot := p + down * 1.9
			var brow := p - down * 1.9
			var low := world.height_at(foot.x, foot.y)
			var high := world.height_at(brow.x, brow.y)
			var step := high - low
			if step < 0.6:
				continue
			if Relief.street_at(p.x, p.y) > 0.3 or Relief.street_at(foot.x, foot.y) > 0.75:
				continue
			_stake(world, id, c, brow, down, step, rng, staked, stakes)
			var pool: Array = AssetLib.ROCKS[&"medium"]
			for least: float in FACES:
				if step >= least:
					pool = FACES[least]
					break
			var path: String = pool[rng.randi() % pool.size()]
			var size := AssetLib.mesh(path).get_aabb().size
			var scan := path.contains("/cliffs/")
			var sc := (step + 0.45) / size.y * rng.randf_range(0.94, 1.06) if scan else clampf(step / size.y, 0.8, 1.5)
			var wide := size.x * sc
			if _near(hash_grid, p, wide * 0.29):
				continue
			# its face stands at the foot of the step, its open back inside the shelf
			var deep := size.z * sc * 0.5
			var at := foot - down * (deep + 0.1) if scan else p + down * 0.4
			if _in_house(houses, foot + down * 0.35, 0.35) or (scan and _open_back(world, at - down * deep * 0.8, high)):
				continue
			var yaw := atan2(down.x, down.y) + (rng.randf_range(-0.16, 0.16) if scan else rng.randf() * TAU)
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(sc * rng.randf_range(0.95, 1.12), sc, sc))
			var y := high - size.y * sc + 0.08 if scan else lerpf(low, high, 0.42) - size.y * sc * 0.45
			if not batches.has(path):
				batches[path] = []
			(batches[path] as Array).append(Transform3D(basis, Vector3(at.x, y, at.y)))
			_take(hash_grid, p, wide * 0.29)
			taken.append(Vector3(p.x, p.y, wide))
			# fallen pieces and moss boulders at the foot break the line
			if rng.randf() < 0.55:
				var side := Vector2(-down.y, down.x)
				var q := foot + down * rng.randf_range(0.2, 1.1) + side * rng.randf_range(-1.6, 1.6)
				if Relief.street_at(q.x, q.y) < 0.1 and not _in_house(houses, q, 0.8):
					var loose: String = AssetLib.ROCKS[&"medium"][rng.randi() % 7]
					var s := rng.randf_range(0.4, 0.85)
					if not batches.has(loose):
						batches[loose] = []
					(batches[loose] as Array).append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s),
							world.ground_point(q.x, q.y) - Vector3.UP * 0.14 * s))


## The long slope behind the bluff is plain hillside: nothing is dressed there.
static func _far_side(id: String, v: Vector2) -> bool:
	if id == "north":
		return v.y < -107.0 or (v.y < -86.0 and absf(v.x) > 45.0)
	return v.length() > Layout.radius(id) + 13.0


## The scan has no back: true where it would come out of the ground behind.
static func _open_back(world: ForestWorld, at: Vector2, high: float) -> bool:
	return world.height_at(at.x, at.y) < high - 0.9


static func _in_house(houses: Array, p: Vector2, margin: float) -> bool:
	for h: Vector3 in houses:
		if Vector2(h.x, h.y).distance_to(p) < h.z + margin:
			return true
	return false


static func _near(grid: Dictionary, p: Vector2, r: float) -> bool:
	var k := Vector2i((p / 6.0).floor())
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for t: Vector3 in grid.get(k + Vector2i(dx, dz), []):
				if Vector2(t.x, t.y).distance_to(p) < t.z + r:
					return true
	return false


static func _take(grid: Dictionary, p: Vector2, r: float) -> void:
	var k := Vector2i((p / 6.0).floor())
	if not grid.has(k):
		grid[k] = []
	(grid[k] as Array).append(Vector3(p.x, p.y, r))


## Sharpened poles leaning out over the drop, on the outer rims of the towns that have no rampart.
static func _stake(world: ForestWorld, id: String, c: Vector2, brow: Vector2, down: Vector2, step: float,
		rng: RandomNumberGenerator, staked: Dictionary, stakes: Array[Transform3D]) -> void:
	if id not in ["kharum", "north"] or step < 1.9 or down.dot((brow - c).normalized()) < 0.35:
		return
	if (brow - c).length() < (Layout.radius(id) - 14.0 if id == "kharum" else 38.0):
		return
	var side := Vector2(-down.y, down.x)
	for i in 2:
		var p := brow + down * 0.55 + side * (i - 0.5) * 0.95
		var k := Vector2i((p / 0.8).floor())
		if staked.has(k) or Relief.street_at(p.x, p.y) > 0.05:
			continue
		staked[k] = true
		var lean := Basis(Vector3(down.y, 0.0, -down.x), rng.randf_range(0.18, 0.42))
		var tall := rng.randf_range(0.85, 1.2)
		stakes.append(Transform3D(lean * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, tall, 1.0)),
				world.ground_point(p.x, p.y) - Vector3.UP * 0.4))


# ---------------------------------------------------------------- treads

## A log across the street for every RISER it climbs, bedded so that only its upper edge shows.
static func _treads(world: ForestWorld, id: String, c: Vector2, rng: RandomNumberGenerator, logs: Array[Transform3D]) -> void:
	var laid := {}
	for ramp: Array in Relief.ramps(id):
		var a: Vector2 = c + ramp[0]
		var b: Vector2 = c + ramp[1]
		var dir := (b - a).normalized()
		var side := Vector2(-dir.y, dir.x)
		var len := a.distance_to(b)
		var last := world.height_at(a.x, a.y)
		var d := 0.0
		var since := 9.0
		while d < len:
			d += 0.2
			since += 0.2
			var p := a + dir * d
			var h := world.height_at(p.x, p.y)
			if absf(h - last) < RISER or since < 0.55:
				continue
			last = h
			since = 0.0
			var k := Vector2i((p / 1.3).floor())
			if laid.has(k):
				continue
			laid[k] = true
			var half: float = float(ramp[4]) * rng.randf_range(0.86, 1.0)
			var l := world.height_at(p.x - side.x * half, p.y - side.y * half)
			var r := world.height_at(p.x + side.x * half, p.y + side.y * half)
			if absf(r - l) > 0.55:
				continue   # a junction: the street beside it lies lower
			var turn := rng.randf_range(-0.05, 0.05)
			var along := Vector3(side.x + dir.x * turn, clampf((r - l) / (2.0 * half), -0.25, 0.25), side.y + dir.y * turn).normalized()
			var up := (Vector3.UP - along * along.y).normalized()
			var girth := rng.randf_range(0.85, 1.2)
			logs.append(Transform3D(Basis(up * girth, along * half * 2.0, up.cross(along) * girth),
					Vector3(p.x, (l + r) * 0.5 + 0.01, p.y)))


static func _log_mesh() -> Mesh:   # one metre long, stretched to the street
	var m := Graybox.cylinder(0.125, 0.14, 1.0, 8)
	m.material = Graybox.tex("Log", Color(0.8, 0.74, 0.66), 0.8)
	return m


static func _stake_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [[0.0, 0.085], [1.75, 0.07], [2.15, 0.008]]
	for i in 2:
		for s in 7:
			var a0 := TAU * s / 7.0
			var a1 := TAU * (s + 1) / 7.0
			var q := []
			for e: Array in [[i, a0], [i, a1], [i + 1, a0], [i + 1, a1]]:
				var ring: Array = rings[e[0]]
				q.append(Vector3(cos(e[1]) * ring[1], ring[0], sin(e[1]) * ring[1]))
			for v: int in [0, 1, 2, 2, 1, 3]:
				st.add_vertex(q[v])
	st.generate_normals()
	var m := st.commit()
	m.surface_set_material(0, Graybox.tex("Log", Color(0.86, 0.78, 0.68), 0.9))
	return m


# ---------------------------------------------------------------- where the streets enter

static func _entrances(world: ForestWorld, city: Node3D, id: String, c: Vector2, style: String,
		rng: RandomNumberGenerator) -> void:
	var gates: Array = []   # [point, outward]
	if id == "north":
		gates = [[c + Vector2(-96, -37), Vector2.LEFT], [c + Vector2(96, -37), Vector2.RIGHT], [c + Vector2(0, 58), Vector2.DOWN]]
	else:
		for g in Relief.GATES:
			gates.append([c + g * (Layout.radius(id) + GATE_OUT), g])
	for i in gates.size():
		var at: Vector2 = gates[i][0]
		var out: Vector2 = gates[i][1]
		var side := Vector2(-out.y, out.x)
		for s: float in [-1.0, 1.0]:
			_painted_stone(world, city, at + side * s * 5.6, out, PAINTINGS[(i * 2 + int(s > 0.0)) % PAINTINGS.size()], rng)
	if id == "aruun":
		return   # nobody keeps a flame in the ruins
	# a torch at the foot of every other climb to a court
	var courts: Array = Layout.COURTS[id]
	for i in range(0, courts.size(), 2):
		var hub: Vector2 = courts[i][1]
		var from := Vector2(hub.x, -44) if id == "north" else Layout.court_axis(id, hub) * float(Relief.HILLS[id].avenue)
		var axis := (hub - from).normalized()
		_torch(world, city, c + from + axis * 3.4 + Vector2(-axis.y, axis.x) * 3.1)


## A slab set on end, its painted face to whoever comes up the road.
static func _painted_stone(world: ForestWorld, city: Node3D, at: Vector2, out: Vector2, picture: String,
		rng: RandomNumberGenerator) -> void:
	if world.height_at(at.x, at.y) < ForestWorld.WATER_LEVEL + 0.4:
		return
	var body := StaticBody3D.new()
	body.name = "PaintedStone"
	body.collision_mask = 0
	body.position = world.ground_point(at.x, at.y) - Vector3.UP * 0.45
	body.rotation.y = atan2(out.x, out.y) + rng.randf_range(-0.2, 0.2)
	city.add_child(body, true)
	var tall := rng.randf_range(1.75, 2.15)
	var rock := AssetLib.instance("res://assets/models/rocks/SM_RockMoss_A04.gltf")
	rock.scale = Vector3(1.25, tall, 0.85)
	body.add_child(rock)
	Detail.dress(rock, "Banner", body.position)
	Graybox.add_shape(body, Graybox.box_shape(Vector3(2.1, 1.6 * tall, 1.3)), Vector3.UP * 0.8 * tall)
	var tex := load("res://assets/textures/cave/paintings/T_Painting_%s.png" % picture) as Texture2D
	if tex == null:
		return
	var d := Decal.new()
	d.texture_albedo = tex
	var aspect := float(tex.get_height()) / float(tex.get_width())
	var width := minf(1.7, 2.2 / aspect)
	d.size = Vector3(width, 1.6, width * aspect)
	d.transform = Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), Vector3(0.0, 0.95 * tall, 0.75))
	d.normal_fade = 0.25
	d.distance_fade_enabled = true
	d.distance_fade_begin = 55.0
	d.distance_fade_length = 15.0
	body.add_child(d)
	body.add_child(d.duplicate())  # the pigment is thin; on open rock it takes two coats


static func _torch(world: ForestWorld, city: Node3D, at: Vector2) -> void:
	var post := Node3D.new()
	post.name = "StreetTorch"
	post.position = world.ground_point(at.x, at.y)
	city.add_child(post, true)
	var pole := MeshInstance3D.new()
	pole.mesh = Graybox.cylinder(0.045, 0.07, 2.3, 7)
	pole.material_override = Graybox.tex("Log", Color(0.7, 0.62, 0.52), 0.9)
	pole.position.y = 0.95
	pole.visibility_range_end = 220.0
	post.add_child(pole)
	var wrap_node := MeshInstance3D.new()
	wrap_node.mesh = Graybox.cylinder(0.1, 0.075, 0.3, 8)
	wrap_node.material_override = Graybox.tex("Leather", Color(0.3, 0.24, 0.2), 1.4)
	wrap_node.position.y = 2.1
	wrap_node.visibility_range_end = 220.0
	post.add_child(wrap_node)
	var flame := FireFX.new()
	flame.preset = &"torch"
	flame.size = 1.5
	flame.target_intensity = 0.85
	flame.cast_shadows = false
	flame.position.y = 2.25
	post.add_child(flame)


# ---------------------------------------------------------------- drawing

static func _batch(city: Node3D, label: String, mesh: Mesh, list: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = list.size()
	var middle := Vector3.ZERO
	for t: Transform3D in list:
		middle += t.origin / list.size()
	for i in list.size():
		var t: Transform3D = list[i]
		mm.set_instance_transform(i, Transform3D(t.basis, t.origin - middle))
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = mm
	node.position = middle
	if ForestWorld.taiga_at(middle.x, middle.z) > 0.05:
		node.material_overlay = Vegetation.snow_overlay()
	node.lod_bias = 0.6
	node.visibility_range_end = VIEW
	node.visibility_range_end_margin = 60.0
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	city.add_child(node, true)
	return node


static var _tones := {}

## The scans are darker and browner than the rock the terrain shader paints beside them (see Cliffs._toned).
static func _toned(path: String, cold: bool) -> Material:
	var key := path + ("|cold" if cold else "")
	if not _tones.has(key):
		var src := AssetLib.mesh(path).surface_get_material(0)
		if src is StandardMaterial3D:
			src = src.duplicate()
			(src as StandardMaterial3D).albedo_color = Color(1.18, 1.22, 1.26) if path.contains("Mountainside") else Color(1.3, 1.25, 1.18)
			if cold:
				(src as StandardMaterial3D).albedo_color = Color(0.86, 1.02, 1.28)
		_tones[key] = src
	return _tones[key]
