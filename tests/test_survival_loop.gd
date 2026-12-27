extends TestCase
## The survival loop around death and gear: armour and clothing, food that goes off, coming to at camp after a
## death, searching fallen raiders, and the caches at the back of the caves.


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	s.world.raids.enabled = false
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func test_wear_armour_and_take_it_off() -> void:
	var inv := Inventory.new()
	inv.add_item(&"hide_armor", 1)
	var i := inv.first_slot_of(&"hide_armor")
	check(ItemDB.get_item(&"hide_armor").is_wearable(), "hide armour is clothing")
	check(not inv.equip_slot(i), "armour does not go in the hand")
	check(inv.wear_slot(i), "armour is put on")
	check(inv.worn != null and inv.get_slot(i) == null, "it leaves the bag for the body")
	near(inv.armor(), 0.25, 0.001, "it takes a quarter of a blow")
	check(inv.worn_insulation() > 0.0, "and keeps a little cold out")
	inv.add_item(&"fur_cloak", 1)
	check(inv.wear_slot(inv.first_slot_of(&"fur_cloak")), "the cloak goes on over")
	eq(inv.count_of(&"hide_armor"), 1, "the armour comes back into the bag")
	check(inv.worn_insulation() >= 9.0, "the cloak is warm")
	var d := inv.to_dict()
	var back := Inventory.new()
	back.from_dict(d)
	eq(back.worn.id if back.worn else &"", &"fur_cloak", "what is worn is saved")
	check(back.take_off() and back.worn == null and back.count_of(&"fur_cloak") == 1, "and can be taken off")


func test_armour_softens_blows_and_wears_out() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	p.stats.health = 100.0
	p.take_hit(20.0, &"wolf")
	var bare := 100.0 - p.stats.health
	p.stats.health = 100.0
	p.inventory.add_item(&"bone_armor", 1)
	p.use_slot(p.inventory.first_slot_of(&"bone_armor"))
	eq(p.inventory.worn.id if p.inventory.worn else &"", &"bone_armor", "using armour from the bag puts it on")
	var dur := p.inventory.worn.durability
	p.take_hit(20.0, &"wolf")
	var armoured := 100.0 - p.stats.health
	near(armoured, bare * 0.55, 0.5, "bone armour takes 45%% of the blow (%.1f vs %.1f)" % [armoured, bare])
	check(p.inventory.worn.durability < dur, "the blow wears the armour")
	p.inventory.worn.durability = 1
	p.take_hit(20.0, &"wolf")
	check(p.inventory.worn == null, "worn-out armour falls apart")
	await _teardown(s)


func test_meat_goes_off_and_dried_meat_keeps() -> void:
	var inv := Inventory.new()
	inv.add_item(&"meat_raw", 4)
	inv.add_item(&"meat_dried", 3)
	var day := 600.0
	var period := ItemDB.get_item(&"meat_raw").spoil_days * day
	inv.spoil(period * 0.5, day)
	eq(inv.count_of(&"meat_raw"), 4, "fresh meat keeps for a while")
	check(inv.freshness(&"meat_raw", day) < 0.6, "but it is getting older")
	inv.spoil(period * 0.6, day)
	eq(inv.count_of(&"meat_raw"), 3, "the oldest piece goes off first")
	eq(inv.count_of(&"meat_spoiled"), 1, "and turns rotten")
	inv.spoil(period * 3.0, day)
	eq(inv.count_of(&"meat_raw"), 0, "left long enough, all of it goes")
	eq(inv.count_of(&"meat_spoiled"), 4, "every piece is rotten")
	eq(inv.count_of(&"meat_dried"), 3, "dried meat keeps")
	check(ItemDB.get_item(&"meat_spoiled").sickness_chance > 0.5, "rotten meat makes you sick")
	inv.add_item(&"fish_raw", 2)
	inv.spoil(10.0, day)
	var back := Inventory.new()
	back.from_dict(inv.to_dict())
	near(float(back.ages.get(&"fish_raw", 0.0)), 10.0, 0.01, "how old the food is, is saved")


func test_death_wakes_you_at_camp_and_the_pack_lies_where_you_fell() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var w := s.world
	var bed := p.global_position + Vector3(6, 0, 0)
	p.respawn_point = w.ground_point(bed.x, bed.z) + Vector3.UP * 0.4
	p.inventory.add_item(&"stone_axe", 1)
	p.inventory.add_item(&"spear", 1)
	p.inventory.add_item(&"wood", 5)
	p.inventory.add_item(&"meat_cooked", 2)
	p.inventory.add_item(&"hide_armor", 1)
	p.inventory.wear_slot(p.inventory.first_slot_of(&"hide_armor"))
	var fell := p.global_position + Vector3(-30, 0, 0)
	p.teleport_to(w.ground_point(fell.x, fell.z) + Vector3.UP * 0.2)
	p.stats.add_condition(&"bleeding")
	var day := w.day_night.day
	var hour := w.day_night.time_hours
	p.stats.damage(500.0, &"wolf")
	check(p.dead and s.death_screen.visible, "dead, the death screen is up")
	s.respawn()
	check(not p.dead and not p.stats.dead, "he comes to")
	check(p.global_position.distance_to(p.respawn_point) < 1.0, "at his bed")
	check(p.stats.health > 30.0 and p.stats.health < p.stats.max_health(), "weak but alive")
	check(not p.stats.has_condition(&"bleeding"), "the wound has closed")
	check(not s.death_screen.visible and p.input_enabled, "back in control")
	eq(p.inventory.count_of(&"stone_axe") + p.inventory.count_of(&"spear"), 2, "tools and weapons stay with him")
	check(p.inventory.worn != null, "so does what he wears")
	eq(p.inventory.count_of(&"wood") + p.inventory.count_of(&"meat_cooked"), 0, "the rest of the pack is gone")
	var left := {}
	for pk: Node in tree.get_nodes_in_group("pickup"):
		if pk is WorldPickup and (pk as Node3D).global_position.distance_to(fell) < 4.0:
			left[(pk as WorldPickup).stack.id] = (pk as WorldPickup).stack.count
	eq(left.get(&"wood", 0), 5, "the wood lies where he fell")
	eq(left.get(&"meat_cooked", 0), 2, "and the meat")
	check(w.waypoint.distance_to(fell) < 3.0, "the spot is marked on the map")
	check(w.day_night.day > day or w.day_night.time_hours > hour + 3.0, "hours have passed")
	await _teardown(s)


func test_a_fallen_raider_can_be_searched_once() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var party := s.world.raids.start(&"varkai", 2)
	var n: HumanNPC = party[0]
	n.global_position = p.global_position + Vector3(2, 0, 0)
	n.die(true, false)
	var opts := n.get_interactions(p)
	eq(opts.size(), 2, "a body can be searched or taken up")
	var before := 0
	for st: ItemStack in p.inventory.slots:
		if st != null:
			before += st.count
	n.perform_interaction(p, &"interact")
	var after := 0
	for st: ItemStack in p.inventory.slots:
		if st != null:
			after += st.count
	check(after > before, "searching the body finds something (%d -> %d)" % [before, after])
	check(n.get_interactions(p).all(func(o: Dictionary) -> bool: return o.action != &"interact"),
		"a searched body has nothing more to search")
	s.world.raids.call_off()
	check(not s.world.raids.active(), "a raid can be called off")
	await _teardown(s)


func test_caves_hide_a_cache() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	for id: String in ["kharum_cave", "varkai_grotto"]:
		var cave: UndergroundCave = null
		for c: UndergroundCave in w.cave_system.caves:
			if String(c.def.id) == id:
				cave = c
		check(cave != null, "the valley has the cave %s" % id)
		if cave == null:
			continue
		var mouth: Array = cave.meta.route[0]  # (a cave further than its unload distance from the camera goes again)
		s.player.global_position = Vector3(float(mouth[0]), w.height_at(float(mouth[0]), float(mouth[2])) + 1.0, float(mouth[2]))
		await tree.process_frame
		await tree.process_frame
		cave.load_now()
		await tree.physics_frame
		var cache := w.get_node_by_save_id("cave_cache_%s" % id) as Stash
		check(cache != null, "a cache in %s" % id)
		if cache == null:
			continue
		check(w.cave_at(cache.global_position + Vector3.UP * 0.5) == cave, "the %s cache is inside the cave" % id)
		check(not cache.contents.is_empty(), "the %s cache holds something" % id)
		var p := s.player
		cache.perform_interaction(p, &"interact")
		check(cache.looted, "the cache is emptied")
		check("JOURNAL_CAVE_CACHE" in w.journal, "and it goes in the journal")
	await _teardown(s)


func test_raiders_hack_through_a_wall_in_their_way() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var w := s.world
	var at := p.global_position + Vector3(4, 0, 0)
	var wall := w.spawn_structure(&"piece", Transform3D(Basis(), w.ground_point(at.x, at.z)),
		{"piece": "palisade", "built": true}) as BuildingPiece
	check(wall != null and wall.built and ForestWorld.is_player_structure(wall.structure_id), "a palisade of the player's")
	var party := w.raids.start(&"varkai", 1)
	var n: HumanNPC = party[0]
	n.global_position = at + Vector3(1.2, 0, 0)
	n.raid_mode = &"attack"
	n._siege_wall = wall
	var hp := wall.health
	for i in 60:
		n._tick_siege(0.1)
	check(wall.health < hp, "the raider hacks at the wall (%.0f -> %.0f)" % [hp, wall.health])
	check(wall.health > hp * 0.5, "a palisade holds for a while")
	n._siege_seen = HumanNPC.SIEGE_FORGET + 1.0
	n._tick_siege(0.1)
	check(n._siege_wall == null, "once he no longer runs into it he lets it be")
	w.raids.call_off()
	await _teardown(s)


func test_after_the_second_week_the_camp_has_to_be_held() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var p := s.player
	for id: String in ["gather", "knife", "fire", "skin", "shelter"] + ForestWorld.WEEK_STEPS:
		w.mark_day(id)
	s.hud._update_days()
	eq(s.hud._day_title.text, Loc.t("HOLD_HEADER").to_upper(), "the third tier comes up")
	p.inventory.add_item(&"fur_cloak", 1)
	p.inventory.wear_slot(p.inventory.first_slot_of(&"fur_cloak"))
	p.inventory.add_item(&"bow", 1)
	p.inventory.add_item(&"arrow", 5)
	s.hud._update_days()
	check(w.days_done.has("armor") and w.days_done.has("bow"), "gear is ticked off")
	var party := w.raids.start(&"varkai", 2)
	party[0].die(true, false)
	w.raids._set_phase(&"withdraw")
	check(w.days_done.has("raid"), "a raid beaten off counts")
	w.raids.call_off()
	await _teardown(s)


func test_struck_bison_turns_and_the_herd_stampedes() -> void:
	var s: GameSession = await _boot()
	var at := s.player.global_position + Vector3(0, 0, -25)
	var herd := s.world.wildlife._place_herd(&"bison", 4, s.world.ground_point(at.x, at.z))
	await tree.physics_frame
	check(herd.size() >= 2, "a herd of bison")
	if herd.size() < 2:
		await _teardown(s)
		return
	var bull: Animal = herd[0]
	bull.take_damage(5.0, s.player)
	check(bull.state in [Animal.State.CHASE, Animal.State.ATTACK], "the struck bison turns on the hunter")
	var running := 0
	for a: Animal in herd:
		if a != bull and a.state == Animal.State.FLEE:
			running += 1
	eq(running, herd.size() - 1, "the rest of the herd stampedes instead of standing and watching")
	await _teardown(s)


func test_raiders_have_voices() -> void:
	for n: StringName in SoundSynth.VOICE_NAMES:
		var buf := SoundSynth.build_voice(n, 1)
		var peak := 0.0
		for v in buf:
			peak = maxf(peak, absf(v))
		check(buf.size() > 2000 and peak > 0.5, "%s is a real sound" % n)
		eq((Sfx._variants.get(n, []) as Array).size(), 4, "%s: four men's voices" % n)
	var s: GameSession = await _boot()
	var r := s.world.raids
	var party := r.start(&"varkai", 3)
	r._set_phase(&"attack")
	eq(r._said.size(), party.size(), "every raider gives a war cry when they rush in")
	r._said.clear()
	r._set_phase(&"stalk")
	r._voice_t = 0.0
	r._voices(0.25)
	check(not r._said.is_empty(), "they call and chatter while they circle")
	r.call_off()
	await _teardown(s)


func test_bodies_are_carried_and_burned_or_they_rot_and_sicken() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var p := s.player
	var party := w.raids.start(&"varkai", 1)
	var n: HumanNPC = party[0]
	n.global_position = p.global_position + Vector3(2, 0, 0)
	n.die(true, false)
	var carry := n.get_interactions(p).filter(func(o: Dictionary) -> bool: return o.action == &"alt_interact")
	check(not carry.is_empty(), "a body can be taken up")
	n.perform_interaction(p, &"alt_interact")
	check(p.is_carrying_body() and n.is_queued_for_deletion(), "it goes over the shoulder")
	check(n.looted, "and what he carried comes along")
	var body := p.drop_body()
	check(body != null and not p.is_carrying_body() and body.is_in_group("corpse"), "set down, it lies there")
	var saved := false
	for st: Dictionary in w.collect_save().structures:
		saved = saved or st.type == "body"
	check(saved, "a body lying about is saved")
	body.perform_interaction(p, &"alt_interact")
	check(p.is_carrying_body(), "taken up again")
	var fire: Campfire = w.spawn_structure(&"campfire", Transform3D(Basis(), p.global_position + Vector3(1.5, 0, 0)),
		{"fuel": 60.0, "lit": true})
	var fuel := fire.fuel
	check(p.burn_body(fire), "thrown on the fire")
	check(not p.is_carrying_body() and fire.fuel > fuel, "it burns, and the fire flares on it")
	check("JOURNAL_BURNED" in w.journal, "journal")
	# a body left lying rots and makes him ill
	p.pick_up_body({"rot": 0.0, "faction": "varkai"})
	var left := p.drop_body()
	w.corpses._age(Corpses.rot_seconds(w.day_night.day_length_sec) * 0.9, false)
	check(not p.stats.has_condition(&"illness") and left.get_node_or_null("Flies") == null, "a fresh body is harmless")
	for i in 600:
		w.corpses._age(1.0, false)
		if p.stats.has_condition(&"illness"):
			break
	check(left.get_node_or_null("Flies") != null, "a rotten body draws flies")
	check(p.stats.has_condition(&"illness"), "staying beside it makes him ill")
	check("JOURNAL_BODIES" in w.journal, "and he is warned")
	p.inventory.add_item(&"herbal_tonic", 1)
	p.consume_slot(p.inventory.first_slot_of(&"herbal_tonic"))
	check(not p.stats.has_condition(&"illness"), "a herbal tonic cures it")
	w.raids.call_off()
	await _teardown(s)


func test_a_body_cannot_be_taken_up_with_logs_on_the_shoulder() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var p := s.player
	var party := w.raids.start(&"varkai", 1)
	var n: HumanNPC = party[0]
	n.global_position = p.global_position + Vector3(2, 0, 0)
	n.die(true, false)
	p.carried_logs = 1
	var carry := n.get_interactions(p).filter(func(o: Dictionary) -> bool: return o.action == &"alt_interact")
	check(not carry.is_empty() and not carry[0].enabled and carry[0].text == Loc.t("ACT_HANDS_FULL"), "hands full with a log")
	n.perform_interaction(p, &"alt_interact")
	check(not p.is_carrying_body() and not n.is_queued_for_deletion(), "the body stays where it lies")
	p.carried_logs = 0
	n.perform_interaction(p, &"alt_interact")
	var body := p.drop_body()
	p.carried_logs = 1
	var opt: Dictionary = body.get_interactions(p)[0]
	check(not opt.enabled and opt.text == Loc.t("ACT_HANDS_FULL"), "a laid-down body is refused too")
	body.perform_interaction(p, &"alt_interact")
	check(not p.is_carrying_body() and not body.is_queued_for_deletion(), "and stays")
	p.carried_logs = 0
	w.raids.call_off()
	await _teardown(s)


func test_an_effigy_turns_the_raiders_back() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var p := s.player
	p.pick_up_body({"rot": 0.0, "faction": "varkai"})
	check(p.raise_effigy() == null, "an effigy needs stakes")
	p.inventory.add_item(&"stick", Player.EFFIGY_STICKS)
	var e := p.raise_effigy()
	check(e != null and not p.is_carrying_body() and p.inventory.count_of(&"stick") == 0, "the body goes up on a cross of stakes")
	check(not e.is_in_group("corpse"), "an effigy does not rot")
	var saved := false
	for st: Dictionary in w.collect_save().structures:
		saved = saved or st.type == "effigy"
	check(saved, "an effigy is saved")
	var opts := e.get_interactions(p)
	check(not opts[0].enabled, "lighting it wants a torch in hand")
	e.ignite()
	check(e.is_burning(), "lit, it burns")
	var r := w.raids
	r.start(&"varkai", 3)
	check(r._effigy_dread(), "a burning effigy by the camp turns a war party back")
	eq(r.phase, &"withdraw", "they withdraw")
	eq(r.broke, &"effigy", "for fear of it")
	r.call_off()
	e.simulate(Effigy.BURN_DAYS * w.day_night.day_length_sec + 1.0)
	check(not e.is_burning(), "it burns out in half a day")
	await _teardown(s)


func test_losing_the_leader_or_two_men_breaks_a_raid() -> void:
	var s: GameSession = await _boot()
	var r := s.world.raids
	var party := r.start(&"varkai", 4)
	r._set_phase(&"attack")
	party[1].die(true, false)
	party[2].die(true, false)
	r._direct(0.1)
	eq(r.phase, &"withdraw", "two men down in quick succession: the rest run")
	eq(r.broke, &"losses", "they broke")
	r.call_off()
	party = r.start(&"varkai", 3)
	r._set_phase(&"stalk")
	check(r.leader == party[0], "the first of them leads")
	r.leader.die(true, false)
	r._direct(0.1)
	check(r._leader_mourned, "his fall is felt")
	check((r.phase == &"withdraw" and r.broke == &"leader") or r.phase == &"attack",
		"they either break or come on in a fury (%s)" % r.phase)
	r.call_off()
	await _teardown(s)


func test_a_rain_catcher_fills_with_clean_water() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var p := s.player
	var at := p.global_position + Vector3(3, 0, 0)
	var c: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis(), w.ground_point(at.x, at.z)), {"piece": "rain_catcher"})
	c.complete()
	await tree.physics_frame
	c.simulate(600.0)
	check(c.water < 1.0, "dry weather leaves it empty")
	w.weather.set_state(&"rain", true)
	w.weather.state_left = 1.0e9
	c.simulate(w.day_night.day_length_sec / 24.0 * 3.0)
	check(c.water >= 3.0, "a few hours of rain fill it (%.1f)" % c.water)
	p.inventory.add_item(&"waterskin_empty", 1)
	c.perform_interaction(p, &"interact")
	check(p.inventory.count_of(&"waterskin_boiled") == 1, "a waterskin filled with clean water")
	p.stats.thirst = 20.0
	c.perform_interaction(p, &"interact")
	check(p.stats.thirst > 45.0, "and it can be drunk from")
	check(c.save_state().has("water"), "the water is saved")
	await _teardown(s)
