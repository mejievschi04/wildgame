extends TestCase


class SpawnProbe extends Wildlife:
	var wolf_spawn_attempts := 0

	func living(_species: StringName = &"") -> Array[Animal]:
		return []

	func _active_groups(_diet: String) -> int:
		return 0

	func _camp_points() -> Array[Vector3]:
		return []

	func _home_near(species: StringName, _pos: Vector3, _extra: float) -> Dictionary:
		return {"id": "ossara_woods"} if species == &"wolf" else {}

	func spawn_group(_species: StringName, _n: int, _around: Vector3, _camp: Array[Vector3] = []) -> Array[Animal]:
		return []

	func spawn_home(species: StringName, _n: int, _around: Vector3, _camp: Array[Vector3] = []) -> Array[Animal]:
		if species == &"wolf":
			wolf_spawn_attempts += 1
		return []


func test_wolves_roam_mostly_at_night() -> void:
	var daytime := 0
	for day in range(1, 501):
		var first := Wildlife.wolf_roams(day, false, "ossara_woods")
		check(first == Wildlife.wolf_roams(day, false, "ossara_woods"), "the daytime decision is stable within a day")
		if first:
			daytime += 1
		check(Wildlife.wolf_roams(day, true, "ossara_woods"), "the pack can roam each night")
	check(daytime >= 15 and daytime <= 65, "daytime activity is rare across 500 days (%d)" % daytime)


func test_daytime_retirement_keeps_nearby_and_engaged_wolves() -> void:
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	world.day_night.time_hours = 12.0
	var director := Wildlife.new()
	director.world = world
	var home: Dictionary = Wildlife.range_table()["wolf"][0]
	var day := 1
	while Wildlife.wolf_roams(day, false, str(home.id)):
		day += 1
	world.day_night.day = day
	var coords: Array = home.at
	var wolf := Animal.new()
	wolf.setup(&"wolf", null, Vector3(float(coords[0]), 0, float(coords[1])), 73)
	tree.root.add_child(wolf)
	wolf.set_physics_process(false)
	wolf.state = Animal.State.PATROL
	var near := wolf.global_position + Vector3(10, 0, 0)
	var far := wolf.global_position + Vector3(150, 0, 0)
	check(not director._wolf_retires_by_day(wolf, near), "a nearby wolf stays present after dawn")
	wolf.state = Animal.State.ATTACK
	check(not director._wolf_retires_by_day(wolf, far), "a fighting wolf is not removed")
	wolf.state = Animal.State.PATROL
	check(director._wolf_retires_by_day(wolf, far), "a distant inactive pack can retire during the day")
	world.day_night.time_hours = 23.0
	check(not director._wolf_retires_by_day(wolf, far), "wolves do not retire under the daytime rule at night")
	world.day_night.time_hours = 12.0
	wolf.species = &"bear"
	check(not director._wolf_retires_by_day(wolf, far), "other species are unaffected by the wolf rule")
	wolf.queue_free()
	await tree.process_frame
	world.day_night.free()
	world.free()
	director.free()


func test_balance_uses_the_day_and_night_schedule() -> void:
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	var player := Node3D.new()
	tree.root.add_child(player)
	world.player = player
	var director := SpawnProbe.new()
	director.world = world
	var day := 1
	while Wildlife.wolf_roams(day, false, "ossara_woods"):
		day += 1
	world.day_night.day = day
	world.day_night.time_hours = 12.0
	for i in 10:
		director.balance()
	eq(director.wolf_spawn_attempts, 0, "repeated daytime balance ticks cannot reroll a closed territory")
	world.day_night.time_hours = 23.0
	director.balance()
	eq(director.wolf_spawn_attempts, 1, "the same territory can spawn wolves at night")
	while not Wildlife.wolf_roams(day, false, "ossara_woods"):
		day += 1
	world.day_night.day = day
	world.day_night.time_hours = 12.0
	director.balance()
	eq(director.wolf_spawn_attempts, 2, "a rare daytime roaming day can spawn a pack")
	player.queue_free()
	await tree.process_frame
	world.day_night.free()
	world.free()
	director.free()
