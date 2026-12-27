class_name Weather
extends Node3D
## Basic weather (GDD Phase 2): clear / cloudy / fog / rain / storm / cold snap.
## Deterministic Markov chain (seeded), smooth parameter blending, visuals (clouds, rain particles that
## stop under roofs, wet ground, wind on foliage) and gameplay hooks (temperature, wetness, fires,
## drying, storm damage). All timing is in simulated seconds so sleeping advances weather too.

signal state_changed(state: StringName)

const STATES := {
	&"clear": {"cloud": 0.1, "rain": 0.0, "wind": 0.2, "temp": 1.5, "fog": 0.0},
	&"cloudy": {"cloud": 0.65, "rain": 0.0, "wind": 0.35, "temp": -1.0, "fog": 0.001},
	&"fog": {"cloud": 0.5, "rain": 0.0, "wind": 0.05, "temp": -1.5, "fog": 0.018},
	&"rain": {"cloud": 0.9, "rain": 0.6, "wind": 0.5, "temp": -3.0, "fog": 0.004},
	&"storm": {"cloud": 1.0, "rain": 1.0, "wind": 1.0, "temp": -5.0, "fog": 0.006},
	&"cold_snap": {"cloud": 0.2, "rain": 0.0, "wind": 0.6, "temp": -7.0, "fog": 0.0},
}
## Transition weights from each state. Rain only ever comes out of a cloudy sky, and fair spells are long.
const NEXT := {
	&"clear": {&"clear": 5, &"cloudy": 2, &"fog": 1, &"cold_snap": 1},
	&"cloudy": {&"clear": 3, &"cloudy": 2, &"rain": 2, &"fog": 1},
	&"fog": {&"clear": 3, &"cloudy": 1},
	&"rain": {&"cloudy": 4, &"rain": 1, &"storm": 1},
	&"storm": {&"rain": 2, &"cloudy": 2},
	&"cold_snap": {&"clear": 2, &"cloudy": 1},
}
## Hours each state holds (min, max).
const HOURS := {&"clear": Vector2(5, 12), &"cloudy": Vector2(2, 5), &"fog": Vector2(2, 4), &"rain": Vector2(1.5, 4),
	&"storm": Vector2(1, 2.5), &"cold_snap": Vector2(4, 9)}
## After rain has gone, the next can't come for this many days (a dry spell): rain is some days, not every day.
const DRY_SPELL_DAYS := Vector2(1.2, 3.0)
## The sky changes slowly (in-game seconds to close most of the way): the cloud builds first and darkens,
## the rain follows only once the sky is overcast, and stops before the cloud breaks.
const BLEND_SECONDS := 90.0
const CLOUD_BLEND_SECONDS := 150.0
const STORM_DAMAGE_PER_HOUR := 3.0

var world: ForestWorld
var state: StringName = &"clear"
var state_left := 0.0  # simulated seconds until next transition
## How soaked the ground is, 0..1: it lags the rain (soaks in over a game hour or so, dries over a few after it
## stops), so puddles stand after a shower instead of vanishing with the last drop.
var ground_wet := 0.0
var _sent_wet := -1.0
## Current blended parameters.
var cloud := 0.1
var rain := 0.0
var wind := 0.2
var temp_offset := 1.5
var fog_extra := 0.0
var wind_dir := Vector2(0.8, 0.6)

var _rng := RandomNumberGenerator.new()
var _rain_fx: GPUParticles3D
var _rain_far: GPUParticles3D
var _splashes: GPUParticles3D
var _flakes: GPUParticles3D
var _snow_near: GPUParticles3D
var _rain_mat: ParticleProcessMaterial
var _rain_far_mat: ParticleProcessMaterial
var _flake_mat: ParticleProcessMaterial
var _snow_near_mat: ParticleProcessMaterial
var _rain_audio: AudioStreamPlayer
var _thunder_t := 6.0
var _damage_accum := 0.0
var _clouds: NoiseTexture2D
var _sent_wind := -1.0
var _sent_dir := Vector2(INF, INF)
var _sent_rain := -1.0
var _sent_cloud := -1.0
var _expose_t := 0.0
var _indoor := false
var _snow_t := 0.0
var _snow_k := 0.0
## In-game seconds left of the dry spell after the last rain (no rain picked while > 0).
var dry_left := 0.0


func _ready() -> void:
	add_to_group("weather")
	add_to_group("time_sim")
	_rng.seed = ForestWorld.SEED + 404
	if state_left <= 0.0:
		state_left = _duration_for(state)
	_build_rain()
	_build_clouds()
	_apply_visuals()


func _duration_for(s: StringName) -> float:
	var h: Vector2 = HOURS.get(s, Vector2(2, 6))
	var hours := _rng.randf_range(h.x, h.y)
	return hours * world.day_night.day_length_sec / 24.0 if world else hours * 60.0


func _pick_next() -> StringName:
	var opts: Dictionary = NEXT[state]
	var total := 0
	for w: int in opts.values():
		total += w
	var r := _rng.randi_range(1, total)
	for s: StringName in opts.keys():
		r -= int(opts[s])
		if r <= 0:
			if s in [&"rain", &"storm"] and state not in [&"rain", &"storm"] and dry_left > 0.0:
				return &"cloudy"  # a grey day that does not break
			return s
	return &"clear"


func set_state(s: StringName, instant: bool = false) -> void:
	if state in [&"rain", &"storm"] and s not in [&"rain", &"storm"]:
		var day := world.day_night.day_length_sec if world and world.day_night else 1440.0
		dry_left = _rng.randf_range(DRY_SPELL_DAYS.x, DRY_SPELL_DAYS.y) * day
	state = s
	state_left = _duration_for(s)
	if instant:
		var t: Dictionary = STATES[s]
		cloud = t.cloud
		rain = t.rain
		wind = t.wind
		temp_offset = t.temp
		fog_extra = t.fog
	state_changed.emit(s)


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"weather", int(Time.get_ticks_usec() - t0))


func _process_work(delta: float) -> void:
	if world and world.menu_mode:
		return
	simulate(delta)
	_expose_t -= delta
	_snow_t -= delta
	_apply_visuals()
	_roll_thunder(delta)


## Advances weather by simulated seconds (also used for sleep time-skips).
func simulate(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.0:
		var step := minf(remaining, 10.0)
		remaining -= step
		state_left -= step
		dry_left = maxf(dry_left - step, 0.0)
		if state_left <= 0.0:
			set_state(_pick_next())
		var t: Dictionary = STATES[state]
		var k := clampf(step / BLEND_SECONDS, 0.0, 1.0)
		cloud = lerpf(cloud, t.cloud, clampf(step / CLOUD_BLEND_SECONDS, 0.0, 1.0))
		# no rain out of a broken sky: it waits for the overcast, and eases off as the cloud thins
		var rain_to: float = float(t.rain) * smoothstep(0.62, 0.85, cloud)
		rain = lerpf(rain, rain_to, k)
		wind = lerpf(wind, t.wind, k)
		temp_offset = lerpf(temp_offset, t.temp, k)
		fog_extra = lerpf(fog_extra, t.fog, k)
		wind_dir = wind_dir.rotated(_rng.randf_range(-0.02, 0.02) * step / 10.0).normalized()
		var soak := clampf(rain * 1.3, 0.0, 1.0)
		ground_wet = move_toward(ground_wet, soak, step / (90.0 if soak > ground_wet else 260.0))
		_storm_damage(step)


## A storm speaks every half a minute or so: near and loud, or rolling away over the ridges.
func _roll_thunder(delta: float) -> void:
	if state != &"storm" or rain < 0.4 or world.day_night.underground > 0.6:
		return
	_thunder_t -= delta
	if _thunder_t <= 0.0:
		_thunder_t = randf_range(14.0, 42.0)
		Sfx.play(&"thunder", null, randf_range(-13.0, -3.0) - (6.0 if _indoor else 0.0), 0.12)


func _storm_damage(step: float) -> void:
	if wind < 0.8 or world == null:
		return
	_damage_accum += step
	var hour := world.day_night.day_length_sec / 24.0
	if _damage_accum < hour * 0.25:
		return
	var dmg := STORM_DAMAGE_PER_HOUR * (_damage_accum / hour) * wind
	_damage_accum = 0.0
	for p: BuildingPiece in get_tree().get_nodes_in_group("building"):
		if p.built and not p.is_queued_for_deletion():
			p.damage(dmg)


# ---------------------------------------------------------------- gameplay queries

## True when nothing built is overhead (roof, hut, house, …) at this position.
func is_exposed(pos: Vector3) -> bool:
	if world and world.get_shelter_at(pos + Vector3.UP * 0.3) > 0.0:
		return false
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.4, pos + Vector3.UP * 12.0, 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return true
	var col: Object = hit.collider
	if col is BuildingPiece:
		return false
	return not (col is Node and (col as Node).is_in_group("roofed"))


## Rain hitting this position (0..1).
func rain_at(pos: Vector3) -> float:
	return rain if rain > 0.02 and is_exposed(pos) else 0.0


## Extra cooling from wind when exposed (°C, negative).
func wind_chill_at(pos: Vector3) -> float:
	return -3.5 * wind if is_exposed(pos) else 0.0


# ---------------------------------------------------------------- visuals

func _streak_mesh(size: Vector2, strength: float) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = size
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/shaders/rain_streak.gdshader")
	mat.set_shader_parameter("strength", strength)
	quad.material = mat
	return quad


func _flake_mesh(size: float, strength: float) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/shaders/snow_flake.gdshader")
	mat.set_shader_parameter("strength", strength)
	quad.material = mat
	return quad


func _volume(amount: int, life: float, box: Vector3, speed_a: float, speed_b: float, spread: float, collide: bool) -> Dictionary:
	var fx := GPUParticles3D.new()
	fx.amount = Settings.particle_amount(amount)
	fx.lifetime = life
	fx.preprocess = life
	fx.local_coords = false
	fx.interpolate = true
	fx.visibility_aabb = AABB(Vector3(-36, -24, -36), Vector3(72, 48, 72))
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box
	pm.direction = Vector3.DOWN
	pm.spread = spread
	pm.initial_velocity_min = speed_a
	pm.initial_velocity_max = speed_b
	pm.gravity = Vector3(0, -1, 0)
	pm.particle_flag_align_y = true
	pm.scale_min = 0.75
	pm.scale_max = 1.2
	if collide:
		pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
		fx.collision_base_size = 0.02
	fx.process_material = pm
	return {"fx": fx, "mat": pm}


func _build_rain() -> void:
	# The streaks live in a tight sheet around the eye. Spread over the old wide box, the same
	# count was a few lines in the whole valley.
	var near := _volume(2200, 0.7, Vector3(8, 0.4, 8), 14.0, 19.0, 2.0, false)
	_rain_fx = near.fx
	_rain_mat = near.mat
	_rain_fx.draw_pass_1 = _streak_mesh(Vector2(0.011, 1.1), 0.6)
	add_child(_rain_fx)
	var far := _volume(1500, 1.05, Vector3(18, 0.5, 18), 12.0, 16.0, 3.0, false)
	_rain_far = far.fx
	_rain_far_mat = far.mat
	_rain_far.draw_pass_1 = _streak_mesh(Vector2(0.022, 1.15), 0.34)
	add_child(_rain_far)
	# Spray at the feet: the drops you can hear hitting the ground.
	var splash := _volume(320, 0.32, Vector3(5.0, 0.1, 5.0), 0.6, 1.8, 50.0, false)
	_splashes = splash.fx
	var sm: ParticleProcessMaterial = splash.mat
	sm.direction = Vector3.UP
	sm.gravity = Vector3(0, -9.0, 0)
	sm.particle_flag_align_y = false
	sm.scale_min = 0.4
	sm.scale_max = 1.0
	var disc := QuadMesh.new()
	disc.size = Vector2(0.09, 0.045)
	var splash_mat := ShaderMaterial.new()
	splash_mat.shader = preload("res://world/shaders/rain_splash.gdshader")
	disc.material = splash_mat
	_splashes.draw_pass_1 = disc
	add_child(_splashes)
	# Fine flakes through the air, and a few larger ones tumbling close to the eye.
	var veil := _volume(1600, 7.0, Vector3(12, 5.0, 12), 0.35, 0.9, 16.0, false)
	_flakes = veil.fx
	_flake_mat = veil.mat
	_flake_mat.particle_flag_align_y = false
	_flake_mat.turbulence_enabled = true
	_flake_mat.turbulence_noise_strength = 0.55
	_flake_mat.turbulence_noise_scale = 1.6
	_flake_mat.turbulence_influence_min = 0.04
	_flake_mat.turbulence_influence_max = 0.16
	_flake_mat.scale_min = 0.45
	_flake_mat.scale_max = 1.15
	_flakes.draw_pass_1 = _flake_mesh(0.034, 0.8)
	add_child(_flakes)
	var close := _volume(800, 6.0, Vector3(5.0, 3.0, 5.0), 0.25, 0.7, 32.0, false)
	_snow_near = close.fx
	_snow_near_mat = close.mat
	_snow_near_mat.particle_flag_align_y = false
	_snow_near_mat.turbulence_enabled = true
	_snow_near_mat.turbulence_noise_strength = 0.9
	_snow_near_mat.turbulence_noise_scale = 0.8
	_snow_near_mat.turbulence_influence_min = 0.08
	_snow_near_mat.turbulence_influence_max = 0.28
	_snow_near_mat.scale_min = 0.7
	_snow_near_mat.scale_max = 1.8
	_snow_near.draw_pass_1 = _flake_mesh(0.085, 0.95)
	add_child(_snow_near)
	_rain_audio = AudioStreamPlayer.new()
	_rain_audio.stream = Sfx.stream(&"rain_loop")
	_rain_audio.bus = &"Ambience"
	_rain_audio.volume_db = -80.0
	add_child(_rain_audio)


## Wind leans the rain into streaks and walks the snow sideways. Called only when the wind or the fall changes.
func _aim_precip() -> void:
	if _rain_mat == null:
		return
	var push := Vector3(wind_dir.x, 0.0, wind_dir.y)
	var rain_g := push * lerpf(5.0, 18.0, wind) + Vector3(0, -14.0, 0)
	var rain_dir := Vector3(rain_g.x, -11.0, rain_g.z).normalized()
	for mat in [_rain_mat, _rain_far_mat]:
		mat.gravity = rain_g
		mat.direction = rain_dir
	var snow_g := push * lerpf(0.55, 3.0, wind) + Vector3(0, -0.42, 0)
	var snow_dir := Vector3(snow_g.x, -0.85, snow_g.z).normalized()
	for mat in [_flake_mat, _snow_near_mat]:
		mat.gravity = snow_g
		mat.direction = snow_dir


func _build_clouds() -> void:
	_clouds = NoiseTexture2D.new()
	_clouds.width = 1024
	_clouds.height = 512
	_clouds.seamless = true
	var n := FastNoiseLite.new()
	n.seed = ForestWorld.SEED + 9
	n.frequency = 0.006
	n.fractal_octaves = 5
	_clouds.noise = n
	var cr := Gradient.new()
	cr.set_color(0, Color(0, 0, 0))
	cr.set_color(1, Color(1, 1, 1))
	cr.add_point(0.45, Color(0, 0, 0))
	_clouds.color_ramp = cr


func _apply_visuals() -> void:
	var slant := false
	if absf(wind - _sent_wind) > 0.004:
		_sent_wind = wind
		RenderingServer.global_shader_parameter_set(&"wind_strength", wind)
		slant = true
	if wind_dir.distance_squared_to(_sent_dir) > 0.00015:
		_sent_dir = wind_dir
		RenderingServer.global_shader_parameter_set(&"wind_direction", wind_dir)
		slant = true
	if absf(rain - _sent_rain) > 0.004:
		_sent_rain = rain
		RenderingServer.global_shader_parameter_set(&"rain_amount", rain)
		slant = true
	if absf(ground_wet - _sent_wet) > 0.004:
		_sent_wet = ground_wet
		if world:
			world.set_ground_wetness(ground_wet)
	if slant:
		_aim_precip()
	if world == null:
		return
	var dn := world.day_night
	if dn and absf(cloud - _sent_cloud) > 0.004:
		_sent_cloud = cloud
		dn.cloud_cover = clampf(0.15 + cloud * 0.9, 0.0, 1.0)
	var r := rain if not world.menu_mode else 0.0
	var falling := _rain_fx.emitting or _rain_far.emitting or _flakes.emitting or _snow_near.emitting or _splashes.emitting
	if r <= 0.02 and not falling and (_rain_audio.stream == null or not _rain_audio.playing):
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var indoor := false
	if r > 0.05 and world.player is Node3D:
		if _expose_t <= 0.0:
			_expose_t = 0.25
			_indoor = not is_exposed((world.player as Node3D).global_position + Vector3.UP * 1.1)
		indoor = _indoor
	else:
		_indoor = false
	var snow_ratio := 0.0
	if cam and world.snow and r > 0.02:
		if _snow_t <= 0.0:
			_snow_t = 0.25
			_snow_k = smoothstep(0.12, 0.68, world.snow.climate(cam.global_position))
		snow_ratio = _snow_k
		var drift_at := cam.global_position + Vector3.UP * 3.0
		_flakes.global_position = drift_at
		_snow_near.global_position = cam.global_position + Vector3.UP * 1.5
	var flake_on := r * snow_ratio > 0.05 and not indoor
	if _flakes.emitting != flake_on:
		_flakes.emitting = flake_on
		_snow_near.emitting = flake_on
	var flake_amt := maxf(0.01, r * snow_ratio)
	if absf(_flakes.amount_ratio - flake_amt) > 0.01:
		_flakes.amount_ratio = flake_amt
		_snow_near.amount_ratio = flake_amt
	r *= 1.0 - snow_ratio
	var rain_on := r > 0.05 and not indoor
	if cam and rain_on:
		var sheet := cam.global_position + Vector3.UP * 7.0
		_rain_fx.global_position = sheet
		_rain_far.global_position = sheet + Vector3.UP * 4.0
		var feet := cam.global_position
		_splashes.global_position = Vector3(feet.x, world.height_at(feet.x, feet.z) + 0.06, feet.z)
	if _rain_fx.emitting != rain_on:
		_rain_fx.emitting = rain_on
		_rain_far.emitting = rain_on
		_splashes.emitting = rain_on
	var rain_amt := clampf(r, 0.05, 1.0)
	if absf(_rain_fx.amount_ratio - rain_amt) > 0.01:
		_rain_fx.amount_ratio = rain_amt
		_rain_far.amount_ratio = rain_amt * 0.85
		_splashes.amount_ratio = rain_amt
	if _rain_audio.stream and (r > 0.05 or _rain_audio.playing):
		if r > 0.05 and not _rain_audio.playing:
			var here := (world.player as Node3D).global_position if world.player is Node3D else Vector3.ZERO
			_rain_audio.stream = Sfx.stream(&"rain_leaves_loop" if ForestWorld.painted_forest_at(here.x, here.z) > 0.4 else &"rain_loop")
			_rain_audio.play(randf() * 20.0)
		var loud := r * (0.16 if indoor else 0.55)
		_rain_audio.volume_db = linear_to_db(maxf(loud, 0.0001))
		if r <= 0.05 and _rain_audio.playing:
			_rain_audio.stop()


# ---------------------------------------------------------------- persistence

func save_state() -> Dictionary:
	return {"state": String(state), "left": state_left, "cloud": cloud, "rain": rain, "wind": wind,
		"temp": temp_offset, "fog": fog_extra, "dir": [wind_dir.x, wind_dir.y], "rng": _rng.state, "dry": dry_left, "wet": ground_wet}


func load_state(d: Dictionary) -> void:
	state = StringName(str(d.get("state", "clear")))
	if not STATES.has(state):
		state = &"clear"
	state_left = float(d.get("left", 600.0))
	cloud = float(d.get("cloud", 0.1))
	rain = float(d.get("rain", 0.0))
	ground_wet = float(d.get("wet", rain))
	wind = float(d.get("wind", 0.2))
	temp_offset = float(d.get("temp", 0.0))
	fog_extra = float(d.get("fog", 0.0))
	var dir: Array = d.get("dir", [0.8, 0.6])
	wind_dir = Vector2(float(dir[0]), float(dir[1])).normalized()
	if d.has("rng"):
		_rng.state = int(d.rng)
	dry_left = float(d.get("dry", 0.0))
