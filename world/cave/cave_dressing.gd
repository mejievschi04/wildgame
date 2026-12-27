class_name CaveDressing
extends Node3D
## Everything in a cave that is not its rock, built from the bake's meta.json once the chunks are in:
##  · formations, instanced (MultiMesh per room and kind): stalactites where the ceiling drips, stalagmites under
##    them, columns where the two met, rootlets through the cracks near the surface, fallen blocks;
##  · what people and animals left: the Aruun hearth, bedding and tools, their stash and burial, the den's bones,
##    a cave bear's skull, a mammoth tusk; old torches to take;
##  · the paintings (decals in ochre and charcoal), the stone that can be worked (flint, ochre, calcite);
##  · the water: the lake and the stream (one mesh), the fall into the great hall;
##  · the light that comes in: the shaft down the chimney, the glow round each opening (only by day);
##  · the rope over the step;
##  · the air: dust in the shaft, drips, mist on the lake, breath in the cold, falling grit (CaveFX).
## Each piece belongs to a room; only the rooms the camera can see into are drawn (UndergroundCave.update_visibility).

var cave: UndergroundCave
var world: ForestWorld
var _by_room: Dictionary = {}     # room id -> Array[Node3D]
var _shafts: Array = []           # [MeshInstance3D, SpotLight3D, OmniLight3D]
var _mouth_lights: Array[OmniLight3D] = []
var _water_mat: ShaderMaterial
var _persistent: Array[Node] = []
var _light_t := 0.0
var _residents: Dictionary = {}   # species -> Animal (alive) living in its den here
var _resident_t := 0.0
var _rng := RandomNumberGenerator.new()


func build(c: UndergroundCave) -> void:
	cave = c
	world = c.world
	_rng.seed = hash(String(cave.def.id))
	_formations()
	_props()
	_water()
	_falls()
	_lights()
	_darkness()
	var fx := CaveFX.new()
	add_child(fx)
	fx.build(self)
	_out_of_the_sun(self)
	_dress_rim()
	_spawn_residents()


## Pockets of broken stone and low vegetation on the actual bank, in daylight.
## Keep the walking line clear and give these small pieces no collision.
func _dress_rim() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(cave.def.id) + "_rim")
	var plants: Array = AssetLib.PLANTS[&"broadleaf" if cave.def.id == &"varkai_grotto" else &"fern"]
	var stones: Array = AssetLib.ROCKS[&"small"]
	var patches := {}
	for opening in cave.openings:
		for i in 42:
			var centre := Vector2(opening.x, opening.z) + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(1.0, opening.y + 4.0)
			var col := cave._col(centre.x, centre.y)
			if col < 0 or cave.rim_distance[col] < 5 or cave.rim_distance[col] > 11:
				continue
			var leafy := rng.randf() < 0.42 and world.normal_at(centre.x, centre.y).y > 0.8
			var paths := plants if leafy else stones
			var path: String = paths[rng.randi_range(0, 1)]
			var mesh := AssetLib.coarse_mesh(path, 1100)
			var bounds := mesh.get_aabb()
			for j in rng.randi_range(3, 7):
				var p := centre + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 1.35)
				col = cave._col(p.x, p.y)
				if col < 0 or cave.rim_distance[col] < 5 or cave.rim_distance[col] >= UndergroundCave.RIM_CELLS:
					continue
				var at := world.ground_point(p.x, p.y)
				var n := world.normal_at(p.x, p.y)
				if n.y < 0.58 or cave.floor_at(at + Vector3.UP) > at.y + 0.22:
					continue
				var width := rng.randf_range(0.42, 1.15) if leafy else rng.randf_range(0.09, 0.64)
				var scale_factor := width / maxf(maxf(bounds.size.x, bounds.size.z), 0.01)
				var basis := Basis(Quaternion(Vector3.UP, n)) * Basis(Vector3.UP, rng.randf() * TAU)
				var anchor := bounds.get_center()
				anchor.y = bounds.position.y + bounds.size.y * (0.08 if leafy else 0.42)
				var xf := Transform3D(basis.scaled(Vector3.ONE * scale_factor), at)
				xf.origin -= xf.basis * anchor
				if not patches.has(mesh):
					patches[mesh] = []
				patches[mesh].append(xf)
	for mesh: Mesh in patches:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = patches[mesh].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i, patches[mesh][i])
		var patch := MultiMeshInstance3D.new()
		patch.multimesh = batch
		patch.visibility_range_end = 75.0
		add_child(patch)


## The animals that live here (CaveDefinition.residents): each in its den, back there a while after it is gone
## from the player's surroundings, never again once killed (CaveSystem keeps that in the save).
func _spawn_residents() -> void:
	if world.wildlife == null:
		return
	var player := world.player as Node3D
	for species: String in cave.def.residents:
		var a: Variant = _residents.get(species)
		if a != null and is_instance_valid(a):
			continue
		var key := "%s:%s" % [cave.def.id, species]
		if world.cave_system.resident_gone(key):
			continue
		var room_id: String = cave.def.residents[species]
		var room: Dictionary = {}
		for r: Dictionary in cave.rooms:
			if r.id == room_id:
				room = r
		if room.is_empty():
			continue
		var bb: Array = room.aabb
		var c := Vector3((bb[0] + bb[3]) * 0.5, bb[1] + 1.2, (bb[2] + bb[5]) * 0.5)
		if player and player.global_position.distance_to(c) < 35.0:
			continue  # never appear in sight
		var f := cave.floor_at(c)
		if is_nan(f):
			continue
		var animal := world.wildlife.spawn(StringName(species), Vector3(c.x, f + 0.3, c.z), "cave_%s" % key.replace(":", "_"))
		animal.set_meta("cave_den", room_id)
		animal.home = Vector3(c.x, f, c.z)
		animal.died.connect(func(_a: Animal) -> void: world.cave_system.resident_died(key))
		_residents[species] = animal


## Where a stalagmite of the bake stands: on the cave floor under it. The bake drops it from the column of the
## stalactite above, which on a sloping floor (the plunge pool, the screes) can read another level of the floor grid
## and bury the foot half a metre deep; the runtime floor (bilinear over its own column) puts it back on the rock.
static func mite_base(c: UndergroundCave, at: Vector3) -> Vector3:
	var f := c.floor_at(at + Vector3.UP * 0.6)
	if is_nan(f) or f < at.y - 0.6 or f > at.y + 0.8:
		return at
	return Vector3(at.x, f - 0.04, at.z)


func _room_of(p: Vector3) -> String:
	var r := cave.room_at(p)
	return String(cave.rooms[r].id) if r >= 0 else ""


func _own(room: String, n: Node3D) -> void:
	if not _by_room.has(room):
		_by_room[room] = []
	_by_room[room].append(n)


## Shows the pieces of the rooms in sight.
func set_visible_rooms(rooms: Dictionary, _sees_outside: bool) -> void:
	for id: String in _by_room:
		var show := id == "" or rooms.has(id)
		for n: Node3D in _by_room[id]:
			if is_instance_valid(n) and not (n is CaveFind and (n as CaveFind).taken):
				n.visible = show
				if n is GPUParticles3D and not (n as GPUParticles3D).one_shot and not n.has_meta("cave_drip"):
					(n as GPUParticles3D).emitting = show  # out of sight: not simulated either


# ---------------------------------------------------------------- formations

func _formations() -> void:
	var f: Dictionary = cave.meta.formations
	var buckets: Dictionary = {}  # "room|kind|variant" -> Array[[Transform3D, Color]]
	var bodies := StaticBody3D.new()
	bodies.name = "FormationBodies"
	bodies.collision_layer = 1
	bodies.collision_mask = 0
	bodies.add_to_group("terrain")
	add_child(bodies)
	var add := func(kind: String, variant: int, xf: Transform3D, probe: Vector3, wet: float, flow: float) -> void:
		var room := _room_of(probe)
		var key := "%s|%s|%d" % [room, kind, variant]
		if not buckets.has(key):
			buckets[key] = []
		var sky := cave.sky_at(probe)
		buckets[key].append([xf, Color(sky, wet, flow, 0.0)])
	for s: Array in f.get("stalactites", []):
		var at := Vector3(s[0], s[1], s[2])
		var length := float(s[3])
		var r := float(s[4])
		var sink := 0.12 + r * 0.8  # rooted in the ceiling's bumps
		var xf := Transform3D(Basis(Vector3.UP, float(s[5])).scaled(Vector3(r, length + sink, r)), at + Vector3.UP * sink)
		add.call("stalactite", _rng.randi() % 3, xf, at - Vector3.UP * 0.3, 0.75, 0.85)
	for s: Array in f.get("stalagmites", []):
		var at := mite_base(cave, Vector3(s[0], s[1], s[2]))
		var room := cave.clearance_at(at + Vector3.UP * 0.3)
		var h := float(s[3]) if is_nan(room) else minf(float(s[3]), room - 0.5)
		if h < 0.08:
			continue  # no room left once it stands on the real floor
		var r := float(s[4])
		var sink := 0.08 + r * 0.4
		var xf := Transform3D(Basis(Vector3.UP, float(s[5])).scaled(Vector3(r, h + sink, r)), at - Vector3.UP * sink)
		add.call("stalagmite", _rng.randi() % 3, xf, at + Vector3.UP * 0.3, 0.6, 0.9)
		if h > 0.45 and r > 0.12:
			Graybox.add_shape(bodies, Graybox.cyl_shape(r * 0.8, h * 0.85), at + Vector3.UP * h * 0.42)
	for s: Array in f.get("columns", []):
		var at := Vector3(s[0], s[1], s[2])
		var h := float(s[3])
		var r := float(s[4])
		var xf := Transform3D(Basis(Vector3.UP, float(s[5])).scaled(Vector3(r, h + 0.5, r)), at - Vector3.UP * 0.2)
		add.call("column", _rng.randi() % 3, xf, at + Vector3.UP * 0.8, 0.6, 0.95)
		Graybox.add_shape(bodies, Graybox.cyl_shape(r * 0.75, h), at + Vector3.UP * h * 0.5)
	for s: Array in f.get("roots", []):
		var at := Vector3(s[0], s[1], s[2])
		var length := float(s[3])
		var xf := Transform3D(Basis(Vector3.UP, float(s[4])).scaled(Vector3.ONE * length), at + Vector3.UP * 0.05)
		add.call("root", _rng.randi() % 3, xf, at - Vector3.UP * 0.3, 0.3, 0.0)
	for s: Array in f.get("rubble", []):
		var at := Vector3(s[0], s[1], s[2])
		var sc := float(s[3])
		var tilt := Basis(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0.0, 0.35))
		var xf := Transform3D((tilt * Basis(Vector3.UP, float(s[4]))).scaled(Vector3.ONE * sc), at - Vector3.UP * sc * 0.25)
		add.call("rubble", int(s[5]) % CaveFormations.VARIANTS, xf, at + Vector3.UP * 0.4, 0.35, 0.0)
		if sc > 0.45:
			var hull := Graybox.add_shape(bodies, SphereShape3D.new(), at + Vector3.UP * sc * 0.15)
			hull.scale = Vector3.ONE * sc * 0.7
			hull.disabled = false
	for key: String in buckets:
		var parts := key.split("|")
		var list: Array = buckets[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = CaveFormations.mesh(StringName(parts[1]), int(parts[2]))
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])
			mm.set_instance_custom_data(i, list[i][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "F_%s_%s_%s" % [parts[0], parts[1], parts[2]]
		mmi.multimesh = mm
		if parts[1] != "root":
			mmi.material_override = CaveMaterials.formation()
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if parts[1] in ["column", "stalagmite", "stalactite"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mmi.visibility_range_end = 70.0 if parts[1] in ["root", "rubble"] else 160.0
		add_child(mmi)
		_own(parts[0], mmi)


# ---------------------------------------------------------------- props

func _props() -> void:
	var cid := String(cave.def.id)
	var bone_groups: Dictionary = {}
	var n := 0
	for p: Dictionary in cave.meta.props:
		n += 1
		var t: String = p.type
		var room: String = p.get("room", "")
		match t:
			"hearth":
				_own(room, _hearth(_v(p.pos)))
			"bedding":
				_own(room, _bedding(_v(p.pos), deg_to_rad(float(p.get("yaw", 0)))))
			"tools":
				_own(room, _tools(_v(p.pos)))
			"stash":
				var s := Stash.new()
				# (a plan may keep an older id: the hunters' caches of Kharum and Varkai were "cave_cache_<cave>" before
				# those caves were baked, and the hold's "find what the caves hide" step counts those)
				s.save_id = String(p.get("save_id", "region_cave_%s_%s" % [cid, p.get("id", "stash")]))
				s.journal_key = String(p.get("journal", "JOURNAL_CAVE_ARUUN"))
				s.contents = {}
				for k: String in cave.def.stashes.get(p.get("id", ""), {}):
					s.contents[StringName(k)] = int(cave.def.stashes[p.id][k])
				s.name = "Stash_%s" % p.get("id", "stash")
				add_child(s)
				s.global_position = _v(p.pos)
				s.rotation.y = 0.7
				_register(s)
				_own(room, s)
			"burial":
				_own(room, _burial(_v(p.pos), deg_to_rad(float(p.get("yaw", 0)))))
			"painting":
				_own(room, _painting(p))
			"bone":
				if not bone_groups.has(room):
					bone_groups[room] = []
				bone_groups[room].append(p)
			"skull":
				var find := _find("region_cave_%s_skull" % cid, {&"bone": 2}, "NODE_BEAR_SKULL", 1.0)
				find.position = _v(p.pos)
				find.rotation.y = 2.4
				var sk := MeshInstance3D.new()
				sk.mesh = _skull_mesh()
				sk.material_override = Landmarks._bone()
				find.add_child(sk)
				Graybox.add_shape(find, Graybox.box_shape(Vector3(0.45, 0.25, 0.3)), Vector3(0, 0.12, 0))
				_own(room, find)
			"tusk":
				var node := ResourceNode.new()
				var mesh := _tusk_mesh()
				var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(float(p.get("yaw", 0)))), _v(p.pos))
				node.setup_scattered("region_cave_%s_tusk" % cid, &"tusk", mesh, xf)
				_register_resource(node)
				_own(room, node)
			"resource":
				var kind := StringName(p.kind)
				var node_kind: StringName = {&"flint": &"flint", &"ochre": &"ochre_vein", &"calcite": &"calcite"}.get(kind, kind)
				var node := ResourceNode.new()
				var sc := 0.55 if kind == &"ochre" else 0.7
				var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc, sc * 0.6, sc)), _v(p.pos) - Vector3.UP * 0.1)
				node.setup_scattered("region_cave_%s_%s_%d" % [cid, p.kind, n], node_kind, _vein_mesh(kind), xf)
				_register_resource(node)
				_own(room, node)
			"torch_stub":
				var find := _find("region_cave_%s_torch_%d" % [cid, n], {&"torch": 1}, "NODE_OLD_TORCH", 0.4)
				find.position = _v(p.pos) + Vector3.UP * 0.04
				find.rotation.y = _rng.randf() * TAU
				find.add_child(_torch_stub_mesh())
				Graybox.add_shape(find, Graybox.box_shape(Vector3(0.5, 0.15, 0.15)), Vector3(0, 0.05, 0))
				_own(room, find)
			"rope":
				_own(room, _rope(p))
	for room: String in bone_groups:
		_own(room, _bones(bone_groups[room]))
		# a handful of them can be taken
		var c := Vector3.ZERO
		for p: Dictionary in bone_groups[room]:
			c += _v(p.pos)
		c /= bone_groups[room].size()
		var find := _find("region_cave_%s_bones_%s" % [cid, room], {&"bone": mini(bone_groups[room].size() / 3, 5)}, "NODE_CAVE_BONES", 1.2)
		find.position = c
		Graybox.add_shape(find, Graybox.box_shape(Vector3(1.4, 0.3, 1.4)), Vector3(0, 0.1, 0))
		_own(room, find)


static func _v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _find(id: String, items: Dictionary, name_key: String, hold: float) -> CaveFind:
	var f := CaveFind.new()
	f.setup(id, items, name_key, hold)
	add_child(f)
	_register(f)
	return f


## Persistent things in a cave come and go with its streaming: their state is parked in the world while unloaded.
func _register(n: Node) -> void:
	_persistent.append(n)
	world.register_streamed(n)


func _register_resource(n: ResourceNode) -> void:
	add_child(n)
	_persistent.append(n)
	world.register_streamed(n)


func _exit_tree() -> void:
	for n in _persistent:
		if is_instance_valid(n):
			world.shelve_streamed(n)
	for a: Variant in _residents.values():
		if a != null and is_instance_valid(a) and not (a as Animal).is_dead():
			(a as Animal).queue_free()


func _mesh(mesh: Mesh, mat: Material, xf: Transform3D, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xf
	parent.add_child(mi)
	return mi


## A cold hearth: a ring of fire-cracked stones round a bed of ash and charcoal.
func _hearth(at: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Hearth"
	add_child(root)
	root.position = at
	var ash := CylinderMesh.new()
	ash.top_radius = 0.55
	ash.bottom_radius = 0.62
	ash.height = 0.04
	ash.radial_segments = 16
	_mesh(ash, Graybox.mat(Color(0.32, 0.3, 0.28), 1.0), Transform3D(Basis(), Vector3(0, 0.0, 0)), root)
	for k in 9:
		var a := TAU * k / 9.0 + _rng.randf_range(-0.15, 0.15)
		var sc := _rng.randf_range(0.13, 0.2)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc * 1.3, sc, sc)), Vector3(cos(a) * 0.68, sc * 0.3, sin(a) * 0.68))
		_mesh(CaveFormations.mesh(&"rubble", k), CaveMaterials.formation(), xf, root)
	var char_m := Landmarks._char()
	for k in 6:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(0.0, 0.35)
		var from := Vector3(cos(a) * r, 0.04, sin(a) * r)
		var d := Vector3(cos(a + 1.7), 0, sin(a + 1.7)) * _rng.randf_range(0.12, 0.3)
		var stick := CylinderMesh.new()
		stick.top_radius = 0.018
		stick.bottom_radius = 0.025
		stick.height = d.length() * 2.0
		stick.radial_segments = 5
		var basis := Basis.looking_at(d.normalized(), Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
		_mesh(stick, char_m, Transform3D(basis, from), root)
	return root


## A sleeping place: a bed of dry grass with a hide thrown over it.
func _bedding(at: Vector3, yaw: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Bedding"
	add_child(root)
	root.position = at
	root.rotation.y = yaw
	var grass := SphereMesh.new()
	grass.radius = 0.5
	grass.height = 0.3
	grass.radial_segments = 12
	grass.rings = 6
	_mesh(grass, Graybox.tex("Thatch", Color(0.6, 0.55, 0.45), 2.0), Transform3D(Basis().scaled(Vector3(1.0, 0.45, 1.9)), Vector3(0, 0.02, 0)), root)
	var hide := SphereMesh.new()
	hide.radius = 0.45
	hide.height = 0.2
	hide.radial_segments = 12
	hide.rings = 5
	_mesh(hide, Graybox.tex("Leather", Color(0.55, 0.42, 0.32), 1.5), Transform3D(Basis(Vector3.UP, 0.2).scaled(Vector3(1.05, 0.4, 1.3)), Vector3(0.05, 0.08, 0.15)), root)
	return root


## Knapping debris round a hammerstone: flakes, a core, a bone awl.
func _tools(at: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Tools"
	add_child(root)
	root.position = at
	var flint := Graybox.mat(Color(0.2, 0.21, 0.23), 0.35)
	for k in 14:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(0.05, 0.45)
		var sc := _rng.randf_range(0.02, 0.05)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc * 1.4, sc * 0.3, sc)), Vector3(cos(a) * r, sc * 0.1, sin(a) * r))
		_mesh(CaveFormations.mesh(&"rubble", k), flint, xf, root)
	_mesh(CaveFormations.mesh(&"rubble", 2), CaveMaterials.formation(), Transform3D(Basis().scaled(Vector3(0.11, 0.08, 0.09)), Vector3(0.1, 0.03, -0.12)), root)
	var awl := CylinderMesh.new()
	awl.top_radius = 0.002
	awl.bottom_radius = 0.01
	awl.height = 0.16
	awl.radial_segments = 5
	_mesh(awl, Landmarks._bone(), Transform3D(Basis(Vector3.FORWARD, PI * 0.5) * Basis(Vector3.RIGHT, 0.1), Vector3(-0.2, 0.012, 0.05)), root)
	return root


## A grave: a low mound of stones over the dead, red ochre dusted on it, an antler laid across.
func _burial(at: Vector3, yaw: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Burial"
	add_child(root)
	root.position = at
	root.rotation.y = yaw
	var earth := SphereMesh.new()
	earth.radius = 0.5
	earth.height = 0.4
	_mesh(earth, Graybox.mat(Color(0.3, 0.2, 0.15), 1.0), Transform3D(Basis().scaled(Vector3(1.0, 0.35, 2.0)), Vector3.ZERO), root)
	for k in 16:
		var u := _rng.randf_range(-0.9, 0.9)
		var v := _rng.randf_range(-0.42, 0.42)
		var sc := _rng.randf_range(0.1, 0.18)
		var y := 0.12 * (1.0 - u * u) * (1.0 - (v / 0.5) * (v / 0.5)) + sc * 0.2
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc * 1.2, sc * 0.7, sc)), Vector3(v, y, u))
		_mesh(CaveFormations.mesh(&"rubble", k), CaveMaterials.formation(), xf, root)
	var dust := CylinderMesh.new()
	dust.top_radius = 0.5
	dust.bottom_radius = 0.5
	dust.height = 0.01
	_mesh(dust, Landmarks._ochre(), Transform3D(Basis().scaled(Vector3(1.0, 1.0, 1.9)), Vector3(0, 0.18, 0)), root).transparency = 0.35
	var antler := BuildingVisuals.Acc.new()
	var bone := Landmarks._bone()
	var pts := [Vector3(-0.2, 0.3, -0.5), Vector3(-0.1, 0.32, -0.1), Vector3(0.0, 0.31, 0.3), Vector3(0.1, 0.3, 0.6)]
	for k in pts.size() - 1:
		antler.pole(0, bone, pts[k], pts[k + 1], 0.03 - k * 0.006, 0.026 - k * 0.006, 6, false)
	antler.pole(0, bone, pts[1], pts[1] + Vector3(0.22, 0.02, 0.05), 0.02, 0.006, 5, false)
	antler.pole(0, bone, pts[2], pts[2] + Vector3(-0.2, 0.02, 0.12), 0.018, 0.005, 5, false)
	_mesh(CaveFormations.acc_mesh(antler), null, Transform3D(), root)
	return root


## A painting: ochre and charcoal projected onto the wall at the bake's point (a decal follows the rock's relief).
func _painting(p: Dictionary) -> Node3D:
	var img: String = p.image
	var tex := load("res://assets/textures/cave/paintings/T_Painting_%s.png" % img) as Texture2D
	var d := Decal.new()
	d.name = "Painting_%s" % img
	var nrm := _v(p.normal).normalized()
	var x := Vector3.UP.cross(nrm)
	if x.length() < 0.2:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(nrm).normalized()
	var size := float(p.get("size", 2.0))
	var aspect := 1.0
	if tex:
		aspect = float(tex.get_height()) / float(tex.get_width())
		d.texture_albedo = tex
	# deep enough to hold on a wall that curves away under a 3 m picture (the bake picks flat panels, never planes)
	d.size = Vector3(size, 2.0, size * aspect)
	# the decal projects along its -y: y is the wall's normal; its +z is "down" in the picture
	d.transform = Transform3D(Basis(x, nrm, -z), _v(p.pos))
	d.normal_fade = 0.2
	d.upper_fade = 0.15
	d.lower_fade = 0.15
	d.albedo_mix = 1.0
	d.distance_fade_enabled = true
	d.distance_fade_begin = 40.0
	d.distance_fade_length = 10.0
	d.cull_mask = 1
	add_child(d)
	return d


func _bones(list: Array) -> Node3D:
	var mms: Array = []
	var by_variant: Dictionary = {}
	for p: Dictionary in list:
		var v := int(p.get("variant", 0)) % 4
		if not by_variant.has(v):
			by_variant[v] = []
		by_variant[v].append(p)
	var root := Node3D.new()
	root.name = "Bones"
	add_child(root)
	for v: int in by_variant:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _bone_mesh(v)
		mm.instance_count = by_variant[v].size()
		for i in by_variant[v].size():
			var p: Dictionary = by_variant[v][i]
			var sc := float(p.get("scale", 1.0))
			var tilt := Basis(Vector3.FORWARD, _rng.randf_range(-0.15, 0.15))
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, float(p.yaw)) * tilt.scaled(Vector3.ONE * sc), _v(p.pos) + Vector3.UP * 0.02))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = Landmarks._bone()
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
		mms.append(mmi)
	return root


static var _bone_cache: Dictionary = {}


## Long bone, rib, jaw-like, vertebra: lathed and bent, about life size for deer and bear.
static func _bone_mesh(v: int) -> Mesh:
	if _bone_cache.has(v):
		return _bone_cache[v]
	var acc := BuildingVisuals.Acc.new()
	var mat := Landmarks._bone()
	match v:
		0:  # femur: a shaft with knobbed ends
			acc.pole(0, mat, Vector3(-0.2, 0.03, 0), Vector3(0.2, 0.03, 0), 0.022, 0.02, 7, false)
			acc.pole(0, mat, Vector3(-0.24, 0.035, 0), Vector3(-0.19, 0.035, 0), 0.04, 0.03, 7, true)
			acc.pole(0, mat, Vector3(0.19, 0.035, 0.0), Vector3(0.24, 0.035, 0.01), 0.032, 0.042, 7, true)
		1:  # rib: a flat curve
			var prev := Vector3(-0.22, 0.01, 0)
			for k in range(1, 7):
				var t := k / 6.0
				var p := Vector3(-0.22 + t * 0.44, 0.012, sin(t * PI) * 0.12)
				acc.pole(0, mat, prev, p, 0.012, 0.01, 5, false)
				prev = p
		2:  # shorter limb bone
			acc.pole(0, mat, Vector3(-0.13, 0.025, 0), Vector3(0.13, 0.025, 0.02), 0.018, 0.016, 6, false)
			acc.pole(0, mat, Vector3(-0.16, 0.03, 0), Vector3(-0.12, 0.03, 0), 0.032, 0.026, 6, true)
			acc.pole(0, mat, Vector3(0.12, 0.028, 0.02), Vector3(0.16, 0.028, 0.02), 0.024, 0.03, 6, true)
		3:  # vertebra: a short spool with a spine
			acc.pole(0, mat, Vector3(0, 0.03, -0.03), Vector3(0, 0.03, 0.03), 0.035, 0.035, 8, true)
			acc.pole(0, mat, Vector3(0, 0.05, 0), Vector3(0.0, 0.11, -0.02), 0.012, 0.006, 5, false)
	_bone_cache[v] = CaveFormations.acc_mesh(acc)
	return _bone_cache[v]


## A cave bear's skull: long, domed brow, broad cheekbones, a heavy snout.
static func _skull_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 14
	var seg := 12
	var pts: Array[PackedVector3Array] = []
	for i in rings + 1:
		var t := float(i) / rings  # 0 back of the head → 1 nose
		var w := 0.13 * sin(PI * pow(t, 0.75)) * (1.0 - 0.45 * smoothstep(0.55, 1.0, t)) + 0.012
		var h := 0.11 * sin(PI * pow(t, 0.7)) * (1.0 - 0.55 * smoothstep(0.45, 1.0, t)) + 0.01
		var brow := 0.025 * exp(-pow((t - 0.42) / 0.12, 2.0))
		var ring := PackedVector3Array()
		for j in seg:
			var a := TAU * j / seg
			var y := sin(a) * (h + (brow if sin(a) > 0.0 else 0.0))
			if y < 0.0:
				y *= 0.55  # flat palate
			ring.append(Vector3(cos(a) * w * (1.0 + 0.15 * exp(-pow((t - 0.55) / 0.1, 2.0))), y + 0.07, -0.22 + t * 0.44))
		pts.append(ring)
	for i in rings:
		for j in seg:
			var j1 := (j + 1) % seg
			var quad := [pts[i][j], pts[i][j1], pts[i + 1][j1], pts[i + 1][j]]
			for tri: Array in [[0, 2, 1], [0, 3, 2]]:
				for k: int in tri:
					st.add_vertex(quad[k])
	st.generate_normals()
	return st.commit()


## A mammoth's tusk half out of the floor: a long tapering spiral of ivory.
static func _tusk_mesh() -> Mesh:
	var acc := BuildingVisuals.Acc.new()
	var mat := Landmarks._ivory()
	var prev := Vector3(-1.1, -0.05, 0)
	for k in range(1, 13):
		var t := k / 12.0
		var a := t * 2.0
		var p := Vector3(-1.1 + t * 2.0, 0.05 + sin(t * PI) * 0.35, sin(a) * 0.3 * t)
		acc.pole(0, mat, prev, p, lerpf(0.085, 0.02, t - 1.0 / 12.0), lerpf(0.085, 0.02, t), 8, false)
		prev = p
	return CaveFormations.acc_mesh(acc)


## A seam of workable stone in the rock: flint nodules, a soft red ochre pocket, a crust of calcite.
func _vein_mesh(kind: StringName) -> Mesh:
	var base := CaveFormations.mesh(&"rubble", {&"flint": 1, &"ochre": 2, &"calcite": 3}.get(kind, 0))
	var mat: Material
	match kind:
		&"flint":
			mat = Graybox.mat(Color(0.17, 0.18, 0.2), 0.3)
		&"ochre":
			mat = Graybox.mat(Color(0.5, 0.17, 0.07), 0.95)
		_:
			mat = Graybox.mat(Color(0.86, 0.83, 0.76), 0.25)
	var m := (base as ArrayMesh).duplicate() as ArrayMesh
	for s in m.get_surface_count():
		m.surface_set_material(s, mat)
	return m


func _torch_stub_mesh() -> Node3D:
	var root := Node3D.new()
	var acc := BuildingVisuals.Acc.new()
	acc.pole(0, BuildingVisuals.m_log(), Vector3(-0.25, 0.03, 0), Vector3(0.12, 0.035, 0), 0.025, 0.025, 6, true)
	acc.pole(0, Landmarks._char(), Vector3(0.12, 0.035, 0), Vector3(0.25, 0.04, 0), 0.04, 0.03, 6, true)
	acc.commit(root)
	return root


## The rope: tied round a block on the upper floor, over the lip, down the face, its tail lying at the foot.
func _rope(p: Dictionary) -> Node3D:
	var top := _v(p.top)
	var bottom := _v(p.bottom)
	# walk from the top toward the bottom until the floor drops: that is the lip of the step
	var lip := top
	var prev_f := top.y
	var steps := 40
	for k in range(1, steps + 1):
		var q := top.lerp(bottom, float(k) / steps)
		q.y = prev_f + 0.3
		var f := cave.floor_at(q)
		if is_nan(f) or f < prev_f - 0.8:
			break
		lip = Vector3(q.x, f, q.z)
		prev_f = f
	var away := Vector3(bottom.x - top.x, 0, bottom.z - top.z).normalized()
	var foot := lip + away * 0.35
	var fy := cave.floor_at(Vector3(foot.x, bottom.y + 0.4, foot.z))
	if is_nan(fy):
		fy = bottom.y
	var rope := CaveRope.new()
	add_child(rope)
	rope.setup(lip + away * 0.15, away, top.y, fy, lip - away * 0.6 + Vector3.UP * 0.05)
	var acc := BuildingVisuals.Acc.new()
	var mat := BuildingVisuals.m_leather()
	var anchor := top + Vector3.UP * 0.2
	var pts: Array[Vector3] = [anchor, lip + Vector3.UP * 0.06 - away * 0.05, lip + away * 0.06 + Vector3.DOWN * 0.15]
	var face_bottom := Vector3(lip.x, fy + 0.05, lip.z) + away * 0.22
	pts.append(face_bottom)
	pts.append(Vector3(foot.x, fy + 0.03, foot.z) + away * 0.6)
	for k in pts.size() - 1:
		acc.pole(0, mat, pts[k], pts[k + 1], 0.017, 0.017, 6, false)
	# the stake it is tied to
	acc.pole(0, BuildingVisuals.m_post(), top - away * 0.1 + Vector3.DOWN * 0.1, top - away * 0.1 + Vector3.UP * 0.55, 0.05, 0.04, 7, true)
	var root := Node3D.new()
	root.name = "RopeLook"
	add_child(root)
	acc.commit(root)
	root.set_meta("rope", rope)
	return root


# ---------------------------------------------------------------- water

func _water() -> void:
	var raw := UndergroundCave._read_packed(cave.def.bake_dir.path_join("water.bin"))
	if raw.size() < 12:
		return
	var nv := raw.decode_u32(4)
	var ni := raw.decode_u32(8)
	if nv == 0 or ni == 0:  # a dry cave (Kharum)
		return
	var o := 12
	var verts := raw.slice(o, o + nv * 12).to_vector3_array()
	o += nv * 12
	var cols := raw.slice(o, o + nv * 16).to_color_array()
	o += nv * 16
	var idx := raw.slice(o, o + ni * 4).to_int32_array()
	var normals := PackedVector3Array()
	normals.resize(nv)
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_water_mat = CaveMaterials.water().duplicate() as ShaderMaterial
	var falls := []
	for f: Dictionary in cave.meta.falls:
		var b := _v(f.bottom)
		falls.append(Vector4(b.x, b.z, 3.5, 1.0))
	while falls.size() < 2:
		falls.append(Vector4.ZERO)
	_water_mat.set_shader_parameter("falls", falls)
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = mesh
	mi.material_override = _water_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	for w: Dictionary in cave.meta.water:
		for r: String in w.rooms:
			_own(r, mi)
			break


func _falls() -> void:
	for f: Dictionary in cave.meta.falls:
		var lip := _v(f.lip)
		var dir := Vector3(float(f.dir[0]), 0, float(f.dir[1])).normalized()
		var bottom_y := float(f.bottom[1])
		var across := Vector3.UP.cross(dir).normalized()
		var pts := PackedVector3Array()
		var widths := PackedFloat32Array()
		var v0 := 1.4  # m/s over the lip
		var t := 0.0
		while true:
			var p := lip + dir * (v0 * t) + Vector3.DOWN * (4.9 * t * t)
			pts.append(p)
			widths.append(float(f.width) * (1.0 + t * 0.35))
			if p.y <= bottom_y:
				break
			t += 0.06
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var total := 0.0
		var dist := PackedFloat32Array([0.0])
		for i in range(1, pts.size()):
			total += pts[i].distance_to(pts[i - 1])
			dist.append(total)
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var wa := across * widths[i] * 0.5
			var wb := across * widths[i + 1] * 0.5
			var va := dist[i] / total
			var vb := dist[i + 1] / total
			for vv: Array in [[a - wa, 0.0, va], [a + wa, 1.0, va], [b - wb, 0.0, vb], [b - wb, 0.0, vb], [a + wa, 1.0, va], [b + wb, 1.0, vb]]:
				st.set_uv(Vector2(vv[1], vv[2]))
				st.set_normal(-dir)
				st.add_vertex(vv[0])
		var m := ShaderMaterial.new()
		m.shader = preload("res://world/shaders/falling_water.gdshader")
		m.set_shader_parameter("noise_tex", CaveMaterials.noise_texture())
		m.set_shader_parameter("speed", 4.0)
		m.set_shader_parameter("whiteness", 0.8)
		m.set_shader_parameter("length_m", total)
		m.set_shader_parameter("glow", 0.0)  # in the dark it shines only where a light finds it
		var mi := MeshInstance3D.new()
		mi.name = "Fall_%s" % f.id
		mi.mesh = st.commit()
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_own(_room_of(Vector3(lip.x, bottom_y + 2.0, lip.z) + dir * 1.5), mi)
		# spray at the foot: a faint drift of droplets, only near
		var mist := GPUParticles3D.new()
		mist.name = "Spray_%s" % f.id
		mist.amount = 40
		mist.lifetime = 2.2
		mist.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 5, 8))
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(float(f.width) * 0.6, 0.1, 0.6)
		pm.direction = Vector3.UP
		pm.spread = 50.0
		pm.initial_velocity_min = 0.4
		pm.initial_velocity_max = 1.1
		pm.gravity = Vector3(0, -0.4, 0)
		pm.damping_min = 0.6
		pm.damping_max = 1.0
		pm.scale_min = 0.6
		pm.scale_max = 1.4
		mist.process_material = pm
		var quad := QuadMesh.new()
		quad.size = Vector2(0.5, 0.5)
		var qm := StandardMaterial3D.new()
		qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		qm.albedo_color = Color(0.8, 0.85, 0.85, 0.06)
		qm.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		qm.albedo_texture = CaveMaterials.puff_texture()
		qm.proximity_fade_enabled = true
		qm.proximity_fade_distance = 0.3
		quad.material = qm
		mist.draw_pass_1 = quad
		mist.visibility_range_end = 30.0
		add_child(mist)
		mist.global_position = Vector3(pts[-1].x, bottom_y + 0.15, pts[-1].z)
		_own(_room_of(mist.global_position + Vector3.UP), mist)


# ---------------------------------------------------------------- light

func _lights() -> void:
	for L: Dictionary in cave.meta.lights:
		match String(L.type):
			"skylight":
				_skylight(L)
			"mouth":
				var o := OmniLight3D.new()
				o.name = "MouthGlow_%s" % L.room
				o.omni_range = 11.0
				o.omni_attenuation = 1.4
				o.light_color = Color(0.75, 0.8, 0.88)
				o.light_energy = 0.0
				o.shadow_enabled = false
				o.light_specular = 0.15
				o.light_cull_mask = 1 | SUNLESS_LAYER | Gore.BODY_LAYER
				add_child(o)
				o.global_position = _v(L.pos)
				_mouth_lights.append(o)
				_own(String(L.room), o)


## What the cave holds is never lit by the sun or the moon: they light the hillside, and down here only the rock's
## shadow would keep them off, which the shadow map cannot do under fifty metres of hill (the lake and the fall shone
## in the dark of the great hall at noon). Their light comes in only as the shaft, the mouths' glow and the bounce.
const SUNLESS_LAYER := 1 << 10

static func _out_of_the_sun(root: Node) -> void:
	for n: Node in root.find_children("*", "VisualInstance3D", true, false):
		if n is Light3D or n is ReflectionProbe or n is Decal:
			continue
		(n as VisualInstance3D).layers = SUNLESS_LAYER


## The dark of each room: an interior probe over it, so what stands inside (props, water, animals, the hands, the
## dust) takes no light from the sky, while the world seen out of a mouth keeps its own daylight. The rock shades
## itself from the bake already. The mouths and the chimney, which see the sky, have none. The probe renders nothing
## (cull mask 0): only its ambient is wanted.
const ROOM_DARK := Color(0.012, 0.011, 0.010)

func _darkness() -> void:
	for r: Dictionary in cave.meta.rooms:
		if String(r.zone) == "entrance" or String(r.kind) == "shaft":
			continue
		var bb: Array = r.aabb
		var lo := Vector3(float(bb[0]), float(bb[1]), float(bb[2]))
		var hi := Vector3(float(bb[3]), float(bb[4]), float(bb[5]))
		var probe := ReflectionProbe.new()
		probe.name = "Dark_%s" % r.id
		probe.interior = true
		probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		probe.ambient_color = ROOM_DARK
		probe.ambient_color_energy = 1.0
		probe.cull_mask = 0
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.blend_distance = 1.5
		probe.size = hi - lo + Vector3.ONE * 2.0
		add_child(probe)
		probe.global_position = (lo + hi) * 0.5
		_own(String(r.id), probe)


## The beam starts this far up inside the chimney, so its top end is hidden in the rock, not cut off in the air.
const SHAFT_UP := 10.0
const BOUNCE := 2.5  # the daylight bounced off the floor under the chimney (subtle: the near walls read, no more)

## Daylight down the chimney: a soft spotlight onto the floor below (the sun's own beam where it reaches, through the
## rock shader), the bounce off that floor, and a faint shaft in the dusty air.
func _skylight(L: Dictionary) -> void:
	var top := _v(L.top)
	var bottom := _v(L.bottom)
	var floor_y := float(L.floor)
	var foot := Vector3(bottom.x, floor_y, bottom.z)
	var spot := SpotLight3D.new()
	spot.name = "SkySpot"
	spot.light_color = Color(0.92, 0.94, 1.0)
	spot.spot_range = top.y - floor_y + 6.0
	spot.spot_angle = 9.0
	spot.spot_attenuation = 0.4
	spot.spot_angle_attenuation = 2.0
	spot.shadow_enabled = true
	spot.light_energy = 0.0
	add_child(spot)
	spot.global_position = Vector3(bottom.x, bottom.y + 6.0, bottom.z) + (top - bottom).normalized() * 6.0
	spot.look_at(foot, Vector3.RIGHT)
	# The daylight that lands on the floor and the lake goes up again: a soft fill that finds the near walls and the
	# roof round the chimney, so the hall shows its size by day, and fades out before the far walls. Shadowed, or it
	# would shine through the rock into the passages beyond.
	var bounce := OmniLight3D.new()
	bounce.name = "SkyBounce"
	bounce.omni_range = 26.0
	bounce.omni_attenuation = 0.9
	bounce.light_color = Color(0.82, 0.84, 0.86)  # the sky's light off wet limestone: neutral, a little cool
	bounce.light_energy = 0.0
	bounce.light_specular = 0.05
	bounce.shadow_enabled = true
	bounce.shadow_bias = 0.15
	add_child(bounce)
	bounce.global_position = foot + Vector3.UP * 2.5
	# the shaft: a tall cone from the chimney's foot to the floor
	var cone := CylinderMesh.new()
	var radius := float(L.radius)
	cone.top_radius = radius * 0.8
	cone.bottom_radius = radius * 1.6
	cone.height = bottom.y - floor_y + SHAFT_UP
	cone.radial_segments = 20
	cone.cap_top = false
	cone.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.name = "Shaft"
	mi.mesh = cone
	var mat := CaveMaterials.shaft().duplicate() as ShaderMaterial
	mat.set_shader_parameter("top_y", bottom.y + SHAFT_UP)
	mat.set_shader_parameter("bottom_y", floor_y)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = Vector3((bottom.x + foot.x) * 0.5, (bottom.y + SHAFT_UP + floor_y) * 0.5, (bottom.z + foot.z) * 0.5)
	_shafts.append([mi, spot, bounce, mat])
	var room := _room_of(foot + Vector3.UP * 2.0)
	for n: Node3D in [mi, spot, bounce]:
		_own(room, n)


func _process(delta: float) -> void:
	_resident_t -= delta
	if _resident_t <= 0.0:
		_resident_t = 5.0
		_spawn_residents()
	_light_t -= delta
	if _light_t > 0.0:
		return
	_light_t = 0.25
	var dn := world.day_night
	if dn == null:
		return
	var day := dn.daylight
	var cloud := dn.cloud_cover
	for s: Array in _shafts:
		var e := day * (1.0 - 0.6 * cloud)
		(s[1] as SpotLight3D).light_energy = 5.0 * e
		(s[2] as OmniLight3D).light_energy = BOUNCE * e
		(s[3] as ShaderMaterial).set_shader_parameter("intensity", e * (1.0 - 0.5 * cloud))
	for o in _mouth_lights:
		o.light_energy = 0.55 * day * (1.0 - 0.3 * cloud) + 0.03
	if OS.get_environment("WILD_CAVE_DEBUG") != "":
		for s: Array in _shafts:
			print("CAVE_SHAFT day=%.2f spot_e=%.2f spot_vis=%s cone_vis=%s at=%s" % [day, (s[1] as SpotLight3D).light_energy,
				(s[1] as Node3D).is_visible_in_tree(), (s[0] as Node3D).is_visible_in_tree(), (s[1] as Node3D).global_position.snappedf(0.1)])
	if _water_mat:
		var sky := 0.0
		for s: Array in _shafts:
			sky = maxf(sky, (s[1] as SpotLight3D).light_energy / 5.0)
		_water_mat.set_shader_parameter("sky_light", sky)
