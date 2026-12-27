class_name SmokeSign
extends MeshInstance3D
## A tall column of smoke over a camp, seen across the valley: people live there. It thins out once `out` is called.

const TALL := 480.0
const WIDE := 260.0
static var _noise: NoiseTexture2D

var _mat: ShaderMaterial
var _t := 0.0


func _init() -> void:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.frequency = 0.012
		n.fractal_octaves = 4
		_noise = NoiseTexture2D.new()
		_noise.noise = n
		_noise.seamless = true
		_noise.generate_mipmaps = true
	var quad := QuadMesh.new()
	quad.size = Vector2(WIDE, TALL)
	quad.center_offset = Vector3(0, TALL * 0.5, 0)
	mesh = quad
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://world/shaders/smoke_column.gdshader")
	_mat.set_shader_parameter("noise", _noise)
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-WIDE, 0, -WIDE) * 0.5, Vector3(WIDE, TALL, WIDE))


## It is lit by the day: grey at noon, all but gone against the night sky.
func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.5
	var story := get_parent() as Story
	if story == null:
		return
	var h := story.world.day_night.time_hours
	var day := smoothstep(5.0, 7.5, h) * (1.0 - smoothstep(18.5, 20.8, h))
	_mat.set_shader_parameter("smoke", Color(0.035, 0.035, 0.05).lerp(Color(0.3, 0.29, 0.3), day))


## The fire below is dead: the last of it drifts off.
func out() -> void:
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: _mat.set_shader_parameter("strength", v), 1.0, 0.0, 20.0)
	tw.tween_callback(queue_free)
