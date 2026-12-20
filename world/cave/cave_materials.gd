class_name CaveMaterials
extends RefCounted
## Shared materials of the underground: one rock material for every cave chunk, one for the instanced formations,
## the cave water, the light shafts. Built once, on first use (the texture arrays load only when a cave streams in).

static var _rock: ShaderMaterial
static var _formation: ShaderMaterial
static var _water: ShaderMaterial
static var _shaft: ShaderMaterial
static var _noise: Texture2D
static var _puff: Texture2D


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


## A soft round puff for dust, mist and spray: the noise inside a falloff to nothing at the edge, so a particle never
## shows the square of its quad.
static func puff_texture() -> Texture2D:
	if _puff == null:
		var n := FastNoiseLite.new()
		n.seed = ForestWorld.SEED + 91
		n.frequency = 0.09
		n.fractal_octaves = 3
		var size := 64
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var d := Vector2(x + 0.5 - size * 0.5, y + 0.5 - size * 0.5).length() / (size * 0.5)
				var fall := 1.0 - smoothstep(0.15, 1.0, d)
				var v := 0.55 + 0.45 * (n.get_noise_2d(x, y) * 0.5 + 0.5)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(fall * fall * v, 0.0, 1.0)))
		img.generate_mipmaps()
		_puff = ImageTexture.create_from_image(img)
	return _puff


static func rock() -> ShaderMaterial:
	if _rock == null:
		_rock = ShaderMaterial.new()
		_rock.shader = preload("res://world/shaders/cave_rock.gdshader")
		_rock.set_shader_parameter("albedo_tex", load("res://assets/textures/cave/T_Cave_albedo.jpg"))
		_rock.set_shader_parameter("normal_tex", load("res://assets/textures/cave/T_Cave_normal.jpg"))
		_rock.set_shader_parameter("arm_tex", load("res://assets/textures/cave/T_Cave_arm.jpg"))
		_rock.set_shader_parameter("noise_tex", noise_texture())
		_rock.set_shader_parameter("hillside_tex", load("res://assets/textures/terrain/T_Terrain_albedo.jpg"))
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
