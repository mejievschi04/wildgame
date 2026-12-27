class_name WaterFx
extends Node
## Shared water reactions: a few surface rings, a small splash pool, the sound and sight of being under (Underwater).
## No per-water simulation. The shader reads the rings; this node only keeps four of them.

const SLOTS := 4
const EARSHOT := 60.0  # m: how far the river is heard

var world: ForestWorld
var _ring := [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
var _slot := 0
var _splash: Array[GPUParticles3D] = []
var _splash_i := 0
var _under := 0.0
var _view: Underwater
var _lp: AudioEffectLowPassFilter
var _bed: AudioStreamPlayer3D
var _bubble_t := 0.0
var _bed_t := 0.0


func _ready() -> void:
	add_to_group("water_fx")
	var bus := AudioServer.get_bus_index(&"Ambience")
	if bus >= 0:
		_lp = AudioEffectLowPassFilter.new()
		_lp.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(bus, _lp)
	for i in SLOTS:
		var p := GPUParticles3D.new()
		p.amount = 14
		p.lifetime = 0.7
		p.one_shot = true
		p.explosiveness = 0.9
		p.emitting = false
		p.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 4, 6))
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 55.0
		pm.initial_velocity_min = 0.8
		pm.initial_velocity_max = 2.4
		pm.gravity = Vector3(0, -6.0, 0)
		pm.scale_min = 0.04
		pm.scale_max = 0.12
		p.process_material = pm
		var quad := QuadMesh.new()
		quad.size = Vector2(0.16, 0.16)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.85, 0.9, 0.88, 0.7)
		quad.material = m
		p.draw_pass_1 = quad
		add_child(p)
		_splash.append(p)
	_bed = AudioStreamPlayer3D.new()
	_bed.stream = Sfx.stream(&"river_loop")
	_bed.bus = &"Ambience"
	_bed.unit_size = 14.0
	_bed.max_distance = 70.0
	_bed.volume_db = -80.0
	add_child(_bed)


func _exit_tree() -> void:
	if _lp:
		var bus := AudioServer.get_bus_index(&"Ambience")
		if bus >= 0:
			for i in AudioServer.get_bus_effect_count(bus):
				if AudioServer.get_bus_effect(bus, i) == _lp:
					AudioServer.remove_bus_effect(bus, i)
					break
		_lp = null


## A splash or a wake. strength 0..1. Reuses one of four rings and, if strong enough, one particle burst.
func disturb(at: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.05, 1.0)
	_ring[_slot] = Vector4(at.x, at.z, float(Time.get_ticks_msec()) * 0.001, s)
	_push_ring(_slot)
	_slot = (_slot + 1) % SLOTS
	if s < 0.35 or int(water_quality()) < 2:
		return
	var p := _splash[_splash_i]
	_splash_i = (_splash_i + 1) % SLOTS
	p.global_position = at + Vector3.UP * 0.15
	var pm := p.process_material as ParticleProcessMaterial
	pm.initial_velocity_max = lerpf(1.2, 3.4, s)
	p.amount = Settings.particle_amount(8 + int(s * 10.0))
	p.restart()
	p.emitting = true


func _push_ring(i: int) -> void:
	RenderingServer.global_shader_parameter_set(StringName("ripple_%d" % i), _ring[i])


func _process(delta: float) -> void:
	var now := float(Time.get_ticks_msec()) * 0.001
	for i in SLOTS:
		var r: Vector4 = _ring[i]
		if r.w > 0.0 and now - r.z > 2.6:
			_ring[i] = Vector4.ZERO
			_push_ring(i)
	_underwater(delta)
	_bed_audio(delta)


func _underwater(delta: float) -> void:
	if world == null or world.day_night == null:
		return
	if _view == null:
		_view = Underwater.new()
		_view.name = "Underwater"
		_view.world = world
		add_child(_view)
	_view.update(delta)
	_under = _view.amount
	if _lp:
		var hz := lerpf(20000.0, 650.0, _under)
		if absf(_lp.cutoff_hz - hz) > 40.0:
			_lp.cutoff_hz = hz
	if _under < 0.02:
		return
	# the air's own haze ends at the surface: the water's is drawn by Underwater
	var env := world.day_night.environment
	env.fog_density = lerpf(env.fog_density, 0.0, _under)
	env.fog_height_density = lerpf(env.fog_height_density, 0.0, _under)
	env.fog_sky_affect = lerpf(env.fog_sky_affect, 0.0, _under)
	env.volumetric_fog_enabled = false


func _bed_audio(delta: float) -> void:
	_bed_t -= delta
	if _bed_t > 0.0:
		return
	_bed_t = 0.12
	if _bed.stream == null or world == null or world.player == null:
		return
	var p := (world.player as Node3D).global_position
	var d := world.water_distance(p.x, p.z)
	if d > EARSHOT:
		if _bed.playing:
			_bed.stop()
		return
	# the sound comes from the water: down the slope of the distance to it, as far as the bank
	var creek := world.creek_distance(p.x, p.z) + 7.0 < world.river_distance(p.x, p.z)
	var to := Vector2(world.water_distance(p.x - 1.5, p.z) - world.water_distance(p.x + 1.5, p.z),
		world.water_distance(p.x, p.z - 1.5) - world.water_distance(p.x, p.z + 1.5)) / 3.0
	var reach := maxf(d - 9.0, 0.0)
	_bed.global_position = _bed.global_position.lerp(p + Vector3(to.x, 0.0, to.y).limit_length(1.0) * reach, 0.35) \
		if _bed.playing else p
	var bed := Sfx.stream(&"stream_loop" if creek else &"river_loop")
	if _bed.stream != bed:
		_bed.stream = bed
	if not _bed.playing:
		_bed.play(randf() * 20.0)
	var close := 1.0 - smoothstep(6.0, EARSHOT, d)
	_bed.volume_db = linear_to_db(maxf(close * (0.4 if creek else 0.44), 0.0001))


func water_quality() -> float:
	return float(Settings.get_value("video", "water"))
