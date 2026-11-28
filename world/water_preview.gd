extends Node3D
## Standalone look at the shared water shader: a river, a lake and a short fall.
## Run this scene from the editor. It does not load the open world.

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.62, 0.68)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.48, 0.46)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 30, 0)
	add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 4.5, 14)
	cam.rotation_degrees = Vector3(-18, 0, 0)
	cam.current = true
	add_child(cam)
	RenderingServer.global_shader_parameter_set(&"water_quality", 3.0)
	RenderingServer.global_shader_parameter_set(&"wind_strength", 0.45)
	RenderingServer.global_shader_parameter_set(&"wind_direction", Vector2(0.8, 0.4))
	RenderingServer.global_shader_parameter_set(&"cloud_sun_dir", Vector3(0.4, 0.7, 0.3))
	RenderingServer.global_shader_parameter_set(&"cloud_cover", 0.2)
	RenderingServer.global_shader_parameter_set(&"rain_amount", 0.0)
	var mat := _material()
	_plane(mat, Vector3(0, 0, 0), Vector2(8, 28), _color(0.0, Vector2(0, 1), 0.7))
	_plane(mat, Vector3(16, 0, -2), Vector2(18, 14), _color(0.35, Vector2.ZERO, 0.08))
	_plane(mat, Vector3(-14, 0, 0), Vector2(10, 10), _color(0.65, Vector2(0.2, 0.1), 0.15))
	_fall()


func _material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://world/shaders/water.gdshader")
	for key in ["wave_a", "wave_b"]:
		var nt := NoiseTexture2D.new()
		nt.width = 256
		nt.height = 256
		nt.seamless = true
		nt.as_normal_map = true
		nt.bump_strength = 5.0
		var fn := FastNoiseLite.new()
		fn.frequency = 0.02 if key == "wave_a" else 0.05
		nt.noise = fn
		m.set_shader_parameter(key, nt)
	m.set_shader_parameter("rapids", Vector4(-14, 6, 3.5, 0.8))
	return m


func _color(kind: float, flow: Vector2, speed: float) -> Color:
	var d := flow.normalized() if flow.length() > 0.001 else Vector2.ZERO
	return Color(kind, d.x * 0.5 + 0.5, d.y * 0.5 + 0.5, speed)


func _plane(mat: Material, at: Vector3, size: Vector2, tint: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [
		Vector3(-size.x * 0.5, 0, -size.y * 0.5), Vector3(size.x * 0.5, 0, -size.y * 0.5),
		Vector3(size.x * 0.5, 0, size.y * 0.5), Vector3(-size.x * 0.5, 0, size.y * 0.5),
	]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_color(tint)
		st.add_vertex(corners[i] + at)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)
	var bed := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size.x, 0.4, size.y)
	bed.mesh = box
	bed.position = at + Vector3(0, -0.35, 0)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.28, 0.24, 0.16)
	bed.material_override = sm
	add_child(bed)


func _fall() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var y0 := 6.0 - i * 0.8
		var y1 := y0 - 0.8
		for v in [Vector3(-0.6, y0, 6), Vector3(0.6, y0, 6), Vector3(0.6, y1, 6.4), Vector3(-0.6, y0, 6), Vector3(0.6, y1, 6.4), Vector3(-0.6, y1, 6.4)]:
			st.set_uv(Vector2(0.5, 1.0 - y0 / 6.0))
			st.set_normal(Vector3(0, 0, 1))
			st.add_vertex(v + Vector3(-14, 0, 0))
	var m := ShaderMaterial.new()
	m.shader = preload("res://world/shaders/falling_water.gdshader")
	var nt := NoiseTexture2D.new()
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.08
	nt.noise = fn
	m.set_shader_parameter("noise_tex", nt)
	m.set_shader_parameter("speed", 2.4)
	m.set_shader_parameter("whiteness", 0.9)
	m.set_shader_parameter("length_m", 8.0)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	add_child(mi)
