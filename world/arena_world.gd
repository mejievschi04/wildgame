class_name ArenaWorld
extends ForestWorld
## DEV — the empty world of the Beast Arena scene (scenes/arena.tscn): flat open ground under a fixed midday sky,
## and nothing else: no terrain bake, forest, grass, water, mountains, camps or wildlife director. Fights there run at
## full frame rate. The fighters are the ordinary Animal / HumanNPC with the ordinary systems they need (day/night,
## weather, tracks, factions, NPC navigation; wildlife and raids exist but are off).

const GROUND_Y := 10.0
const GROUND_SIZE := 1600.0
const RING := 34.0  # radius of the trampled ring marked on the ground

## The centre of the arena. On the Aruun plain's x/z, so what reads climate from position (temperature, biome)
## sees an ordinary temperate place.
var center := Vector3(SPAWN.x, GROUND_Y, SPAWN.y)


func _ready() -> void:
	_rng.seed = SEED
	nodes_root = _child_root("Nodes")
	structures_root = _child_root("Structures")
	pickups_root = _child_root("Pickups")
	day_night = DayNight.new()
	day_night.name = "DayNight"
	day_night.time_hours = 11.0
	day_night.frozen = true
	add_child(day_night)
	weather = Weather.new()
	weather.name = "Weather"
	weather.world = self
	weather.state = &"clear"
	add_child(weather)
	weather.set_state(&"clear", true)
	weather.set_process(false)  # always clear: no rain particles, no wet ground
	_build_ground()
	tracks = Tracks.new()
	tracks.name = "Tracks"
	add_child(tracks)
	wildlife = Wildlife.new()
	wildlife.name = "Wildlife"
	wildlife.world = self
	wildlife.enabled = false
	add_child(wildlife)
	factions = Factions.new()
	factions.name = "Factions"
	factions.world = self
	add_child(factions)
	npc_nav = NpcNav.new()
	npc_nav.name = "NpcNav"
	npc_nav.world = self
	add_child(npc_nav)
	raids = Raids.new()
	raids.name = "Raids"
	raids.world = self
	raids.enabled = false
	add_child(raids)


## One big flat slab (collision) and a plane of trampled mud with a darker worn ring in the middle.
func _build_ground() -> void:
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("terrain")
	var box := BoxShape3D.new()
	box.size = Vector3(GROUND_SIZE, 4.0, GROUND_SIZE)
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.position = Vector3(center.x, GROUND_Y - 2.0, center.z)
	body.add_child(cs)
	add_child(body)

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/textures/materials/T_Mud_diff.jpg")
	mat.normal_enabled = true
	mat.normal_texture = load("res://assets/textures/materials/T_Mud_nor_gl.jpg")
	mat.roughness = 0.95
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.22
	mat.albedo_color = Color(0.72, 0.74, 0.62)  # the mud scan is red-brown: pull it toward a dry steppe earth
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	plane.material = mat
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = plane
	ground.position = center
	add_child(ground)

	# a darker trampled ring so the eye reads distance and the camera's turn
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.2, 0.15, 0.1, 0.22)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ring := TorusMesh.new()
	ring.inner_radius = RING - 1.6
	ring.outer_radius = RING + 1.6
	ring.rings = 96
	ring.ring_segments = 4
	ring.material = ring_mat
	var ring_mi := MeshInstance3D.new()
	ring_mi.name = "Ring"
	ring_mi.mesh = ring
	ring_mi.scale = Vector3(1.0, 0.01, 1.0)
	ring_mi.position = center + Vector3.UP * 0.01
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring_mi)


func _process_work(_delta: float) -> void:
	pass


# ---------------------------------------------------------------- flat, dry ground everywhere

func _terrain_height(_x: float, _z: float) -> float:
	return GROUND_Y


func height_at(_x: float, _z: float) -> float:
	return GROUND_Y


func normal_at(_x: float, _z: float) -> Vector3:
	return Vector3.UP


func spawn_position() -> Vector3:
	return center + Vector3(0.0, 0.0, RING * 0.8)


func region_at(_x: float, _z: float) -> StringName:
	return &"aruun"


func habitat_ok_for_people(_p: Vector3) -> bool:
	return true


func in_settlement(_x: float, _z: float) -> bool:
	return false


func river_distance(_x: float, _z: float) -> float:
	return INF


func creek_distance(_x: float, _z: float) -> float:
	return INF


func water_distance(_x: float, _z: float) -> float:
	return INF


func creek_level_at(_x: float, _z: float, _within_surface := false) -> float:
	return -INF


func water_current(_x: float, _z: float, _y: float = NAN) -> Vector2:
	return Vector2.ZERO


func submersion_depth(_p: Vector3) -> float:
	return 0.0


func blocks_flora(_x: float, _z: float) -> bool:
	return false


func get_map_image() -> Image:
	return null


func uses_current_layout(_save: Dictionary) -> bool:
	return true
