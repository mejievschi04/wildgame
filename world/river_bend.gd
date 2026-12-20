extends RefCounted
## Each bend uses signed lateral distances. Negative points at the cut bank.
const Layout := preload("res://world/world_layout.gd")
const REVISION := 4
const VALLEY_RADIUS := 160.0
var middle: float
var span: float
var scale_x: float
var rocks: Array[Vector3]
var western: bool


func _init(z: float, length_z: float, width_scale: float, stones: Array[Vector3], west := false) -> void:
	middle = z
	span = length_z
	scale_x = width_scale
	rocks = stones
	western = west


func weight(z: float) -> float:
	var t := absf(z - middle) / span
	if western:
		# Keep the valley_brook confluence at its original level.
		return smoothstep(13.0, 41.0, absf(z + 772.0)) * smoothstep(-848.0, -738.0, z) * (1.0 - smoothstep(-568.0, -448.0, z))
	return 1.0 - smoothstep(0.38, 1.0, t)


func near_rocks(z: float, margin: float) -> bool:
	for rock in rocks:
		if absf(z - rock.x) < margin:
			return true
	return false


func start_z(river: Dictionary) -> float:
	# Leave the large lake and its approaches on MainRiver intact.
	return 285.0 if river.name == "MainRiver" else float(river.points[0][0]) + 600.0


func shape(river: Dictionary, heights: PackedFloat32Array, n: int, cell: float, half: float) -> void:
	var start := start_z(river)
	for iz in range(ceili((start + half) / cell), floori((4000.0 + half) / cell)):
		var z := iz * cell - half
		var cx := Layout.river_x(river, z)
		var center := roundi((cx + half) / cell)
		var radius := ceili(24.0 * absf(scale_x) / cell)
		var w := weight(z)
		if not western and w > 0.0:
			_valley_sides(heights, iz * n, center, cell, cx + half, z, w)
		var reach := smoothstep(start, start + 90.0, z) * (1.0 - smoothstep(3900.0, 4000.0, z))
		var pool := 0.45 * sin(z * 0.033 + cx * 0.014) + 0.22 * sin(z * 0.073)
		for ix in range(center - radius, center + radius + 1):
			var d := (ix * cell - half - cx) / scale_x
			var i := iz * n + ix
			# Low submerged riffles and pools. Preserve shallow crossings and the shore.
			var bed := heights[i]
			var submerged := smoothstep(1.15, 1.62, -bed) * (1.0 - smoothstep(5.0, 11.0, absf(d)))
			if absf(z - middle) > span:
				var fade := smoothstep(span, span + 60.0, absf(z - middle))
				heights[i] += pool * submerged * reach * fade
			elif w > 0.0:
				var blend := w * (1.0 - smoothstep(16.0, 23.0, absf(d)))
				heights[i] = lerpf(bed, _profile(d, z), blend)


## The open eastern valley has low braided terraces. The tighter central
## valley has one pronounced spur with a saddle above the outside bank.
func _valley_sides(heights: PackedFloat32Array, row: int, center: int, cell: float, axis: float, z: float, w: float) -> void:
	var reach := ceili(VALLEY_RADIUS / cell)
	var t := z - middle
	var broad := scale_x < 1.2
	for ix in range(center - reach, center + reach + 1):
		var offset := ix * cell - axis
		var d := absf(offset)
		var ground := heights[row + ix]
		if d < 33.0 or d >= VALLEY_RADIUS or ground < 0.75:
			continue
		var fade := smoothstep(33.0, 57.0, d) * (1.0 - smoothstep(118.0, VALLEY_RADIUS, d))
		var along := t + signf(offset) * 0.53 * d
		var lift: float
		if broad:
			var ledge := d + 8.0 * sin(along * 0.043) + 3.0 * sin(t * 0.085)
			lift = 3.4 * smoothstep(43.0, 61.0, ledge) + 4.6 * smoothstep(78.0, 108.0, ledge)
			lift *= 0.68 + 0.32 * cos(along * 0.037)
		else:
			var spur := 1.0 - smoothstep(0.0, 67.0, absf(along - 17.0 * sin(d * 0.05)))
			lift = (3.5 + spur * (16.0 if offset < 0.0 else 7.0)) * smoothstep(35.0, 97.0, d)
		heights[row + ix] += w * fade * lift * smoothstep(0.75, 2.0, ground)


func _profile(d: float, z: float) -> float:
	var bend := sin(z * 0.057) + 0.42 * sin(z * 0.19)
	var pool := 0.5 + 0.5 * cos((z - middle - 2.0) * 0.061)
	var deep := -2.1 - 0.95 * pool
	var floor_y := lerpf(deep, -1.18 + 0.22 * bend, smoothstep(-8.0, 1.0, d))
	var outer := lerpf(1.65, floor_y, smoothstep(-18.5 + bend, -9.0 + bend, d))
	var bar := 0.34 + 0.13 * sin(z * 0.107) + 0.065 * sin(d * 1.6 + z * 0.36)
	var inner := lerpf(floor_y, bar, smoothstep(-0.5 + bend, 10.0 + 2.0 * bend, d))
	return (outer if d < -6.0 else inner) + 0.65 * smoothstep(12.0, 21.0, d)


func current(base: Vector2, d: float, z: float) -> Vector2:
	d /= scale_x
	var core := exp(-pow((d + 6.5) / 7.5, 2.0))
	var velocity := base.normalized() * (0.28 + 1.62 * core)
	for rock: Vector3 in rocks:
		var side := d - rock.y
		var along := z - rock.x
		if absf(along) > 9.0 or absf(side) > 5.0:
			continue
		velocity.x += signf(scale_x) * 0.52 * tanh(side) * exp(-0.16 * (side * side + (along + 1.5) ** 2))
		velocity *= 1.0 - 0.72 * exp(-0.55 * side * side - 0.09 * (along - 2.0) ** 2)
	return base.lerp(velocity, weight(z))


func foam(d: float, z: float) -> float:
	d /= scale_x
	var wake := 0.0
	for rock: Vector3 in rocks:
		var along := z - rock.x
		if along < -2.5 or along > 10.0:
			continue
		var side := absf(d - rock.y)
		var rim := absf(Vector2(side, minf(along, 0.0)).length() - rock.z + maxf(along, 0.0) * 0.12)
		var trail := 1.0 - smoothstep(-0.5, 4.0 + rock.z * 1.7, along)
		wake = maxf(wake, (1.0 - smoothstep(0.12, 0.95, rim)) * trail)
	return wake


func dress(world: Node3D, center_x: Callable) -> void:
	for i in rocks.size():
		var rock: Vector3 = rocks[i]
		var mesh := AssetLib.mesh(AssetLib.ROCKS[&"medium"][i])
		var bounds := mesh.get_aabb()
		var size := Vector3(2.0, 2.35, 1.85) * rock.z
		var body := StaticBody3D.new()
		var x := float(center_x.call(rock.x)) + rock.y * scale_x
		body.position = Vector3(x, -rock.z * 0.46, rock.x)
		body.rotation.y = i * 2.4
		var model := MeshInstance3D.new()
		model.mesh = mesh
		model.scale = size / bounds.size
		model.position = -bounds.get_center() * model.scale
		model.visibility_range_end = 450.0
		body.add_child(model)
		var collider := CollisionShape3D.new()
		var hull := ConvexPolygonShape3D.new()
		var points := mesh.create_convex_shape(true, true).points
		for j in points.size():
			points[j] = model.transform * points[j]
		hull.points = points
		collider.shape = hull
		body.add_child(collider)
		world.add_child(body)
	_gravel(world, center_x)


func _gravel(world: Node3D, center_x: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 27061 + int(middle)
	for path: String in AssetLib.ROCKS[&"small"]:
		var batch := MultiMesh.new()
		batch.mesh = AssetLib.coarse_mesh(path, 120)
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.instance_count = 320
		var bounds := batch.mesh.get_aabb()
		var count := 0
		for i in batch.instance_count:
			var z := rng.randf_range(middle - span * 0.67, middle + span * 0.67)
			var d := clampf(rng.randfn(9.5 + 2.0 * sin(z * 0.16), 2.4), 4.0, 16.0)
			var x := float(center_x.call(z)) + d * scale_x
			var y: float = world.height_at(x, z)
			if y < -0.6 or y > 0.68:
				continue
			var width := rng.randf_range(0.07, 0.32) * (1.2 - 0.04 * d)
			var scale := Vector3(1.0, rng.randf_range(0.33, 0.7), 0.8) * width / bounds.size
			var basis := Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled_local(scale)
			batch.set_instance_transform(count, Transform3D(basis, Vector3(x, y, z) - basis * bounds.get_center()))
			count += 1
		batch.visible_instance_count = count
		var group := MultiMeshInstance3D.new()
		group.multimesh = batch
		group.visibility_range_end = 220.0
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(group)
