extends TestCase
## Fire system: Campfire state machine (igniting, burning levels, dying, embers, relighting), rain and wet wood,
## heavy rain drowning an exposed fire, warmth from the coals, burns, saves; FireManager LOD and shadow budget.

const FS := Campfire.FireState


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	s.world.weather.set_state(&"clear", true)
	s.world.weather.state_left = 1.0e9
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _fire(s: GameSession, offset: Vector3) -> Campfire:
	var p := s.player.global_position + offset
	return s.world.spawn_structure(&"campfire", Transform3D(Basis(), s.world.ground_point(p.x, p.z)))


func test_bonfire_capacity_warmth_and_restore() -> void:
	var s: GameSession = await _boot()
	var f: Campfire = s.world.spawn_structure(&"bonfire", Transform3D(Basis(), s.player.global_position + Vector3(10, 0, 0)))
	f.add_fuel(Campfire.MAX_FUEL * 3.0)
	eq(f.fuel, Campfire.MAX_FUEL * 2.0, "bonfire holds twice the fuel")
	f.ignite()
	f.simulate(Campfire.IGNITE_TIME + 1.0)
	check(f.warmth_at(f.global_position + Vector3(10, 0, 0)) > 0.0, "bonfire warms farther away")
	var restored: Campfire = s.world.spawn_structure(&"bonfire", Transform3D(Basis(), f.global_position + Vector3(5, 0, 0)), f.save_state())
	eq(restored.structure_type, &"bonfire", "restored as a bonfire")
	check(restored.fuel > Campfire.MAX_FUEL, "restored fuel preserved")
	await _teardown(s)


func test_choose_fuel_and_fallback() -> void:
	var s: GameSession = await _boot()
	var f := _fire(s, Vector3(6, 0, 0))
	var p := s.player
	p.inventory = Inventory.new(8)
	p.inventory.add_item(&"stick", 2)
	p.inventory.add_item(&"wood", 1)
	eq(f.current_fuel(p.inventory), &"stick", "first available fuel initially selected")
	f.perform_interaction(p, &"cycle_fuel")
	eq(f.current_fuel(p.inventory), &"wood", "fuel choice switches to wood")
	f.perform_interaction(p, &"interact")
	eq(p.inventory.count_of(&"wood"), 0, "selected wood consumed")
	eq(p.inventory.count_of(&"stick"), 2, "sticks remain")
	eq(f.fuel, ItemDB.get_item(&"wood").fuel_seconds, "wood fuel value applied")
	eq(f.current_fuel(p.inventory), &"stick", "falls back when selected fuel runs out")
	await _teardown(s)


func test_states_from_lighting_to_cold() -> void:
	var s: GameSession = await _boot()
	var f := _fire(s, Vector3(6, 0, 0))
	eq(f.state, FS.EXTINGUISHED, "a new fire is cold")
	check(not f.ignite(), "nothing to light without fuel")
	f.add_fuel(Campfire.FUEL_HIGH + 200.0)
	check(f.ignite() and f.lit, "lit")
	eq(f.state, FS.IGNITING, "it catches first")
	check(f.heat() < 1.0, "a catching fire is not yet at full heat (%.2f)" % f.heat())
	f.simulate(Campfire.IGNITE_TIME + 1.0)
	eq(f.state, FS.BURNING_HIGH, "plenty of fuel: burns high")
	f.simulate(f.fuel - Campfire.FUEL_HIGH + 5.0)
	eq(f.state, FS.BURNING_NORMAL, "less fuel: normal")
	f.simulate(f.fuel - Campfire.FUEL_NORMAL + 5.0)
	eq(f.state, FS.BURNING_LOW, "little fuel: low")
	f.simulate(f.fuel + 1.0)
	check(not f.lit and f.fuel == 0.0, "out of fuel")
	f.simulate(Campfire.DYING_TIME + 1.0)
	eq(f.state, FS.EMBERS, "the flames die down to coals")
	var warm := s.world.get_warmth_at(f.global_position + Vector3(1.5, 0, 0))
	check(warm > 2.0, "the coals still warm (%.1f)" % warm)
	check(f.warmth_at(f.global_position + Vector3(1.5, 0, 0)) < Campfire.WARMTH * 0.6, "but less than flames")
	f.simulate(Campfire.EMBER_TIME + 60.0)
	eq(f.state, FS.EXTINGUISHED, "the coals go cold")
	eq(f.warmth_at(f.global_position), 0.0, "and give no warmth")
	await _teardown(s)


func test_fuel_on_live_coals_catches_again() -> void:
	var s: GameSession = await _boot()
	var f := _fire(s, Vector3(6, 0, 0))
	f.add_fuel(60.0)
	f.ignite()
	f.simulate(60.0 + Campfire.DYING_TIME + 2.0)
	eq(f.state, FS.EMBERS, "burnt down to coals")
	f.add_fuel(300.0)
	f.simulate(1.0)
	check(f.state == FS.IGNITING and f.lit, "fuel on hot coals catches by itself")
	await _teardown(s)


func test_heavy_rain_drowns_an_exposed_fire_and_wets_the_wood() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var f := _fire(s, Vector3(-22, 0, 18))  # clear of the hall and the canopy (see test_weather)
	f.add_fuel(Campfire.MAX_FUEL)
	f.ignite()
	f.simulate(Campfire.IGNITE_TIME + 1.0)
	var dry_level := f.state
	w.weather.set_state(&"storm", true)
	w.weather.state_left = 1.0e9
	await tree.physics_frame
	check(w.weather.rain_at(f.global_position + Vector3(0, 0.5, 0)) > 0.7, "the storm reaches this fire")
	f.simulate(20.0)
	check(f.wetness > 0.0, "rain wets the wood (%.2f)" % f.wetness)
	check(f.state < dry_level, "rain keeps the fire lower (%d < %d)" % [f.state, dry_level])
	check(f.fx.steam > 0.5, "steam rises from it")
	f.simulate(Campfire.DOUSE_TIME)
	check(not f.lit, "a storm long enough drowns an exposed fire")
	check(f.fuel > 0.0, "with fuel left (it is wet, not burnt)")
	await _teardown(s)


func test_tended_fires_never_drown() -> void:
	var s: GameSession = await _boot()
	var f := _fire(s, Vector3(-22, 0, 18))
	f.load_state({"fuel": Campfire.MAX_FUEL, "lit": true, "eternal": true})
	s.world.weather.set_state(&"storm", true)
	f.simulate(Campfire.DOUSE_TIME * 3.0)
	check(f.lit, "a camp's tended fire keeps burning in a storm")
	await _teardown(s)


func test_fuel_laid_in_the_rain_goes_on_wet() -> void:
	var s: GameSession = await _boot()
	var f := _fire(s, Vector3(-22, 0, 18))
	s.world.weather.set_state(&"rain", true)
	s.world.weather.state_left = 1.0e9
	f.simulate(0.5)
	f.add_fuel(400.0)
	check(f.wetness > 0.1, "wet fuel (%.2f)" % f.wetness)
	f.ignite()
	f.simulate(2.0)
	check(f.fx.wetness > 0.1, "the look gets the wetness: duller flames, more smoke")
	await _teardown(s)


func test_save_and_load_keep_the_state() -> void:
	var s: GameSession = await _boot()
	var f := _fire(s, Vector3(6, 0, 0))
	f.add_fuel(100.0)
	f.ignite()
	f.simulate(100.0 + Campfire.DYING_TIME + 5.0)
	f.wetness = 0.4
	var d: Dictionary = JSON.parse_string(JSON.stringify(f.save_state()))
	var g := _fire(s, Vector3(-6, 0, 0))
	g.load_state(d)
	eq(g.state, FS.EMBERS, "coals restored")
	near(g.ember_heat, f.ember_heat, 0.001, "their heat restored")
	near(g.wetness, 0.4, 0.001, "wetness restored")
	var old := _fire(s, Vector3(0, 0, 6))
	old.load_state({"fuel": 300.0, "lit": true})  # a save from before the state machine
	check(old.lit and old.state == FS.BURNING_NORMAL, "old saves load burning")
	await _teardown(s)


func test_standing_in_the_fire_burns() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var f := _fire(s, Vector3(0, 0, 0))
	f.add_fuel(600.0)
	f.ignite()
	f.simulate(Campfire.IGNITE_TIME + 1.0)
	var hp := p.stats.health
	for i in 12:
		await tree.process_frame
		f._burn_check(0.1)
	check(p.stats.health < hp, "burnt (%.1f -> %.1f)" % [hp, p.stats.health])
	await _teardown(s)


func test_lod_by_distance_and_shadow_budget() -> void:
	var s: GameSession = await _boot()
	var cam := s.get_viewport().get_camera_3d()
	check(cam != null, "a camera")
	var eye := cam.global_position
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var fires: Array[Campfire] = []
	for d in [5.0, 8.0, 11.0, 30.0, 60.0, 120.0, 260.0]:
		var at: Vector3 = eye + fwd * d
		var f: Campfire = s.world.spawn_structure(&"campfire", Transform3D(Basis(), s.world.ground_point(at.x, at.z)))
		f.load_state({"fuel": 600.0, "state": FS.BURNING_NORMAL, "ember_heat": 1.0})
		fires.append(f)
	for i in 30:
		await tree.process_frame
	var lods: Array = fires.map(func(f: Campfire) -> int: return f.fx.lod)
	eq(lods[0], 0, "near fire: full detail")
	eq(lods[3], 1, "30 m: LOD 1")
	eq(lods[4], 2, "60 m: LOD 2")
	eq(lods[5], 3, "120 m: LOD 3")
	eq(lods[6], 4, "260 m: nothing drawn")
	check(not fires[6].fx.visible, "the far fire is hidden")
	check(fires[6].lit, "but still burning in the simulation")
	check(FireManager.shadowed_count() <= FireManager.MAX_SHADOW_LIGHTS, "shadowed fire lights within budget (%d)" % FireManager.shadowed_count())
	check(not fires[4].fx.light.shadow_enabled, "no shadows from a LOD 2 fire")
	await _teardown(s)
