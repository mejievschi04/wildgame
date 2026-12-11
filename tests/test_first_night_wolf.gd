extends TestCase
## First night: one wolf while it is night and none are living, announced by prints and a howl, gone by sunrise.


func _world(hour: float) -> ForestWorld:
	ForestWorld._load_bake()
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	world.day_night.day = 1
	world.day_night.time_hours = hour
	world.day_night.frozen = true
	var player := Node3D.new()
	player.position = Vector3(ForestWorld.SPAWN.x, 0.0, ForestWorld.SPAWN.y)
	tree.root.add_child(player)
	world.player = player
	var tracks := Tracks.new()
	tracks.name = "Tracks"
	world.tracks = tracks
	tree.root.add_child(tracks)
	var wildlife := Wildlife.new()
	wildlife.world = world
	wildlife.enabled = false
	world.wildlife = wildlife
	tree.root.add_child(wildlife)
	return world


func _free(world: ForestWorld) -> void:
	for child in world.wildlife.get_children():
		if child is Animal:
			(child as Animal).set_physics_process(false)
	var player := world.player as Node
	if player != null:
		player.queue_free()
	if world.tracks != null and is_instance_valid(world.tracks):
		world.tracks.queue_free()
	world.wildlife.queue_free()
	await tree.process_frame
	world.day_night.free()
	world.free()


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func test_tick_before_bind_is_quiet() -> void:
	FirstNightWolf.new().tick()


func test_night_spawns_one_wolf() -> void:
	var world := _world(22.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	var wolves := world.wildlife.living(&"wolf")
	eq(wolves.size(), 1, "one wolf comes out at night")
	eq(wolves[0].species, &"wolf", "the animal is a wolf")
	eq(world.wildlife.living(&"lion").size(), 0, "a lion stays out of this night")
	eq(world.wildlife.living(&"smilodon").size(), 0, "a cave cat stays out of this night")
	check(not wolves[0].has_meta("cave_den"), "the wolf is on the surface")
	eq(tree.get_nodes_in_group("npc").size(), 0, "no raiders are spawned")
	check(bool(wolves[0].get_meta("roaming", false)), "the wolf visits the camp instead of a distant ground")
	var player := world.player as Node3D
	near(_flat_distance(wolves[0].global_position, player.global_position), FirstNightWolf.MEET_DISTANCE, 0.05,
			"it meets the player out from camp")
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 1, "another tick keeps the same single wolf")
	await _free(world)


func test_before_dawn_is_still_night() -> void:
	var world := _world(4.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 1, "before 05:30 a wolf comes if none are living")
	await _free(world)


func test_day_spawns_nothing() -> void:
	var world := _world(12.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 0, "daylight stays empty")
	eq(world.wildlife.living().size(), 0, "daylight spawns no other animal")
	check(night.trail == null, "daylight lays no trail")
	eq(night.howl_at, Vector3.INF, "daylight is quiet")
	eq(world.tracks.count(), 0, "daylight leaves no prints")
	await _free(world)


func test_evening_before_nightfall_spawns_nothing() -> void:
	var world := _world(20.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 0, "20:00 is still day")
	await _free(world)


func test_sunrise_sends_the_wolf_away() -> void:
	var world := _world(23.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	var wolf := world.wildlife.living(&"wolf")[0]
	world.day_night.time_hours = 8.0
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 0, "the wolf is gone by sunrise")
	check(wolf.is_queued_for_deletion(), "the wolf that came at night left")
	check(night.trail != null and night.trail.points.size() > 0, "the prints stay after the wolf leaves")
	eq(world.tracks.count(), night.trail.points.size(), "the ground still holds that one trail")
	await _free(world)


func test_a_wolf_already_living_is_left_alone() -> void:
	var world := _world(22.0)
	var at := world.ground_point(ForestWorld.SPAWN.x + 40.0, ForestWorld.SPAWN.y)
	var existing := world.wildlife.spawn(&"wolf", at, "already")
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	var wolves := world.wildlife.living(&"wolf")
	eq(wolves.size(), 1, "a living wolf means no second spawn")
	check(wolves[0] == existing, "the wolf already out is the one that stays")
	eq(world.tracks.count(), 0, "a wolf already out is not announced again")
	world.day_night.time_hours = 10.0
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 1, "sunrise leaves a wolf this night did not call")
	check(not existing.is_queued_for_deletion(), "that wolf is still in the forest")
	await _free(world)


func test_an_empty_night_is_filled_again() -> void:
	var world := _world(23.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	var first := world.wildlife.living(&"wolf")[0]
	first.set_physics_process(false)
	first.queue_free()
	night.tick()
	var wolves := world.wildlife.living(&"wolf")
	eq(wolves.size(), 1, "night with no living wolf gets one")
	check(wolves[0] != first, "the replacement is a new wolf")
	eq(wolves[0].species, &"wolf", "the replacement is a wolf")
	await _free(world)


func test_the_next_night_brings_one_wolf() -> void:
	var world := _world(22.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	world.day_night.time_hours = 8.0
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 0, "dawn cleared the night's wolf")
	world.day_night.day = 2
	world.day_night.time_hours = 21.0
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 1, "the next night brings one wolf when none are living")
	await _free(world)


func test_prints_lead_out_and_stop_short() -> void:
	var world := _world(12.0)
	var origin := (world.player as Node3D).global_position
	var meet := origin + Vector3(0.0, 0.0, -FirstNightWolf.MEET_DISTANCE)
	meet.y = world.height_at(meet.x, meet.z)
	var trail := FirstNightTracks.new()
	trail.lay(world, origin, meet)
	check(trail.points.size() >= 2, "the trail is a line of prints")
	var near_d := _flat_distance(trail.points[0], origin)
	var far_d := _flat_distance(trail.points[trail.points.size() - 1], origin)
	near(near_d, FirstNightTracks.NEAR, 0.2, "the first print is a few steps from camp")
	check(far_d <= FirstNightWolf.MEET_DISTANCE - FirstNightTracks.SHORT + 0.2, "the last print stops short of the meeting")
	check(near_d < far_d, "the prints lead away from camp")
	var howl := FirstNightTracks.howl_point(origin, meet)
	var howl_d := _flat_distance(howl, origin)
	check(howl_d > FirstNightWolf.MEET_DISTANCE, "the howl is beyond the meeting")
	check(howl_d < float(Sfx.ANIMAL_RANGE[&"howl"]), "the howl carries to camp")
	var read: Dictionary = world.tracks.nearest(trail.points[0], 0.8)
	eq(read.get("species"), &"wolf", "the print reads as a wolf")
	check(float(read.get("age", 999.0)) < 120.0, "the print is fresh")
	check(Loc.has_key("TRACKS_OF") and Loc.has_key("ANIMAL_WOLF") and Loc.has_key("TRACK_FRESH"), "the print prompt is an existing line")
	check(Loc.has_key("CAPTION_ANIMAL") and Loc.has_key("ANIMAL_SOUND_HOWL"), "the howl caption is an existing line")
	await _free(world)


func test_tracks_and_a_howl_come_before_the_wolf() -> void:
	var world := _world(22.0)
	var player := world.player as Node3D
	var cam := Camera3D.new()
	cam.position = player.global_position + Vector3(0.0, 1.6, 0.0)
	tree.root.add_child(cam)
	cam.current = true
	var heard: Array = []
	var cb := func(t: String) -> void: heard.append(t)
	Sfx.caption.connect(cb)
	var was: Variant = Settings.get_value("accessibility", "subtitles")
	Settings.set_value("accessibility", "subtitles", true, false)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	var wolves := world.wildlife.living(&"wolf")
	eq(wolves.size(), 1, "the wolf comes after the announcement")
	var wolf := wolves[0]
	check(night.trail != null and night.trail.points.size() >= 2, "prints are on the ground before the meeting")
	var wolf_d := _flat_distance(wolf.global_position, player.global_position)
	for p in night.trail.points:
		check(_flat_distance(p, player.global_position) < wolf_d - 1.0, "every print is closer than the wolf")
	var howl_d := _flat_distance(night.howl_at, player.global_position)
	check(howl_d > wolf_d, "the howl is beyond the wolf")
	check(howl_d < float(Sfx.ANIMAL_RANGE[&"howl"]), "the howl reaches camp")
	var line := Loc.t("CAPTION_ANIMAL", {"animal": Loc.t("ANIMAL_WOLF"), "sound": Loc.t("ANIMAL_SOUND_HOWL")})
	eq(heard.size(), 1, "one howl is heard")
	eq(heard[0] if heard.size() > 0 else "", line, "the howl uses the existing caption")
	check(wolf.state != Animal.State.ATTACK and wolf.state != Animal.State.CHASE, "it is not already in a fight")
	check(wolf_d > float(wolf.def.get("attack_range", 1.7)), "it is met outside a bite")
	var fwd := -wolf.global_transform.basis.z
	var to := player.global_position - wolf.global_position
	fwd.y = 0.0
	to.y = 0.0
	check(fwd.normalized().dot(to.normalized()) > 0.9, "the wolf looks back toward camp")
	var at := wolf.global_position
	var prints := world.tracks.count()
	player.global_position += Vector3(40.0, 0.0, 0.0)
	night.tick()
	near(_flat_distance(wolf.global_position, at), 0.0, 0.05, "stepping aside does not drag the wolf")
	eq(world.tracks.count(), prints, "a second tick does not lay another trail")
	eq(world.wildlife.living(&"wolf").size(), 1, "stepping aside does not call a second wolf")
	Settings.set_value("accessibility", "subtitles", was, false)
	Sfx.caption.disconnect(cb)
	cam.queue_free()
	await _free(world)


func test_a_blow_is_a_fight_and_a_bad_wound_sends_it_off() -> void:
	var world := _world(22.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	var wolf := world.wildlife.living(&"wolf")[0]
	wolf.set_physics_process(false)
	var player := world.player as Node3D
	player.add_to_group("player")
	var before := wolf.health
	wolf.take_damage(8.0, player)
	check(wolf.health < before, "a blow lands")
	eq(wolf.state, Animal.State.CHASE, "a wolf that is hit fights")
	var line := wolf.max_health * wolf.brain.flee_line()
	wolf.take_damage(wolf.health - line + 1.0, player)
	check(not wolf.is_dead(), "the wound is not the kill")
	eq(wolf.state, Animal.State.FLEE, "a bad wound sends the wolf off")
	check(world.wildlife.living(&"wolf")[0] == wolf, "it is still the one wolf")
	world.day_night.time_hours = 8.0
	night.tick()
	check(wolf.is_queued_for_deletion(), "sunrise takes the wolf that was driven off")
	eq(world.wildlife.living(&"wolf").size(), 0, "it does not stay to fight the morning")
	await _free(world)


func test_a_killed_wolf_is_not_replaced() -> void:
	var world := _world(23.0)
	var night := FirstNightWolf.new()
	night.bind(world)
	night.tick()
	var wolf := world.wildlife.living(&"wolf")[0]
	wolf.set_physics_process(false)
	var player := world.player as Node3D
	player.add_to_group("player")
	wolf.take_damage(wolf.max_health + 10.0, player)
	check(wolf.is_dead(), "the fight can end the wolf")
	night.tick()
	eq(world.wildlife.living(&"wolf").size(), 0, "the night does not call another")
	eq(world.wildlife.get_child_count(), 1, "only that wolf was called")
	check(is_instance_valid(wolf) and wolf.is_dead(), "the carcass stays")
	world.day_night.time_hours = 8.0
	night.tick()
	check(not wolf.is_queued_for_deletion(), "sunrise leaves the carcass")
	eq(world.wildlife.living(&"wolf").size(), 0, "dawn does not replace a wolf that was killed")
	await _free(world)
