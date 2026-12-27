class_name FirstNightWolf
extends RefCounted
## One wolf at a time for the night at camp. Before it is met, paw prints lead out from camp
## and a howl plays from beyond the meeting. The wolf is a normal animal: it is not already
## biting, a blow makes it fight, a bad wound makes it leave, and walking away does not drag it.
## When it is night and no wolf is living, tick spawns one.
## The next daytime tick sends away only the wolf this slice called. A wolf already living is
## left where it is. A wolf killed this night is not replaced.


const MEET_DISTANCE := 52.0  # within smell, outside the fire, close enough to meet before dawn

var _world: ForestWorld
var _wolf: Animal
## Prints laid for the wolf this tick just called. Empty until the night announces one.
var trail: FirstNightTracks
## Where the howl was played. INF until the night announces a wolf.
var howl_at := Vector3.INF


func bind(world: ForestWorld) -> void:
	_world = world


func tick() -> void:
	if _world == null or _world.day_night == null or _world.wildlife == null:
		return
	if not _world.wildlife.is_inside_tree():
		return
	if not _world.day_night.is_night():
		_leave()
		return
	if _world.story and _world.story.men_tonight():
		return  # one thing to fear at a time
	if not _world.wildlife.living(&"wolf").is_empty():
		return
	# A carcass from this night still counts. A wolf removed from the world does not.
	if _wolf != null and is_instance_valid(_wolf) and not _wolf.is_queued_for_deletion():
		return
	var origin := _origin()
	var meet := _meet_point(origin)
	_announce(origin, meet)
	var wolf := _world.wildlife.spawn(&"wolf", meet)
	# Camp is far from every marked wolf ground. A visit stays with the player; a ground wolf is unloaded.
	wolf.set_meta("roaming", true)
	_face(wolf, origin)
	_wolf = wolf


func _announce(origin: Vector3, meet: Vector3) -> void:
	trail = FirstNightTracks.new()
	trail.lay(_world, origin, meet)
	var at := FirstNightTracks.howl_point(origin, meet)
	howl_at = _world.ground_point(at.x, at.z) + Vector3.UP * 0.8
	# The recording is wolf_howl_*. The subtitle, when it is on, is the existing howl line.
	Sfx.play_animal(&"wolf", &"howl", howl_at)


func _leave() -> void:
	if _wolf != null and is_instance_valid(_wolf) and not _wolf.is_dead() and not _wolf.is_queued_for_deletion():
		_wolf.queue_free()
	_wolf = null


func _origin() -> Vector3:
	var body := _world.player as Node3D
	if body != null:
		return body.global_position
	return Vector3(ForestWorld.SPAWN.x, 0.0, ForestWorld.SPAWN.y)


func _meet_point(origin: Vector3) -> Vector3:
	var x := origin.x
	var z := origin.z - MEET_DISTANCE
	for i in 8:
		var ang := -PI * 0.5 + TAU * float(i) / 8.0
		var tx := origin.x + cos(ang) * MEET_DISTANCE
		var tz := origin.z + sin(ang) * MEET_DISTANCE
		if _world.height_at(tx, tz) <= ForestWorld.WATER_LEVEL + 0.6:
			continue
		if _world.normal_at(tx, tz).y < 0.85:
			continue
		x = tx
		z = tz
		break
	return _world.ground_point(x, z) + Vector3.UP * 0.2


func _face(wolf: Animal, origin: Vector3) -> void:
	var dir := Vector2(origin.x - wolf.global_position.x, origin.z - wolf.global_position.z)
	if dir.length() < 0.1:
		return
	wolf.rotation.y = FirstNightTracks.yaw_of(dir / dir.length())
