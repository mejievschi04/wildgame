extends TestCase
## First night: one evening at camp, the campaign's three fires, dawn under the canopy Atek built.

const CampaignScript := preload("res://world/campaign.gd")
const SIGNAL_IDS: Array[String] = ["signal_south", "signal_mid", "signal_north"]


func _session(hour: float) -> GameSession:
	ForestWorld._load_bake()
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	world.day_night.day = 1
	world.day_night.time_hours = hour
	world.day_night.frozen = true
	world.structures_root = Node3D.new()
	world.structures_root.name = "Structures"
	world.add_child(world.structures_root)
	var body := Node3D.new()
	body.position = Vector3(ForestWorld.SPAWN.x, 0.0, ForestWorld.SPAWN.y)
	tree.root.add_child(body)
	world.player = body
	var wildlife := Wildlife.new()
	wildlife.world = world
	wildlife.enabled = false
	world.wildlife = wildlife
	tree.root.add_child(wildlife)
	var player := Player.new()
	player.world = world
	var session := GameSession.new()
	session.world = world
	session.player = player
	return session


func _piece(session: GameSession, id: String, built: bool) -> void:
	session.world.spawn_structure(&"piece", Transform3D(), {"piece": id, "built": built})


func _cross_to_dawn(session: GameSession) -> void:
	var clock := session.world.day_night
	clock.day = 1
	clock.time_hours = 23.0
	clock.advance(clock.seconds_until(6.0))


## The session stays out of the tree so GameSession._ready does not build a map.
## The night itself has to be in the tree for its frame tick.
func _watch(night: FirstNight) -> void:
	var parent := night.get_parent()
	if parent != null:
		parent.remove_child(night)
	tree.root.add_child(night)


func _quiet_animals(world: ForestWorld) -> void:
	if world == null or world.wildlife == null:
		return
	for child in world.wildlife.get_children():
		if child is Animal:
			(child as Animal).set_physics_process(false)


func _drop(night: FirstNight, session: GameSession) -> void:
	if night != null and is_instance_valid(night):
		night.free()
	if session == null:
		return
	var world := session.world
	var player := session.player
	session.world = null
	session.player = null
	if world != null:
		if world.wildlife != null:
			for child in world.wildlife.get_children():
				if child is Animal:
					(child as Animal).set_physics_process(false)
			world.wildlife.free()
		var body := world.player as Node
		if body != null and body != player and is_instance_valid(body):
			body.free()
		if world.day_night != null:
			world.day_night.free()
		world.free()
	if player != null and is_instance_valid(player):
		player.free()
	session.free()


func test_start_with_no_session_is_quiet() -> void:
	var night := FirstNight.start(null)
	check(not night.won(), "no session is not a win")
	check(not night.lost(), "no session is not a loss")
	night._process(0.016)
	night.free()


func test_a_new_game_starts_the_night() -> void:
	ForestWorld._load_bake()
	var world := ForestWorld.new()
	world.day_night = DayNight.new()
	world.day_night.time_hours = 12.0
	var player := Player.new()
	tree.root.add_child(player)
	var session := GameSession.new()
	session.world = world
	session.player = player
	session._start_new()
	var night := session.get_node_or_null("FirstNight") as FirstNight
	check(night != null, "a new game starts the first night")
	eq(session.get_child_count(), 1, "the night is the only node _start_new adds")
	check(not night.won() and not night.lost(), "the night starts open")
	eq(world.day_night.day, 1, "a new game is still the first day")
	eq(world.day_night.time_hours, FirstNight.START_HOUR, "a new game starts in the evening")
	check(not world.day_night.is_night(), "the evening is before the wolf's night")
	check("JOURNAL_START" in world.journal, "the opening journal line is still written")
	_drop(night, session)


func test_the_evening_uses_the_campaign_fires() -> void:
	var session := _session(FirstNight.START_HOUR)
	session.world.day_night.frozen = false
	var campaign = CampaignScript.new()
	campaign.name = "Campaign"
	campaign.world = session.world
	session.world.campaign = campaign
	session.world.add_child(campaign)
	var structures := session.world.structures_root
	session.world.remove_child(structures)
	tree.root.add_child(structures)
	var night := FirstNight.start(session)
	eq(FirstNightKit.RECIPES[0], &"stone_axe", "the evening kit starts with the stone axe")
	eq(FirstNightKit.RECIPES[1], &"bandage", "the evening kit includes the bandage")
	eq(FirstNightKit.PIECES[0], &"campfire", "the evening kit includes the campfire")
	eq(FirstNightKit.PIECES[1], &"canopy", "the evening kit includes the canopy")
	campaign.tick()
	eq(campaign.stage, 0, "18:00 is before the signal")
	check(campaign.signal_fire("signal_mid") == null, "the far bank is dark at dusk")
	session.world.day_night.time_hours = 20.6
	campaign.tick()
	eq(campaign.stage, 1, "night lights the three fires")
	check("JOURNAL_SIGNAL" in session.world.journal, "the signal is the campaign's journal line")
	var bank: Vector2 = campaign.far_bank(0.0)
	for id in SIGNAL_IDS:
		var fire: Campfire = campaign.signal_fire(id)
		check(fire != null and fire.is_lit() and fire.eternal, "%s is the campaign fire" % id)
		if fire == null:
			continue
		check(fire.global_position.x > ForestWorld.SPAWN.x, "%s is across the river from camp" % id)
		check(absf(fire.global_position.x - bank.x) < 30.0, "%s stands on the far bank" % id)
	var south: Vector3 = campaign.signal_fire("signal_south").global_position
	var mid: Vector3 = campaign.signal_fire("signal_mid").global_position
	var north: Vector3 = campaign.signal_fire("signal_north").global_position
	check(south.z < mid.z and mid.z < north.z, "the three fires follow the bank")
	session.world.day_night.time_hours = 21.2
	campaign.tick()
	eq(campaign.stage, 2, "the middle fire goes out first")
	check(not campaign.signal_fire("signal_mid").is_lit(), "the middle fire is out")
	check(campaign.signal_fire("signal_south").is_lit() and campaign.signal_fire("signal_north").is_lit(), "the other two keep burning")
	session.world.spawn_structure(&"piece", Transform3D(), {"piece": "canopy", "built": true}, "hide_canopy")
	session.world.day_night.day = 2
	session.world.day_night.time_hours = 5.5
	night._process(0.016)
	check(not session.world.day_night.is_night(), "05:30 is sunrise")
	check(not night.won(), "the campaign's hideout is not the canopy that wins the night")
	tree.root.remove_child(structures)
	session.world.add_child(structures)
	_drop(night, session)


func test_dawn_without_a_canopy_is_not_a_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_cross_to_dawn(session)
	eq(session.world.day_night.day, 2, "dawn opens day 2")
	check(night._alive_for_dawn(), "the player is alive")
	check(not night.won(), "day 2 without a canopy is not a win")
	check(not night.lost(), "living through the night is not a loss")
	_drop(night, session)


func test_a_save_goes_on_with_the_same_night() -> void:
	var session := _session(23.0)
	session.world.day_night.day = 1
	var night := FirstNight.resume(session, {"lost": true})
	check(night != null and night.lost(), "a lost night stays lost after loading")
	check(FirstNight.limits_lists(session), "the evening kit is still the list")
	_drop(night, session)
	session = _session(9.0)
	session.world.day_night.day = 2
	eq(FirstNight.resume(session, {}), null, "after sunrise there is no night to go on with")
	_drop(null, session)


func test_a_blueprint_canopy_is_not_a_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", false)
	_cross_to_dawn(session)
	check(not night.won(), "a canopy blueprint is not a shelter")
	_drop(night, session)


func test_a_campfire_is_not_a_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_piece(session, "campfire", true)
	session.world.spawn_structure(&"campfire", Transform3D(), {"fuel": 30.0, "lit": true})
	_cross_to_dawn(session)
	check(not night.won(), "a campfire is not the shelter")
	_drop(night, session)


func test_dawn_under_a_canopy_is_a_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	check(not night.won(), "the canopy before dawn is not yet a win")
	_cross_to_dawn(session)
	eq(session.world.day_night.day, 2, "the clock reached day 2")
	near(session.world.day_night.time_hours, 6.0, 0.02, "dawn is 06:00")
	check(not session.world.day_night.is_night(), "06:00 is after sunrise")
	check(session.player.stats.hunger > 0.0, "the player is not hungry")
	check(not session.player.stats.dead, "the player is alive")
	check(night.won(), "day 2, alive, under a canopy, after the night")
	check(not night.lost(), "a win is not a death")
	_drop(night, session)


func test_midnight_on_day_2_is_not_a_win() -> void:
	var session := _session(23.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	var clock := session.world.day_night
	clock.day = 2
	clock.time_hours = 0.0
	clock.new_day.emit(2)
	night._process(0.016)
	check(clock.is_night(), "midnight is still night")
	check(not night.won(), "day 2 at midnight is not sunrise")
	clock.time_hours = 5.49
	night._process(0.016)
	check(clock.is_night(), "05:29 is still night")
	check(not night.won(), "the night has not ended")
	clock.time_hours = 5.5
	night._process(0.016)
	_quiet_animals(session.world)
	check(not clock.is_night(), "05:30 is sunrise")
	check(night.won(), "the night ends at sunrise")
	_drop(night, session)


func test_a_later_morning_does_not_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	session.world.day_night.day = 3
	session.world.day_night.new_day.emit(3)
	check(not night.won(), "day 3 is not the first dawn")
	_drop(night, session)


func test_dawn_while_hungry_and_alive_is_still_a_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	session.player.stats.hunger = 0.0
	_cross_to_dawn(session)
	check(night._needs.hungry(), "hunger at zero is hungry")
	check(night._needs.alive(), "hunger at zero is still alive")
	check(night.won(), "an empty hunger meter does not cost the dawn")
	check(not night.lost(), "hunger is not a death")
	_drop(night, session)


func test_dead_at_dawn_is_not_a_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	session.player.stats.dead = true
	_cross_to_dawn(session)
	check(not night._needs.alive(), "stats.dead is not alive")
	check(not night.won(), "a dead player does not win the dawn")
	check(not night.lost(), "stats.dead without the death signal is not the loss")
	_drop(night, session)


func test_player_died_is_a_loss() -> void:
	var session := _session(22.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	session.player.died.emit(&"hunger")
	check(night.lost(), "Player.died loses the night")
	check(not night.won(), "a death before dawn is not a win")
	_drop(night, session)


func test_events_player_died_is_a_loss() -> void:
	var session := _session(22.0)
	var night := FirstNight.start(session)
	Events.player_died.emit(&"wolf")
	check(night.lost(), "Events.player_died loses the night")
	check(not night.won(), "the bus death is not a win")
	_drop(night, session)


func test_a_win_is_kept_when_the_player_dies_afterwards() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	_cross_to_dawn(session)
	check(night.won(), "dawn is a win")
	session.player.died.emit(&"wolf")
	check(night.won(), "a later death does not erase the win")
	check(night.lost(), "a later death is still a loss")
	_drop(night, session)


func test_lists_open_at_sunrise_whether_won_or_not() -> void:
	for sheltered: bool in [true, false]:
		var session := _session(22.0)
		var night := FirstNight.start(session)
		if sheltered:
			_piece(session, "canopy", true)
		check(FirstNight.limits_lists(session), "the evening limits the lists")
		var clock := session.world.day_night
		clock.day = 2
		clock.time_hours = 3.0
		night._process(0.016)
		_quiet_animals(session.world)
		check(FirstNight.limits_lists(session), "the small hours of day 2 are still the first night")
		clock.time_hours = 5.5
		night._process(0.016)
		eq(night.won(), sheltered, "only a canopy wins")
		check(not FirstNight.limits_lists(session), "sunrise opens the lists, won %s" % sheltered)
		clock.time_hours = 22.0
		check(not FirstNight.limits_lists(session), "the second night does not close them again")
		_drop(night, session)


func test_lists_open_when_the_dawn_was_skipped() -> void:
	var session := _session(22.0)
	var night := FirstNight.start(session)
	session.world.day_night.day = 2
	session.world.day_night.time_hours = 22.0
	check(not FirstNight.limits_lists(session), "the evening of day 2 is past the first night")
	session.world.day_night.day = 3
	session.world.day_night.time_hours = 1.0
	check(not FirstNight.limits_lists(session), "day 3 is past the first night")
	_drop(night, session)


func test_death_and_respawn_lose_the_night_and_open_the_lists_at_sunrise() -> void:
	var session := _session(22.0)
	var night := FirstNight.start(session)
	_piece(session, "canopy", true)
	session.player.stats.dead = true
	session.player.died.emit(&"wolf")
	session.player.stats.dead = false
	session.world.day_night.advance(session.world.day_night.seconds_until(2.0))
	check(FirstNight.limits_lists(session), "he comes to in the same night, with the same lists")
	_cross_to_dawn(session)
	check(night.lost() and not night.won(), "a night he died in is not won by the dawn after")
	check(not FirstNight.limits_lists(session), "the lists open at sunrise after a lost night")
	_drop(night, session)


func test_a_shelter_raised_after_dawn_is_not_a_win() -> void:
	var session := _session(10.0)
	var night := FirstNight.start(session)
	_cross_to_dawn(session)
	check(not night.won(), "dawn with no shelter")
	_piece(session, "canopy", true)
	check(not night.won(), "a canopy built after day 2 does not win the night")
	_drop(night, session)


func test_the_win_is_written_in_the_journal() -> void:
	var session := _session(FirstNight.START_HOUR)
	var night := FirstNight.start(session)
	session.world.day_night.day = 2
	session.world.day_night.time_hours = 6.0
	session._process(1.0)
	check(not ("JOURNAL_FIRST_NIGHT" in session.world.journal), "morning without a canopy is not the win")
	_piece(session, "canopy", true)
	_cross_to_dawn(session)
	check(night.won(), "the canopy at dawn wins")
	check("JOURNAL_FIRST_NIGHT" in session.world.journal, "the win is the first-night journal line")
	_drop(night, session)


func test_hunger_thirst_and_health_can_kill() -> void:
	var session := _session(FirstNight.START_HOUR)
	var player := session.player
	tree.root.add_child(player)
	var night := FirstNight.start(session)
	var env := {"ambient_temp": 16.0, "warmth": 0.0, "insulation": 4.0}
	player.stats.hunger = 0.0
	player.stats.thirst = 40.0
	player.stats.health = 4.0
	player.stats.tick(20.0, env)
	check(player.stats.dead, "empty hunger drains health to death")
	eq(player.stats.death_cause, &"starvation", "the cause is starvation")
	check(night.lost(), "starvation loses the night")
	_drop(night, session)
	session = _session(FirstNight.START_HOUR)
	player = session.player
	tree.root.add_child(player)
	night = FirstNight.start(session)
	player.stats.hunger = 40.0
	player.stats.thirst = 0.0
	player.stats.health = 4.0
	player.stats.tick(20.0, env)
	check(player.stats.dead, "empty thirst drains health to death")
	eq(player.stats.death_cause, &"dehydration", "the cause is dehydration")
	check(night.lost(), "dehydration loses the night")
	_drop(night, session)


func test_the_night_ticks_one_wolf() -> void:
	var session := _session(22.0)
	var night := FirstNight.start(session)
	_watch(night)
	night._process(0.016)
	_quiet_animals(session.world)
	eq(session.world.wildlife.living(&"wolf").size(), 1, "one wolf comes out at night")
	night._process(0.016)
	eq(session.world.wildlife.living(&"wolf").size(), 1, "the next tick keeps that wolf")
	session.world.day_night.time_hours = 12.0
	night._process(0.016)
	eq(session.world.wildlife.living(&"wolf").size(), 0, "sunrise sends that wolf away")
	_drop(night, session)


func test_daylight_ticks_no_wolf() -> void:
	var session := _session(12.0)
	var night := FirstNight.start(session)
	_watch(night)
	night._process(0.016)
	eq(session.world.wildlife.living(&"wolf").size(), 0, "a daytime tick spawns nothing")
	_drop(night, session)


func test_a_wolf_already_out_is_left_at_sunrise() -> void:
	var session := _session(22.0)
	var at := session.world.ground_point(ForestWorld.SPAWN.x + 40.0, ForestWorld.SPAWN.y)
	var existing := session.world.wildlife.spawn(&"wolf", at, "already")
	existing.set_physics_process(false)
	var night := FirstNight.start(session)
	_watch(night)
	night._process(0.016)
	eq(session.world.wildlife.living(&"wolf").size(), 1, "no second wolf is added")
	check(session.world.wildlife.living(&"wolf")[0] == existing, "the wolf already out stays")
	session.world.day_night.time_hours = 10.0
	night._process(0.016)
	eq(session.world.wildlife.living(&"wolf").size(), 1, "sunrise leaves a wolf this night did not call")
	check(not existing.is_queued_for_deletion(), "that wolf is still in the forest")
	_drop(night, session)
