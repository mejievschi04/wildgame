class_name CaveFX
extends Node3D
## The cave's air, small and local, each effect owned by a room so it is drawn and simulated only while that room is
## in sight (CaveDressing.set_visible_rooms turns `emitting` off with `visible`):
##  · dust turning in the daylight down the chimney (only as bright as the day out there);
##  · drops falling where the ceiling drips (the bake's drip emitters), a fleck of splash where they land;
##  · a low mist lying on the lake, thicker under the fall;
##  · the player's breath showing when the air is cold (cave air near the mouths in winter, ice-cold rooms);
##  · now and then a few pebbles off the roof of the rooms with loose rock overhead, with their knock.
## Budget: every count goes through Settings.particle_amount; drips farther than DRIP_RANGE from the camera stop.

const DRIP_RANGE := 22.0
const BREATH_BELOW_C := 6.0
## Rooms whose roof sheds grit (breakdown under a shaft, a squeeze in shattered rock).
const LOOSE_ROOFS := ["chimney", "squeeze", "cavern", "climb"]

var dressing: CaveDressing
var cave: UndergroundCave
var _dust: Array[GPUParticles3D] = []
var _drips: Array = []            # [GPUParticles3D, Vector3]
var _breath: GPUParticles3D
var _breath_t := 0.0
var _pebble_t := 20.0
var _tick := 0.0
var _rng := RandomNumberGenerator.new()


func build(d: CaveDressing) -> void:
	dressing = d
	cave = d.cave
	name = "FX"
	_rng.seed = hash(String(cave.def.id)) ^ 0x5eed
	for L: Dictionary in cave.meta.lights:
		if String(L.type) == "skylight":
			_shaft_dust(L)
	for e: Dictionary in cave.meta.emitters:
		if String(e.type) == "drip":
			_drip(Vector3(float(e.pos[0]), float(e.pos[1]), float(e.pos[2])))
	for w: Dictionary in cave.meta.water:
		if not bool(w.get("stream", false)):
			_lake_mist(w)
	_breath = _make_breath()


# ---------------------------------------------------------------- builders

static func _soft_quad(size: float, color: Color, shaded: bool) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	m.albedo_texture = CaveMaterials.puff_texture()
	m.proximity_fade_enabled = true  # no hard line where a puff meets the rock or the water
	m.proximity_fade_distance = 0.6
	# lit: seen only where a light (the shaft, a torch) finds it, never glowing on its own
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX if shaded else BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_receive_shadows = true
	quad.material = m
	return quad


func _particles(amount: int, life: float, box: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = Settings.particle_amount(amount)
	p.lifetime = life
	p.local_coords = false
	p.visibility_aabb = AABB(-box - Vector3.ONE * 2.0, box * 2.0 + Vector3.ONE * 4.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _own_at(n: Node3D, at: Vector3) -> void:
	add_child(n)
	n.global_position = at
	dressing._own(dressing._room_of(at + Vector3.UP * 0.5), n)


func _shaft_dust(L: Dictionary) -> void:
	var bottom := Vector3(float(L.bottom[0]), float(L.bottom[1]), float(L.bottom[2]))
	var floor_y := float(L.floor)
	var h := bottom.y - floor_y
	var r := float(L.radius)
	var p := _particles(90, 14.0, Vector3(r * 1.3, h * 0.5, r * 1.3))
	p.name = "ShaftDust"
	p.preprocess = 14.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(r * 1.1, h * 0.5, r * 1.1)
	pm.direction = Vector3.DOWN
	pm.spread = 180.0
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.05
	pm.gravity = Vector3(0, -0.02, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.turbulence_influence_min = 0.04
	pm.turbulence_influence_max = 0.1
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.color_ramp = _fade_ramp(Color(1, 1, 1, 0.0), Color(1, 0.97, 0.9, 0.5))
	p.process_material = pm
	p.draw_pass_1 = _soft_quad(0.02, Color(1.0, 0.96, 0.86), true)
	p.visibility_range_end = 45.0
	_own_at(p, Vector3(bottom.x, floor_y + h * 0.5, bottom.z))
	_dust.append(p)


func _drip(at: Vector3) -> void:
	# the drop falls from the ceiling over `at` to the floor under it
	var f := cave.floor_at(at)
	var top := at.y
	var floor_y := f if not is_nan(f) else at.y - 2.0
	var p := _particles(3, 0.9, Vector3(0.3, (top - floor_y) * 0.5, 0.3))
	p.name = "Drip"
	p.set_meta("cave_drip", true)  # CaveFX starts and stops it by distance
	p.randomness = 0.8
	p.explosiveness = 0.0
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.DOWN
	pm.spread = 0.0
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	p.process_material = pm
	p.lifetime = clampf(sqrt(2.0 * maxf(top - floor_y, 0.3) / 9.8), 0.25, 1.6)
	var drop := QuadMesh.new()
	drop.size = Vector2(0.012, 0.06)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.albedo_color = Color(0.75, 0.8, 0.82, 0.55)
	m.metallic_specular = 1.0
	m.roughness = 0.05
	drop.material = m
	p.draw_pass_1 = drop
	p.visibility_range_end = DRIP_RANGE
	p.emitting = false
	_own_at(p, Vector3(at.x, top - 0.05, at.z))
	_drips.append([p, at])


func _lake_mist(w: Dictionary) -> void:
	var box: Array = w.box
	var level := float(w.level)
	var c := Vector3((float(box[0]) + float(box[1])) * 0.5, level + 0.35, (float(box[2]) + float(box[3])) * 0.5)
	var ext := Vector3((float(box[1]) - float(box[0])) * 0.42, 0.25, (float(box[3]) - float(box[2])) * 0.42)
	var p := _particles(28, 16.0, ext)
	p.name = "LakeMist_%s" % w.id
	p.preprocess = 16.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = Vector3(1, 0, 0)
	pm.spread = 180.0
	pm.flatness = 1.0
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.2
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.7
	pm.scale_max = 1.5
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color_ramp = _fade_ramp(Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.07))
	p.process_material = pm
	p.draw_pass_1 = _soft_quad(4.5, Color(0.8, 0.84, 0.86), true)
	p.visibility_range_end = 60.0
	_own_at(p, c)
	# under the fall the spray keeps it thick: handled by the fall's own spray (CaveDressing._falls)


func _make_breath() -> GPUParticles3D:
	var p := _particles(6, 1.6, Vector3(0.3, 0.3, 0.3))
	p.name = "Breath"
	p.one_shot = true
	p.explosiveness = 0.35
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.15, -1)
	pm.spread = 14.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.45
	pm.gravity = Vector3(0, 0.05, 0)
	pm.damping_min = 0.5
	pm.damping_max = 0.9
	pm.scale_min = 0.6
	pm.scale_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.3))
	grow.add_point(Vector2(1, 1.4))
	var ct := CurveTexture.new()
	ct.curve = grow
	pm.scale_curve = ct
	pm.color_ramp = _fade_ramp(Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.16), 0.15)
	p.process_material = pm
	p.local_coords = true  # the puff leaves the mouth in the head's frame
	p.draw_pass_1 = _soft_quad(0.22, Color(0.9, 0.92, 0.95), true)
	add_child(p)
	return p


func _pebbles(at: Vector3) -> void:
	var p := _particles(5, 2.0, Vector3(1, 3, 1))
	p.one_shot = true
	p.explosiveness = 0.7
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.3
	pm.direction = Vector3.DOWN
	pm.spread = 20.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 0.8
	pm.gravity = Vector3(0, -9.8, 0)
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.25
	pm.collision_friction = 0.6
	pm.angular_velocity_min = -360.0
	pm.angular_velocity_max = 360.0
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	p.process_material = pm
	var bit := BoxMesh.new()
	bit.size = Vector3(0.03, 0.025, 0.035)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.42, 0.39, 0.35)
	m.roughness = 0.95
	bit.material = m
	p.draw_pass_1 = bit
	add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	Sfx.play(&"stone_knock", at + Vector3.DOWN * 2.0, -16.0, 0.3, 1.6)


static func _fade_ramp(a: Color, b: Color, hold := 0.3) -> GradientTexture1D:
	var g := Gradient.new()
	g.set_color(0, a)
	g.set_color(1, a)
	g.add_point(hold, b)
	g.add_point(1.0 - hold * 0.5, b)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := cam.global_position
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.3
		_slow_update(at)
	_update_breath(delta, cam)
	_update_pebbles(delta, at)


func _slow_update(at: Vector3) -> void:
	var dn := cave.world.day_night
	var day := dn.daylight * (1.0 - 0.6 * dn.cloud_cover) if dn else 1.0
	for p in _dust:
		p.amount_ratio = clampf(day, 0.0, 1.0)
	# drips: near ones fall, far ones stop (their room may still be in sight)
	for d: Array in _drips:
		var p: GPUParticles3D = d[0]
		p.emitting = p.visible and (d[1] as Vector3).distance_to(at) < DRIP_RANGE


func _update_breath(delta: float, cam: Camera3D) -> void:
	_breath_t -= delta
	if _breath_t > 0.0:
		return
	_breath_t = _rng.randf_range(3.2, 4.2)
	var w := cave.world
	if not cave.in_cave_air(cam.global_position):
		return
	var outside := w.day_night.ambient_temperature() + (w.weather.temp_offset if w.weather else 0.0) if w.day_night else 10.0
	var t := cave.temperature_at(cam.global_position, outside)
	if t > BREATH_BELOW_C:
		return
	if _breath.get_parent() != cam:
		_breath.reparent(cam, false)
	_breath.position = Vector3(0, -0.12, -0.25)
	_breath.amount_ratio = clampf((BREATH_BELOW_C - t) / 10.0 + 0.4, 0.4, 1.0)
	_breath.restart()


func _update_pebbles(delta: float, at: Vector3) -> void:
	_pebble_t -= delta
	if _pebble_t > 0.0:
		return
	_pebble_t = _rng.randf_range(25.0, 70.0)
	var r := cave.room_at(at)
	if r < 0 or not String(cave.rooms[r].id) in LOOSE_ROOFS:
		return
	# somewhere above, a few metres off the player, where there is a roof
	for i in 6:
		var off := Vector3(_rng.randf_range(-7, 7), 0.0, _rng.randf_range(-7, 7))
		if off.length() < 2.5:
			continue
		var p := at + off
		var f := cave.floor_at(p)
		if is_nan(f):
			continue
		var head := cave.clearance_at(Vector3(p.x, f + 0.5, p.z))
		if is_nan(head) or head == INF or head < 2.5:
			continue
		_pebbles(Vector3(p.x, f + head - 0.2, p.z))
		return


func _exit_tree() -> void:
	if _breath and is_instance_valid(_breath) and _breath.get_parent() != self:
		_breath.queue_free()
