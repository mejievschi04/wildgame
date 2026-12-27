class_name AssetLib
extends RefCounted
## Loads processed art (assets/models/**.gltf) with caching and engine-side material tuning:
## alpha-scissor foliage gets translucency (backlight) and soft shadows-friendly settings.
## Art lists live here so gameplay code asks for "a spruce" rather than a file path.

const JUNGLE_TREE := "res://assets/models/trees/SM_Jungle_Tripo.gltf"
const TREE_MODEL_SCALE := 1.3
const TREES := {
	&"spruce": ["res://assets/models/trees/SM_Spruce_01.gltf", "res://assets/models/trees/SM_Spruce_02.gltf", "res://assets/models/trees/SM_Spruce_03.gltf", "res://assets/models/trees/SM_Spruce_04.gltf", "res://assets/models/trees/SM_Spruce_05.gltf", "res://assets/models/trees/SM_Spruce_06.gltf"],
	# Scots pine: the Poly Haven scan pine_tree_01 (tools/blender/scan_tree.py). The procedural SM_Pine_0N stay on disk.
	&"pine": ["res://assets/models/trees/SM_ScanPine_01.gltf", "res://assets/models/trees/SM_ScanPine_02.gltf"],
	&"alder": ["res://assets/models/trees/SM_Alder_01.gltf", "res://assets/models/trees/SM_Alder_02.gltf", "res://assets/models/trees/SM_Alder_03.gltf", "res://assets/models/trees/SM_Alder_04.gltf"],
	# 01–02: Poly Haven pachira (gen_jungle.py). 03–04: Poly Haven island_tree_02 / island_tree_01,
	# trunk and boughs decimated and leaves rebaked to cards (tools/blender/scan_tree.py). The spruce list is untouched.
	&"jungle": ["res://assets/models/trees/SM_Jungle_01.gltf", "res://assets/models/trees/SM_Jungle_02.gltf",
		"res://assets/models/trees/SM_Jungle_03.gltf", "res://assets/models/trees/SM_Jungle_04.gltf"],
	&"palm": ["res://assets/models/trees/SM_Palm_01.gltf", "res://assets/models/trees/SM_Palm_02.gltf"],
	&"stump": ["res://assets/models/trees/SM_Stump_01.gltf", "res://assets/models/trees/SM_Stump_02.gltf"],
	&"dead_trunk": ["res://assets/models/trees/SM_DeadTrunk_01.gltf", "res://assets/models/trees/SM_DeadTrunk_02.gltf"],
}
const ROCKS := {
	&"big": ["res://assets/models/rocks/SM_RockMoss_A01.gltf", "res://assets/models/rocks/SM_RockMoss_A02.gltf",
		"res://assets/models/rocks/SM_RockMoss_A03.gltf", "res://assets/models/rocks/SM_RockMoss_A04.gltf",
		"res://assets/models/rocks/SM_RockMoss_A05.gltf", "res://assets/models/rocks/SM_RockMoss_A06.gltf",
		"res://assets/models/rocks/SM_Boulder_01.gltf"],
	&"medium": ["res://assets/models/rocks/SM_RockMoss_B01.gltf", "res://assets/models/rocks/SM_RockMoss_B02.gltf",
		"res://assets/models/rocks/SM_RockMoss_B03.gltf", "res://assets/models/rocks/SM_RockMoss_B04.gltf",
		"res://assets/models/rocks/SM_RockMoss_B05.gltf", "res://assets/models/rocks/SM_RockMoss_B06.gltf",
		"res://assets/models/rocks/SM_RockMoss_B07.gltf"],
	&"small": ["res://assets/models/rocks/SM_Stone_01.gltf", "res://assets/models/rocks/SM_Stone_07.gltf",
		"res://assets/models/rocks/SM_Stone_09.gltf"],
}
const PLANTS := {
	&"fern": ["res://assets/models/plants/SM_Fern_01.gltf", "res://assets/models/plants/SM_Fern_02.gltf",
		"res://assets/models/plants/SM_Fern_03.gltf", "res://assets/models/plants/SM_Fern_04.gltf"],
	&"shrub": ["res://assets/models/plants/SM_Shrub04_01.gltf", "res://assets/models/plants/SM_Shrub03_01.gltf",
		"res://assets/models/plants/SM_Shrub03_02.gltf"],
	&"grass": ["res://assets/models/plants/SM_Grass_01.gltf", "res://assets/models/plants/SM_Grass_02.gltf",
		"res://assets/models/plants/SM_Grass_03.gltf", "res://assets/models/plants/SM_Grass_06.gltf"],
	# forest floor and understory (CC0 Poly Haven: shrub_02, nettle_plant, periwinkle_plant, celandine_01,
	# weed_plant_02, fir_sapling_medium, pine_sapling_medium) placed by Vegetation._place_forest_floor
	&"bush": ["res://assets/models/plants/SM_Shrub02_01.gltf", "res://assets/models/plants/SM_Shrub02_02.gltf", "res://assets/models/plants/SM_Shrub02_03.gltf", "res://assets/models/plants/SM_Shrub02_04.gltf"],
	&"nettle": ["res://assets/models/plants/SM_Nettle_01.gltf", "res://assets/models/plants/SM_Nettle_02.gltf", "res://assets/models/plants/SM_Nettle_05.gltf", "res://assets/models/plants/SM_Nettle_06.gltf"],
	&"flowers": ["res://assets/models/plants/SM_Periwinkle_01.gltf", "res://assets/models/plants/SM_Periwinkle_02.gltf", "res://assets/models/plants/SM_Periwinkle_03.gltf", "res://assets/models/plants/SM_Celandine_01.gltf", "res://assets/models/plants/SM_Celandine_03.gltf", "res://assets/models/plants/SM_Celandine_04.gltf"],
	&"weed": ["res://assets/models/plants/SM_Weed_01.gltf", "res://assets/models/plants/SM_Weed_02.gltf", "res://assets/models/plants/SM_Weed_03.gltf"],
	&"sapling": ["res://assets/models/plants/SM_FirSaplingM_01.gltf", "res://assets/models/plants/SM_FirSaplingM_02.gltf", "res://assets/models/plants/SM_FirSaplingM_03.gltf", "res://assets/models/plants/SM_PineSaplingM_01.gltf", "res://assets/models/plants/SM_PineSaplingM_02.gltf", "res://assets/models/plants/SM_PineSaplingM_03.gltf"],
	# jungle floor (CC0 Poly Haven): calathea and anthurium, used instead of the temperate herbs
	&"broadleaf": ["res://assets/models/plants/SM_Calathea_01.gltf", "res://assets/models/plants/SM_Calathea_02.gltf", "res://assets/models/plants/SM_Calathea_03.gltf", "res://assets/models/plants/SM_Anthurium_01.gltf", "res://assets/models/plants/SM_Anthurium_02.gltf", "res://assets/models/plants/SM_Anthurium_03.gltf"],
	&"roots": ["res://assets/models/ground/SM_Roots_01.gltf"],
	&"branches": ["res://assets/models/ground/SM_Branches_01.gltf", "res://assets/models/ground/SM_Branches_02.gltf",
		"res://assets/models/ground/SM_Branches_03.gltf"],
}
const PROPS := {
	&"fire_pit": "res://assets/models/props/SM_StoneFirePit_01.gltf",
	&"basket": "res://assets/models/props/SM_WickerBasket_01.gltf",
}

static var _scenes: Dictionary = {}
static var _tuned: Dictionary = {}  # [original material, profile] -> tuned material
static var _icons: Dictionary = {}
const FOLIAGE_SHADER := preload("res://world/shaders/foliage.gdshader")
const BARK_SHADER := preload("res://world/shaders/bark.gdshader")


## The far LOD of a tree model (tools/blender/gen_trees.py writes <name>_LOD.gltf beside it), or "" if it has none.
static func lod_path(path: String) -> String:
	var p := path.get_basename() + "_LOD." + path.get_extension()
	return p if ResourceLoader.exists(p) else ""


static func pick(list: Array, key: String) -> String:
	return list[absi(hash(key)) % list.size()]


static func scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path)
	return _scenes[path]


## Instantiates an asset with tuned materials. Returns a Node3D (no collision).
static func instance(path: String) -> Node3D:
	var ps := scene(path)
	if ps == null:
		push_error("AssetLib: cannot load %s" % path)
		return Node3D.new()
	var n: Node3D = ps.instantiate()
	var profile: StringName = &"tree" if "/trees/" in path else (&"building" if "/buildings/" in path else (&"rock" if "/rocks/" in path else &"ground"))
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			var t := tuned(m, profile)
			if t != m:
				mi.set_surface_override_material(s, t)
	return n


## MultiMesh has no per-surface overrides. Copy the instance's materials onto a local mesh.
static func mesh(path: String) -> Mesh:
	var n := instance(path)
	var mi: MeshInstance3D = n.find_children("*", "MeshInstance3D", true, false)[0]
	var m := mi.mesh.duplicate() as Mesh
	for surface in m.get_surface_count():
		m.surface_set_material(surface, mi.get_active_material(surface))
	n.free()
	return m


static var _coarse: Dictionary = {}  # "path|tris" -> Mesh


## The same model reduced to one of the LOD levels the importer generated, the first at or under max_tris per
## surface. For small props seen many times (berries: a 1200-triangle sphere, six on every fruiting bush, were
## ~2 M triangles in a forest view). Falls back to the full mesh when the import has no LODs.
static func coarse_mesh(path: String, max_tris: int) -> Mesh:
	var key := "%s|%d" % [path, max_tris]
	if _coarse.has(key):
		return _coarse[key]
	var src := mesh(path)
	var out := ArrayMesh.new()
	for si in src.get_surface_count():
		var arrays := src.surface_get_arrays(si)
		var sd := RenderingServer.mesh_get_surface(src.get_rid(), si)
		var vcount := int(sd.get("vertex_count", 0))
		for lod: Dictionary in sd.get("lods", []):
			var data: PackedByteArray = lod.get("index_data", PackedByteArray())
			var idx := PackedInt32Array()
			if vcount <= 65535:  # the renderer keeps 16-bit indices for meshes this small
				idx.resize(data.size() / 2)
				for i in idx.size():
					idx[i] = data.decode_u16(i * 2)
			else:
				idx = data.to_int32_array()
			if idx.size() >= 3 and idx.size() / 3 <= max_tris:
				arrays[Mesh.ARRAY_INDEX] = idx
				break
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(si, src.surface_get_material(si))
	_coarse[key] = out
	return out


## A boulder is a 1k scan stretched over several metres: at arm's length it was a blur. Stone grain at a fixed size in
## the world (tools/rock_grain.gd) is laid over the scan's colour and relief.
static func _grained(b: StandardMaterial3D) -> StandardMaterial3D:
	var d := b.duplicate() as StandardMaterial3D
	d.detail_enabled = true
	d.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	d.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	d.uv2_triplanar = true
	d.uv2_world_triplanar = true
	d.uv2_scale = Vector3.ONE * 0.75
	d.detail_albedo = preload("res://assets/textures/materials/T_RockGrain.png")
	d.detail_normal = preload("res://assets/textures/materials/T_Rock_nor_gl.jpg")
	# the grain's linear mean is 0.5: double the colour to keep the scan's own brightness
	var lin := b.albedo_color.srgb_to_linear()
	d.albedo_color = Color(lin.r * 2.0, lin.g * 2.0, lin.b * 2.0, lin.a).linear_to_srgb()
	return d


## Alpha-scissor materials become wind-animated foliage ShaderMaterials.
## profile: &"tree" (tall, slow sway) or &"ground" (grass/ferns/shrubs, small flutter).
static func tuned(m: Material, profile: StringName = &"ground") -> Material:
	if not m is BaseMaterial3D or profile == &"building":  # banners stay cloth, not swaying foliage
		return m
	var key := [m, profile]
	if _tuned.has(key):
		return _tuned[key]
	var b := m as BaseMaterial3D
	var out: Material = b
	if b.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		var f := ShaderMaterial.new()
		f.shader = FOLIAGE_SHADER
		f.set_shader_parameter("albedo_tex", b.albedo_texture)
		f.set_shader_parameter("albedo_tint", b.albedo_color)
		f.set_shader_parameter("alpha_cut", 0.42)
		if b.normal_enabled and b.normal_texture:
			f.set_shader_parameter("normal_tex", b.normal_texture)
			f.set_shader_parameter("use_normal", true)
		if b.roughness_texture:   # an ORM map (glTF metallicRoughness: roughness in G), e.g. the alder atlas
			f.set_shader_parameter("rough_tex", b.roughness_texture)
			f.set_shader_parameter("use_rough", true)
		if profile == &"tree":
			f.set_shader_parameter("sway", 0.7)
			f.set_shader_parameter("height_ref", 14.0)
			var mname := String(b.resource_name)
			var conifer := "Spruce" in mname or "Pine" in mname
			var tropical := "Jungle" in mname or "Palm" in mname
			f.set_shader_parameter("crown", true)
			f.set_shader_parameter("snow_crown", conifer)
			# Pachira crowns are leafy from a few metres up; palms carry the crown at the top of a bare trunk.
			f.set_shader_parameter("crown_center", 7.5 if "Jungle" in mname else (9.0 if "Palm" in mname else (8.0 if conifer else 10.0)))
			f.set_shader_parameter("crown_radius", 5.0 if "Jungle" in mname else (3.6 if "Palm" in mname else (3.0 if conifer else 4.0)))
			var alder := "Alder" in mname   # the alder atlas is painted in its final greens (tools/alder)
			# Alder keeps its painted greens. The others were a pale yellow-green in the sun; a deeper leaf,
			# and the hour's light comes through from behind (foliage.gdshader, canopy_transmit).
			f.set_shader_parameter("color_mul", Vector3(1.0, 1.04, 0.9) if tropical else (Vector3(1.0, 0.98, 0.9) if alder else (Vector3(0.88, 0.9, 0.7) if not conifer else Vector3(0.96, 0.98, 0.84))))
			f.set_shader_parameter("backlight_color", Color(0.38, 0.42, 0.16))
		else:
			var broad := "Broadleaf" in String(b.resource_name)
			f.set_shader_parameter("sway", 0.2 if broad else 0.12)
			f.set_shader_parameter("height_ref", 1.1 if broad else 0.35)
			# ferns and shrubs: deeper, less yellow green (the scans read lime against the forest floor).
			# The jungle herbs are already a dark scanned green; only a light touch, or they go black in the shade.
			f.set_shader_parameter("color_mul", Vector3(0.94, 0.95, 0.84) if broad else Vector3(0.76, 0.78, 0.58))
			f.set_shader_parameter("backlight_color", Color(0.42, 0.52, 0.16) if broad else Color(0.34, 0.46, 0.12))
		out = f
	elif profile == &"tree" and b.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and b.albedo_texture:
		var bark := ShaderMaterial.new()
		bark.shader = BARK_SHADER
		bark.set_shader_parameter("albedo_tex", b.albedo_texture)
		bark.set_shader_parameter("albedo_tint", b.albedo_color)
		bark.set_shader_parameter("roughness", b.roughness)
		if b.normal_enabled and b.normal_texture:
			bark.set_shader_parameter("normal_tex", b.normal_texture)
			bark.set_shader_parameter("use_normal", true)
		if b.roughness_texture:
			bark.set_shader_parameter("rough_tex", b.roughness_texture)
			bark.set_shader_parameter("use_rough", true)
			bark.set_shader_parameter("rough_channel", b.roughness_texture_channel)
		out = bark
	elif profile == &"rock" and b is StandardMaterial3D and b.albedo_texture:
		out = _grained(b as StandardMaterial3D)
	_tuned[key] = out
	return out


## Items without art of their own borrow the closest picture or model. A file of their own always wins.
const ICON_ALIAS := {
	&"copper_axe": &"stone_axe", &"copper_knife": &"flint_knife", &"copper_spear": &"spear",
	&"shovel": &"digging_stick", &"stone_pick": &"stone_axe", &"copper_pick": &"stone_pick",
	&"obsidian": &"flint", &"charcoal": &"wood", &"copper_ingot": &"stone", &"amulet": &"sinew_cord",
	&"workbench_kit": &"wood", &"tanning_rack_kit": &"hide", &"kiln_kit": &"clay", &"bonfire_kit": &"campfire_kit",
	&"coal": &"stone", &"copper": &"stone", &"silver": &"stone", &"gold": &"stone", &"diamond": &"flint",
	&"ochre": &"clay", &"calcite": &"stone", &"ivory": &"bone",
}
## Borrowed pictures that are stained, so two items never share one face. Alpha 0: only the grey stone of the
## picture takes the colour, the wood and the lashing keep theirs.
const ICON_STAIN := {
	&"copper_axe": Color(0.95, 0.5, 0.28, 0.0), &"copper_knife": Color(0.95, 0.5, 0.28, 0.0), &"copper_spear": Color(0.95, 0.5, 0.28, 0.0),
	&"copper_pick": Color(0.95, 0.5, 0.28, 0.0),
	&"obsidian": Color(0.17, 0.18, 0.24), &"charcoal": Color(0.2, 0.19, 0.19), &"copper_ingot": Color(0.95, 0.5, 0.28),
	&"amulet": Color(1.0, 0.8, 0.36), &"coal": Color(0.19, 0.19, 0.2), &"copper": Color(0.62, 0.55, 0.36),
	&"silver": Color(1.0, 1.04, 1.1), &"gold": Color(1.1, 0.8, 0.25), &"diamond": Color(0.95, 1.2, 1.3),
	&"ochre": Color(0.95, 0.48, 0.24), &"calcite": Color(1.15, 1.1, 0.98),
}
const MODEL_ALIAS := {&"obsidian": &"flint", &"workbench_kit": &"campfire_kit", &"bonfire_kit": &"campfire_kit",
	&"tanning_rack_kit": &"stick", &"kiln_kit": &"clay", &"ivory": &"bone", &"log": &"wood"}


## Item model / icon by convention (generated by tools/blender/gen_items.py).
static func item_model_path(id: StringName) -> String:
	if id == &"fish_raw":
		return "res://assets/models/fish/rainbow-trout.glb"
	var p := "res://assets/models/items/SM_Item_%s.gltf" % id
	if ResourceLoader.exists(p):
		return p
	return item_model_path(MODEL_ALIAS[id]) if MODEL_ALIAS.has(id) else ""


static func item_icon(id: StringName) -> Texture2D:
	var p := item_icon_path(id)
	if not _icons.has(p):
		_icons[p] = load(p) if ResourceLoader.exists(p) else null
	if ICON_STAIN.has(id) and not p.ends_with("T_Icon_%s.png" % id):
		if not _icons.has(id):
			_icons[id] = _stained(_icons[p], ICON_STAIN[id])
		return _icons[id]
	return _icons[p]


static func _stained(base: Texture2D, stain: Color) -> Texture2D:
	var img: Image = base.get_image() if base else null
	if img == null or img.is_empty():
		return base
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(128, 128, Image.INTERPOLATE_LANCZOS)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.02:
				continue
			var k := 1.0 if stain.a > 0.5 else 1.0 - smoothstep(0.16, 0.34, c.s)
			var v := c.get_luminance() * 1.45
			img.set_pixel(x, y, Color(lerpf(c.r, v * stain.r, k), lerpf(c.g, v * stain.g, k), lerpf(c.b, v * stain.b, k), c.a).clamp())
	if base.get_image().has_mipmaps():
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func item_icon_path(id: StringName) -> String:
	var p := "res://assets/icons/T_Icon_%s.png" % id
	if ICON_ALIAS.has(id) and not ResourceLoader.exists(p):
		return "res://assets/icons/T_Icon_%s.png" % ICON_ALIAS[id]
	return p


## Keep the loaded resources in the same caches used by the HUD and by instance().
static func warm_assets(paths: PackedStringArray, tree: SceneTree) -> void:
	var pending := PackedStringArray()
	for path in paths:
		if path.is_empty() or _scenes.has(path) or _icons.has(path) or not ResourceLoader.exists(path):
			continue
		if ResourceLoader.load_threaded_request(path) == OK:
			pending.append(path)
	for path in pending:
		while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await tree.process_frame
		var resource := ResourceLoader.load_threaded_get(path)
		if resource is PackedScene:
			_scenes[path] = resource
		elif resource is Texture2D:
			_icons[path] = resource


## Local AABB of an instantiated asset (merged over its meshes).
static func aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var b := mi.transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box
