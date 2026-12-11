class_name FirstNightTracks
extends RefCounted
## Paw prints between camp and the night's wolf, laid before the wolf is there.
## The first print is the one crossed first. The last stops short of the meeting.
## The howl sits past the wolf, still inside the distance a howl carries.


const NEAR := 8.0   # metres from camp to the first print
const STEP := 4.0
const SHORT := 4.0  # the last print stays this far short of the wolf
const PAST := 36.0  # the howl sits this far beyond the wolf

var points: Array[Vector3] = []


func lay(world: ForestWorld, origin: Vector3, meet: Vector3) -> void:
	points.clear()
	if world == null:
		return
	var flat := Vector2(meet.x - origin.x, meet.z - origin.z)
	var dist := flat.length()
	if dist < NEAR + SHORT:
		return
	var dir := flat / dist
	var yaw := yaw_of(dir)
	var kind := _kind()
	var along := NEAR
	var last := dist - SHORT
	while along <= last + 0.01:
		var x := origin.x + dir.x * along
		var z := origin.z + dir.y * along
		if _standable(world, x, z):
			_stamp(world, world.ground_point(x, z), yaw, kind)
		along += STEP
	if points.is_empty():
		var back := maxf(dist - SHORT, NEAR)
		_stamp(world, world.ground_point(origin.x + dir.x * back, origin.z + dir.y * back), yaw, kind)


## A point past the meeting. Flat distance from origin stays inside a howl's reach.
static func howl_point(origin: Vector3, meet: Vector3) -> Vector3:
	var flat := Vector2(meet.x - origin.x, meet.z - origin.z)
	var dist := flat.length()
	if dist < 0.5:
		return meet
	var dir := flat / dist
	var reach := float(Sfx.ANIMAL_RANGE.get(&"howl", 400.0))
	var far := minf(dist + PAST, reach - 4.0)
	far = maxf(far, dist + 1.0)
	return Vector3(origin.x + dir.x * far, meet.y, origin.z + dir.y * far)


## rotation.y whose forward (-Z) points along dir (x, z).
static func yaw_of(dir: Vector2) -> float:
	return atan2(-dir.x, -dir.y)


func _stamp(world: ForestWorld, at: Vector3, yaw: float, kind: String) -> void:
	var p := at + Vector3.UP * 0.02
	points.append(p)
	var tracks := world.tracks
	if tracks != null and tracks.is_inside_tree():
		tracks.add(&"wolf", kind, p, yaw)


func _kind() -> String:
	if ItemDB.animals.has(&"wolf"):
		return str(ItemDB.get_animal(&"wolf").get("track", "paw"))
	return "paw"


func _standable(world: ForestWorld, x: float, z: float) -> bool:
	if not ForestWorld.in_playable(x, z, 2.0):
		return false
	if world.height_at(x, z) <= ForestWorld.WATER_LEVEL + 0.6:
		return false
	return world.normal_at(x, z).y >= 0.85
