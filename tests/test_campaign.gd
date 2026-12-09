extends TestCase
## The first night of the campaign: three fires on the far bank, then the middle one goes out.

const Layout := preload("res://world/world_layout.gd")


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 8:
		await tree.physics_frame
	return s


func test_first_night_signal() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var c = w.campaign
	check(c != null, "campaign is part of the world")
	# A save from before the beat, already past the first night, is left alone.
	w.day_night.day = 2
	w.day_night.time_hours = 8.0
	c.load_state({})
	eq(c.stage, 3, "an old morning does not grow signal fires")
	c.tick()
	check(c.signal_fire("signal_mid") == null, "no pits are added to an old save")
	check(not ("JOURNAL_SIGNAL" in w.journal), "and it writes nothing in the journal")
	check(not c.trail and c.trail_mark(0) == null, "an old morning has no chisel trail")
	check(c.get_node_or_null("enar") == null, "an old morning does not grow Enar")
	check(c.get_node_or_null("witness") == null, "an old morning has no survivors")
	check(c.get_node_or_null("ford_guard_0") == null, "an old morning has no ford")
	check(w.structures_root.get_node_or_null("sacred_fire") == null, "an old morning has no sacred hearth")
	check(c.get_node_or_null("price_scout_0") == null and c.price == "", "an old morning has no second fight")
	check(c.ash == "" and c.get_node_or_null("ash_guard_0") == null, "an old morning has no ash gate")
	check(w.structures_root.get_node_or_null("ash_hut") == null, "an old morning does not grow the gate")
	check(c.depot == "" and c.get_node_or_null("depot_guard_0") == null, "an old morning has no stone depot")
	check(w.structures_root.get_node_or_null("depot_hut") == null, "an old morning does not grow the depot")
	check(c.fort == "" and c.get_node_or_null("tharok") == null, "an old morning has no fortress")
	check(w.structures_root.get_node_or_null("fort_hall") == null, "an old morning does not grow the hall")
	check(c.channel == "" and c.get_node_or_null("meyra") == null, "an old morning has no reed ford")
	check(w.structures_root.get_node_or_null("channel_canopy") == null, "an old morning does not grow the channel")
	check(c.isle == "" and c.get_node_or_null("healer") == null, "an old morning has no remedy island")
	check(w.structures_root.get_node_or_null("isle_canopy") == null, "an old morning does not grow the island")
	check(c.dry == "" and c.get_node_or_null("trapper") == null, "an old morning has no dry ford")
	check(w.structures_root.get_node_or_null("dry_canopy") == null, "an old morning does not grow the dry ford")
	check(c.mound == "" and c.get_node_or_null("lookout") == null, "an old morning has no wind mound")
	check(w.structures_root.get_node_or_null("wind_fire") == null, "an old morning does not grow the signal")
	check(c.deer == "" and c.get_node_or_null("tracker") == null, "an old morning has no deer path")
	check(c.get_node_or_null("deer_blind") == null, "an old morning does not grow the blind")
	check(c.oak == "" and c.get_node_or_null("shade") == null, "an old morning has no old oak")
	check(c.get_node_or_null("oak_trunk") == null, "an old morning does not grow the oak")
	check(c.gap == "" and c.get_node_or_null("mason") == null, "an old morning has no stone pass")
	check(c.get_node_or_null("gap_post_0") == null, "an old morning does not grow the pass")
	check(c.mouth == "" and c.get_node_or_null("delver") == null, "an old morning has no cave mouth")
	check(c.get_node_or_null("mouth_frame") == null, "an old morning does not grow the mouth")
	check(c.hall == "" and c.get_node_or_null("warden") == null, "an old morning has no hunters' hall")
	check(c.get_node_or_null("hall_roof") == null and w.structures_root.get_node_or_null("hall_fire") == null, "an old morning does not grow the hall")
	# A new game, still on the first day.
	c.stage = 0
	c._prev_clock = -1.0
	w.day_night.day = 1
	w.day_night.time_hours = 10.0
	w.journal.clear()
	c.tick()
	eq(c.stage, 0, "daylight does not light them")
	check(c.signal_fire("signal_mid") == null, "the bank is dark before night")
	w.day_night.time_hours = 20.6
	c.tick()
	eq(c.stage, 1, "night catches the three fires")
	check("JOURNAL_SIGNAL" in w.journal, "he remembers the signal")
	check(not ("JOURNAL_SIGNAL_MID" in w.journal), "the middle is still burning")
	var bank: Vector2 = c.far_bank(0.0)
	for id in ["signal_south", "signal_mid", "signal_north"]:
		var fire: Campfire = c.signal_fire(id)
		check(fire != null and fire.is_lit() and fire.eternal, "%s is burning" % id)
		if fire == null:
			continue
		check(fire.global_position.x > ForestWorld.SPAWN.x + 40.0, "%s is across the water from camp" % id)
		check(absf(fire.global_position.x - bank.x) < 30.0, "%s is on the far bank" % id)
		check(w.water_distance(fire.global_position.x, fire.global_position.z) > 8.0, "%s is on dry ground" % id)
		check(fire.fx_preset == &"ceremonial", "%s reads as a signal fire" % id)
	var south: Vector3 = c.signal_fire("signal_south").global_position
	var mid: Vector3 = c.signal_fire("signal_mid").global_position
	var north: Vector3 = c.signal_fire("signal_north").global_position
	check(south.z < mid.z and mid.z < north.z, "the three are spread along the bank")
	check(mid.distance_to(s.player.global_position) < 250.0, "they can be seen from the camp (%.0f m)" % mid.distance_to(s.player.global_position))
	w.day_night.time_hours = 21.2
	c.tick()
	eq(c.stage, 2, "the middle goes out first")
	check(not c.signal_fire("signal_mid").is_lit(), "middle fire is out")
	check(c.signal_fire("signal_mid").fuel == 0.0, "and it has no fuel to catch again")
	check(c.signal_fire("signal_south").is_lit() and c.signal_fire("signal_north").is_lit(), "the other two keep burning")
	check("JOURNAL_SIGNAL_MID" in w.journal, "he remembers who used to put that fire out")
	var saved := w.collect_save()
	w.apply_save(saved)
	eq(w.campaign.stage, 2, "the beat is saved")
	check(w.campaign.signal_fire("signal_mid") != null and not w.campaign.signal_fire("signal_mid").is_lit(), "the middle stays out after loading")
	check(w.campaign.signal_fire("signal_south") != null and w.campaign.signal_fire("signal_south").is_lit(), "a side fire stays lit after loading")
	check("JOURNAL_SIGNAL" in w.journal and "JOURNAL_SIGNAL_MID" in w.journal, "the journal comes back")
	check(w.campaign.trail_mark(0) == null, "the cuts wait for morning")
	w.day_night.day = 2
	w.day_night.time_hours = 8.0
	w.campaign.tick()
	eq(w.campaign.stage, 3, "dawn ends the signal")
	check(w.campaign.trail, "the morning trail is cut")
	var count := 0
	var prev := Vector3.INF
	var first_node: Node3D = w.campaign.trail_mark(0)
	check(first_node != null, "the first cut is there")
	if first_node == null:
		s.queue_free()
		await tree.process_frame
		return
	var first: Vector3 = first_node.global_position
	check(first.distance_to(mid) < 14.0, "the first cut is beside the cold fires")
	while w.campaign.trail_mark(count) != null:
		var mark: Node3D = w.campaign.trail_mark(count)
		var p := mark.global_position
		check(w.water_distance(p.x, p.z) > 8.0, "cut %d is on dry ground" % count)
		if count > 0:
			var step := p.distance_to(prev)
			check(step >= 8.0 and step <= 22.0, "cut %d is one visible step on (%.1f m)" % [count, step])
		prev = p
		count += 1
	check(count >= 5, "the cuts form a chain")
	check(first.distance_to(prev) >= 55.0, "the chain leaves the river")
	check(first.distance_to(s.player.global_position) > 40.0, "the cuts are not visible from camp")
	var hide: Node3D = w.structures_root.get_node_or_null("hide_canopy")
	check(hide != null, "the cuts end at a shelter")
	if hide != null:
		check(hide.global_position.distance_to(prev) < 16.0, "the shelter is at the last cut")
		check((hide as BuildingPiece).built, "the shelter is already standing")
	check(w.structures_root.get_node_or_null("hide_fire") != null, "a cold pit sits under the shelter")
	check(not ("JOURNAL_CHISEL" in w.journal), "standing in camp does not reveal the cuts")
	check(w.waypoint == Vector3.INF, "the trail is not a map marker")
	s.player.global_position = first + Vector3(0, 1, 0)
	w.campaign.tick()
	eq(w.campaign.found, 1, "finding the first cut starts the trail")
	check("JOURNAL_CHISEL" in w.journal, "he recognises the chisel")
	if hide != null:
		s.player.global_position = hide.global_position + Vector3(0, 1, 0)
		w.campaign.tick()
	eq(w.campaign.found, 2, "the shelter is the end of the trail")
	check("JOURNAL_HIDEOUT" in w.journal, "the hideout is written down")
	check(w.waypoint == Vector3.INF, "reaching it still sets no waypoint")
	var enar = w.campaign.get_node_or_null("enar")
	check(enar != null, "Enar is waiting at the shelter")
	if enar != null and hide != null:
		check(enar.global_position.distance_to(hide.global_position) < 4.0, "he sits by the canopy")
		check(enar.global_position.distance_to(s.player.global_position) > 0.8, "he stands beside the canopy, not on Atek")
	check(w.campaign.heard == 0, "nothing has been said yet")
	check(not ("JOURNAL_ENAR" in w.journal), "the pendant is not recognised from camp")
	check(Loc.t("ENAR_LINE_2").find("Орун") >= 0, "the second line is the pendant")
	var witness = w.campaign.get_node_or_null("witness")
	var wounded = w.campaign.get_node_or_null("wounded")
	check(witness != null and wounded != null, "two survivors sit with him")
	if hide != null:
		if witness != null:
			check(witness.global_position.distance_to(hide.global_position) < 5.0, "the witness is by the canopy")
		if wounded != null:
			check(wounded.global_position.distance_to(hide.global_position) < 5.0, "the wounded one is by the canopy")
	if witness != null:
		witness.perform_interaction(s.player, &"interact")
	check(not ("JOURNAL_KAVOR" in w.journal), "she waits until the fires have been spoken of")
	if enar != null:
		var talk: Array = enar.get_interactions(s.player)
		check(talk.size() == 1 and talk[0].enabled, "he can be spoken to")
		for _i in 3:
			enar.perform_interaction(s.player, &"interact")
	eq(w.campaign.heard, 3, "three lines, and he knows the pendant")
	check("JOURNAL_ENAR" in w.journal, "the meeting is written down")
	check(w.waypoint == Vector3.INF, "Enar sets no map marker")
	if witness != null:
		witness.perform_interaction(s.player, &"interact")
	check(w.campaign.told, "she says who taught the signal")
	check("JOURNAL_KAVOR" in w.journal, "Kavor's sign is written down")
	check(Loc.t("WITNESS_LINE").find("Кавор") >= 0, "she names Kavor")
	if wounded != null:
		wounded.perform_interaction(s.player, &"alt_interact")
	check(not w.campaign.fed, "an empty bag feeds no one")
	s.player.give_item(&"berries", 1)
	if wounded != null:
		wounded.perform_interaction(s.player, &"alt_interact")
	check(w.campaign.fed, "food from the bag reaches him")
	check(s.player.inventory.count_of(&"berries") == 0, "the meal leaves the bag")
	var pit: Campfire = w.structures_root.get_node_or_null("hide_fire")
	check(pit != null, "the hearth is there")
	if pit != null:
		pit.fuel = 40.0
		check(pit.ignite(), "the hearth catches")
	w.campaign.tick()
	check(w.campaign.hearth and w.campaign.raised, "fire and food raise the camp")
	check("JOURNAL_CAMP" in w.journal, "the first camp is written down")
	check(Loc.t("ENAR_CAMP").find("Кавор") >= 0, "Enar names the betrayal once the camp stands")
	check(w.waypoint == Vector3.INF, "the camp sets no map marker")
	var again := w.collect_save()
	for i in count:
		w.campaign.trail_mark(i).free()
	for who in ["enar", "witness", "wounded"]:
		var body = w.campaign.get_node_or_null(who)
		if body:
			body.free()
	w.apply_save(again)
	eq(w.campaign.found, 2, "how far he followed is saved")
	eq(w.campaign.heard, 3, "the talk is saved")
	check(w.campaign.raised, "the camp stays raised")
	check(w.campaign.trail_mark(0) != null, "the cuts come back with the save")
	check(w.structures_root.get_node_or_null("hide_canopy") != null, "the shelter comes back with the save")
	var back = w.campaign.get_node_or_null("enar")
	check(back != null and back.heard == 3, "Enar comes back, and he remembers the talk")
	check(w.campaign.get_node_or_null("witness") != null, "the witness comes back")
	check(w.campaign.get_node_or_null("wounded") != null and w.campaign.get_node_or_null("wounded").fed, "the wounded one comes back fed")
	var guard = w.campaign.get_node_or_null("ford_guard_0")
	var prisoner = w.campaign.get_node_or_null("ford_prisoner_0")
	check(guard != null and w.campaign.get_node_or_null("ford_guard_1") != null, "two guards hold the ford")
	check(prisoner != null, "prisoners wait in the reeds")
	check(w.campaign.get_node_or_null("reed_0") != null, "the reed path is there")
	check(w.structures_root.get_node_or_null("ford_hut") != null, "a hut marks the post")
	check("JOURNAL_FORD" in w.journal, "Enar says where the ford is")
	check(w.waypoint == Vector3.INF, "the ford is not a map marker")
	if guard != null and prisoner != null:
		check(prisoner.global_position.distance_to(guard.global_position) > 34.0, "the reeds sit out of the guards' reach")
		var camp_xz := Vector2(ForestWorld.SPAWN.x, ForestWorld.SPAWN.y)
		var pg := Vector2(prisoner.global_position.x, prisoner.global_position.z)
		var gg := Vector2(guard.global_position.x, guard.global_position.z)
		check(pg.distance_to(camp_xz) > gg.distance_to(camp_xz) + 20.0, "the reeds are inland of the post")
		check(w.water_distance(guard.global_position.x, guard.global_position.z) > 8.0, "the post is on dry ground")
		check(guard.global_position.distance_to(s.player.global_position) > 40.0, "the ford is not the camp")
	var open := w.collect_save()
	for id in ["ford_guard_0", "ford_guard_1"]:
		var g = w.campaign.get_node_or_null(id)
		if g:
			g.die(false)
	w.campaign.tick()
	eq(w.campaign.ford, "held", "a cleared garrison holds the ford")
	check("JOURNAL_HELD" in w.journal, "scouts warn of the night")
	check(w.campaign.counter_at > w.campaign.clock(), "the return is a later night")
	check(w.waypoint == Vector3.INF, "holding the ford sets no waypoint")
	var held_save := w.collect_save()
	if guard != null:
		s.player.global_position = guard.global_position
	var due: float = w.campaign.counter_at
	w.day_night.day = int(floor(due / 24.0)) + 1
	w.day_night.time_hours = due - floor(due / 24.0) * 24.0 + 0.15
	w.campaign.tick()
	check(w.campaign.get_node_or_null("ford_counter_0") != null, "the night party arrives if he is there")
	for id in ["ford_counter_0", "ford_counter_1"]:
		var g = w.campaign.get_node_or_null(id)
		if g:
			g.die(false)
	w.campaign.tick()
	eq(w.campaign.ford, "kept", "beating the night party keeps the ford")
	check("JOURNAL_KEPT" in w.journal, "the defense is written down")
	_drop_ford(w)
	w.apply_save(held_save)
	s.player.global_position = Vector3(ForestWorld.SPAWN.x, 8.0, ForestWorld.SPAWN.y)
	due = w.campaign.counter_at
	w.day_night.day = int(floor(due / 24.0)) + 1
	w.day_night.time_hours = due - floor(due / 24.0) * 24.0 + 3.0
	w.campaign.tick()
	eq(w.campaign.ford, "lost", "missing the night gives the ford back")
	check("JOURNAL_LOST" in w.journal, "the loss is written down")
	check(not w.campaign.get_node_or_null("ford_guard_0").is_dead(), "the garrison is back")
	var lost_save := w.collect_save()
	_drop_ford(w)
	w.apply_save(lost_save)
	eq(w.campaign.ford, "lost", "the loss is in the save")
	check(not w.campaign.get_node_or_null("ford_guard_0").is_dead(), "the garrison is still there after loading")
	_drop_ford(w)
	w.apply_save(open)
	eq(w.campaign.ford, "", "an earlier save still has the choice open")
	check(not w.campaign.get_node_or_null("ford_guard_0").is_dead(), "the guards are alive again")
	var slip = w.campaign.get_node_or_null("ford_prisoner_0")
	check(slip != null, "the prisoners are back in the reeds")
	if slip != null:
		slip.perform_interaction(s.player, &"interact")
	w.campaign.tick()
	eq(w.campaign.ford, "extracted", "the reeds get the prisoners out")
	check("JOURNAL_EXTRACT" in w.journal, "the escape is written down")
	check(not w.campaign.get_node_or_null("ford_guard_0").is_dead(), "Varkai still hold the crossing")
	var hide_again: Node3D = w.structures_root.get_node_or_null("hide_canopy")
	var slipped = w.campaign.get_node_or_null("ford_prisoner_0")
	if hide_again != null and slipped != null:
		check(slipped.global_position.distance_to(hide_again.global_position) < 8.0, "they reach the camp")
	check(w.waypoint == Vector3.INF, "the escape sets no waypoint")
	var escaped := w.collect_save()
	_drop_ford(w)
	w.apply_save(escaped)
	eq(w.campaign.ford, "extracted", "the escape is in the save")
	eq(w.campaign.flame, "open", "the cold hearth opens once the ford is decided")
	check("JOURNAL_RUIN" in w.journal, "Enar sends him north to the ruins")
	var sacred: Campfire = w.structures_root.get_node_or_null("sacred_fire")
	var ruin := Layout.point("aruun")
	check(sacred != null and not sacred.is_lit(), "the sacred hearth is cold")
	if sacred != null:
		var ruin_at := Vector2(sacred.global_position.x, sacred.global_position.z)
		check(ruin_at.distance_to(ruin) < 20.0, "it stands in the Aruun ruins")
	var kavor = w.campaign.get_node_or_null("kavor")
	check(kavor != null, "Kavor is at the hearth")
	check(w.campaign.get_node_or_null("flee_0") == null, "he has not run yet")
	check(w.waypoint == Vector3.INF, "the ruins are not a map marker")
	var seen_save := w.collect_save()
	if sacred != null:
		s.player.global_position = sacred.global_position + Vector3(0, 1, 0)
	w.campaign.tick()
	eq(w.campaign.flame, "seen", "Kavor sees him and runs")
	check(w.campaign.get_node_or_null("flee_0") != null, "the tracks start")
	var last = w.campaign.get_node_or_null("flee_4")
	check(last != null, "the tracks leave the hearth")
	if sacred != null and last != null:
		check(last.global_position.distance_to(sacred.global_position) > 40.0, "the tracks reach toward the fortress")
	check(w.campaign.get_node_or_null("kavor") != null, "Kavor is ahead on the tracks")
	check(not ("JOURNAL_ROUTE" in w.journal), "the route is not known until the tracks end")
	if last != null:
		s.player.global_position = last.global_position + Vector3(0, 1, 0)
	w.campaign.tick()
	eq(w.campaign.flame, "route", "following the tracks shows the fortress road")
	check(w.campaign.get_node_or_null("kavor") == null, "Kavor is gone")
	check(w.campaign.get_node_or_null("saved_0") == null, "nobody was left to save")
	check("JOURNAL_ROUTE" in w.journal, "the road east is written down")
	check(Loc.t("JOURNAL_ROUTE").find("крепост") >= 0, "the tracks point at the fortress")
	if sacred != null:
		check(not sacred.is_lit(), "the hearth stays cold if he chased")
	check(w.waypoint == Vector3.INF, "the road is not a map marker")
	eq(w.campaign.price, "wait", "the ridge watch is the price of the chase")
	check(w.campaign.price_at >= 0.0, "meeting them on the ridge starts the window")
	check("JOURNAL_PRICE_ROAD" in w.journal, "the watch is written down")
	check(not ("JOURNAL_PRICE_HEARTH" in w.journal), "the ruins are not attacked if he chased")
	var route_save := w.collect_save()
	_drop_flame(w)
	_drop_price(w)
	w.apply_save(route_save)
	eq(w.campaign.flame, "route", "the chase is in the save")
	check(w.campaign.get_node_or_null("kavor") == null, "Kavor stays gone after loading")
	eq(w.campaign.price, "wait", "the watch is still waiting after loading")
	if last != null:
		s.player.global_position = last.global_position + Vector3(0, 1, 0)
	w.campaign.tick()
	var scout_a = w.campaign.get_node_or_null("price_scout_0")
	var scout_b = w.campaign.get_node_or_null("price_scout_1")
	check(scout_a != null and scout_b != null, "two scouts stand further along the ridge")
	check(w.campaign.get_node_or_null("price_band_0") == null, "the hearth is not attacked")
	if sacred != null and last != null and scout_a != null and scout_b != null:
		check(not scout_a.is_dead() and not scout_b.is_dead(), "the watch is alive")
		check(scout_a.global_position.distance_to(sacred.global_position) > last.global_position.distance_to(sacred.global_position) + 8.0, "they are past the last track")
		check(scout_a.global_position.distance_to(last.global_position) < 50.0, "they can be reached from the tracks")
	check(w.waypoint == Vector3.INF, "the watch sets no waypoint")
	if scout_a != null:
		scout_a.die(false)
	if scout_b != null:
		scout_b.die(false)
	w.campaign.tick()
	eq(w.campaign.price, "road", "stopping the watch keeps the road quiet")
	check("JOURNAL_PRICE_ROAD_HELD" in w.journal, "the fortress has not heard")
	_drop_price(w)
	w.apply_save(route_save)
	eq(w.campaign.price, "wait", "an earlier save still has the watch ahead")
	if last != null:
		s.player.global_position = last.global_position + Vector3(0, 1, 0)
	_at_clock(w, w.campaign.price_at + 3.0)
	w.campaign.tick()
	eq(w.campaign.price, "lost", "leaving the ridge lets the watch report")
	check(w.campaign.get_node_or_null("price_scout_0") == null, "the scouts are gone")
	check("JOURNAL_PRICE_ROAD_LOST" in w.journal, "the fortress is warned")
	eq(w.campaign.flame, "route", "the road he found is still the road")
	check(w.campaign.get_node_or_null("flee_0") != null, "the tracks stay")
	check(w.waypoint == Vector3.INF, "the report sets no waypoint")
	eq(w.campaign.ash, "open", "the warned road opens the ash gate")
	check("JOURNAL_ASH" in w.journal and "JOURNAL_ASH_WARNED" in w.journal, "three hold it because the scouts reported")
	check(w.campaign.get_node_or_null("ash_guard_2") != null, "the warned gate has a third guard")
	check(not w.campaign.get_node_or_null("ash_guard_0").is_dead(), "the garrison is alive")
	var warned_hut: Node3D = w.structures_root.get_node_or_null("ash_hut")
	check(warned_hut != null and w.campaign.get_node_or_null("ash_mark_0") != null, "the gate and the cuts are on the ridge")
	if warned_hut != null and last != null:
		check(warned_hut.global_position.distance_to(last.global_position) > 30.0, "the gate is past the tracks")
		check(warned_hut.global_position.distance_to(last.global_position) < 140.0, "the gate can be walked from the ridge")
	check(w.waypoint == Vector3.INF, "the gate sets no waypoint")
	_drop_flame(w)
	_drop_ash(w)
	w.apply_save(seen_save)
	eq(w.campaign.flame, "open", "an earlier save still has the choice")
	eq(w.campaign.ash, "", "an earlier save has no gate")
	check(w.campaign.get_node_or_null("ash_guard_0") == null, "the warned garrison does not survive the rewind")
	check(w.structures_root.get_node_or_null("ash_hut") == null, "the hut does not survive the rewind")
	sacred = w.structures_root.get_node_or_null("sacred_fire") as Campfire
	if sacred != null:
		s.player.global_position = sacred.global_position + Vector3(0, 1, 0)
		sacred.fuel = 40.0
		check(sacred.ignite(), "the sacred hearth catches")
	w.campaign.tick()
	eq(w.campaign.flame, "lit", "staying relights the hearth")
	check("JOURNAL_FLAME" in w.journal, "the people of the ruins are written down")
	check(not ("JOURNAL_ROUTE" in w.journal), "staying does not reveal the fortress road")
	check(w.campaign.get_node_or_null("kavor") == null, "Kavor still escapes")
	var kin = w.campaign.get_node_or_null("saved_0")
	check(kin != null, "people come out of the ruins")
	if sacred != null and kin != null:
		check(kin.global_position.distance_to(sacred.global_position) < 16.0, "they come to the flame")
	check(w.waypoint == Vector3.INF, "the flame sets no waypoint")
	var lit_save := w.collect_save()
	_drop_flame(w)
	w.apply_save(lit_save)
	eq(w.campaign.flame, "lit", "relighting the hearth is in the save")
	check(w.campaign.get_node_or_null("saved_0") != null, "the people are still there after loading")
	eq(w.campaign.price, "wait", "the night attack is the price of the flame")
	check(w.campaign.price_at > w.campaign.clock(), "they come at the next night, not at once")
	check("JOURNAL_PRICE_HEARTH" in w.journal, "he is told they will come for the fire")
	check(not ("JOURNAL_PRICE_ROAD" in w.journal), "staying does not put a watch on the ridge")
	check(w.campaign.get_node_or_null("price_band_0") == null, "the party has not arrived")
	var hearth_wait := w.collect_save()
	sacred = w.structures_root.get_node_or_null("sacred_fire") as Campfire
	if sacred != null:
		s.player.global_position = sacred.global_position + Vector3(0, 1, 0)
	_at_clock(w, w.campaign.price_at + 0.15)
	w.campaign.tick()
	var band_a = w.campaign.get_node_or_null("price_band_0")
	var band_b = w.campaign.get_node_or_null("price_band_1")
	var band_c = w.campaign.get_node_or_null("price_band_2")
	check(band_a != null and band_b != null and band_c != null, "three come for the flame")
	if band_a != null and band_b != null and band_c != null:
		check(band_a.is_dead() and not band_b.is_dead() and not band_c.is_dead(), "the people from the ruins drop the first")
	check(w.campaign.get_node_or_null("saved_0") != null, "the people stay for the fight")
	check(w.campaign.get_node_or_null("price_scout_0") == null, "there is no ridge watch")
	if sacred != null:
		check(sacred.is_lit(), "the flame is still burning when they arrive")
	check(w.waypoint == Vector3.INF, "the attack sets no waypoint")
	if band_b != null:
		band_b.die(false)
	if band_c != null:
		band_c.die(false)
	w.campaign.tick()
	eq(w.campaign.price, "hearth", "holding the night keeps the ruins")
	check("JOURNAL_PRICE_HEARTH_HELD" in w.journal, "the hearth is written as held")
	check(w.campaign.get_node_or_null("saved_0") != null, "the people remain")
	if sacred != null:
		check(sacred.is_lit(), "the flame stays lit")
	_drop_price(w)
	w.apply_save(hearth_wait)
	eq(w.campaign.price, "wait", "an earlier save still has the night ahead")
	sacred = w.structures_root.get_node_or_null("sacred_fire") as Campfire
	if sacred != null:
		s.player.global_position = sacred.global_position + Vector3(0, 1, 0)
	_at_clock(w, w.campaign.price_at + 3.0)
	w.campaign.tick()
	eq(w.campaign.price, "lost", "missing the night loses the ruins")
	check(w.campaign.get_node_or_null("saved_0") == null, "the people are taken")
	check(w.campaign.get_node_or_null("price_band_0") == null, "the party does not stay")
	check("JOURNAL_PRICE_HEARTH_LOST" in w.journal, "the cold hearth is written down")
	sacred = w.structures_root.get_node_or_null("sacred_fire") as Campfire
	if sacred != null:
		check(not sacred.is_lit(), "the flame is out")
	check(w.waypoint == Vector3.INF, "the loss sets no waypoint")
	var hearth_lost := w.collect_save()
	_drop_flame(w)
	_drop_price(w)
	w.apply_save(hearth_lost)
	eq(w.campaign.price, "lost", "the loss is in the save")
	eq(w.campaign.flame, "lit", "he did stay, and the night still failed")
	check(w.campaign.get_node_or_null("saved_0") == null, "the people stay gone after loading")
	sacred = w.structures_root.get_node_or_null("sacred_fire") as Campfire
	if sacred != null:
		check(not sacred.is_lit(), "the flame stays out after loading")
	eq(w.campaign.ash, "open", "losing the hearth still opens the gate")
	check("JOURNAL_ASH" in w.journal, "the gate is written down")
	check(not ("JOURNAL_ASH_WARNED" in w.journal), "the fortress was not warned from the ridge")
	check(w.campaign.get_node_or_null("ash_guard_0") != null, "two hold the gate")
	check(w.campaign.get_node_or_null("ash_guard_2") == null, "there is no third guard")
	check(not w.campaign.get_node_or_null("ash_guard_0").is_dead(), "the garrison is alive")
	var hut: Node3D = w.structures_root.get_node_or_null("ash_hut")
	check(hut != null and w.campaign.get_node_or_null("ash_post_0") != null, "a hut stands between two posts")
	if hut != null:
		var along := Vector2(hut.global_position.x, hut.global_position.z) - ruin
		check(along.length() > 90.0, "the gate is out along the ridge, not at the hearth")
		s.player.global_position = hut.global_position + Vector3(0, 1, 0)
	var gate_a = w.campaign.get_node_or_null("ash_guard_0")
	var gate_b = w.campaign.get_node_or_null("ash_guard_1")
	if gate_a != null:
		gate_a.die(false)
	if gate_b != null:
		gate_b.die(false)
	w.campaign.tick()
	eq(w.campaign.ash, "held", "clearing the garrison takes the gate")
	check(w.campaign.ash_at > w.campaign.clock(), "they come back the next night")
	check("JOURNAL_ASH_HELD" in w.journal, "the night is written down")
	check(w.waypoint == Vector3.INF, "holding the gate sets no waypoint")
	var ash_held := w.collect_save()
	if hut != null:
		s.player.global_position = hut.global_position + Vector3(0, 1, 0)
	_at_clock(w, w.campaign.ash_at + 0.15)
	w.campaign.tick()
	var back_a = w.campaign.get_node_or_null("ash_counter_0")
	var back_b = w.campaign.get_node_or_null("ash_counter_1")
	check(back_a != null and back_b != null, "the night party comes for the gate")
	if back_a != null:
		back_a.die(false)
	if back_b != null:
		back_b.die(false)
	w.campaign.tick()
	eq(w.campaign.ash, "kept", "beating the night keeps the gate")
	check("JOURNAL_ASH_KEPT" in w.journal, "the road stays his")
	check(w.structures_root.get_node_or_null("ash_hut") != null, "the gate is still standing")
	check(w.waypoint == Vector3.INF, "keeping the gate sets no waypoint")
	eq(w.campaign.depot, "open", "a kept gate opens a thin depot")
	check("JOURNAL_DEPOT" in w.journal, "the thinned store is written down")
	check(not ("JOURNAL_DEPOT_FULL" in w.journal), "a kept gate does not leave the depot full")
	check(w.campaign.get_node_or_null("depot_guard_0") != null and w.campaign.get_node_or_null("depot_guard_1") != null, "two watch the remaining stone")
	check(w.campaign.get_node_or_null("depot_guard_2") == null, "the third guard is not there")
	check(w.campaign.get_node_or_null("depot_store_0") != null and w.campaign.get_node_or_null("depot_store_1") != null, "two piles of stone remain")
	check(w.campaign.get_node_or_null("depot_store_2") == null, "the third pile never arrived")
	var store: Node3D = w.structures_root.get_node_or_null("depot_hut")
	check(store != null and w.campaign.get_node_or_null("depot_mark_0") != null, "the depot and the cuts are off the ridge")
	if store != null and hut != null:
		check(store.global_position.distance_to(hut.global_position) > 70.0, "the depot is past the gate")
		check(store.global_position.distance_to(hut.global_position) < 200.0, "the depot can be walked from the gate")
		s.player.global_position = store.global_position + Vector3(0, 1, 0)
	check(w.waypoint == Vector3.INF, "the depot sets no waypoint")
	var pile_a = w.campaign.get_node_or_null("depot_guard_0")
	var pile_b = w.campaign.get_node_or_null("depot_guard_1")
	if pile_a != null:
		pile_a.die(false)
	if pile_b != null:
		pile_b.die(false)
	w.campaign.tick()
	eq(w.campaign.depot, "held", "clearing the watch takes the depot")
	check(w.campaign.depot_at > w.campaign.clock(), "the carriers come the next night")
	check("JOURNAL_DEPOT_HELD" in w.journal, "the stone night is written down")
	var depot_held := w.collect_save()
	store = w.structures_root.get_node_or_null("depot_hut") as Node3D
	if store != null:
		s.player.global_position = store.global_position + Vector3(0, 1, 0)
	_at_clock(w, w.campaign.depot_at + 0.15)
	w.campaign.tick()
	check(w.campaign.get_node_or_null("depot_counter_0") != null and w.campaign.get_node_or_null("depot_counter_1") != null, "two carriers come for the stone")
	check(w.campaign.get_node_or_null("depot_counter_2") == null, "the road you held sends no third carrier")
	var carry_a = w.campaign.get_node_or_null("depot_counter_0")
	var carry_b = w.campaign.get_node_or_null("depot_counter_1")
	if carry_a != null:
		carry_a.die(false)
	if carry_b != null:
		carry_b.die(false)
	w.campaign.tick()
	eq(w.campaign.depot, "kept", "beating the carriers keeps the stone")
	check("JOURNAL_DEPOT_KEPT" in w.journal, "the fortress does not get this stone")
	check(w.campaign.get_node_or_null("depot_store_0") != null, "the piles stay")
	check(w.waypoint == Vector3.INF, "keeping the stone sets no waypoint")
	_drop_depot(w)
	w.apply_save(depot_held)
	eq(w.campaign.depot, "held", "an earlier save is still waiting for the carriers")
	s.player.global_position = Vector3(Layout.point("player_camp").x, 2, Layout.point("player_camp").y)
	_at_clock(w, w.campaign.depot_at + 3.0)
	w.campaign.tick()
	eq(w.campaign.depot, "lost", "missing the night hauls the stone away")
	check(w.campaign.get_node_or_null("depot_store_0") == null, "the piles are gone")
	check(w.campaign.get_node_or_null("depot_guard_0") != null and not w.campaign.get_node_or_null("depot_guard_0").is_dead(), "the depot watch is back")
	check("JOURNAL_DEPOT_LOST" in w.journal, "the haul is written down")
	var depot_lost := w.collect_save()
	_drop_depot(w)
	w.apply_save(depot_lost)
	eq(w.campaign.depot, "lost", "the haul is in the save")
	check(w.campaign.get_node_or_null("depot_store_0") == null, "the stone stays gone after loading")
	eq(w.campaign.fort, "open", "a settled depot opens Tharok's fortress")
	check("JOURNAL_FORT" in w.journal, "the fortress is written down")
	check(not ("JOURNAL_FORT_KIN" in w.journal), "the people from the ruins were already taken")
	check(w.campaign.get_node_or_null("kavor_face") == null, "Kavor waits until Tharok falls")
	var tharok = w.campaign.get_node_or_null("tharok")
	check(tharok != null and not tharok.is_dead(), "Tharok holds the hall")
	check(w.campaign.get_node_or_null("fort_guard_0") != null and w.campaign.get_node_or_null("fort_guard_2") != null, "a lost depot leaves him three guards")
	check(w.campaign.get_node_or_null("fort_guard_3") == null, "the gate he kept keeps the fourth away")
	var hall: Node3D = w.structures_root.get_node_or_null("fort_hall")
	var store_hut: Node3D = w.structures_root.get_node_or_null("depot_hut")
	check(hall != null and w.campaign.get_node_or_null("fort_mark_0") != null and w.campaign.get_node_or_null("fort_post_0") != null, "the hall, the posts and the cuts are there")
	if hall != null and store_hut != null:
		check(hall.global_position.distance_to(store_hut.global_position) > 80.0, "the fortress is past the depot")
		check(hall.global_position.distance_to(store_hut.global_position) < 220.0, "the fortress can be walked from the depot")
	check(w.waypoint == Vector3.INF, "the fortress sets no waypoint")
	if tharok != null:
		tharok.die(false)
	for gi in 3:
		var fort_guard = w.campaign.get_node_or_null("fort_guard_%d" % gi)
		if fort_guard != null:
			fort_guard.die(false)
	w.campaign.tick()
	eq(w.campaign.fort, "kavor", "Tharok's fall brings Kavor out")
	check("JOURNAL_KAVOR_FACE" in w.journal, "Kavor is written down")
	var face = w.campaign.get_node_or_null("kavor_face")
	check(face != null, "Kavor stands at the hall")
	check(w.waypoint == Vector3.INF, "Kavor sets no waypoint")
	var face_save := w.collect_save()
	if face != null:
		face.perform_interaction(s.player, &"interact")
		face.perform_interaction(s.player, &"interact")
	w.campaign.tick()
	eq(w.campaign.fort, "spared", "hearing him and sparing exiles Kavor")
	check("JOURNAL_KAVOR_SPARED" in w.journal, "the exile is written down")
	check(w.campaign.get_node_or_null("kavor_face") != null, "the spared man is still there")
	check(not ("JOURNAL_KAVOR_DEAD" in w.journal), "sparing him does not end him")
	eq(w.campaign.channel, "open", "sparing Kavor opens the reed ford")
	eq(w.campaign.isle, "", "the island waits until the reeds are open")
	eq(w.campaign.dry, "", "the dry ford waits until the bandages are taken")
	check(w.campaign.get_node_or_null("healer") == null, "the healer is not on a closed channel")
	check("JOURNAL_CHANNEL" in w.journal and "JOURNAL_CHANNEL_ECHO" in w.journal, "his name reaches the marsh")
	check(w.campaign.get_node_or_null("channel_watch_0") != null and w.campaign.get_node_or_null("channel_watch_1") != null, "two stand on the bank")
	check(w.waypoint == Vector3.INF, "the reed ford sets no waypoint")
	_drop_fort(w)
	_drop_channel(w)
	w.apply_save(face_save)
	eq(w.campaign.fort, "kavor", "an earlier save still has the choice")
	face = w.campaign.get_node_or_null("kavor_face")
	check(face != null, "Kavor is back for the other choice")
	if face != null:
		face.perform_interaction(s.player, &"interact")
		face.perform_interaction(s.player, &"alt_interact")
	w.campaign.tick()
	eq(w.campaign.fort, "dead", "ending him closes the betrayal")
	check("JOURNAL_KAVOR_DEAD" in w.journal, "his death is written down")
	check(w.campaign.get_node_or_null("kavor_face") == null, "he is gone")
	var fort_dead := w.collect_save()
	_drop_fort(w)
	w.apply_save(fort_dead)
	eq(w.campaign.fort, "dead", "his death is in the save")
	check(w.campaign.get_node_or_null("kavor_face") == null, "he stays gone after loading")
	eq(w.campaign.channel, "open", "ending Kavor still opens the ford")
	check(not ("JOURNAL_CHANNEL_ECHO" in w.journal), "a dead Kavor sends no second man")
	check(w.campaign.get_node_or_null("channel_watch_0") != null and not w.campaign.get_node_or_null("channel_watch_0").is_dead(), "one Varkai holds the bank")
	check(w.campaign.get_node_or_null("channel_watch_1") == null, "there is no second watch")
	var reed_roof: Node3D = w.structures_root.get_node_or_null("channel_canopy")
	var marsh := Vector2(972.0, -1643.0)
	check(reed_roof != null and w.campaign.get_node_or_null("meyra") != null, "a Meyra guide waits under the reeds")
	check(w.campaign.get_node_or_null("channel_reed_0") != null and w.campaign.get_node_or_null("channel_choke_0") != null, "the channel is still choked")
	check(w.campaign.get_node_or_null("channel_mark_0") == null, "the path is not marked until it opens")
	if reed_roof != null:
		var reed_at := Vector2(reed_roof.global_position.x, reed_roof.global_position.z)
		check(reed_at.distance_to(marsh) < 220.0, "the ford stands in the southern marsh (%.0f m)" % reed_at.distance_to(marsh))
		check(float(w.swamp_at(reed_at.x, reed_at.y)) > 0.15, "the ground there is swamp")
		var guide = w.campaign.get_node_or_null("meyra")
		if guide != null:
			check(guide.global_position.distance_to(reed_roof.global_position) < 16.0, "she stands by the shelter")
	check(w.waypoint == Vector3.INF, "the marsh sets no waypoint")
	var watch = w.campaign.get_node_or_null("channel_watch_0")
	if watch != null:
		watch.die(false)
	w.campaign.tick()
	eq(w.campaign.channel, "cleared", "a clear bank opens the reeds")
	check("JOURNAL_CHANNEL_OPEN" in w.journal, "the channel is written down")
	check(w.campaign.get_node_or_null("channel_choke_0") == null, "the choke is pulled aside")
	check(w.campaign.get_node_or_null("channel_mark_0") != null, "cuts mark the way through")
	check(w.campaign.get_node_or_null("meyra") != null, "the guide stays")
	check(w.waypoint == Vector3.INF, "the open channel sets no waypoint")
	eq(w.campaign.isle, "open", "the open channel reaches the remedy island")
	eq(w.campaign.dry, "", "the dry ford waits while the healer still holds the bundle")
	check("JOURNAL_ISLE" in w.journal, "the island is written down")
	check(w.campaign.get_node_or_null("healer") != null, "a healer waits on the island")
	check(w.campaign.get_node_or_null("isle_herb_0") != null, "herb bundles are drying")
	check(w.campaign.get_node_or_null("isle_mark_0") != null, "cuts continue along the channel")
	var isle_roof: Node3D = w.structures_root.get_node_or_null("isle_canopy")
	check(isle_roof != null, "a leaf shelter stands on the island")
	var lake := Vector2(226.0, -537.0)
	if reed_roof != null and isle_roof != null:
		var from_bank := Vector2(reed_roof.global_position.x, reed_roof.global_position.z)
		var isle_at := Vector2(isle_roof.global_position.x, isle_roof.global_position.z)
		check(isle_at.distance_to(lake) < from_bank.distance_to(lake), "the island sits further along the channel, toward the lake")
		check(isle_at.distance_to(from_bank) > 40.0 and isle_at.distance_to(from_bank) < 180.0, "it is a walk past the reeds (%.0f m)" % isle_at.distance_to(from_bank))
	check(w.waypoint == Vector3.INF, "the island sets no waypoint")
	var channel_save := w.collect_save()
	_drop_channel(w)
	w.apply_save(channel_save)
	eq(w.campaign.channel, "cleared", "the open channel is in the save")
	check(w.campaign.get_node_or_null("meyra") != null, "she is still there after loading")
	check(w.campaign.get_node_or_null("channel_choke_0") == null, "the choke stays open after loading")
	check(w.structures_root.get_node_or_null("channel_canopy") != null, "the shelter stays")
	eq(w.campaign.isle, "open", "the island is in the save")
	check(w.campaign.get_node_or_null("healer") != null, "the healer is still there after loading")
	check(w.structures_root.get_node_or_null("isle_canopy") != null, "the island shelter stays")
	var before := s.player.inventory.count_of(&"bandage")
	var healer = w.campaign.get_node_or_null("healer")
	if healer != null:
		healer.perform_interaction(s.player, &"interact")
	eq(w.campaign.isle, "kept", "her words put the bandages in the bag")
	check("JOURNAL_ISLE_KEPT" in w.journal, "the bundle is written down")
	eq(s.player.inventory.count_of(&"bandage"), before + 1, "a dead Kavor leaves one bundle")
	if healer != null:
		healer.perform_interaction(s.player, &"interact")
	eq(s.player.inventory.count_of(&"bandage"), before + 1, "she does not give a second bundle")
	var isle_save := w.collect_save()
	_drop_channel(w)
	w.apply_save(isle_save)
	eq(w.campaign.isle, "kept", "the bundle is in the save")
	eq(s.player.inventory.count_of(&"bandage"), before + 1, "loading does not add more bandages")
	eq(w.campaign.dry, "", "the dry ford waits for the next morning of this save")
	w.campaign.tick()
	eq(w.campaign.dry, "open", "kept bandages open the dry ford")
	check("JOURNAL_DRY" in w.journal, "the dry ford is written down")
	check(not ("JOURNAL_DRY_ECHO" in w.journal), "a dead Kavor sends no second man onto the steppe")
	check(w.campaign.get_node_or_null("dry_watch_0") != null and not w.campaign.get_node_or_null("dry_watch_0").is_dead(), "one Varkai stands in the dry bed")
	check(w.campaign.get_node_or_null("dry_watch_1") == null, "there is no second man in the bed")
	check(w.campaign.get_node_or_null("trapper") != null, "an Ossara trapper waits on the bank")
	check(w.campaign.get_node_or_null("dry_stake_0") != null, "stakes close the bed")
	check(w.campaign.get_node_or_null("dry_trap_0") != null, "one trap is already sprung")
	check(w.campaign.get_node_or_null("dry_mark_0") == null, "the bed is not marked until the stakes come out")
	var dry_roof: Node3D = w.structures_root.get_node_or_null("dry_canopy")
	var steppe_pt := Vector2(2575.0, -759.0)
	check(dry_roof != null, "a leaf shelter stands at the dry ford")
	if dry_roof != null:
		var grass_at := Vector2(dry_roof.global_position.x, dry_roof.global_position.z)
		check(grass_at.distance_to(steppe_pt) < 360.0, "the ford stands on the eastern steppe (%.0f m)" % grass_at.distance_to(steppe_pt))
		check(float(w.steppe_at(grass_at.x, grass_at.y)) > 0.12, "the ground there is open grass")
		check(grass_at.x > 900.0, "it sits east of the lake")
		var trapper = w.campaign.get_node_or_null("trapper")
		if trapper != null:
			check(trapper.global_position.distance_to(dry_roof.global_position) < 16.0, "he stands by the shelter")
	check(w.waypoint == Vector3.INF, "the dry ford sets no waypoint")
	eq(w.campaign.mound, "", "the mound waits until the stakes are out")
	var bed_watch = w.campaign.get_node_or_null("dry_watch_0")
	if bed_watch != null:
		bed_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.dry, "cleared", "a clear bed pulls the stakes")
	check("JOURNAL_DRY_OPEN" in w.journal, "the open ford is written down")
	check(w.campaign.get_node_or_null("dry_stake_0") == null, "the stakes are pulled")
	check(w.campaign.get_node_or_null("dry_mark_0") != null, "cuts mark the dry bed")
	check(w.campaign.get_node_or_null("dry_trap_0") != null, "the sprung trap stays")
	check(w.campaign.get_node_or_null("trapper") != null, "the trapper stays")
	check(w.waypoint == Vector3.INF, "the open dry ford sets no waypoint")
	eq(w.campaign.mound, "open", "a clear bed opens the wind mound")
	check("JOURNAL_MOUND" in w.journal, "the mound is written down")
	check(not ("JOURNAL_MOUND_ECHO" in w.journal), "a dead Kavor sends no second man to the mound")
	check(w.campaign.get_node_or_null("mound_watch_0") != null and not w.campaign.get_node_or_null("mound_watch_0").is_dead(), "one Varkai watches from the mound")
	check(w.campaign.get_node_or_null("mound_watch_1") == null, "there is no second watcher")
	check(w.campaign.get_node_or_null("lookout") != null, "an Ossara lookout waits on the mound")
	check(w.campaign.get_node_or_null("mound_pole") != null, "a pole stands on the rise")
	check(w.campaign.get_node_or_null("mound_mark_0") != null, "cuts lead on from the dry bed")
	var wind: Campfire = w.campaign.signal_fire("wind_fire")
	check(wind != null and wind.is_lit() and wind.eternal, "the signal fire is burning")
	if dry_roof != null and wind != null:
		var rise_at := Vector2(wind.global_position.x, wind.global_position.z)
		var ford_at := Vector2(dry_roof.global_position.x, dry_roof.global_position.z)
		check(rise_at.distance_to(ford_at) > 40.0 and rise_at.distance_to(ford_at) < 160.0, "the mound is a walk past the ford (%.0f m)" % rise_at.distance_to(ford_at))
		check(float(w.steppe_at(rise_at.x, rise_at.y)) > 0.1, "the mound stands on the grass")
	check(w.waypoint == Vector3.INF, "the mound sets no waypoint")
	var dry_save := w.collect_save()
	_drop_dry(w)
	w.apply_save(dry_save)
	eq(w.campaign.dry, "cleared", "the open dry ford is in the save")
	check(w.campaign.get_node_or_null("dry_watch_0") == null, "the bed stays empty after loading")
	check(w.campaign.get_node_or_null("dry_mark_0") != null, "the cuts stay after loading")
	check(w.campaign.get_node_or_null("trapper") != null, "he is still there after loading")
	check(w.structures_root.get_node_or_null("dry_canopy") != null, "the steppe shelter stays")
	eq(w.campaign.mound, "open", "the mound is in the save")
	var wind_again: Campfire = w.campaign.signal_fire("wind_fire")
	check(wind_again != null and wind_again.is_lit(), "the signal is still burning after loading")
	check(w.campaign.get_node_or_null("lookout") != null, "the lookout is still there after loading")
	eq(w.campaign.deer, "", "the deer path waits while the signal still burns")
	var mound_watch = w.campaign.get_node_or_null("mound_watch_0")
	if mound_watch != null:
		mound_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.mound, "quiet", "a fallen watch puts the signal out")
	check("JOURNAL_MOUND_QUIET" in w.journal, "the quiet plain is written down")
	var wind_out: Campfire = w.campaign.signal_fire("wind_fire")
	check(wind_out != null and not wind_out.is_lit() and wind_out.fuel == 0.0, "the signal fire is out")
	check(w.campaign.get_node_or_null("mound_watch_0") == null, "the watcher is gone")
	check(w.campaign.get_node_or_null("lookout") != null, "the lookout stays")
	check(w.waypoint == Vector3.INF, "a quiet mound sets no waypoint")
	eq(w.campaign.deer, "open", "a quiet mound opens the deer path")
	check("JOURNAL_DEER" in w.journal, "the deer path is written down")
	check(not ("JOURNAL_DEER_ECHO" in w.journal), "a dead Kavor sends no second man into the trees")
	check(w.campaign.get_node_or_null("deer_watch_0") != null and not w.campaign.get_node_or_null("deer_watch_0").is_dead(), "one Varkai stands on the path")
	check(w.campaign.get_node_or_null("deer_watch_1") == null, "there is no second man on the path")
	check(w.campaign.get_node_or_null("tracker") != null, "a Tavren tracker waits by the blind")
	check(w.campaign.get_node_or_null("deer_blind") != null, "a branch blind stands in the trees")
	check(w.campaign.get_node_or_null("deer_hoof_0") != null, "hoof prints mark the path")
	check(w.campaign.get_node_or_null("deer_screen_0") != null, "branches still close the path")
	check(w.campaign.get_node_or_null("deer_cover_0") == null, "the trees have not covered the path yet")
	var forest_pt := Vector2(-2343.0, -2834.0)
	var blind = w.campaign.get_node_or_null("deer_blind")
	if blind != null:
		var wood_at := Vector2(blind.global_position.x, blind.global_position.z)
		check(wood_at.distance_to(forest_pt) < 460.0, "the path stands in the deep forest (%.0f m)" % wood_at.distance_to(forest_pt))
		check(float(w.painted_forest_at(wood_at.x, wood_at.y)) > 0.12, "the ground there is wooded")
		check(wood_at.distance_to(Vector2(2575.0, -759.0)) > 800.0, "it is not on the steppe")
		var tracker_node = w.campaign.get_node_or_null("tracker")
		if tracker_node != null:
			check(tracker_node.global_position.distance_to(blind.global_position) < 16.0, "he stands by the blind")
	check(w.waypoint == Vector3.INF, "the deer path sets no waypoint")
	var mound_save := w.collect_save()
	_drop_mound(w)
	w.apply_save(mound_save)
	eq(w.campaign.mound, "quiet", "the quiet mound is in the save")
	var wind_kept: Campfire = w.campaign.signal_fire("wind_fire")
	check(wind_kept != null and not wind_kept.is_lit(), "the signal stays out after loading")
	check(w.campaign.get_node_or_null("lookout") != null, "she is still there after loading")
	eq(w.campaign.deer, "open", "the deer path is in the save")
	check(w.campaign.get_node_or_null("deer_screen_0") != null, "the branches are still across the path")
	check(w.campaign.get_node_or_null("tracker") != null, "the tracker is still there after loading")
	eq(w.campaign.oak, "", "the oak waits while the branches still close the path")
	var path_watch = w.campaign.get_node_or_null("deer_watch_0")
	if path_watch != null:
		path_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.deer, "hidden", "a clear path lets the trees cover it")
	check("JOURNAL_DEER_HIDDEN" in w.journal, "the hidden path is written down")
	check(w.campaign.get_node_or_null("deer_screen_0") == null, "the branches are pulled aside")
	check(w.campaign.get_node_or_null("deer_cover_0") != null, "brush covers the way")
	check(w.campaign.get_node_or_null("deer_hoof_0") != null, "the hoof prints stay")
	check(w.campaign.get_node_or_null("tracker") != null, "the tracker stays")
	check(w.campaign.get_node_or_null("deer_watch_0") == null, "the path watch is gone")
	check(w.waypoint == Vector3.INF, "a hidden path sets no waypoint")
	eq(w.campaign.oak, "open", "a hidden path reaches the old oak")
	check("JOURNAL_OAK" in w.journal, "the oak is written down")
	check(not ("JOURNAL_OAK_ECHO" in w.journal), "a dead Kavor sends no second man to the oak")
	check(w.campaign.get_node_or_null("oak_watch_0") != null and not w.campaign.get_node_or_null("oak_watch_0").is_dead(), "one Varkai stands under the oak")
	check(w.campaign.get_node_or_null("oak_watch_1") == null, "there is no second man under the oak")
	check(w.campaign.get_node_or_null("shade") != null, "a Tavren watcher waits under the oak")
	check(w.campaign.get_node_or_null("oak_trunk") != null, "the old trunk is standing")
	check(w.campaign.get_node_or_null("oak_mark_0") == null, "the flank is not marked yet")
	var bole = w.campaign.get_node_or_null("oak_trunk")
	var path_blind = w.campaign.get_node_or_null("deer_blind")
	if bole != null and path_blind != null:
		var bole_at := Vector2(bole.global_position.x, bole.global_position.z)
		var blind_at := Vector2(path_blind.global_position.x, path_blind.global_position.z)
		check(bole_at.distance_to(blind_at) > 40.0 and bole_at.distance_to(blind_at) < 150.0, "the oak is a walk past the blind (%.0f m)" % bole_at.distance_to(blind_at))
		check(float(w.painted_forest_at(bole_at.x, bole_at.y)) > 0.1, "the oak stands in the woods")
		var shade_node = w.campaign.get_node_or_null("shade")
		if shade_node != null:
			check(shade_node.global_position.distance_to(bole.global_position) < 16.0, "she stands by the trunk")
	check(w.waypoint == Vector3.INF, "the oak sets no waypoint")
	var deer_save := w.collect_save()
	_drop_deer(w)
	w.apply_save(deer_save)
	eq(w.campaign.deer, "hidden", "the hidden path is in the save")
	check(w.campaign.get_node_or_null("deer_screen_0") == null, "the branches stay aside after loading")
	check(w.campaign.get_node_or_null("deer_cover_0") != null, "the brush stays after loading")
	check(w.campaign.get_node_or_null("tracker") != null, "he is still there after loading the path")
	eq(w.campaign.oak, "open", "the oak is in the save")
	check(w.campaign.get_node_or_null("oak_trunk") != null, "the trunk is still there after loading")
	check(w.campaign.get_node_or_null("oak_mark_0") == null, "the flank stays unmarked until the watch falls")
	eq(w.campaign.gap, "", "the pass waits while the oak watch still stands")
	var oak_watch = w.campaign.get_node_or_null("oak_watch_0")
	if oak_watch != null:
		oak_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.oak, "flank", "a fallen watch opens the flank")
	check("JOURNAL_OAK_FLANK" in w.journal, "the flank is written down")
	check(w.campaign.get_node_or_null("oak_mark_0") != null, "cuts mark the side way")
	check(w.campaign.get_node_or_null("oak_watch_0") == null, "the oak watch is gone")
	check(w.campaign.get_node_or_null("oak_trunk") != null, "the trunk stays")
	check(w.campaign.get_node_or_null("shade") != null, "she stays under the oak")
	check(w.waypoint == Vector3.INF, "an open flank sets no waypoint")
	eq(w.campaign.gap, "blocked", "an open flank reaches the stone pass")
	check("JOURNAL_PASS" in w.journal, "the pass is written down")
	check(not ("JOURNAL_PASS_ECHO" in w.journal), "a dead Kavor sends no second man to the ridge")
	check(w.campaign.get_node_or_null("gap_watch_0") != null and not w.campaign.get_node_or_null("gap_watch_0").is_dead(), "one Varkai holds the pass")
	check(w.campaign.get_node_or_null("gap_watch_1") == null, "there is no second man in the pass")
	check(w.campaign.get_node_or_null("mason") != null, "a Kharum mason waits by the stones")
	check(w.campaign.get_node_or_null("gap_post_0") != null and w.campaign.get_node_or_null("gap_post_1") != null, "two posts flank the gap")
	check(w.campaign.get_node_or_null("gap_stone_0") != null, "boulders close the pass")
	check(w.campaign.get_node_or_null("gap_mark_0") == null, "the way through is not marked yet")
	var spine := Vector2(-1624.0, -906.0)
	var gate = w.campaign.get_node_or_null("gap_post_0")
	if gate != null:
		var ridge_at := Vector2(gate.global_position.x, gate.global_position.z)
		var ridge_h: float = w.height_at(ridge_at.x, ridge_at.y)
		var ridge_rock: float = w.montane_at(ridge_at.x, ridge_at.y, ridge_h)
		check(ridge_at.distance_to(spine) < 480.0, "the pass stands on the stone spine (%.0f m)" % ridge_at.distance_to(spine))
		check(ridge_h > 12.0 or ridge_rock > 0.05, "the ground there is a ridge")
		check(ridge_at.distance_to(Vector2(-2343.0, -2834.0)) > 500.0, "it is not in the deep forest")
		var mason_node = w.campaign.get_node_or_null("mason")
		if mason_node != null:
			check(mason_node.global_position.distance_to(gate.global_position) < 20.0, "he stands by the posts")
	check(w.waypoint == Vector3.INF, "the pass sets no waypoint")
	var oak_save := w.collect_save()
	_drop_oak(w)
	w.apply_save(oak_save)
	eq(w.campaign.oak, "flank", "the open flank is in the save")
	check(w.campaign.get_node_or_null("oak_mark_0") != null, "the side cuts stay after loading")
	check(w.campaign.get_node_or_null("oak_watch_0") == null, "the watch stays gone after loading")
	check(w.campaign.get_node_or_null("shade") != null, "she is still under the oak after loading")
	eq(w.campaign.gap, "blocked", "the blocked pass is in the save")
	check(w.campaign.get_node_or_null("gap_stone_0") != null, "the boulders are still there after loading")
	check(w.campaign.get_node_or_null("mason") != null, "the mason is still there after loading")
	eq(w.campaign.mouth, "", "the cave mouth waits while the boulders still stand")
	var gap_watch = w.campaign.get_node_or_null("gap_watch_0")
	if gap_watch != null:
		gap_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.gap, "open", "a fallen watch rolls the stones aside")
	check("JOURNAL_PASS_OPEN" in w.journal, "the open pass is written down")
	check(w.campaign.get_node_or_null("gap_stone_0") == null, "the boulders are gone")
	check(w.campaign.get_node_or_null("gap_mark_0") != null, "cuts mark the way through")
	check(w.campaign.get_node_or_null("gap_post_0") != null, "the posts stay")
	check(w.campaign.get_node_or_null("mason") != null, "the mason stays")
	check(w.campaign.get_node_or_null("gap_watch_0") == null, "the pass watch is gone")
	check(w.waypoint == Vector3.INF, "an open pass sets no waypoint")
	eq(w.campaign.mouth, "shut", "an open pass reaches the cave mouth")
	check("JOURNAL_MOUTH" in w.journal, "the mouth is written down")
	check(not ("JOURNAL_MOUTH_ECHO" in w.journal), "a dead Kavor sends no second man to the mouth")
	check(w.campaign.get_node_or_null("mouth_watch_0") != null and not w.campaign.get_node_or_null("mouth_watch_0").is_dead(), "one Varkai holds the mouth")
	check(w.campaign.get_node_or_null("mouth_watch_1") == null, "there is no second man at the mouth")
	check(w.campaign.get_node_or_null("delver") != null, "a Kharum delver waits by the slab")
	check(w.campaign.get_node_or_null("mouth_frame") != null, "a stone frame stands over the mouth")
	check(w.campaign.get_node_or_null("mouth_slab") != null, "a slab covers the mouth")
	check(w.campaign.get_node_or_null("mouth_mark_0") == null, "the way in is not marked yet")
	var lip = w.campaign.get_node_or_null("mouth_frame")
	var pass_post = w.campaign.get_node_or_null("gap_post_0")
	if lip != null and pass_post != null:
		var lip_at := Vector2(lip.global_position.x, lip.global_position.z)
		var post_at := Vector2(pass_post.global_position.x, pass_post.global_position.z)
		check(lip_at.distance_to(post_at) > 30.0 and lip_at.distance_to(post_at) < 140.0, "the mouth is a walk past the pass (%.0f m)" % lip_at.distance_to(post_at))
		check(lip_at.distance_to(Vector2(-1624.0, -906.0)) < 560.0, "the mouth stays on the stone spine")
		var delver_node = w.campaign.get_node_or_null("delver")
		if delver_node != null:
			check(delver_node.global_position.distance_to(lip.global_position) < 16.0, "she stands by the frame")
	check(w.waypoint == Vector3.INF, "the cave mouth sets no waypoint")
	var gap_save := w.collect_save()
	_drop_gap(w)
	w.apply_save(gap_save)
	eq(w.campaign.gap, "open", "the open pass is in the save")
	check(w.campaign.get_node_or_null("gap_stone_0") == null, "the boulders stay gone after loading")
	check(w.campaign.get_node_or_null("gap_mark_0") != null, "the cuts stay after loading")
	check(w.campaign.get_node_or_null("mason") != null, "he is still at the pass after loading")
	eq(w.campaign.mouth, "shut", "the shut mouth is in the save")
	check(w.campaign.get_node_or_null("mouth_slab") != null, "the slab is still there after loading")
	check(w.campaign.get_node_or_null("delver") != null, "the delver is still there after loading")
	eq(w.campaign.hall, "", "the hall waits while the slab still stands")
	var mouth_watch = w.campaign.get_node_or_null("mouth_watch_0")
	if mouth_watch != null:
		mouth_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.mouth, "open", "a fallen watch slides the slab aside")
	check("JOURNAL_MOUTH_OPEN" in w.journal, "the open mouth is written down")
	check(w.campaign.get_node_or_null("mouth_slab") == null, "the slab is gone")
	check(w.campaign.get_node_or_null("mouth_mark_0") != null, "cuts mark the way into the rock")
	check(w.campaign.get_node_or_null("mouth_frame") != null, "the frame stays")
	check(w.campaign.get_node_or_null("delver") != null, "the delver stays")
	check(w.campaign.get_node_or_null("mouth_watch_0") == null, "the mouth watch is gone")
	check(w.waypoint == Vector3.INF, "an open mouth sets no waypoint")
	eq(w.campaign.hall, "held", "an open mouth reaches the hunters' hall")
	check("JOURNAL_HALL" in w.journal, "the hall is written down")
	check(not ("JOURNAL_HALL_ECHO" in w.journal), "a dead Kavor sends no second man to the hall")
	check(w.campaign.get_node_or_null("hall_watch_0") != null and not w.campaign.get_node_or_null("hall_watch_0").is_dead(), "one Kharum holds the hall")
	check(w.campaign.get_node_or_null("hall_watch_1") == null, "there is no second man in the hall")
	check(w.campaign.get_node_or_null("warden") != null, "a warden waits by the hearth")
	check(w.campaign.get_node_or_null("hall_roof") != null, "a stone roof covers the hall")
	check(w.campaign.get_node_or_null("hall_mark_0") == null, "the hall is not marked yet")
	var hearth = w.structures_root.get_node_or_null("hall_fire")
	check(hearth != null and hearth.is_lit() and hearth.fuel > 0.0, "the hearth burns while the hall is held")
	var roof = w.campaign.get_node_or_null("hall_roof")
	var lip_again = w.campaign.get_node_or_null("mouth_frame")
	if roof != null and lip_again != null:
		var roof_at := Vector2(roof.global_position.x, roof.global_position.z)
		var lip_again_at := Vector2(lip_again.global_position.x, lip_again.global_position.z)
		check(roof_at.distance_to(lip_again_at) > 18.0 and roof_at.distance_to(lip_again_at) < 80.0, "the hall is a short walk past the mouth (%.0f m)" % roof_at.distance_to(lip_again_at))
		check(roof_at.distance_to(Vector2(-1624.0, -906.0)) < 640.0, "the hall stays on the stone spine")
		var warden_node = w.campaign.get_node_or_null("warden")
		if warden_node != null:
			check(warden_node.global_position.distance_to(roof.global_position) < 12.0, "he stands under the roof")
	check(w.waypoint == Vector3.INF, "the hall sets no waypoint")
	var mouth_save := w.collect_save()
	_drop_mouth(w)
	w.apply_save(mouth_save)
	eq(w.campaign.mouth, "open", "the open mouth is in the save")
	check(w.campaign.get_node_or_null("mouth_slab") == null, "the slab stays gone after loading")
	check(w.campaign.get_node_or_null("mouth_mark_0") != null, "the cuts into the rock stay")
	check(w.campaign.get_node_or_null("delver") != null, "she is still at the mouth after loading")
	eq(w.campaign.hall, "held", "the held hall is in the save")
	check(w.structures_root.get_node_or_null("hall_fire") != null and w.structures_root.get_node_or_null("hall_fire").is_lit(), "the hearth is still burning after loading")
	check(w.campaign.get_node_or_null("warden") != null, "the warden is still there after loading")
	var hall_watch = w.campaign.get_node_or_null("hall_watch_0")
	if hall_watch != null:
		hall_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.hall, "taken", "a fallen watch puts the hearth out")
	check("JOURNAL_HALL_TAKEN" in w.journal, "the taken hall is written down")
	var hearth_out = w.structures_root.get_node_or_null("hall_fire")
	check(hearth_out != null and not hearth_out.is_lit() and hearth_out.fuel <= 0.0, "the hearth is out")
	check(w.campaign.get_node_or_null("hall_mark_0") != null, "cuts mark the taken hall")
	check(w.campaign.get_node_or_null("hall_roof") != null, "the roof stays")
	check(w.campaign.get_node_or_null("warden") != null, "the warden stays")
	check(w.campaign.get_node_or_null("hall_watch_0") == null, "the hall watch is gone")
	check(w.waypoint == Vector3.INF, "a taken hall sets no waypoint")
	var hall_save := w.collect_save()
	_drop_hall(w)
	w.apply_save(hall_save)
	eq(w.campaign.hall, "taken", "the taken hall is in the save")
	var hearth_kept = w.structures_root.get_node_or_null("hall_fire")
	check(hearth_kept != null and not hearth_kept.is_lit(), "the hearth stays out after loading")
	check(w.campaign.get_node_or_null("hall_mark_0") != null, "the hall cuts stay after loading")
	check(w.campaign.get_node_or_null("warden") != null, "he is still in the hall after loading")
	_drop_channel(w)
	w.campaign.isle = ""
	w.campaign.fort = "spared"
	w.campaign.tick()
	eq(w.campaign.isle, "open", "the island can be met again")
	eq(w.campaign.dry, "", "the dry ford closes when the bundle is not yet taken")
	eq(w.campaign.mound, "", "the mound closes with the ford")
	eq(w.campaign.deer, "", "the deer path closes with the mound")
	eq(w.campaign.oak, "", "the oak closes with the path")
	eq(w.campaign.gap, "", "the pass closes with the oak")
	eq(w.campaign.mouth, "", "the cave mouth closes with the pass")
	eq(w.campaign.hall, "", "the hall closes with the mouth")
	var isle_healer = w.campaign.get_node_or_null("healer")
	if isle_healer != null:
		isle_healer.perform_interaction(s.player, &"interact")
	eq(s.player.inventory.count_of(&"bandage"), before + 4, "an exiled Kavor brings three more")
	w.campaign.tick()
	eq(w.campaign.dry, "open", "the exile puts two men in the dry bed")
	check("JOURNAL_DRY_ECHO" in w.journal, "his name reaches the steppe")
	check(w.campaign.get_node_or_null("dry_watch_0") != null and w.campaign.get_node_or_null("dry_watch_1") != null, "two stand in the bed")
	eq(w.campaign.mound, "", "the mound waits while the stakes are still in")
	var steppe_watch = w.campaign.get_node_or_null("dry_watch_0")
	if steppe_watch != null:
		steppe_watch.die(false)
	steppe_watch = w.campaign.get_node_or_null("dry_watch_1")
	if steppe_watch != null:
		steppe_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.dry, "cleared", "a clear bed still pulls the stakes")
	eq(w.campaign.mound, "open", "the exile puts two watchers on the mound")
	check("JOURNAL_MOUND_ECHO" in w.journal, "his name reaches the mound")
	check(w.campaign.get_node_or_null("mound_watch_0") != null and w.campaign.get_node_or_null("mound_watch_1") != null, "two stand on the rise")
	var wind_pair: Campfire = w.campaign.signal_fire("wind_fire")
	check(wind_pair != null and wind_pair.is_lit(), "the signal burns for both of them")
	eq(w.campaign.deer, "", "the deer path waits while the signal still burns")
	var rise_watch = w.campaign.get_node_or_null("mound_watch_0")
	if rise_watch != null:
		rise_watch.die(false)
	rise_watch = w.campaign.get_node_or_null("mound_watch_1")
	if rise_watch != null:
		rise_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.mound, "quiet", "the exile can still put the signal out")
	eq(w.campaign.deer, "open", "the exile puts two men on the deer path")
	check("JOURNAL_DEER_ECHO" in w.journal, "his name reaches the forest")
	check(w.campaign.get_node_or_null("deer_watch_0") != null and w.campaign.get_node_or_null("deer_watch_1") != null, "two stand among the trees")
	eq(w.campaign.oak, "", "the oak waits while the path is still watched")
	var tree_watch = w.campaign.get_node_or_null("deer_watch_0")
	if tree_watch != null:
		tree_watch.die(false)
	tree_watch = w.campaign.get_node_or_null("deer_watch_1")
	if tree_watch != null:
		tree_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.deer, "hidden", "the exile can still hide the path")
	eq(w.campaign.oak, "open", "the exile puts two men under the oak")
	check("JOURNAL_OAK_ECHO" in w.journal, "his name reaches the oak")
	check(w.campaign.get_node_or_null("oak_watch_0") != null and w.campaign.get_node_or_null("oak_watch_1") != null, "two stand under the oak")
	eq(w.campaign.gap, "", "the pass waits while the oak is still watched")
	var bole_watch = w.campaign.get_node_or_null("oak_watch_0")
	if bole_watch != null:
		bole_watch.die(false)
	bole_watch = w.campaign.get_node_or_null("oak_watch_1")
	if bole_watch != null:
		bole_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.oak, "flank", "the exile can still open the flank")
	eq(w.campaign.gap, "blocked", "the exile puts two men in the pass")
	check("JOURNAL_PASS_ECHO" in w.journal, "his name reaches the ridge")
	check(w.campaign.get_node_or_null("gap_watch_0") != null and w.campaign.get_node_or_null("gap_watch_1") != null, "two stand between the posts")
	eq(w.campaign.mouth, "", "the cave mouth waits while the boulders still stand")
	var stone_watch = w.campaign.get_node_or_null("gap_watch_0")
	if stone_watch != null:
		stone_watch.die(false)
	stone_watch = w.campaign.get_node_or_null("gap_watch_1")
	if stone_watch != null:
		stone_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.gap, "open", "the exile can still open the pass")
	eq(w.campaign.mouth, "shut", "the exile puts two men at the mouth")
	check("JOURNAL_MOUTH_ECHO" in w.journal, "his name reaches the cave")
	check(w.campaign.get_node_or_null("mouth_watch_0") != null and w.campaign.get_node_or_null("mouth_watch_1") != null, "two stand at the slab")
	eq(w.campaign.hall, "", "the hall waits while the slab still stands")
	var cave_watch = w.campaign.get_node_or_null("mouth_watch_0")
	if cave_watch != null:
		cave_watch.die(false)
	cave_watch = w.campaign.get_node_or_null("mouth_watch_1")
	if cave_watch != null:
		cave_watch.die(false)
	w.campaign.tick()
	eq(w.campaign.mouth, "open", "the exile can still open the mouth")
	eq(w.campaign.hall, "held", "the exile puts two men in the hall")
	check("JOURNAL_HALL_ECHO" in w.journal, "his name reaches the hall")
	check(w.campaign.get_node_or_null("hall_watch_0") != null and w.campaign.get_node_or_null("hall_watch_1") != null, "two stand under the roof")
	_drop_fort(w)
	_drop_channel(w)
	_drop_dry(w)
	_drop_mound(w)
	_drop_deer(w)
	_drop_oak(w)
	_drop_gap(w)
	_drop_mouth(w)
	w.campaign.fort = ""
	w.campaign.price = "hearth"
	w.campaign.tick()
	eq(w.campaign.fort, "open", "the fortress can be met again")
	check("JOURNAL_FORT_KIN" in w.journal, "the people from the ruins are written down")
	check(w.campaign.get_node_or_null("fort_guard_1") != null, "two remain when the ruins already took one")
	check(w.campaign.get_node_or_null("fort_guard_2") == null, "the third does not stand")
	_drop_fort(w)
	_drop_depot(w)
	_drop_ash(w)
	w.apply_save(ash_held)
	eq(w.campaign.ash, "held", "an earlier save is still waiting for the night")
	eq(w.campaign.depot, "", "the depot waits until the gate night is over")
	check(w.structures_root.get_node_or_null("depot_hut") == null, "the depot hut does not survive that rewind")
	s.player.global_position = Vector3(Layout.point("player_camp").x, 2, Layout.point("player_camp").y)
	_at_clock(w, w.campaign.ash_at + 3.0)
	w.campaign.tick()
	eq(w.campaign.ash, "lost", "missing the night gives the gate back")
	check("JOURNAL_ASH_LOST" in w.journal, "the loss is written down")
	check(w.campaign.get_node_or_null("ash_guard_0") != null and not w.campaign.get_node_or_null("ash_guard_0").is_dead(), "the garrison is back")
	check(w.waypoint == Vector3.INF, "losing the gate sets no waypoint")
	var ash_lost := w.collect_save()
	_drop_ash(w)
	w.apply_save(ash_lost)
	eq(w.campaign.ash, "lost", "the loss is in the save")
	check(w.campaign.get_node_or_null("ash_guard_0") != null and not w.campaign.get_node_or_null("ash_guard_0").is_dead(), "the garrison is still there after loading")
	eq(w.campaign.depot, "open", "a lost gate opens a full depot")
	check("JOURNAL_DEPOT_FULL" in w.journal, "the full store is written down")
	check(w.campaign.get_node_or_null("depot_guard_2") != null and not w.campaign.get_node_or_null("depot_guard_2").is_dead(), "three watch the full store")
	check(w.campaign.get_node_or_null("depot_store_2") != null, "three piles are on the ground")
	check(w.waypoint == Vector3.INF, "the full depot sets no waypoint")
	eq(w.campaign.fort, "", "the fortress waits until the depot night is over")
	check(w.campaign.get_node_or_null("tharok") == null, "Tharok is not at an open depot")
	eq(w.campaign.channel, "", "the reed ford waits until Kavor's fate is decided")
	eq(w.campaign.isle, "", "the island waits with the channel")
	eq(w.campaign.dry, "", "the dry ford waits with the island")
	check(w.campaign.get_node_or_null("meyra") == null, "Meyra are not at an unfinished fortress")
	check(w.campaign.get_node_or_null("healer") == null, "the healer is not at an unfinished depot")
	check(w.campaign.get_node_or_null("trapper") == null, "Ossara are not at an unfinished depot")
	eq(w.campaign.mound, "", "the mound waits with the ford")
	check(w.campaign.get_node_or_null("lookout") == null, "the lookout is not at an unfinished depot")
	check(w.structures_root.get_node_or_null("wind_fire") == null, "the signal does not survive that rewind")
	eq(w.campaign.deer, "", "the deer path waits with the mound")
	check(w.campaign.get_node_or_null("tracker") == null, "Tavren are not at an unfinished depot")
	eq(w.campaign.oak, "", "the oak waits with the path")
	check(w.campaign.get_node_or_null("shade") == null, "the oak has no one at an unfinished depot")
	check(w.campaign.get_node_or_null("oak_trunk") == null, "the trunk does not survive that rewind")
	eq(w.campaign.gap, "", "the pass waits with the oak")
	check(w.campaign.get_node_or_null("mason") == null, "Kharum are not at an unfinished depot")
	check(w.campaign.get_node_or_null("gap_post_0") == null, "the posts do not survive that rewind")
	eq(w.campaign.mouth, "", "the cave mouth waits with the pass")
	check(w.campaign.get_node_or_null("delver") == null, "the delver is not at an unfinished depot")
	check(w.campaign.get_node_or_null("mouth_frame") == null, "the mouth does not survive that rewind")
	eq(w.campaign.hall, "", "the hall waits with the mouth")
	check(w.campaign.get_node_or_null("warden") == null, "the warden is not at an unfinished depot")
	check(w.campaign.get_node_or_null("hall_roof") == null, "the roof does not survive that rewind")
	check(w.structures_root.get_node_or_null("hall_fire") == null, "the hearth does not survive that rewind")
	s.queue_free()
	await tree.process_frame


func _at_clock(w, t: float) -> void:
	var day := int(t / 24.0)
	w.day_night.day = day + 1
	w.day_night.time_hours = t - float(day) * 24.0


func _drop_hall(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "warden" or n.begins_with("hall_"):
			gone.append(c)
	for c in gone:
		c.free()
	var hut = w.structures_root.get_node_or_null("hall_fire")
	if hut:
		hut.free()


func _drop_mouth(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "delver" or n.begins_with("mouth_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_gap(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "mason" or n.begins_with("gap_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_oak(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "shade" or n == "oak_trunk" or n.begins_with("oak_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_deer(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "tracker" or n == "deer_blind" or n.begins_with("deer_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_mound(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "lookout" or n == "mound_pole" or n.begins_with("mound_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_dry(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "trapper" or n.begins_with("dry_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_channel(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "meyra" or n == "healer" or n.begins_with("channel_") or n.begins_with("isle_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_fort(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n.begins_with("fort_") or n == "tharok" or n == "kavor_face":
			gone.append(c)
	for c in gone:
		c.free()


func _drop_depot(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n.begins_with("depot_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_ash(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n.begins_with("ash_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_price(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n.begins_with("price_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_flame(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n == "kavor" or n.begins_with("flee_") or n.begins_with("saved_"):
			gone.append(c)
	for c in gone:
		c.free()


func _drop_ford(w) -> void:
	var gone: Array = []
	for c in w.campaign.get_children():
		var n := str(c.name)
		if n.begins_with("ford_") or n.begins_with("reed_"):
			gone.append(c)
	for c in gone:
		c.free()
