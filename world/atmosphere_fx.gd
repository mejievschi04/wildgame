class_name AtmosphereFX
extends Node3D
## The air around the camera: shafts of low sun and mist on the valley floor (air_veil.gdshader, one screen pass),
## leaves coming down in a wood, pollen and dust motes drifting in daylight (most visible against the sun),
## and fireflies blinking low over the ground on dry evenings. Both follow the camera and fade with the clock
## and the weather (rain, storms and fog clear them).

var world: ForestWorld
var _pollen: GPUParticles3D
var _flies: GPUParticles3D
var _leaves: GPUParticles3D
var _leaf_mat: ParticleProcessMaterial
var _veil: MeshInstance3D
var _veil_mat: ShaderMaterial
var _base := NAN      # height the mist lies on, eased
var _base_to := 0.0
var _base_due := 0.0


func _ready() -> void:
	_pollen = _make(220, 9.0, Vector3(14, 4, 14), 0.022, Color(1.0, 0.95, 0.82, 0.55), false)
	_flies = _make(36, 6.0, Vector3(18, 1.4, 18), 0.032, Color(2.2, 2.6, 0.85, 1.0), true)
	_flies.position = Vector3(0, -1.0, 0)  # low over the grass
	_make_leaves()
	_make_veil()


func _make(amount: int, life: float, box: Vector3, size: float, color: Color, blink: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = Settings.particle_amount(amount)
	p.lifetime = life
	p.preprocess = life
	p.local_coords = false
	p.visibility_aabb = AABB(-box * 2.0, box * 4.0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.15
	pm.gravity = Vector3(0, 0.01 if blink else -0.015, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6 if blink else 0.35
	pm.turbulence_noise_speed_random = 0.4
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	var g := Gradient.new()
	if blink:  # two slow pulses of light over a firefly's life
		g.offsets = PackedFloat32Array([0.0, 0.15, 0.3, 0.5, 0.65, 0.8, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0), Color(1, 1, 1, 0),
			Color(1, 1, 1, 1), Color(1, 1, 1, 0), Color(1, 1, 1, 0)])
	else:
		g.offsets = PackedFloat32Array([0.0, 0.2, 0.8, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = g
	pm.color_ramp = ramp
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if blink else BaseMaterial3D.BLEND_MODE_MIX
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	var dot := GradientTexture2D.new()  # a soft round mote, not a square
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var dg := Gradient.new()
	dg.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	dot.gradient = dg
	dot.width = 32
	dot.height = 32
	m.albedo_texture = dot
	m.disable_receive_shadows = true
	quad.material = m
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _make_leaves() -> void:
	_leaves = _make(44, 9.0, Vector3(13, 3, 13), 0.075, Color(1, 1, 1), false)
	_leaves.position = Vector3(0, 4.0, 0)
	_leaf_mat = _leaves.process_material
	_leaf_mat.gravity = Vector3(0, -0.12, 0)
	_leaf_mat.initial_velocity_min = 0.3
	_leaf_mat.initial_velocity_max = 0.6
	_leaf_mat.direction = Vector3.DOWN
	_leaf_mat.spread = 40.0
	_leaf_mat.angle_max = 360.0
	_leaf_mat.angular_velocity_min = -140.0
	_leaf_mat.angular_velocity_max = 140.0
	var tones := Gradient.new()  # olive, straw and rust
	tones.colors = PackedColorArray([Color(0.30, 0.33, 0.12), Color(0.58, 0.42, 0.14), Color(0.42, 0.20, 0.08)])
	tones.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	var pick := GradientTexture1D.new()
	pick.gradient = tones
	_leaf_mat.color_initial_ramp = pick
	var quad := _leaves.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.075, 0.034)
	var m := quad.material as StandardMaterial3D
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.disable_receive_shadows = false
	var shape := (m.albedo_texture as GradientTexture2D).gradient  # a leaf has an edge, a mote does not
	shape.offsets = PackedFloat32Array([0.8, 1.0])


func _make_veil() -> void:
	_veil_mat = ShaderMaterial.new()
	_veil_mat.shader = preload("res://world/shaders/air_veil.gdshader")
	_veil_mat.render_priority = 90  # over the water and the smoke, under the underwater pass
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2, 2)
	_veil = MeshInstance3D.new()
	_veil.name = "AirVeil"
	_veil.mesh = mesh
	_veil.material_override = _veil_mat
	_veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_veil.custom_aabb = AABB(Vector3.ONE * -50.0, Vector3.ONE * 100.0)
	_veil.visible = false
	add_child(_veil)


## The lowest ground within a stone's throw: mist drains there, so from a slope it is seen lying below.
func _low_ground(eye: Vector3) -> float:
	var low := world.height_at(eye.x, eye.z)
	for i in 12:
		var at := Vector2(eye.x, eye.z) + Vector2.from_angle(TAU * i / 12.0) * (45.0 if i % 2 == 0 else 110.0)
		low = minf(low, world.height_at(at.x, at.y))
	return maxf(low, ForestWorld.WATER_LEVEL)


func _update_veil(cam: Camera3D, delta: float) -> void:
	var dn := world.day_night
	var eye := cam.global_position
	var rays := dn.ray_strength if dn.sun.visible else 0.0
	var dry := world.submersion_depth(eye) <= 0.0
	# the lowest preset goes without
	_veil.visible = dry and dn.underground < 0.5 and Settings.quality_level() > 0 and (rays > 0.01 or dn.mist_density > 0.0003)
	if not _veil.visible:
		return
	_base_due -= delta
	if _base_due <= 0.0 or is_nan(_base):
		_base_due = 0.5
		_base_to = _low_ground(eye)
	if is_nan(_base) or absf(_base - _base_to) > 60.0:
		_base = _base_to
	_base = lerpf(_base, _base_to, 1.0 - exp(-delta * 0.5))
	_veil_mat.set_shader_parameter("sun_dir", dn.sun.global_transform.basis.z)
	_veil_mat.set_shader_parameter("ray_color", dn.ray_color)
	_veil_mat.set_shader_parameter("ray_strength", rays * (1.0 - dn.underground))
	_veil_mat.set_shader_parameter("mist_color", dn.mist_color)
	_veil_mat.set_shader_parameter("mist_density", dn.mist_density)
	_veil_mat.set_shader_parameter("mist_base", _base)
	_veil_mat.set_shader_parameter("drift", dn._cloud_offset * 1.6)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or world == null or world.day_night == null:
		return
	global_position = cam.global_position
	var dn := world.day_night
	_update_veil(cam, delta)
	var w := world.weather
	var wet: float = w.rain if w else 0.0
	var fog: float = w.fog_extra if w else 0.0
	var clear := clampf(1.0 - wet * 3.0 - fog * 60.0, 0.0, 1.0)
	var day := smoothstep(-0.05, 0.25, dn.sun_elevation())
	var h := dn.time_hours
	# From dusk through the small hours, gone by dawn. Sparse: a meadow, not a swarm.
	var since_dusk := fposmod(h - 20.0, 24.0)
	var flies := smoothstep(0.0, 1.0, since_dusk) * (1.0 - smoothstep(6.5, 8.5, since_dusk))
	var pollen_k := day * clear
	if absf(_pollen.amount_ratio - pollen_k) > 0.02:
		_pollen.amount_ratio = pollen_k
		_pollen.emitting = pollen_k > 0.02
	var fly_k := flies * clear * (1.0 - day)
	if absf(_flies.amount_ratio - fly_k) > 0.02:
		_flies.amount_ratio = fly_k
		_flies.emitting = fly_k > 0.02
	# Leaves let go in a wood by day, more of them in a wind; none from the northern conifers.
	var blow: float = w.wind if w else 0.2
	var fall := dn._canopy * day * clampf(0.3 + blow, 0.0, 1.0) * (1.0 - smoothstep(0.1, 0.4, ForestWorld.cold_at(cam.global_position.x, cam.global_position.z)))
	if absf(_leaves.amount_ratio - fall) > 0.02:
		_leaves.amount_ratio = fall
		_leaves.emitting = fall > 0.02
		if w:
			_leaf_mat.gravity = Vector3(w.wind_dir.x * blow * 0.8, -0.12, w.wind_dir.y * blow * 0.8)
