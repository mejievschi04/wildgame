class_name CaveMaterials
extends RefCounted
## Shared materials of the underground: one rock material for every cave chunk, one for the instanced formations,
## the cave water, the light shafts. Built once, on first use (the texture arrays load only when a cave streams in).

static var _rock: ShaderMaterial
static var _formation: ShaderMaterial
static var _water: ShaderMaterial
static var _shaft: ShaderMaterial
static var _noise: Texture2D


static func noise_texture() -> Texture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.seed = ForestWorld.SEED + 77
		n.frequency = 0.035
		n.fractal_octaves = 4
		var img := n.get_seamless_image(256, 256)
		img.generate_mipmaps()
		_noise = ImageTexture.create_from_image(img)
	return _noise


static func rock() -> ShaderMaterial:
	if _rock == null:
		_rock = ShaderMaterial.new()
		_rock.shader = preload("res://world/shaders/cave_rock.gdshader")
		_rock.set_shader_parameter("albedo_tex", load("res://assets/textures/cave/T_Cave_albedo.jpg"))
		_rock.set_shader_parameter("normal_tex", load("res://assets/textures/cave/T_Cave_normal.jpg"))
		_rock.set_shader_parameter("arm_tex", load("res://assets/textures/cave/T_Cave_arm.jpg"))
		_rock.set_shader_parameter("noise_tex", noise_texture())
	return _rock


## Stalactites, stalagmites, columns, loose rock: the same rock, its sky light / wetness / flowstone per instance.
static func formation() -> ShaderMaterial:
	if _formation == null:
		_formation = rock().duplicate() as ShaderMaterial
		_formation.set_shader_parameter("instanced", true)
		_formation.set_shader_parameter("scale", 0.9)
	return _formation


static func water() -> ShaderMaterial:
	if _water == null:
		_water = ShaderMaterial.new()
		_water.shader = preload("res://world/shaders/cave_water.gdshader")
		_water.set_shader_parameter("noise_tex", noise_texture())
	return _water


static func shaft() -> ShaderMaterial:
	if _shaft == null:
		_shaft = ShaderMaterial.new()
		_shaft.shader = preload("res://world/shaders/light_shaft.gdshader")
		_shaft.set_shader_parameter("noise_tex", noise_texture())
	return _shaft


static func roots() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.2, 0.15, 0.11)
	m.roughness = 0.95
	return m
