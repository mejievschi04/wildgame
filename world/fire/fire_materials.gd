class_name FireMaterials
extends RefCounted
## Resources shared by every fire in the world (FireFX): built once, never per fire or per frame.
## Per-fire differences (intensity, wetness, steam, heat of the coals) go through instance uniforms
## (GeometryInstance3D.set_instance_shader_parameter), so 100 fires still use one material each.
## Particle process materials are shared per (preset, size): the wind is global, so FireManager updates
## the few cached ones instead of every fire.

const FLAME_SHADER := preload("res://world/shaders/fire_flame.gdshader")
const SMOKE_SHADER := preload("res://world/shaders/fire_smoke.gdshader")
const EMBER_SHADER := preload("res://world/shaders/fire_embers.gdshader")
const HAZE_SHADER := preload("res://world/shaders/fire_heat_haze.gdshader")

static var _noise: NoiseTexture2D
static var _flame_mat: ShaderMaterial
static var _base_flame_mat: ShaderMaterial
static var _smoke_mat: ShaderMaterial
static var _ember_mat: ShaderMaterial
static var _log_mat: ShaderMaterial
static var _haze_mat: ShaderMaterial
static var _spark_mesh: ArrayMesh
static var _ash_mesh: QuadMesh
static var _ember_mesh: ArrayMesh
static var _quads: Dictionary = {}       # "w|h|kind" -> QuadMesh
static var _process: Dictionary = {}     # "preset|size|layer" -> ParticleProcessMaterial
static var _wind_k: Dictionary = {}      # ParticleProcessMaterial -> [wind gain, base gravity]


## Seamless fractal noise every fire shader samples (one 256² texture for all of them).
static func noise() -> NoiseTexture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.012
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 3
		n.seed = 1771
		_noise = NoiseTexture2D.new()
		_noise.noise = n
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.generate_mipmaps = true
	return _noise


static func flame_material(base := false) -> ShaderMaterial:
	if base and _base_flame_mat:
		return _base_flame_mat
	if not base and _flame_mat:
		return _flame_mat
	var m := ShaderMaterial.new()
	m.shader = FLAME_SHADER
	m.set_shader_parameter(&"noise_tex", noise())
	m.set_shader_parameter(&"base_tongue", 1.0 if base else 0.0)
	m.set_shader_parameter(&"rise_speed", 2.1 if base else 1.5)
	m.set_shader_parameter(&"soft_distance", 0.06 if base else 0.12)
	if base:
		_base_flame_mat = m
	else:
		_flame_mat = m
	return m


static func smoke_material() -> ShaderMaterial:
	if _smoke_mat == null:
		_smoke_mat = ShaderMaterial.new()
		_smoke_mat.shader = SMOKE_SHADER
		_smoke_mat.set_shader_parameter(&"noise_tex", noise())
	return _smoke_mat


static func ember_material() -> ShaderMaterial:
	if _ember_mat == null:
		_ember_mat = ShaderMaterial.new()
		_ember_mat.shader = EMBER_SHADER
		_ember_mat.set_shader_parameter(&"noise_tex", noise())
		_ember_mat.set_shader_parameter(&"bark_tex", Graybox.tex("Log").albedo_texture)
		_ember_mat.set_shader_parameter(&"log_mode", 0.0)
		_ember_mat.set_shader_parameter(&"crack_scale", 9.0)
	return _ember_mat


static func log_material() -> ShaderMaterial:
	if _log_mat == null:
		_log_mat = ShaderMaterial.new()
		_log_mat.shader = EMBER_SHADER
		_log_mat.set_shader_parameter(&"noise_tex", noise())
		_log_mat.set_shader_parameter(&"bark_tex", Graybox.tex("Log").albedo_texture)
		_log_mat.set_shader_parameter(&"log_mode", 1.0)
		_log_mat.set_shader_parameter(&"crack_scale", 5.0)
	return _log_mat


static func haze_material() -> ShaderMaterial:
	if _haze_mat == null:
		_haze_mat = ShaderMaterial.new()
		_haze_mat.shader = HAZE_SHADER
		_haze_mat.set_shader_parameter(&"noise_tex", noise())
	return _haze_mat


## A quad for a particle layer, shared by size; its material is set on the quad (one draw pass).
static func quad(w: float, h: float, kind: StringName) -> QuadMesh:
	var key := "%.3f|%.3f|%s" % [w, h, kind]
	if not _quads.has(key):
		var q := QuadMesh.new()
		q.size = Vector2(w, h)
		match kind:
			&"flame":
				q.center_offset = Vector3(0, h * 0.38, 0)  # the root of the tongue sits on the emission point
				q.material = flame_material()
			&"base":
				q.center_offset = Vector3(0, h * 0.4, 0)
				q.material = flame_material(true)
			&"smoke":
				q.material = smoke_material()
			&"haze":
				q.material = haze_material()
		_quads[key] = q
	return _quads[key]


## Sparks: two thin crossed quads stretched along the particle's velocity (the emitter aligns Y to it), so a
## spark reads as a short glowing streak from every side, never as a dot.
static func spark_mesh() -> ArrayMesh:
	if _spark_mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var w := 0.006
		var h := 0.045
		for axis: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
			var a := axis * w
			var pts := [-a + Vector3(0, -h, 0), a + Vector3(0, -h, 0), a + Vector3(0, h, 0), -a + Vector3(0, h, 0)]
			var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
			for i: int in [0, 1, 2, 0, 2, 3]:
				st.set_uv(uvs[i])
				st.add_vertex(pts[i])
		_spark_mesh = st.commit()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = true
		m.disable_fog = true
		m.no_depth_test = false
		var g := Gradient.new()   # bright head fading along the streak
		g.set_color(0, Color(1, 1, 1, 0))
		g.add_point(0.2, Color(1, 1, 1, 1))
		g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill_from = Vector2(0, 0)
		gt.fill_to = Vector2(0, 1)
		gt.width = 4
		gt.height = 32
		m.albedo_texture = gt
		_spark_mesh.surface_set_material(0, m)
	return _spark_mesh


static func ash_mesh() -> QuadMesh:
	if _ash_mesh == null:
		_ash_mesh = QuadMesh.new()
		_ash_mesh.size = Vector2(0.012, 0.009)
		var m := StandardMaterial3D.new()
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.55, 0.53, 0.5)
		_ash_mesh.material = m
	return _ash_mesh


## The bed of coals: a heap of small irregular lumps (built once, ~600 triangles).
static func ember_mesh() -> ArrayMesh:
	if _ember_mesh == null:
		var sphere := SphereMesh.new()
		sphere.radius = 1.0
		sphere.height = 2.0
		sphere.radial_segments = 7
		sphere.rings = 4
		var src := sphere.get_mesh_arrays()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		var verts: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = src[Mesh.ARRAY_TEX_UV]
		var idx: PackedInt32Array = src[Mesh.ARRAY_INDEX]
		for k in 16:
			var a := rng.randf() * TAU
			var r := sqrt(rng.randf()) * 0.24
			var s := Vector3(rng.randf_range(0.035, 0.07), rng.randf_range(0.02, 0.04), rng.randf_range(0.035, 0.065))
			var c := Vector3(cos(a) * r, s.y * 0.4 + (0.24 - r) * 0.12, sin(a) * r)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(s)
			for i in idx:
				var v := verts[i]
				v += v * (rng.randf_range(-0.12, 0.12))  # lumpy
				st.set_normal((b.inverse().transposed() * norms[i]).normalized())
				st.set_uv(uvs[i])
				st.add_vertex(c + b * v)
		_ember_mesh = st.commit()
	return _ember_mesh


## Shared process material for one particle layer of one preset at one size. `wind_gain` says how much the
## layer leans with the wind (applied to all of them by apply_wind).
static func process(key: String, build: Callable, wind_gain: float) -> ParticleProcessMaterial:
	if not _process.has(key):
		var pm: ParticleProcessMaterial = build.call()
		_process[key] = pm
		_wind_k[pm] = [wind_gain, pm.gravity]
	return _process[key]


## Leans every fire's flames, smoke and sparks downwind (FireManager, a few times a second).
static func apply_wind(wind: Vector2) -> void:
	for pm: ParticleProcessMaterial in _wind_k:
		var k: Array = _wind_k[pm]
		var g: Vector3 = k[1]
		pm.gravity = g + Vector3(wind.x, 0.0, wind.y) * float(k[0])


static func curve_tex(points: Array) -> CurveTexture:
	var c := Curve.new()
	var top := 1.0
	for p: Vector2 in points:
		top = maxf(top, p.y)
	c.max_value = top  # set before the points, or values above 1 are clipped
	for p: Vector2 in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	t.width = 64
	return t


static func gradient_tex(stops: Array, hdr := false) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(stops.map(func(s: Array) -> float: return s[0]))
	g.colors = PackedColorArray(stops.map(func(s: Array) -> Color: return s[1]))
	var t := GradientTexture1D.new()
	t.gradient = g
	t.use_hdr = hdr
	t.width = 64
	return t
