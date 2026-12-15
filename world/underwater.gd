class_name Underwater
extends Node3D
## What the eye sees when it is under the surface: the volume of water (two full-screen quads), drifting motes, and
## plants and stones on the bed round the swimmer. Nothing here draws while the eye is in the air.

const NEAR_SURFACE := 0.35  # metres above the water where the lens can already be cut by it
const CELL := 3.0
const BED_RADIUS := 9       # cells
const PLANT_FAR := 26.0

var world: ForestWorld
## 0 in the air … 1 under.
var amount := 0.0
var _mul: ShaderMaterial
var _add: ShaderMaterial
var _quads: Array[MeshInstance3D] = []
var _motes: GPUParticles3D
var _plants: MultiMeshInstance3D
var _stones: MultiMeshInstance3D
var _plant_mat: ShaderMaterial
var _bed_cell := Vector2i(2147483647, 2147483647)


func _ready() -> void:
	var fn := FastNoiseLite.new()
	fn.seed = 4111
	fn.frequency = 0.022
	var noise := NoiseTexture2D.new()
	noise.width = 256
	noise.height = 256
	noise.seamless = true
	noise.noise = fn
	_mul = _quad(preload("res://world/shaders/underwater_mul.gdshader"), noise, 120)
	_add = _quad(preload("res://world/shaders/underwater_add.gdshader"), noise, 121)
	_make_motes()
	_make_bed()


func _quad(shader: Shader, noise: Texture2D, priority: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.render_priority = priority
	m.set_shader_parameter("noise_tex", noise)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3.ONE * -50.0, Vector3.ONE * 100.0)
	mi.visible = false
	add_child(mi)
	_quads.append(mi)
	return m


func _make_motes() -> void:
	_motes = GPUParticles3D.new()
	_motes.amount = 220
	_motes.lifetime = 7.0
	_motes.preprocess = 5.0
	_motes.local_coords = false
	_motes.emitting = false
	_motes.visibility_aabb = AABB(Vector3.ONE * -9.0, Vector3.ONE * 18.0)
	_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(7, 3.5, 7)
	pm.direction = Vector3(0.3, 0.1, 0.2)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.1
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	var fade := Curve.new()
	fade.add_point(Vector2(0, 0))
	fade.add_point(Vector2(0.2, 1))
	fade.add_point(Vector2(0.8, 1))
	fade.add_point(Vector2(1, 0))
	var fade_tex := CurveTexture.new()
	fade_tex.curve = fade
	pm.alpha_curve = fade_tex
	_motes.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.011, 0.011)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.render_priority = 110
	m.albedo_color = Color(0.72, 0.8, 0.7, 0.4)
	m.proximity_fade_enabled = false
	var dot := GradientTexture2D.new()
	dot.width = 16
	dot.height = 16
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = g
	m.albedo_texture = dot
	quad.material = m
	_motes.draw_pass_1 = quad
	add_child(_motes)


func _make_bed() -> void:
	_plant_mat = ShaderMaterial.new()
	_plant_mat.shader = preload("res://world/shaders/water_plant.gdshader")
	_plants = _bed_layer(_plant_mesh())
	_plants.material_override = _plant_mat
	_stones = _bed_layer(AssetLib.mesh("res://assets/models/rocks/SM_Stone_07.gltf"))


func _bed_layer(mesh: Mesh) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visible = false
	add_child(mmi)
	return mmi


## One tuft of river weed, a metre tall: long ribbons that bend over with the stream.
static func _plant_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for b in 11:
		var a := rng.randf() * TAU
		var root := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, 0.16)
		var face := rng.randf() * TAU
		var side := Vector3(cos(face), 0, sin(face))
		var lean := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.05, 0.3)
		var h := rng.randf_range(0.55, 1.0)
		var half := rng.randf_range(0.011, 0.022)
		var tone := rng.randf_range(0.7, 1.15)
		for k in 6:
			var t := k / 5.0
			var p := root + lean * t * t + Vector3.UP * h * t
			var w := half * (1.0 - pow(t, 3.0)) + 0.001
			for s: float in [-1.0, 1.0]:
				st.set_normal((Vector3.UP * 0.6 + side.cross(Vector3.UP) * 0.8).normalized())
				st.set_color(Color(tone, t * h, 0.0))
				st.set_uv(Vector2(s * 0.5 + 0.5, t))
				st.add_vertex(p + side * w * s)
		for k in 5:
			var i := base + k * 2
			for v: int in [i, i + 1, i + 2, i + 2, i + 1, i + 3]:
				st.add_index(v)
		base += 12
	return st.commit()


## The surface over (or just under) the eye, NAN when there is no water there.
func surface_at(eye: Vector3) -> float:
	var d := world.submersion_depth(eye)
	if d > 0.0:
		return eye.y + d
	var low := eye - Vector3.UP * NEAR_SURFACE
	d = world.submersion_depth(low)
	return low.y + d if d > 0.0 else NAN


func update(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var level := surface_at(cam.global_position) if cam else NAN
	var wet := not is_nan(level)
	var below := level - cam.global_position.y if wet else -1.0
	amount = move_toward(amount, clampf(below / 0.15, 0.0, 1.0), delta * 8.0)
	# seen from below the surface hides what stands over it: it has to come after the fading trees and the mist
	var order := 100 if below > 0.0 else 0
	if world._water_mat and world._water_mat.render_priority != order:
		world._water_mat.render_priority = order
	if world._water_mat:
		world._water_mat.set_shader_parameter("still", 1.0 - smoothstep(0.1, 0.3, absf(below)) if wet else 0.0)
	for q in _quads:
		q.visible = wet
	_motes.emitting = wet and cam.global_position.y < level
	_motes.visible = _motes.emitting
	if cam:
		_update_bed(cam.global_position)
	if not wet:
		return
	var eye := cam.global_position
	for q in _quads:
		q.global_position = eye
	_motes.global_position = eye - cam.global_transform.basis.z * 3.0
	var dn := world.day_night
	var open_air := 1.0 - float(dn.underground)
	var sun := dn.sun.global_transform.basis.z
	var day := float(dn.daylight) * open_air
	var sun_k := smoothstep(0.05, 0.45, sun.y) * day if dn.sun.visible else 0.0
	var murk := _murk(eye)
	var absorb := Vector3(0.26, 0.085, 0.10).lerp(Vector3(0.62, 0.50, 0.95), murk)
	var scatter := Color(0.15, 0.36, 0.33).lerp(Color(0.17, 0.17, 0.07), murk)
	var tint := Vector3(dn.sun.light_color.r, dn.sun.light_color.g, dn.sun.light_color.b)
	for m: ShaderMaterial in [_mul, _add]:
		m.set_shader_parameter("level", level)
		m.set_shader_parameter("absorb", absorb)
		m.set_shader_parameter("scatter", scatter)
		m.set_shader_parameter("light", lerpf(0.03, 1.0, day))
		m.set_shader_parameter("sun_dir", sun)
		m.set_shader_parameter("sun_tint", tint)
		m.set_shader_parameter("sun_k", sun_k * (1.0 - murk * 0.7))
		m.set_shader_parameter("steps", [0.0, 6.0, 8.0, 12.0][clampi(int(Settings.get_value("video", "water")), 0, 3)])


## 0 clear river or lake … 1 standing swamp water.
func _murk(at: Vector3) -> float:
	var swamp := ForestWorld.swamp_at(at.x, at.z)
	var creek := 0.25 if world.creek_level_at(at.x, at.z, true) > -1000.0 else 0.0
	return clampf(maxf(swamp, creek), 0.0, 1.0)


func _update_bed(eye: Vector3) -> void:
	var near := eye.y < ForestWorld.WATER_LEVEL + 9.0 and world.water_distance(eye.x, eye.z) < 30.0
	_plants.visible = near
	_stones.visible = near
	if not near:
		return
	var cell := Vector2i(floori(eye.x / CELL), floori(eye.z / CELL))
	if maxi(absi(cell.x - _bed_cell.x), absi(cell.y - _bed_cell.y)) < 3:
		return
	_bed_cell = cell
	var weeds: Array[Transform3D] = []
	var rocks: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	for x in range(-BED_RADIUS, BED_RADIUS + 1):
		for z in range(-BED_RADIUS, BED_RADIUS + 1):
			var c := cell + Vector2i(x, z)
			rng.seed = hash(Vector3i(c.x, c.y, 7171))
			var patch := 0.5 + 0.5 * sin(c.x * 0.9 + sin(c.y * 0.6) * 2.0) * cos(c.y * 0.7)
			for i in 1 + int(patch * 5.0):
				var px := (c.x + rng.randf()) * CELL
				var pz := (c.y + rng.randf()) * CELL
				var roll := rng.randf()
				var turn := rng.randf() * TAU
				var size := rng.randf_range(0.7, 1.5)
				var bed := world.height_at(px, pz)
				var depth := world.submersion_depth(Vector3(px, bed + 0.03, pz))
				if depth < 0.5:
					continue
				var b := Basis(Vector3.UP, turn)
				if roll < 0.2:
					rocks.append(Transform3D(b.scaled(Vector3.ONE * size * 1.6), Vector3(px, bed - 0.05, pz)))
				else:
					var tall := minf(size * 1.1, depth - 0.2)
					weeds.append(Transform3D(b.scaled(Vector3(size, tall, size)), Vector3(px, bed - 0.02, pz)))
	_fill(_plants, weeds)
	_fill(_stones, rocks)


func _fill(layer: MultiMeshInstance3D, list: Array[Transform3D]) -> void:
	var origin := Vector3(_bed_cell.x * CELL, 0.0, _bed_cell.y * CELL)
	layer.global_position = origin
	layer.multimesh.instance_count = list.size()
	for i in list.size():
		layer.multimesh.set_instance_transform(i, Transform3D(list[i].basis, list[i].origin - origin))
