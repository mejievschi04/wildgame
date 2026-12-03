extends Node3D

var _pool: Array[GPUParticles3D] = []
var _cursor := 0
var _last_sound := 0

func _ready() -> void:
	var grain := SphereMesh.new()
	grain.radius = 0.018
	grain.height = 0.029
	grain.radial_segments = 4
	grain.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.87,0.91,0.95)
	grain.material = mat
	for i in 10:
		var p := GPUParticles3D.new()
		p.one_shot = true
		p.emitting = false
		p.local_coords = false
		p.lifetime = 0.48
		p.explosiveness = 0.94
		p.amount = 18
		p.draw_pass_1 = grain
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3.UP
		pm.spread = 70
		pm.gravity = Vector3(0,-6,0)
		p.process_material = pm
		add_child(p)
		_pool.append(p)

func contact(at: Vector3, profile: FootprintProfile, speed: float, packed: float, weather: Weather) -> void:
	if speed > 1.6:
		var p := _pool[_cursor]
		_cursor = (_cursor+1)%_pool.size()
		p.global_position = at + Vector3.UP*0.04
		var pm: ParticleProcessMaterial = p.process_material
		pm.initial_velocity_min = 0.25
		pm.initial_velocity_max = clampf(speed*0.36*profile.plume,0.6,3.6)
		pm.gravity = Vector3(weather.wind_dir.x*weather.wind,-6,weather.wind_dir.y*weather.wind)
		p.amount_ratio = clampf(profile.plume*(1-packed*0.7),0.18,1)
		p.restart()
	if Time.get_ticks_msec()-_last_sound < 75:
		return
	_last_sound = Time.get_ticks_msec()
	var temperature := weather.world.ambient_temperature_at(at) + weather.world.get_warmth_at(at)
	var sample_id := 0
	if packed > 0.65 and temperature < -2.0:
		sample_id = 4
	elif temperature > 0.0:
		sample_id = 3
	elif packed > 0.35:
		sample_id = 2
	Sfx.play_snow_contact(sample_id,at,clampf(-23+log(profile.mass_kg)*1.3+speed,-22,-3),profile.pitch)
