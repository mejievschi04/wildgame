extends RefCounted
## Visual dressing only for the duel. Leave the playable centre unobstructed.
const MODELS := "res://assets/models/"

static func build(arena: ArenaWorld, camera: Camera3D) -> void:
	var air := arena.day_night.environment.duplicate() as Environment
	air.fog_mode = Environment.FOG_MODE_DEPTH
	air.fog_depth_begin = 6.0
	air.fog_depth_end = 42.0
	air.fog_depth_curve = 1.45
	air.fog_density = 0.95
	air.fog_aerial_perspective = 0.05
	air.fog_light_color = Color(0.50, 0.58, 0.58)
	air.ambient_light_energy = 2.55
	camera.environment = air
	var grove := Node3D.new()
	grove.name = "Clearing"
	arena.add_child(grove)
	grove.position = arena.center
	var rng := RandomNumberGenerator.new()
	rng.seed = 501
	var ground := arena.get_node("Ground") as MeshInstance3D
	var dirt := ground.get_active_material(0).duplicate() as StandardMaterial3D
	dirt.albedo_color = Color(0.55, 0.56, 0.46)
	ground.material_override = dirt
	# Shared instances keep the undergrowth out of the physics world.
	for patch in [
		["trees/SM_Pine_01_LOD", 43, 13, 38, 0.72, 1.4],
		["trees/SM_Spruce_01_LOD", 46, 11, 31, 0.45, 1.14],
		["trees/SM_Alder_01_LOD", 20, 12, 26, 0.65, 1.15],
		["rocks/SM_RockMoss_A01", 28, 10, 17, 0.45, 1.3],
		["trees/SM_Stump_01", 12, 7, 12, 0.65, 1.2],
		["plants/SM_Fern_01", 190, 7, 11, 0.75, 2.35],
		["plants/SM_Grass_01", 740, 6, 9, 0.8, 1.75],
		["plants/SM_Grass_01", 220, 0, 6, 0.24, 0.48]]:
		var scene := load(MODELS + patch[0] + ".gltf") as PackedScene
		var model := scene.instantiate()
		var transforms: Array[Transform3D] = []
		for i in patch[1]:
			var angle := rng.randf_range(0, TAU)
			var pos := Vector3(cos(angle), 0, sin(angle)) * rng.randf_range(patch[2], patch[3])
			var scale := rng.randf_range(patch[4], patch[5])
			if patch[0].begins_with("rocks/"):
				pos.y -= 0.26 * scale
			transforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * scale), pos))
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			var batch := MultiMeshInstance3D.new()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh.mesh
			mm.instance_count = transforms.size()
			for i in transforms.size():
				mm.set_instance_transform(i, transforms[i] * mesh.transform)
			batch.multimesh = mm
			if patch[0].begins_with("plants/") or patch[0].begins_with("trees/SM_Pine") or patch[0].begins_with("trees/SM_Alder"):
				batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			grove.add_child(batch)
		model.free()
