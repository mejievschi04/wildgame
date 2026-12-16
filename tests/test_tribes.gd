extends TestCase
## Tribes & diplomacy (GDD §7): stances, territory warnings, gestures, offerings, barter, aggression, saves.


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The three clans live in their cities. Streaming keeps them while the player stands just outside the walls.
func _ensure(s: GameSession, base: String) -> void:
	if s.world.camps.npcs.has("npc_base_%s_0" % base):
		return
	var c := Camps.site(Camps.REGIONAL_BASES[base])
	var center := s.world.ground_point(c.x, c.y)
	s.player.global_position = center + Vector3(120.0, 1.0, 0.0)
	s.world.camps._spawn_regional_guards(base, c, int(Camps.REGIONAL_BASES[base].level))


func _npc(s: GameSession, faction: String, i: int = 0) -> HumanNPC:
	_ensure(s, faction)
	return s.world.camps.npcs["npc_base_%s_%d" % [faction, i]]


func _resident(s: GameSession, base: String, i: int = 0) -> HumanNPC:
	_ensure(s, base)
	return s.world.camps.groups["residents_%s" % base].members[i]


func _near(s: GameSession, npc: HumanNPC, dist: float) -> void:
	var p := s.player
	var at := npc.global_position + npc.global_transform.basis.z * dist
	p.global_position = s.world.ground_point(at.x, at.z) + Vector3.UP * 0.2


func test_camps_and_people_exist() -> void:
	var s: GameSession = await _boot()
	eq(s.world.camps.npcs.size(), 0, "the valley starts empty; people live in the three cities")
	check(s.world.structures_root.get_node_or_null("player_camp_fire") == null, "the player builds their own camp")
	check(not s.world.camps.has_node("PlayerCampMarker"), "no hall or tower is waiting at the start")
	eq(s.world.factions.stance(&"kharum"), &"wary", "Skyrang starts wary")
	eq(s.world.factions.stance(&"varkai"), &"hostile", "Bloodleaf starts hostile")
	var tower = s.world.camps.get_node("Kharum/LookoutTower")
	s.player.teleport_to(tower.to_global(tower.foot))
	for endpoint: Vector3 in [tower.LANDING, tower.foot]:
		tower.perform_interaction(s.player, &"interact")
		check(not s.player.ladder_path.is_empty(), "ladder starts at either end")
		for step in 240:
			if s.player.ladder_path.is_empty():
				break
			s.player._physics_process(1.0 / 60.0)
		check(s.player.global_position.distance_to(tower.to_global(endpoint)) < 0.1, "ladder reaches endpoint")
	var hunter := _npc(s, "kharum")
	check(hunter._anim.has_animation("combat/thrust"), "armed NPC receives the authored thrust")
	var root_position := NodePath("Human_rig/Skeleton3D:Root")
	for gait in ["walk", "run"]:
		var clip := hunter._anim.get_animation(gait)
		var track := clip.find_track(root_position, Animation.TYPE_POSITION_3D)
		var origin: Vector3 = clip.track_get_key_value(track, 0)
		check(Vector2(origin.x, origin.z).length() < 0.1, "%s starts over the collision capsule" % gait)
	await _teardown(s)


func test_regional_bases_have_distinct_defenses_and_stream_guards() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var camps := w.camps
	eq(Camps.REGIONAL_BASES.size(), 3, "the three rival clans of the C3 world (Frosttusk, Skyrang, Bloodleaf)")
	var guard_counts := []
	var warning_times := []
	for id: String in Camps.REGIONAL_BASES:
		var def: Dictionary = Camps.REGIONAL_BASES[id]
		var c := Camps.site(def)
		var center := w.ground_point(c.x, c.y)
		check(center.y > ForestWorld.WATER_LEVEL + 1.0, "%s base is on dry ground" % id)
		var fire: Campfire = w.structures_root.get_node("base_%s_fire" % id)
		check(fire.lit and fire.eternal, "%s base fire is active" % id)
		var cache: BuildingPiece = w.get_piece("base_%s_cache" % id)
		check(cache.storage.free_slots() < cache.storage.size, "%s has supplies" % id)
		camps._stream_regional_guards(center)
		var guards: Array = camps._regional_guards[id]
		guard_counts.append(guards.filter(func(n: HumanNPC) -> bool: return n.armed).size())
		warning_times.append((guards[0] as HumanNPC).warn_time)
		check((guards[0] as HumanNPC)._inside_territory(center), "%s guard protects this base" % id)
		var city: Node = camps.get_node(id.capitalize())
		check(city.get_node("Streets") is MeshInstance3D, "%s has streets connecting districts" % id)
		var houses := city.find_children("Interior", "", true, false)
		check(houses.size() >= 35, "%s has enterable buildings across its neighborhoods" % id)
		var pots := city.get_node("SM_Item_clay_pot") as MultiMeshInstance3D
		check(pots.multimesh.instance_count >= houses.size(), "%s has pottery in every household" % id)
		var bedding := city.get_node("SM_Item_hide") as MultiMeshInstance3D
		eq(bedding.multimesh.instance_count, houses.size() * 2, "bedding is batched per city")
		if id == "north":
			check(city.find_children("Smoke", "", true, false).size() > 0, "winter hearths vent through the roofs")
		var residents := camps.groups["residents_%s" % id] as TribeGroup
		for court: Array in Camps.Layout.COURTS[id]:
			var block := city.get_node(court[0])
			var hub: Vector2 = c + court[1]
			check(block.find_children("Interior", "", true, false).size() >= 3, "%s has homes" % court[0])
			check(w.in_settlement(hub.x, hub.y), "keep forest clear of %s" % court[0])
			if court[2] in ["market", "work"]:
				var kind := "storage" if court[2] == "market" else "workbench"
				var piece := w.get_piece("city_%s_%s_%s" % [id, court[0], kind])
				check(piece != null and piece.piece_id == StringName(kind), "%s has a usable %s" % [court[0], kind])
			var locals := 0
			for n: HumanNPC in residents.members:
				if Vector2(n.home.x, n.home.z).distance_to(hub) < 4.0:
					locals += 1
					check(n.home.distance_to(residents.bed_for(n)) < 4.0, "residents sleep in their own court")
			eq(locals, 2, "%s is inhabited" % court[0])
		check(city.has_node("LookoutTower") and city.find_child("GatheringShelter", true, false) != null,
			"%s has its main shelter and lookout tower" % id)
		var owner := StringName(id)
		check(guards.all(func(n: HumanNPC) -> bool: return n.faction == owner), "%s is guarded by its own clan" % id)
		check(guards.any(func(n: HumanNPC) -> bool: return not n.armed), "%s has residents as well as guards" % id)
		if id == "varkai":
			var first: HumanNPC = guards[0]
			first.die(false)
			camps._stream_regional_guards(Vector3.ZERO)
			check(not camps.npcs.has(first.npc_id), "inactive guards are released")
			check(camps.save_state()[first.npc_id].dead, "inactive dead guard is saved")
			camps._stream_regional_guards(center)
			check((camps.npcs[first.npc_id] as HumanNPC).is_dead(), "guard stays dead after streaming")
		camps._stream_regional_guards(Vector3.ZERO)
	eq(guard_counts, [8, 9, 11], "garrisons cover the keep, districts and tower")
	eq(warning_times, [6.0, 4.0, 2.0], "higher difficulty gives a shorter warning")
	eq(w.get_piece("base_varkai_wall2").piece_id, &"palisade", "strongest base uses a palisade")
	# the Ruins of Arun: empty, no fire, no stores, no guards; their architecture all ruins
	var ruins: Node = camps.get_node("Aruun")
	check(ruins.has_node("SacredHearth") and ruins.has_node("Streets"), "the Ruins of Arun keep their old hearth and streets")
	check(not ruins.has_node("LookoutTower"), "nobody keeps a lookout over the ruins")
	check(w.structures_root.get_node_or_null("base_aruun_fire") == null, "no fire burns in the ruins")
	check(ruins.find_children("Smoke", "", true, false).is_empty(), "no hearth smoke rises from the ruins")
	camps._stream_regional_guards(w.ground_point(Camps.site(Camps.RUINS["aruun"]).x, Camps.site(Camps.RUINS["aruun"]).y))
	check(not camps._regional_guards.has("aruun"), "no guards in the ruins")
	await _teardown(s)


func test_regional_bases_migrate_old_saves_without_resetting_new_ones() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var old := w.collect_save()
	old.erase("regional_bases")
	old.erase("city_services")
	old.erase("court_services")
	old.structures = (old.structures as Array).filter(func(row: Dictionary) -> bool:
		return not str(row.id).begins_with("base_") and not str(row.id).begins_with("city_"))
	w.apply_save(old)
	check(w.get_piece("base_kharum_cache") != null, "older saves gain regional bases")
	check(w.get_piece("city_varkai_workers_quarter_store") != null, "older saves gain the city's workshop")
	check(w.get_piece("city_north_Furriers_workbench") != null, "older saves gain village workshops")
	var state := w.collect_save()
	state.structures = (state.structures as Array).filter(func(row: Dictionary) -> bool:
		return str(row.id) not in ["base_kharum_cache", "city_varkai_workers_quarter_store", "city_north_Furriers_workbench"])
	w.apply_save(state)
	check(w.get_piece("city_north_Furriers_workbench") == null, "removed workshop stays removed")
	check(w.get_piece("base_kharum_cache") == null, "a removed cache stays removed after loading")
	check(w.get_piece("city_varkai_workers_quarter_store") == null, "a removed city store stays removed after loading")
	await _teardown(s)


func test_clan_warns_then_attacks_trespasser() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 0)
	_near(s, n, 6.0)
	n.awareness = 1.0
	n._think(0.1)
	eq(n.state, HumanNPC.State.WARN, "warns a trespasser first")
	var before := s.world.factions.relation(&"kharum")
	n.state_time = n.warn_time + 0.5
	n.awareness = 1.0
	n._think(0.1)
	eq(n.state, HumanNPC.State.COMBAT, "attacks if the warning is ignored")
	check(s.world.factions.relation(&"kharum") < before, "trespassing costs trust")
	await _teardown(s)


func test_gesture_and_offering() -> void:
	var s: GameSession = await _boot()
	var f := s.world.factions
	f.relations[&"kharum"] = 0.0
	var r0 := f.relation(&"kharum")
	check(f.gesture_seen(&"kharum"), "gesture counts")
	check(not f.gesture_seen(&"kharum"), "but not spammable")
	near(f.relation(&"kharum"), r0 + 4.0, 0.01, "gesture +4")
	var n := _npc(s, "kharum", 0)
	var p := s.player
	p.inventory.add_item(&"flint", 2)
	var opts := n.get_interactions(p)
	check(not opts.is_empty() and opts[0].enabled, "can offer flint")
	n.perform_interaction(p, &"interact")
	eq(p.inventory.count_of(&"flint"), 1, "offering given")
	near(f.relation(&"kharum"), r0 + 4.0 + 6.0, 0.01, "offering raises trust by the item's value")
	n.perform_interaction(p, &"alt_interact")
	var got := 0
	for id in ["meat_dried", "spear", "bandage"]:
		got += p.inventory.count_of(StringName(id))
	eq(got, 1, "barter returns one of their goods")
	await _teardown(s)


func test_attacking_rallies_the_tribe() -> void:
	var s: GameSession = await _boot()
	var a := _npc(s, "kharum", 0)
	var b := _npc(s, "kharum", 1)
	a.take_damage(10.0, s.player)
	check(s.world.factions.relation(&"kharum") <= Factions.HOSTILE, "Skyrang turns hostile")
	eq(b.state, HumanNPC.State.COMBAT, "armed kin join the fight")
	var g := _resident(s, "kharum")
	g.take_damage(10.0, s.player)
	eq(g.state, HumanNPC.State.FLEE, "an unarmed resident flees")
	await _teardown(s)


func test_npc_spear_hits_player() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 1)
	var p := s.player
	_near(s, n, 1.4)
	n._face(p.global_position)
	n._set_state(HumanNPC.State.COMBAT)
	var hp := p.stats.health
	var before_hit := int((n._hit_t - 0.06) * 60.0)   # each body has its own contact frame
	for i in before_hit:
		n._update_attack(1.0 / 60.0)
	near(p.stats.health, hp, 0.01, "the draw-back telegraphs the attack without doing damage")
	for i in 10:
		n._update_attack(1.0 / 60.0)
	near(p.stats.health, hp - HumanNPC.DAMAGE, 0.01, "the tip lands at full extension")
	for i in 35:
		n._update_attack(1.0 / 60.0)
	near(p.stats.health, hp - HumanNPC.DAMAGE, 0.01, "recovery cannot hit twice")

	n._attack_cd = 0.0
	for i in int((n._commit_t + n._hit_t) * 0.5 * 60.0):   # committed, the tip not yet there
		n._update_attack(1.0 / 60.0)
	var dodge := n.global_transform.basis.x
	p.global_position += dodge
	for i in 45:
		n._update_attack(1.0 / 60.0)
	near(p.stats.health, hp - HumanNPC.DAMAGE, 0.01, "stepping sideways after the thrust commits avoids the tip")

	n._travel = dodge
	n._speed = 1.0
	n._animate()
	eq(n._cur_anim, "combat/strafe_l", "lateral motion uses the matching footwork clip")
	await _teardown(s)


func test_discovery_journal_and_sleep_safety() -> void:
	var s: GameSession = await _boot()
	var f := s.world.factions
	for k in ["kharum", "north", "varkai"]:
		f.meet(StringName(k))
	check("JOURNAL_KHARUM" in s.world.journal and "JOURNAL_NORTH" in s.world.journal and "JOURNAL_VARKAI" in s.world.journal, "each clan writes its own journal")
	_near(s, _npc(s, "kharum", 0), 10.0)
	s.world.day_night.time_hours = 23.0
	check(not s.player._safe_to_sleep(), "unsafe to sleep next to wary armed strangers")
	await _teardown(s)


func test_relations_and_deaths_persist() -> void:
	var s: GameSession = await _boot()
	s.world.factions.change(&"north", 37.0)
	s.world.factions.meet(&"north")
	_npc(s, "kharum", 2).take_damage(1000.0, null)
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))
	await _teardown(s)
	Game.pending_save = data
	var s2: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s2)
	await tree.physics_frame
	near(s2.world.factions.relation(&"north"), -20.0 + 37.0, 0.01, "relation restored")
	check(s2.world.factions.known.has(&"north"), "discovery restored")
	check(_npc(s2, "kharum", 2).is_dead(), "dead stay dead")
	await _teardown(s2)


func test_faces_follow_behaviour() -> void:
	var s: GameSession = await _boot()
	var npc := _npc(s, "north", 2)
	npc.set_physics_process(false)  # hold the state; drive the face directly
	check(npc.expression_weight(&"angry") == 0.0, "a Frosttusk sapiens starts with a neutral face")
	npc.state = HumanNPC.State.WARN
	for i in 30:
		npc._update_face(0.05)
	check(npc.expression_weight(&"angry") > 0.9, "warning someone off → angry face (%.2f)" % npc.expression_weight(&"angry"))
	npc.state = HumanNPC.State.GREET
	for i in 30:
		npc._update_face(0.05)
	check(npc.expression_weight(&"happy") > 0.9 and npc.expression_weight(&"angry") < 0.1, "greeting → smile, anger fades")
	npc._hurt_face_t = 1.0
	for i in 5:
		npc._update_face(0.05)
	check(npc.expression_weight(&"pain") > 0.9, "hit → pain")
	await _teardown(s)


func test_sapiens_have_spring_cloth_and_hair() -> void:
	var s: GameSession = await _boot()
	var npc := _npc(s, "north", 1)
	var sims := npc.find_children("*", "SpringBoneSimulator3D", true, false)
	check(sims.size() == 1, "hominin NPC gets a spring-bone simulator")
	if sims.size() == 1:
		var sim: SpringBoneSimulator3D = sims[0]
		check(sim.setting_count >= 8, "skirt strips (and hair) are simulated (%d chains)" % sim.setting_count)
	await _teardown(s)
