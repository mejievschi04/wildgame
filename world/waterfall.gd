class_name Waterfall
extends Node3D
## The two river reaches live in ForestWorld's creek network. Only the
## free-falling sheet and spray need separate geometry.
const RiverHead := preload("res://world/river_head.gd")
var world: ForestWorld
var lip: Vector3
var foot: Vector3
var bank_axis: Vector2
var upper_index: int
var lower_index: int


func build(w: ForestWorld, river: RiverHead) -> void:
	world = w
	bank_axis = river.side
	upper_index = w._register_creek(river.path(true), 1.0)
	lower_index = w._register_creek(river.path(false), 1.0)
	lip = w.creeks[upper_index][-1] + Vector3.UP * 0.03
	var out := Vector3(-river.uphill.x, 0.0, -river.uphill.y)
	var across := Vector3(river.side.x, 0.0, river.side.y)
	foot = lip + out * RiverHead.RUNOUT - Vector3.UP * lip.y
	var fall := PackedVector3Array()
	var widths := PackedFloat32Array()
	for i in 25:
		var t := i / 24.0
		fall.append(lip + out * RiverHead.RUNOUT * t - Vector3.UP * (lip.y + 0.4) * t * t)
		widths.append(8.0 - 1.4 * sin(t * PI) + 1.2 * t * t)
	_water_mesh(_ribbon(fall, widths, across), 4.0, 1.0, lip.distance_to(foot), "Fall")
	_build_spray(out)
	var roar := AudioStreamPlayer3D.new()
	roar.stream = Sfx.stream(&"waterfall_loop")
	roar.bus = &"Ambience"
	roar.unit_size = 26.0
	roar.max_distance = 220.0
	roar.attenuation_filter_cutoff_hz = 7000.0
	roar.volume_db = 2.0
	roar.autoplay = true
	add_child(roar)
	roar.position = foot + Vector3.UP * 2.0


func _ribbon(points: PackedVector3Array, widths: PackedFloat32Array, across: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var total := 0.0
	var dist := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
		dist.append(total)
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var wa := across * widths[i] * 0.5
		var wb := across * widths[i + 1] * 0.5
		var va := dist[i] / total
		var vb := dist[i + 1] / total
		for v: Array in [[a - wa, 0.0, va], [a + wa, 1.0, va], [b - wb, 0.0, vb], [b - wb, 0.0, vb], [a + wa, 1.0, va], [b + wb, 1.0, vb]]:
			st.set_uv(Vector2(v[1], v[2]))
			st.set_normal((b - a).cross(across).normalized())
			st.add_vertex(v[0])
	return st.commit()


func _water_mesh(mesh: ArrayMesh, speed: float, white: float, length_m: float, nm: String) -> void:
	var m := ShaderMaterial.new()
	m.shader = preload("res://world/shaders/falling_water.gdshader")
	m.set_shader_parameter("noise_tex", world._terrain_mat.get_shader_parameter("macro_noise"))
	m.set_shader_parameter("speed", speed)
	m.set_shader_parameter("whiteness", white)
	m.set_shader_parameter("length_m", length_m)
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_spray(out: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.name = "Spray"
	p.amount = 32
	p.lifetime = 1.8
	p.preprocess = 3.5
	p.position = foot + Vector3.UP * 0.3
	p.visibility_aabb = AABB(Vector3(-12, -2, -12), Vector3(24, 14, 24))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 1.4
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 70.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 2.2
	pm.gravity = out * 0.5 + Vector3.DOWN * 0.45  # mist lifts and drifts downstream
	pm.damping_min = 0.3
	pm.damping_max = 0.8
	pm.scale_min = 1.0
	pm.scale_max = 2.6
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = g
	pm.color_ramp = ramp
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(1.2, 1.2)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.92, 0.95, 0.97)
	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var dg := Gradient.new()
	dg.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	dot.gradient = dg
	m.albedo_texture = dot
	quad.material = m
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)


## Where white water forms on the river: [x, z, radius] for water.gdshader.
func rapids() -> Vector4:
	return Vector4(foot.x, foot.z, 7.0, 1.0)
