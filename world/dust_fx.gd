class_name DustFx
extends Node3D
## Puffs of dust where bodies meet the ground hard: a fall, a landing, the feet planted at the end of a lunge, the
## big beasts' stride at a run. One pool per world (POOL one-shot emitters, reused round-robin: nothing is created
## during a fight), only near the camera, at most a few a frame. On water it makes a splash instead (WaterFx).

const POOL := 14
const NEAR := 70.0          # m from the camera: further off nobody sees a puff
const PER_FRAME := 3
## Off: the puffs read as exaggerated and ugly (2026-12-01); splashes over water still play.
const ENABLED := false

var _emitters: Array[CPUParticles3D] = []
var _next := 0
var _frame := -1
var _this_frame := 0


## The world's dust (created on first use).
static func of(world: Node) -> DustFx:
	if world == null or not world.is_inside_tree():
		return null
	var d := world.get_node_or_null("DustFx") as DustFx
	if d == null:
		d = DustFx.new()
		d.name = "DustFx"
		world.add_child(d)
	return d


## A puff at `at` (on the ground) the size of `size` (0.3 a paw, 1 a body falling, 2 a mammoth).
static func puff(world: Node, at: Vector3, size: float) -> void:
	var w := world as ForestWorld
	if w and w.submersion_depth(at + Vector3.UP * 0.05) > 0.02:
		var fx := world.get_tree().get_first_node_in_group("water_fx")
		if fx and fx.has_method("disturb"):
			fx.disturb(at, clampf(size * 0.6, 0.2, 1.0))
		return
	if not ENABLED:
		return
	var d := of(world)
	if d:
		d._emit(at, size)


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX   # lit like the ground it rose from (unshaded read as steam)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_texture()
	mat.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = mat
	var fade := Gradient.new()
	fade.set_color(0, Color(0.42, 0.35, 0.27, 0.32))
	fade.set_color(1, Color(0.48, 0.41, 0.33, 0.0))
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	for i in POOL:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.one_shot = true
		p.explosiveness = 0.85
		p.lifetime = 1.1
		p.mesh = quad
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.direction = Vector3.UP
		p.spread = 75.0
		p.gravity = Vector3(0, -0.6, 0)
		p.damping_min = 2.5
		p.damping_max = 3.5
		p.color_ramp = fade
		p.scale_amount_curve = grow
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p)
		_emitters.append(p)


func _emit(at: Vector3, size: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(at) > NEAR:
		return
	var f := Engine.get_process_frames()
	if f != _frame:
		_frame = f
		_this_frame = 0
	if _this_frame >= PER_FRAME:
		return
	_this_frame += 1
	var s := clampf(size, 0.2, 2.5)
	var p := _emitters[_next]
	_next = (_next + 1) % POOL
	p.global_position = at + Vector3.UP * 0.1
	p.emission_sphere_radius = 0.15 + 0.35 * s
	p.amount = Settings.particle_amount(6 + int(10.0 * s))
	p.initial_velocity_min = 0.4 + 0.4 * s
	p.initial_velocity_max = 1.0 + 1.2 * s
	p.scale_amount_min = 0.35 + 0.35 * s
	p.scale_amount_max = 0.6 + 0.6 * s
	p.restart()
	p.emitting = true


## A soft round blob, generated once.
static func _soft_texture() -> Texture2D:
	var n := 64
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5).length() / (n * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a * (3.0 - 2.0 * a)))
	return ImageTexture.create_from_image(img)
