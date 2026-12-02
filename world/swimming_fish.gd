extends Node3D
## Small schools near the active camera follow the current water depth.

const FISH := preload("res://world/catchable_fish.gd")
const CELL := 10.0
const RADIUS := 3

var schools := {}
var last_cell := Vector2i(2147483647, 2147483647)
var elapsed := 0.0
@onready var world: ForestWorld = get_parent() as ForestWorld


func _physics_process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var p := camera.global_position
	var cell := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if cell != last_cell:
		_refresh(cell)
		last_cell = cell
	elapsed += delta
	for school: Node3D in get_children():
		var phase := elapsed * 0.52 + school.position.x
		for fish: FISH in school.get_children():
			var angle := phase + fish.swim_phase
			fish.position = Vector3(1.5 * cos(angle), sin(angle * 2.0) * 0.04, sin(angle))
			fish.rotation.y = atan2(-cos(angle), -1.5 * sin(angle))


func _refresh(center: Vector2i) -> void:
	for cell: Vector2i in schools.keys():
		var offset := (cell - center).abs()
		if maxi(offset.x, offset.y) > RADIUS:
			var school: Node3D = schools[cell]
			if school != null:
				remove_child(school)
				school.queue_free()
			schools.erase(cell)
	for x in range(-RADIUS, RADIUS + 1):
		for z in range(-RADIUS, RADIUS + 1):
			var cell := center + Vector2i(x, z)
			if not schools.has(cell):
				schools[cell] = _make_school(cell)


func _make_school(cell: Vector2i) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell)
	var x := (cell.x + rng.randf_range(0.2, 0.8)) * CELL
	var z := (cell.y + rng.randf_range(0.2, 0.8)) * CELL
	var bed := world.height_at(x, z)
	var depth := world.submersion_depth(Vector3(x, bed + 0.05, z))
	if depth < 0.45:
		return null
	var y := bed + 0.05 + depth - rng.randf_range(0.24, 0.35)
	# Check clearance around the swim path, including the body and tail at each turn.
	for i in 16:
		var angle := TAU * i / 16.0
		var at := Vector3(x + 1.8 * cos(angle), y - 0.12, z + 1.3 * sin(angle))
		if world.submersion_depth(at) < 0.30:
			return null
	var school := Node3D.new()
	school.position = Vector3(x, y, z)
	add_child(school)
	var species := rng.randi_range(0, FISH.MODELS.size() - 1)
	for i in rng.randi_range(2, 4):
		var fish := FISH.new(species)
		fish.swim_phase = i * 0.65
		fish.scale = Vector3.ONE * rng.randf_range(0.9, 1.35)
		school.add_child(fish)
	return school
