class_name Gore
extends RefCounted
## Blood (toggle: Settings → Игра → «Кровь и расчленение»).
##
## A hit throws a short spray of streaks. The ones that fall land as stains. A wound that keeps
## bleeding drips where the body is, and a running body flicks those drops into smears. Fresh blood
## is dark red and wet. It dries browner. On snow it stays red, because cold blood does not turn brown.

static var _bead: SphereMesh
static var _drop_mat: StandardMaterial3D
static var _stains: Array = []  # [kind][variant] of Texture2D. 0 drip, 1 spatter, 2 pool.


## Living bodies draw on their own visual layer: a pool or a footprint is a decal for the ground (layer 1), and without
## this whoever lay in one came out painted red all over.
const BODY_LAYER := 1 << 9


static func own_layer(model: Node3D) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.layers = BODY_LAYER


static func enabled() -> bool:
	return bool(Settings.get_value("gameplay", "gore"))


static func _drop_material() -> StandardMaterial3D:
	if _drop_mat == null:
		_drop_mat = StandardMaterial3D.new()
		_drop_mat.albedo_color = Color(0.72, 0.015, 0.018)
		_drop_mat.roughness = 0.32
		_drop_mat.clearcoat_enabled = true
		_drop_mat.clearcoat = 0.4
		_drop_mat.clearcoat_roughness = 0.2
	return _drop_mat


static func _bead_mesh() -> SphereMesh:
	if _bead == null:
		_bead = SphereMesh.new()
		# Fat enough to read at a few metres, long enough to read as a streak in flight.
		_bead.radius = 0.013
		_bead.height = 0.1
		_bead.radial_segments = 6
		_bead.rings = 3
	return _bead


## Spray of streaks from a wound. A one-shot hit also drops stains where the streaks land.
## A lasting spurt (a stump) keeps dripping onto the ground under it.
static func burst(parent: Node, pos: Vector3, dir: Vector3, amount: int = 24, duration: float = 0.0) -> CPUParticles3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var p := CPUParticles3D.new()
	p.one_shot = duration <= 0.0
	p.explosiveness = 0.85 if p.one_shot else 0.15
	p.amount = amount if enabled() else maxi(amount / 6, 2)
	p.lifetime = 0.85 if p.one_shot else 0.42
	var lift := 0.2 if dir.y > 0.65 else 0.65
	var spray_dir := dir
	if spray_dir.length() < 0.01:
		spray_dir = Vector3.UP
	p.direction = (spray_dir.normalized() + Vector3.UP * lift).normalized()
	# A hit throws a fan that clears the body. A stump only pulses.
	p.spread = 14.0 if duration > 0.0 else 42.0
	p.initial_velocity_min = 2.2 if duration > 0.0 else 4.2
	p.initial_velocity_max = 4.2 if duration > 0.0 else 8.6
	p.gravity = Vector3(0, -12.0, 0)
	p.damping_min = 1.6 if duration > 0.0 else 0.2
	p.damping_max = 2.6 if duration > 0.0 else 0.55
	p.scale_amount_min = 0.4 if duration > 0.0 else 0.55
	p.scale_amount_max = 0.9 if duration > 0.0 else 1.35
	p.particle_flag_align_y = true
	p.local_coords = true
	p.visibility_aabb = AABB(Vector3(-8, -8, -8), Vector3(16, 16, 16))
	p.mesh = _bead_mesh()
	p.material_override = _drop_material()
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	var life := p.lifetime + (duration if duration > 0.0 else 0.0) + 0.6
	if duration > 0.0:
		_after(p, duration, p.set.bind("emitting", false))
		if enabled():
			var drip := Timer.new()
			drip.wait_time = 0.34
			drip.timeout.connect(func() -> void:
				if not is_instance_valid(p) or not p.emitting:
					return
				var w := _as_world(p)
				var jitter := Vector3(randf_range(-0.06, 0.06), 0.0, randf_range(-0.06, 0.06))
				Gore.decal(w, p.global_position + jitter, randf_range(0.06, 0.13)))
			p.add_child(drip)
			drip.start()
	elif enabled():
		_throw_drops(_as_world(parent), pos, p.direction, clampi(amount / 2, 5, 12))
	_after(p, life, p.queue_free)
	return p


## A handful of drops with weight. Each one that meets the ground leaves a stain the size of its fall.
static func _throw_drops(world: Node3D, pos: Vector3, dir: Vector3, count: int) -> void:
	if world == null:
		return
	var spray := Spray.new()
	spray.world = world
	spray.launch(pos, dir, count)
	world.add_child(spray)


class Spray extends Node3D:
	var world: Node3D
	var drops: Array[Dictionary] = []

	func launch(pos: Vector3, dir: Vector3, count: int) -> void:
		var base := dir if dir.length() > 0.01 else Vector3.FORWARD
		base = base.normalized()
		for i in count:
			var d := base.rotated(Vector3.UP, randf_range(-0.7, 0.7))
			d = (d + Vector3.UP * randf_range(0.2, 0.85)).normalized()
			drops.append({"p": pos, "v": d * randf_range(4.0, 8.4), "t": 0.0})

	func _physics_process(delta: float) -> void:
		if world == null or not is_instance_valid(world):
			queue_free()
			return
		var i := drops.size()
		while i > 0:
			i -= 1
			var drop: Dictionary = drops[i]
			var v: Vector3 = drop.v
			var at: Vector3 = drop.p
			v.y -= 11.0 * delta
			var drag := clampf(0.6 * delta, 0.0, 0.2)
			v.x *= 1.0 - drag
			v.z *= 1.0 - drag
			at += v * delta
			drop.t = float(drop.t) + delta
			var ground := Gore._surface(world, at)
			if at.y <= ground + 0.03 or float(drop.t) > 1.5:
				if at.y <= ground + 0.6:
					var flat := Vector3(v.x, 0.0, v.z)
					var along := Vector3.ZERO
					if flat.length() > 1.5:
						along = flat.normalized() * clampf(flat.length() / 2.2, 1.15, 2.2)
					Gore.decal(world, Vector3(at.x, ground, at.z), clampf(0.05 + v.length() * 0.011, 0.05, 0.2), along)
				drops.remove_at(i)
			else:
				drop.p = at
				drop.v = v
				drops[i] = drop
		if drops.is_empty():
			queue_free()


## Blood on the ground. `along` smears it: length above 1 stretches the stain in that direction.
static func decal(world: Node3D, pos: Vector3, size: float = 0.6, along: Vector3 = Vector3.ZERO) -> Decal:
	if world == null or not enabled() or not world.is_inside_tree():
		return null
	var h := pos.y
	var n := Vector3.UP
	if world.has_method("height_at"):
		h = world.height_at(pos.x, pos.z)
	if h < ForestWorld.WATER_LEVEL + 0.08:
		return null  # it disperses. A stain on the river bed would show through the water.
	if world.has_method("normal_at"):
		n = world.normal_at(pos.x, pos.z)
	var snow := ForestWorld.cold_at(pos.x, pos.z) > 0.35
	if snow:
		size *= 1.22  # it soaks outward instead of beading
	size *= randf_range(0.88, 1.12)
	var d := Stain.new()
	d.texture_albedo = _stain_tex(size)
	var flat := Vector3(along.x, 0.0, along.z)
	var stretch := 1.0 if flat.length() < 0.4 else clampf(flat.length(), 1.15, 2.5)
	d.size = Vector3(size * stretch, 0.5, size)
	# Mid crimson. Near-pure red clips to orange under the grade; a very dark red turns brown in grass.
	# On snow the white must not mix in, or the stain goes pink.
	var wet := Color(0.48, 0.012, 0.018, 0.98) if snow else Color(0.66, 0.016, 0.02, 0.94)
	var dry := Color(0.36, 0.014, 0.018, 0.9) if snow else Color(0.34, 0.04, 0.03, 0.72)
	d.wet = wet
	d.dry = dry
	d.modulate = wet
	d.albedo_mix = 0.98 if snow else 0.84
	d.normal_fade = 0.0
	d.upper_fade = 0.0
	d.cull_mask = 1
	d.lower_fade = 0.0
	d.distance_fade_enabled = true
	d.distance_fade_begin = 36.0
	d.distance_fade_length = 14.0
	world.add_child(d)
	var y := n.normalized()
	var x := flat if flat.length() > 0.2 else y.cross(Vector3.FORWARD)
	if x.length() < 0.08:
		x = y.cross(Vector3.RIGHT)
	x = (x - y * x.dot(y)).normalized()
	var spin := randf_range(-0.2, 0.2) if flat.length() > 0.2 else randf() * TAU
	x = x.rotated(y, spin)
	var z := x.cross(y).normalized()
	d.global_transform = Transform3D(Basis(x, y, z), Vector3(pos.x, h, pos.z) + y * 0.08)
	d.add_to_group("blood")
	var stains := world.get_tree().get_nodes_in_group("blood")
	while stains.size() > 96:
		var old := stains.pop_front() as Node
		if old and old != d:
			old.queue_free()
	return d


class Stain extends Decal:
	var wet := Color(0.7, 0.03, 0.028, 0.9)
	var dry := Color(0.3, 0.055, 0.038, 0.58)
	var age := 0.0

	var _tick := 0.2  # the fresh colour is written on the first step, then a few times a second while it dries

	func _process(delta: float) -> void:
		age += delta
		if age > 900.0:
			queue_free()
			return
		if age >= 110.0:
			return
		_tick += delta
		if _tick < 0.2:
			return
		_tick = 0.0
		modulate = wet.lerp(dry, smoothstep(14.0, 100.0, age))


static func _stain_tex(size: float) -> Texture2D:
	if _stains.is_empty():
		for kind in 3:
			var row: Array[Texture2D] = []
			for v in 3:
				row.append(_paint(kind, v))
			_stains.append(row)
	var kind := 0 if size < 0.14 else (1 if size < 0.5 else 2)
	var row: Array = _stains[kind]
	return row[randi() % row.size()]


## White-to-dark coverage. The center is thicker, so it reads darker. The edge feathers.
static func _paint(kind: int, variant: int) -> Texture2D:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 100 + kind * 50 + variant * 13
	var center := Vector2(64.0 + rng.randf_range(-4, 4), 64.0 + rng.randf_range(-4, 4))
	var radii := PackedFloat32Array([13.0, 20.0, 36.0])
	var base_r := radii[kind]
	var spine_counts := PackedInt32Array([3, 8, 5])
	var spines: Array[Dictionary] = []
	for i in spine_counts[kind]:
		spines.append({
			"a": rng.randf() * TAU,
			"len": rng.randf_range(base_r * 0.55, base_r * (1.9 if kind == 1 else 1.2)),
			"w": rng.randf_range(1.1, 2.8 if kind != 2 else 4.0),
		})
	var sat_counts := PackedInt32Array([4, 12, 8])
	var sats: Array[Array] = []
	for i in sat_counts[kind]:
		var a := rng.randf() * TAU
		var dist := rng.randf_range(base_r * 0.75, base_r * (1.85 if kind == 1 else 1.35))
		sats.append([center + Vector2(cos(a), sin(a)) * dist, rng.randf_range(0.9, 3.2)])
	for y in 128:
		for x in 128:
			var q := Vector2(x + 0.5, y + 0.5)
			var off := q - center
			var ang := atan2(off.y, off.x)
			var warp := 0.8 + 0.14 * sin(ang * 3.0 + float(variant) * 1.7) + 0.07 * sin(ang * 7.0 + float(variant))
			var core := clampf(1.0 - off.length() / (base_r * warp), 0.0, 1.0)
			core = core * core * (3.0 - 2.0 * core)
			var arm := 0.0
			for s: Dictionary in spines:
				var spine_dir := Vector2(cos(s.a), sin(s.a))
				var t := clampf(off.dot(spine_dir), 0.0, float(s.len))
				var side := (off - spine_dir * t).length()
				arm = maxf(arm, clampf(1.0 - side / float(s.w), 0.0, 1.0) * clampf(1.0 - t / float(s.len), 0.0, 1.0))
			var spec := 0.0
			for b: Array in sats:
				spec = maxf(spec, clampf(1.0 - q.distance_to(b[0]) / float(b[1]), 0.0, 1.0))
			var a := maxf(core, maxf(arm * 0.92, spec))
			if a < 0.035:
				continue
			var thick := clampf(core, 0.0, 1.0)
			var shade := lerpf(1.0, 0.84, thick * thick)
			img.set_pixel(x, y, Color(shade, shade, shade, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _surface(world: Node3D, pos: Vector3) -> float:
	if world != null and world.has_method("height_at"):
		return world.height_at(pos.x, pos.z)
	return pos.y


static func _as_world(node: Node) -> Node3D:
	var n := node
	while n:
		if n is ForestWorld:
			return n
		n = n.get_parent()
	return node as Node3D


## Calls `cb` after `seconds`, owned by `node` (freed together, never calls into a freed object).
static func _after(node: Node, seconds: float, cb: Callable) -> void:
	var t := Timer.new()
	t.one_shot = true
	t.wait_time = seconds
	t.autostart = true
	t.timeout.connect(cb)
	node.add_child(t)


## Flesh cap + pulsing spurt at a severed joint, following the (parent) bone.
static func stump(skel: Skeleton3D, parent_bone: String, joint_local: Vector3, radius: float, fresh := true) -> void:
	var att := BoneAttachment3D.new()
	att.bone_name = parent_bone
	skel.add_child(att)
	var cap := MeshInstance3D.new()
	cap.mesh = Graybox.sphere(1.0, 10)
	cap.scale = Vector3(radius, radius * 0.45, radius)
	cap.position = joint_local
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.03, 0.025)
	m.roughness = 0.42
	m.clearcoat_enabled = true
	m.clearcoat = 0.35
	m.clearcoat_roughness = 0.25
	cap.material_override = m
	att.add_child(cap)
	if fresh and enabled():
		var spurt := burst(att, att.global_position, Vector3.UP, 8, 3.5)
		if spurt:
			spurt.position = joint_local


## Detached part: rigid body with the rest-pose mesh placed at the bone's current pose.
static func spawn_part(world: ForestWorld, path: String, xform: Transform3D, impulse: Vector3) -> RigidBody3D:
	if not ResourceLoader.exists(path):
		return null
	var body := RigidBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 1
	body.mass = 4.0
	body.add_to_group("severed")
	var mesh := AssetLib.instance(path)
	body.add_child(mesh)
	var box := AssetLib.aabb(mesh)
	var center := box.position + box.size * 0.5
	mesh.position = -center
	Graybox.add_shape(body, Graybox.box_shape(box.size.max(Vector3(0.08, 0.08, 0.08)) * 0.9))
	world.add_child(body)
	body.global_transform = Transform3D(xform.basis, xform * center)
	body.apply_central_impulse(impulse)
	body.apply_torque_impulse(Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 0.6)
	burst(body, body.global_position, Vector3.DOWN, 10, 1.2)
	decal(world, body.global_position, 0.55)
	_after(body, 1200.0, body.queue_free)
	return body
