class_name FireFX
extends Node3D
## One fire's look, light and sound: reusable for campfires, torches, village and ceremonial fires, kilns and
## burning buildings (PRESETS). It holds no game logic: its owner (Campfire, a torch...) sets `target_intensity`,
## `ember_heat`, `wetness`, `steam`, `char_amount` and `logs_shown`, and the fire eases toward them, so
## nothing ever pops in or out.
##
## Layers (all GPU particles, materials and meshes shared through FireMaterials):
##   flames      upright tongues of procedural fire (fire_flame.gdshader), white-yellow core, orange edges
##   base        short broad flames licking at the foot of the logs
##   sparks      glowing streaks rising on turbulence and the wind, cooling from yellow to red
##   smoke       lit, soft, slowly turning billows leaning downwind; denser from wet wood, white steam in rain
##   ash         a few grey flakes drifting up and away
##   embers      bed of coals with breathing cracks of heat (fire_embers.gdshader), stays hot after the flames
##   logs        charred, with glowing cracks toward the heart
##   heat haze   screen-space shimmer above the flames (nearest LOD only)
##   light       OmniLight3D flickering on FastNoiseLite (energy, colour, range, a little movement)
##   sound       crackling loop + random pops (never the same twice) + steam hiss in the rain
##
## Level of detail is set by FireManager from the distance to the camera (FireManager.LOD_DISTANCES).

const PRESETS := {
	&"campfire": {"flames": 22, "flame_size": Vector2(0.46, 0.72), "flame_life": 0.9, "flame_r": 0.18,
		"base": 10, "base_size": Vector2(0.22, 0.2), "base_r": 0.2, "sparks": 26, "smoke": 30, "smoke_life": 10.0,
		"smoke_size": 1.1, "ash": 8, "light": 2.6, "range": 11.0, "light_y": 1.0, "haze": Vector2(1.1, 1.7),
		"embers": true, "logs": 4, "sound_db": 2.0, "local": false},
	&"torch": {"flames": 8, "flame_size": Vector2(0.13, 0.26), "flame_life": 0.5, "flame_r": 0.025,
		"base": 0, "base_size": Vector2.ZERO, "base_r": 0.0, "sparks": 5, "smoke": 10, "smoke_life": 3.5,
		"smoke_size": 0.45, "ash": 0, "light": 1.5, "range": 9.0, "light_y": 0.12, "haze": Vector2.ZERO,
		"embers": false, "logs": 0, "sound_db": -8.0, "local": true},
	&"kiln": {"flames": 8, "flame_size": Vector2(0.3, 0.45), "flame_life": 0.7, "flame_r": 0.12,
		"base": 8, "base_size": Vector2(0.2, 0.18), "base_r": 0.16, "sparks": 10, "smoke": 36, "smoke_life": 12.0,
		"smoke_size": 1.4, "ash": 4, "light": 1.8, "range": 8.0, "light_y": 0.5, "haze": Vector2.ZERO,
		"embers": true, "logs": 3, "sound_db": 0.0, "local": false},
	&"ceremonial": {"flames": 24, "flame_size": Vector2(0.36, 0.7), "flame_life": 0.95, "flame_r": 0.2,
		"base": 16, "base_size": Vector2(0.24, 0.22), "base_r": 0.26, "sparks": 60, "smoke": 36, "smoke_life": 12.0,
		"smoke_size": 1.4, "ash": 14, "light": 3.4, "range": 13.0, "light_y": 0.9, "haze": Vector2(1.3, 2.0),
		"embers": true, "logs": 6, "sound_db": 5.0, "local": false},
	&"building": {"flames": 26, "flame_size": Vector2(0.45, 0.9), "flame_life": 1.0, "flame_r": 0.9,
		"base": 0, "base_size": Vector2.ZERO, "base_r": 0.0, "sparks": 70, "smoke": 48, "smoke_life": 14.0,
		"smoke_size": 2.6, "ash": 16, "light": 4.0, "range": 16.0, "light_y": 1.5, "haze": Vector2(2.5, 3.0),
		"embers": false, "logs": 0, "sound_db": 6.0, "local": false},
}

@export var preset: StringName = &"campfire"
@export_range(0.2, 5.0, 0.05) var size := 1.0
@export_group("State (set by the owner)")
## Flame strength the fire eases toward: 0 out, 0.45 low, 0.8 normal, 1.25 high.
@export_range(0.0, 1.5, 0.01) var target_intensity := 0.0
## Heat of the coals (0..1): glows on with no flames, keeps going after them.
@export_range(0.0, 1.0, 0.01) var ember_heat := 0.0
## Wet fuel: duller flames, more and paler smoke.
@export_range(0.0, 1.0, 0.01) var wetness := 0.0
## Rain falling on the fire: white steam in the smoke and a hiss.
@export_range(0.0, 1.0, 0.01) var steam := 0.0
## How burnt the logs are (0 fresh .. 1 charcoal).
@export_range(0.0, 1.0, 0.01) var char_amount := 0.3
## How many of the preset's logs are shown (-1 = all).
@export var logs_shown := -1
@export_group("Look")
@export_range(0.0, 3.0, 0.05) var smoke_amount := 1.0
@export_range(0.0, 3.0, 0.05) var spark_amount := 1.0
@export_group("Light")
@export var light_enabled := true
@export_range(0.0, 3.0, 0.05) var light_scale := 1.0
@export var light_color := Color(1.0, 0.6, 0.28)
## May cast shadows when it is one of the nearest fires (FireManager keeps a global budget).
@export var cast_shadows := true
@export_group("Sound")
@export var sound_enabled := true
@export_range(-30.0, 12.0, 0.5) var sound_db_offset := 0.0
@export_group("LOD")
## Multiplies the LOD distances for this fire (2 = stays detailed twice as far; a ceremonial bonfire).
@export_range(0.25, 4.0, 0.05) var lod_bias := 1.0
## -1: chosen by FireManager from the distance. 0..4: forced (a torch in the player's own hand is always 0).
@export_range(-1, 4) var forced_lod := -1

var lod := -1
var intensity := 0.0   # current, eased
var _ember := 0.0
var _cfg: Dictionary
var _flames: GPUParticles3D
var _base: GPUParticles3D
var _sparks: GPUParticles3D
var _smoke: GPUParticles3D
var _ash: GPUParticles3D
var _haze: MeshInstance3D
var _embers: MeshInstance3D
var _logs: Array[MeshInstance3D] = []
var light: OmniLight3D
var _loop: AudioStreamPlayer3D
var _pops: AudioStreamPlayer3D
var _hiss: AudioStreamPlayer3D
var _pop_t := 1.0
var _shadow_ok := false
var _seed := 0.0
var _t := 0.0
var _shown: Dictionary = {}   # last values pushed to the renderer (skip unchanged ones)
var _built := false

static var _flicker: FastNoiseLite
static var _pop_streams: Array[AudioStream] = []
static var _hiss_stream: AudioStream


func _ready() -> void:
	_cfg = PRESETS.get(preset, PRESETS[&"campfire"])
	_seed = randf() * 1000.0
	if _flicker == null:
		_flicker = FastNoiseLite.new()
		_flicker.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_flicker.frequency = 1.0
		_flicker.fractal_octaves = 3
	_build()
	_built = true
	intensity = target_intensity
	_ember = ember_heat
	set_lod(4 if forced_lod < 0 else forced_lod)  # nothing shown until the manager has measured the distance
	FireManager.register(self)


## Re-registered whenever it comes back into the tree (a torch handed over, a fire moved under another node).
func _enter_tree() -> void:
	if _built:
		FireManager.register(self)


func _exit_tree() -> void:
	FireManager.unregister(self)


# ---------------------------------------------------------------- build

func _build() -> void:
	var s := size
	var c := _cfg
	var key := "%s|%.2f" % [preset, s]
	if c.embers:
		_embers = MeshInstance3D.new()
		_embers.name = "Embers"
		_embers.mesh = FireMaterials.ember_mesh()
		_embers.material_override = FireMaterials.ember_material()
		_embers.scale = Vector3.ONE * s
		_embers.position = Vector3(0, 0.03 * s, 0)
		_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_embers)
	for i in int(c.logs):
		var lg := MeshInstance3D.new()
		lg.mesh = Graybox.cylinder(0.045, 0.06, 0.75, 7)
		lg.material_override = FireMaterials.log_material()
		lg.position = Vector3(0, 0.16, 0) * s
		lg.rotation_degrees = Vector3(62, 360.0 / float(c.logs) * i + 10.0, 0)
		lg.scale = Vector3.ONE * s
		add_child(lg)
		_logs.append(lg)
	var y0 := (0.18 if c.logs > 0 else 0.0) * s
	var fs: Vector2 = c.flame_size * s
	_flames = _emitter("Flames", int(c.flames), float(c.flame_life), FireMaterials.quad(fs.x, fs.y, &"flame"),
		FireMaterials.process(key + "|flame", _flame_process.bind(s, float(c.flame_r) * s), 0.35))
	_flames.position = Vector3(0, y0, 0)
	_flames.local_coords = bool(c.local)
	_flames.visibility_aabb = AABB(Vector3(-1, -0.3, -1) * s, Vector3(2, 2.6, 2) * s)
	if int(c.base) > 0:
		var bs: Vector2 = c.base_size * s
		_base = _emitter("BaseFlames", int(c.base), 0.55, FireMaterials.quad(bs.x, bs.y, &"base"),
			FireMaterials.process(key + "|base", _base_process.bind(s, float(c.base_r) * s), 0.15))
		_base.position = Vector3(0, 0.05 * s, 0)
		_base.visibility_aabb = AABB(Vector3(-0.6, -0.2, -0.6) * s, Vector3(1.2, 1.0, 1.2) * s)
	_sparks = _emitter("Sparks", maxi(int(float(c.sparks) * spark_amount), 1), 2.4, FireMaterials.spark_mesh(),
		FireMaterials.process(key + "|spark", _spark_process.bind(s, float(c.flame_r) * s), 1.1))
	_sparks.position = Vector3(0, y0 + 0.15 * s, 0)
	_sparks.visibility_aabb = AABB(Vector3(-4, -0.5, -4) * s, Vector3(8, 9, 8) * s)
	var ss := float(c.smoke_size) * s
	_smoke = _emitter("Smoke", maxi(int(float(c.smoke) * clampf(smoke_amount, 0.3, 3.0)), 2), float(c.smoke_life),
		FireMaterials.quad(ss, ss, &"smoke"), FireMaterials.process(key + "|smoke", _smoke_process.bind(s), 0.9))
	_smoke.position = Vector3(0, y0 + float(c.flame_size.y) * 0.8 * s, 0)
	_smoke.visibility_aabb = AABB(Vector3(-9, -1, -9) * s, Vector3(18, 18, 18) * s)
	_smoke.preprocess = float(c.smoke_life) * 0.5 if target_intensity > 0.0 else 0.0
	if int(c.ash) > 0:
		_ash = _emitter("Ash", int(c.ash), 5.0, FireMaterials.ash_mesh(),
			FireMaterials.process(key + "|ash", _ash_process.bind(s), 0.7))
		_ash.position = Vector3(0, y0 + 0.3 * s, 0)
		_ash.visibility_aabb = AABB(Vector3(-4, -1, -4) * s, Vector3(8, 6, 8) * s)
	var hz: Vector2 = c.haze
	if hz != Vector2.ZERO:
		_haze = MeshInstance3D.new()
		_haze.name = "HeatHaze"
		_haze.mesh = FireMaterials.quad(hz.x * s, hz.y * s, &"haze")
		_haze.position = Vector3(0, y0 + float(c.flame_size.y) * s + hz.y * s * 0.35, 0)
		_haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_haze)
	if light_enabled:
		light = OmniLight3D.new()
		light.name = "Light"
		light.light_color = light_color
		light.omni_range = float(c.range) * sqrt(s)
		light.light_energy = 0.0
		light.shadow_enabled = false
		light.shadow_bias = 0.08
		light.light_size = 0.15 * s  # soft contact shadows
		light.position = Vector3(0, float(c.light_y) * s, 0)
		light.distance_fade_enabled = true
		light.distance_fade_begin = FireManager.LOD_DISTANCES[2] * lod_bias
		light.distance_fade_length = 25.0
		add_child(light)
	if sound_enabled:
		_loop = _player(Sfx.stream(&"fire_loop"), 4.0 * sqrt(s), 30.0 * sqrt(s))
		_pops = _player(null, 3.0 * sqrt(s), 24.0 * sqrt(s))
		_hiss = _player(_hiss_loop(), 3.0, 20.0)


func _emitter(n: String, amount: int, life: float, mesh: Mesh, pm: ParticleProcessMaterial) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = n
	p.amount = Settings.particle_amount(amount)
	p.lifetime = life
	p.randomness = 0.35
	p.process_material = pm
	p.draw_pass_1 = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.fixed_fps = 30
	p.interpolate = true
	p.emitting = false
	add_child(p)
	return p


func _player(stream: AudioStream, unit: float, max_d: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = stream
	a.bus = &"SFX"
	a.unit_size = unit
	a.max_distance = max_d
	a.attenuation_filter_cutoff_hz = 7000.0
	a.position = Vector3(0, 0.4 * size, 0)
	add_child(a)
	return a


static func _flame_process(s: float, r: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = r
	pm.direction = Vector3.UP
	pm.spread = 7.0
	pm.initial_velocity_min = 0.25 * s
	pm.initial_velocity_max = 0.6 * s
	pm.gravity = Vector3(0, 0.9 * s, 0)
	pm.damping_min = 0.4
	pm.damping_max = 0.9
	pm.scale_min = 0.7
	pm.scale_max = 1.2
	pm.scale_curve = FireMaterials.curve_tex([Vector2(0, 0.55), Vector2(0.25, 1.0), Vector2(1.0, 0.35)])
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.35
	pm.turbulence_noise_scale = 2.2
	pm.turbulence_noise_speed = Vector3(0, 0.6, 0)
	pm.turbulence_influence_min = 0.04
	pm.turbulence_influence_max = 0.1
	return pm


static func _base_process(s: float, r: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = r
	pm.emission_ring_inner_radius = r * 0.35
	pm.emission_ring_height = 0.02
	pm.direction = Vector3.UP
	pm.spread = 10.0
	pm.initial_velocity_min = 0.1 * s
	pm.initial_velocity_max = 0.25 * s
	pm.gravity = Vector3(0, 0.4 * s, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.1
	pm.scale_curve = FireMaterials.curve_tex([Vector2(0, 0.6), Vector2(0.3, 1.0), Vector2(1.0, 0.4)])
	return pm


static func _spark_process(s: float, r: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = r
	pm.direction = Vector3.UP
	pm.spread = 22.0
	pm.initial_velocity_min = 1.0 * s
	pm.initial_velocity_max = 2.6 * s
	pm.gravity = Vector3(0, 0.25, 0)   # hot air carries them up for a while, then they slow and drift
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.particle_flag_align_y = true
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.scale_curve = FireMaterials.curve_tex([Vector2(0, 1.0), Vector2(0.7, 0.6), Vector2(1.0, 0.0)])
	pm.color_ramp = FireMaterials.gradient_tex([[0.0, Color(3.0, 2.2, 1.0, 1.0)], [0.25, Color(2.2, 0.9, 0.2, 1.0)],
		[0.7, Color(0.9, 0.18, 0.03, 0.8)], [1.0, Color(0.3, 0.03, 0.0, 0.0)]], true)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 2.0
	pm.turbulence_noise_scale = 1.6
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.06
	pm.lifetime_randomness = 0.6
	return pm


static func _smoke_process(s: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.12 * s
	pm.direction = Vector3.UP
	pm.spread = 9.0
	pm.initial_velocity_min = 0.7 * s
	pm.initial_velocity_max = 1.1 * s
	pm.gravity = Vector3(0, 0.12, 0)  # warm smoke keeps rising
	pm.damping_min = 0.02
	pm.damping_max = 0.06
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -9.0
	pm.angular_velocity_max = 9.0
	pm.scale_min = 0.8
	pm.scale_max = 1.2
	pm.scale_curve = FireMaterials.curve_tex([Vector2(0, 0.25), Vector2(0.4, 1.4), Vector2(1.0, 3.2)])
	# no turbulence: GPU turbulence replaces the velocity bit by bit and the plume would stop rising; the billows
	# get their churn from the shader's noise and their own slow spin
	return pm


static func _ash_process(s: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.2 * s
	pm.direction = Vector3.UP
	pm.spread = 30.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 1.2
	pm.gravity = Vector3(0, -0.12, 0)
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.turbulence_influence_min = 0.1
	pm.turbulence_influence_max = 0.2
	pm.color_ramp = FireMaterials.gradient_tex([[0.0, Color(0.6, 0.58, 0.55, 0.0)], [0.15, Color(0.6, 0.58, 0.55, 0.9)],
		[1.0, Color(0.4, 0.39, 0.37, 0.0)]])
	return pm


# ---------------------------------------------------------------- level of detail

## 0: everything; 1: fewer particles, no haze; 2: simplified, no base flames / sparks / shadows; 3: minimal
## (a few flames and the plume); 4: nothing drawn, no processing (the owner's logic carries on).
func set_lod(level: int) -> void:
	if forced_lod >= 0 and level < 4:  # forced detail, but still nothing while hidden
		level = forced_lod
	if level == lod:
		return
	lod = level
	visible = level < 4
	set_process(level <= 1)
	if _haze:
		_haze.visible = level == 0
	if _ash:
		_ash.visible = level == 0
	if _base:
		_base.visible = level <= 1
	_sparks.visible = level <= 1
	if _embers:
		_embers.visible = level <= 2
	for l in _logs:
		l.visible = level <= 2 and _log_index_shown(l)
	if light:
		light.visible = level <= 2
		if level > 1:
			set_shadow(false)
	if level >= 2:
		_stop_audio()
	_shown.clear()
	_apply()


func set_shadow(on: bool) -> void:
	on = on and cast_shadows and light != null
	if on == _shadow_ok:
		return
	_shadow_ok = on
	if light:
		light.shadow_enabled = on


func wants_shadow() -> bool:
	# in full sun a fire's own shadow is washed out and costs a cube-map pass (~1.5 ms): only at dusk, night, overcast
	return cast_shadows and light != null and light.visible and intensity > 0.2 and DayNight.daylight < 0.7


func _log_index_shown(l: MeshInstance3D) -> bool:
	return logs_shown < 0 or _logs.find(l) < logs_shown


# ---------------------------------------------------------------- per frame / per tick

func _process(delta: float) -> void:
	_step(delta)


## Far fires (LOD 2-3) are stepped by FireManager a few times a second instead of every frame.
func tick_far(dt: float) -> void:
	if lod >= 2 and lod <= 3:
		_step(dt)


## Is the fire showing anything at all (flames, coals or smoke still clearing)?
func is_active() -> bool:
	return intensity > 0.005 or target_intensity > 0.0 or _ember > 0.01 or ember_heat > 0.0


func _step(dt: float) -> void:
	_t += dt
	# ease toward the owner's state: flames grow over a few seconds and die down more slowly
	var rate := 0.45 if target_intensity > intensity else 0.3
	intensity = move_toward(intensity, target_intensity, rate * dt)
	_ember = move_toward(_ember, ember_heat, 0.15 * dt)
	_apply()
	if lod <= 1:
		_audio(dt)


func _apply() -> void:
	if not _built or lod >= 4:
		return
	var i := intensity
	var lod_k: float = [1.0, 0.6, 0.38, 0.22, 0.0][lod]
	var flame_ratio := clampf(i / 1.25, 0.0, 1.0)
	_set_ratio(_flames, flame_ratio * lerpf(1.0, lod_k, 0.7), i > 0.01)
	if _base:
		_set_ratio(_base, clampf(i / 0.9, 0.0, 1.0) * lod_k, i > 0.03 and lod <= 1)
	_set_ratio(_sparks, clampf((i - 0.25) / 1.0, 0.0, 1.0) * lod_k * (1.0 - wetness * 0.7), i > 0.3 and lod <= 1)
	# smoke: some from any fire, a lot from a smouldering or wet one, and steam when rain hits it
	var smoulder := clampf(_ember - i, 0.0, 1.0)
	var smoke_k := clampf(0.35 + i * 0.45 + smoulder * 0.5 + wetness * 0.6 + steam * 0.4, 0.0, 1.0) * smoke_amount if (i > 0.02 or smoulder > 0.05) else 0.0
	_set_ratio(_smoke, clampf(smoke_k, 0.0, 1.0) * maxf(lod_k, 0.5), smoke_k > 0.04)
	if _ash:
		_set_ratio(_ash, clampf(i, 0.0, 1.0), i > 0.2 and lod == 0)
	_param(_flames, &"intensity", snappedf(i, 0.01))
	_param(_flames, &"wetness", snappedf(wetness, 0.02))
	if _base:
		_param(_base, &"intensity", snappedf(i, 0.01))
	_param(_smoke, &"density", snappedf(0.85 + wetness * 0.9 + smoulder * 0.4, 0.02))
	_param(_smoke, &"steam", snappedf(maxf(steam, wetness * 0.3), 0.02))
	if _haze:
		_param(_haze, &"intensity", snappedf(i, 0.02))
		_haze.visible = lod == 0 and i > 0.25
	var coal := clampf(maxf(_ember, i * 0.9), 0.0, 1.0)
	if _embers:
		_param(_embers, &"heat", snappedf(coal, 0.01))
		_param(_embers, &"wet", snappedf(wetness, 0.02))
	for l in _logs:
		_param(l, &"heat", snappedf(coal * 0.85, 0.01))
		_param(l, &"charred", snappedf(char_amount, 0.02))
		_param(l, &"wet", snappedf(wetness, 0.02))
		l.visible = lod <= 2 and _log_index_shown(l)
	_light_step()


func _set_ratio(p: GPUParticles3D, ratio: float, on: bool) -> void:
	if p == null:
		return
	if p.emitting != on:
		p.emitting = on  # emitting = false lets the live particles finish: nothing vanishes at once
	var r := snappedf(clampf(ratio, 0.0, 1.0), 0.02)
	if on and not is_equal_approx(p.amount_ratio, r):
		p.amount_ratio = maxf(r, 0.02)


## Without a GPU (headless tests) there are no per-instance shader parameters to set.
static var _no_gpu := DisplayServer.get_name() == "headless"


func _param(gi: GeometryInstance3D, n: StringName, v: float) -> void:
	if _no_gpu:
		return
	var key := gi.get_instance_id() * 31 + n.hash()
	if _shown.get(key, -1.0) == v:
		return
	_shown[key] = v
	gi.set_instance_shader_parameter(n, v)


func _light_step() -> void:
	if light == null or not light.visible:
		return
	var glow := maxf(intensity, _ember * 0.22)
	if glow <= 0.002:
		light.light_energy = 0.0
		return
	var tt := _t * 2.2 + _seed
	var n1 := _flicker.get_noise_1d(tt)                 # slow breathing of the whole fire
	var n2 := _flicker.get_noise_1d(tt * 3.7 + 51.0)    # quicker flutter, small
	var flick := 1.0 + n1 * 0.22 + n2 * 0.09
	var base: float = float(_cfg.light) * light_scale
	light.light_energy = base * glow * flick * (1.0 - wetness * 0.25)
	# farther fires light a smaller patch (a light costs by the screen area it covers)
	var lod_range: float = [1.0, 0.8, 0.5, 0.4, 0.4][lod]
	light.omni_range = float(_cfg.range) * sqrt(size) * (0.6 + 0.4 * clampf(glow, 0.0, 1.2)) * (1.0 + n1 * 0.04) * lod_range
	# low fires and coals are redder; a roaring one whiter
	var warm := clampf(glow, 0.0, 1.25) / 1.25
	light.light_color = light_color.lerp(Color(1.0, 0.38, 0.12), (1.0 - warm) * 0.6).lerp(Color(1.0, 0.72, 0.45), maxf(warm - 0.8, 0.0))
	if lod == 0:
		light.position = Vector3(n2 * 0.05, float(_cfg.light_y) * size + n1 * 0.06, _flicker.get_noise_1d(tt + 99.0) * 0.05)


# ---------------------------------------------------------------- sound

func _audio(dt: float) -> void:
	if _loop == null or not sound_enabled:
		return
	var i := intensity
	var vol_base: float = float(_cfg.sound_db) + sound_db_offset
	var want_loop := i > 0.03 and lod <= 1
	if want_loop != _loop.playing:
		if want_loop:
			_loop.play(randf() * maxf(_loop.stream.get_length() - 0.5, 0.0) if _loop.stream else 0.0)
		else:
			_loop.stop()
	if _loop.playing:
		_loop.volume_db = vol_base + linear_to_db(clampf(i, 0.05, 1.3))
		_loop.pitch_scale = 0.9 + 0.12 * clampf(i, 0.0, 1.25)
	# pops and cracks: random intervals, pitch and loudness, more often in a big fire
	if i > 0.15 or _ember > 0.3:
		_pop_t -= dt * (0.4 + i)
		if _pop_t <= 0.0:
			_pop_t = randf_range(0.35, 2.8)
			_pops.stream = _random_pop()
			_pops.pitch_scale = randf_range(0.75, 1.35)
			_pops.volume_db = vol_base - 4.0 + randf_range(-6.0, 3.0) + linear_to_db(clampf(maxf(i, _ember * 0.5), 0.1, 1.2))
			_pops.play()
	var want_hiss := steam > 0.05 and (i > 0.05 or _ember > 0.1)
	if want_hiss != _hiss.playing:
		if want_hiss:
			_hiss.play(randf() * 2.0)
		else:
			_hiss.stop()
	if _hiss.playing:
		_hiss.volume_db = vol_base - 6.0 + linear_to_db(clampf(steam, 0.05, 1.0))


func _stop_audio() -> void:
	for a in [_loop, _pops, _hiss]:
		if a and a.playing:
			a.stop()


## Short cracks of resin and splitting wood, synthesized once in several variants (and the recorded crackle):
## one is picked at random each time, with its own pitch and loudness, so no two pops sound alike.
static func _random_pop() -> AudioStream:
	if _pop_streams.is_empty():
		for k in 7:
			var b := SoundSynth.noise(0.05 + 0.02 * (k % 3), 7500.0 - k * 500.0, 1800.0 + k * 150.0, 0.0004, 0.008 + k * 0.002, 1.0, 900 + k)
			if k % 2 == 0:
				SoundSynth.mix(b, SoundSynth.noise(0.03, 3000.0, 300.0, 0.0005, 0.012, 0.5, 950 + k), 0.004)
			_pop_streams.append(SoundSynth.to_stream(SoundSynth.normalize(b, 0.8)))
		var rec := load("res://assets/audio/AMB_Campfire_Crackle.wav") as AudioStream
		if rec:
			_pop_streams.append(rec)
	return _pop_streams[randi() % _pop_streams.size()]


static func _hiss_loop() -> AudioStream:
	if _hiss_stream == null:
		var b := SoundSynth.noise(3.0, 9000.0, 2500.0, 0.0, 99.0, 0.6, 1201)
		var rng := RandomNumberGenerator.new()
		rng.seed = 1202
		for k in 40:  # droplets spitting on the coals
			SoundSynth.mix(b, SoundSynth.noise(0.04, 6000.0, 1500.0, 0.001, 0.02, rng.randf_range(0.3, 0.8), 1210 + k), rng.randf_range(0.0, 2.9))
		var w := SoundSynth.to_stream(SoundSynth.make_loop(SoundSynth.normalize(b, 0.45), 0.25), true)
		_hiss_stream = w
	return _hiss_stream
