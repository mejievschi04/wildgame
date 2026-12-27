class_name WildPlants
extends RefCounted
## Wild plants gathered by hand (resource_nodes.json): a stand of wild emmer, wild carrot with its lace-white
## umbels, yarrow, blue-flowered flax, a reed bed with brown cattail heads, a wet clay bank.
## Each plant is a pair of crossed cards cut from a sheet of four (tools/blender/plant_cards.py), one mesh per stand,
## swaying with the rest of the foliage.

# how many plants, the radius of the stand, the lowest and highest plant (m), how far the tops travel in the wind
const STANDS := {
	&"wild_grain": ["grain", 24, 0.55, 0.72, 1.0, 0.16],
	&"wild_carrot": ["carrot", 9, 0.42, 0.6, 0.86, 0.09],
	&"herbs": ["yarrow", 11, 0.38, 0.44, 0.66, 0.07],
	&"flax": ["flax", 17, 0.5, 0.58, 0.82, 0.14],
	&"reeds": ["reeds", 13, 0.55, 1.6, 2.3, 0.2],
}
const COLUMNS := 4

static var _mats: Dictionary = {}
static var _clay_mat: StandardMaterial3D


static func build(kind: StringName, parent: Node3D, seed: int, s: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var mi := MeshInstance3D.new()
	if kind == &"clay":
		mi.mesh = _clay_bank(rng, s)
	else:
		mi.mesh = _stand(STANDS[kind], rng, s)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


## Plants of a garden bed (FarmPlot), a few at each spot. A young plant shows only the lower part of its sheet, before the
## ears and the flowers; `tint` is what the season does to it.
static func crop(sheet: String, spots: PackedVector3Array, height: float, shown: float, tint: Vector3, rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_material(sheet, height, 0.08 * height, tint))
	for at in spots:
		for i in 4:
			var foot := at + Vector3(rng.randf_range(-0.1, 0.1), -0.02, rng.randf_range(-0.08, 0.08))
			var h := height * rng.randf_range(0.82, 1.08)
			var yaw := rng.randf() * PI
			var lean := Vector3(rng.randf_range(-0.07, 0.07), 0, rng.randf_range(-0.07, 0.07)) * h
			var column := rng.randi() % COLUMNS
			for k in 2:
				var side := Vector3(cos(yaw + k * PI * 0.5), 0, sin(yaw + k * PI * 0.5)) * h / shown / COLUMNS * 0.5
				_card(st, foot, side, Vector3(lean.x, h, lean.z), column, i % 2 == 0, shown)
	return st.commit()


static func _material(sheet: String, height: float, sway: float, tint := Vector3(0.4, 0.4, 0.29)) -> ShaderMaterial:
	var key := [sheet, height, tint]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = AssetLib.FOLIAGE_SHADER
		m.set_shader_parameter("albedo_tex", load("res://assets/textures/vegetation/T_Wild_%s_D.png" % sheet))
		m.set_shader_parameter("alpha_cut", 0.32)
		m.set_shader_parameter("upright", true)
		m.set_shader_parameter("color_mul", tint)  # the sheets are painted in full light
		m.set_shader_parameter("sway", sway)
		m.set_shader_parameter("height_ref", height)
		m.set_shader_parameter("backlight_color", Color(0.3, 0.32, 0.2))
		_mats[key] = m
	return _mats[key]


static func _stand(look: Array, rng: RandomNumberGenerator, s: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_material(look[0], look[4], look[5]))
	var count: int = look[1]
	for i in count:
		# a sunflower spread with some disorder: no two plants in one spot, no bare middle
		var r := sqrt((i + 0.5) / count) * float(look[2]) * s * rng.randf_range(0.85, 1.12)
		var a := i * 2.39996 + rng.randf_range(-0.35, 0.35)
		var foot := Vector3(cos(a) * r, -0.03, sin(a) * r)
		var h := rng.randf_range(look[3], look[4]) * s
		var lean := (Vector3(foot.x, 0, foot.z) * 0.16 + Vector3(rng.randf_range(-0.05, 0.05), 0, rng.randf_range(-0.05, 0.05))) * h
		var yaw := rng.randf() * PI
		for k in 2:
			var side := Vector3(cos(yaw + k * PI * 0.5), 0, sin(yaw + k * PI * 0.5)) * h / COLUMNS * 0.5
			_card(st, foot, side, Vector3(lean.x, h, lean.z), rng.randi() % COLUMNS, rng.randf() < 0.5)
	return st.commit()


## One upright card in three steps, so it can bend. Its normals look mostly up: a stand is lit as one soft clump.
static func _card(st: SurfaceTool, foot: Vector3, side: Vector3, up: Vector3, column: int, mirrored: bool, shown := 1.0) -> void:
	var u0 := (column + (1.0 if mirrored else 0.0)) / COLUMNS
	var u1 := (column + (0.0 if mirrored else 1.0)) / COLUMNS
	var out := Vector3(foot.x, 0, foot.z)
	var n := (Vector3.UP + (out.normalized() * 0.5 if out.length() > 0.02 else Vector3.ZERO)).normalized()
	for i in 3:
		var t0 := i / 3.0
		var t1 := (i + 1) / 3.0
		var a := foot + Vector3(up.x * t0 * t0, up.y * t0, up.z * t0 * t0)
		var b := foot + Vector3(up.x * t1 * t1, up.y * t1, up.z * t1 * t1)
		for v: Array in [[a - side, u0, t0], [b - side, u0, t1], [b + side, u1, t1], [a - side, u0, t0], [b + side, u1, t1], [a + side, u1, t0]]:
			st.set_normal(n)
			st.set_uv(Vector2(v[1], 1.0 - v[2] * shown))
			st.add_vertex(v[0])


## A slumped bank of wet clay: a low mound with lumps, and a bite taken out of one side.
static func _clay_bank(rng: RandomNumberGenerator, s: float) -> ArrayMesh:
	if _clay_mat == null:
		_clay_mat = (Graybox.tex("Mud", Color.WHITE, 1.1) as StandardMaterial3D).duplicate()
		_clay_mat.albedo_texture = null   # the mud photo has moss in it; dug clay is bare
		_clay_mat.vertex_color_use_as_albedo = true
		_clay_mat.vertex_color_is_srgb = true
		_clay_mat.roughness_texture = null
		_clay_mat.roughness = 0.42
		_clay_mat.metallic_specular = 0.45
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 2.6
	noise.fractal_octaves = 3
	var bite := Vector2.from_angle(rng.randf() * TAU) * 0.42
	const RINGS := 12
	const SIDES := 32
	var pts: Array[PackedVector3Array] = []
	for i in RINGS + 1:
		var row := PackedVector3Array()
		for k in SIDES:
			var a := TAU * k / SIDES
			var d := Vector2.from_angle(a)
			var t := float(i) / RINGS
			var p := d * t * (0.62 + 0.13 * noise.get_noise_2d(d.x * 0.5 + 9.0, d.y * 0.5))
			var h := 0.24 * pow(1.0 - t * t, 0.8) + noise.get_noise_2d(p.x, p.y) * 0.12 * (1.0 - t)
			h -= 0.13 * smoothstep(0.32, 0.2, p.distance_to(bite)) * (1.0 - t * 0.5)
			row.append(Vector3(p.x, maxf(h, 0.015) - 0.05 * t, p.y) * s)
		pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_clay_mat)
	st.set_smooth_group(0)
	for i in RINGS:
		for k in SIDES:
			var j := (k + 1) % SIDES
			for v: Vector3 in [pts[i][k], pts[i + 1][k], pts[i + 1][j], pts[i][k], pts[i + 1][j], pts[i][j]]:
				st.set_uv(Vector2(v.x, v.z))
				var wet := clampf(0.5 + noise.get_noise_2d(v.x * 1.7 + 5.0, v.z * 1.7) * 1.1 - v.y * 1.2, 0.0, 1.0)
				st.set_color(Color(0.47, 0.37, 0.27).lerp(Color(0.28, 0.21, 0.15), wet))
				st.add_vertex(v)
	st.index()
	st.generate_normals()
	st.generate_tangents()
	return st.commit()
