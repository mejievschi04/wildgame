extends TestCase
## Station kits placed from the bag as finished pieces, and the copper tools in the hand.

const KITS := {&"workbench_kit": &"workbench", &"tanning_rack_kit": &"tanning_rack", &"kiln_kit": &"kiln"}
const COPPER := {&"copper_axe": &"stone_axe", &"copper_knife": &"flint_knife", &"copper_spear": &"spear"}


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _begin(s: GameSession, kit: StringName) -> PlacementController:
	var p := s.player
	p.inventory.add_item(kit, 1)
	p.use_slot(p.inventory.first_slot_of(kit))
	p.placement.set_physics_process(false)
	return p.placement


func _confirm_at(s: GameSession, kit: StringName, offset: Vector3) -> BuildingPiece:
	var pc := _begin(s, kit)
	check(pc.active, "%s starts a placement" % kit)
	var at := s.world.ground_point(s.player.global_position.x + offset.x, s.player.global_position.z + offset.z)
	pc._xform = Transform3D(Basis(Vector3.UP, 0.7), at)
	pc.valid = true
	var completed: Array[Node] = []
	var note := func(n: Node) -> void: completed.append(n)
	Events.building_completed.connect(note)
	pc.confirm()
	Events.building_completed.disconnect(note)
	eq(completed.size(), 1, "%s announces one finished piece" % kit)
	return completed[0] as BuildingPiece if not completed.is_empty() else null


func test_kits_place_plain_pieces() -> void:
	for kit: StringName in KITS:
		var item := ItemDB.get_item(kit)
		check(item != null and item.place == KITS[kit], "%s places %s" % [kit, KITS[kit]])
		check(PlacementController.places_piece(KITS[kit]), "%s is a plain piece" % KITS[kit])
	for id: StringName in [&"campfire", &"bonfire", &"bed"]:
		check(not PlacementController.places_piece(id), "%s keeps its own structure" % id)
		eq(PlacementController.footprint(id), PlacementController.FOOTPRINTS[id], "%s keeps its footprint" % id)
	var bench := PlacementController.footprint(&"workbench")
	check(bench.x > 1.5 and bench.x < 2.1 and bench.z > 0.7 and bench.z < 1.1, "bench footprint %s" % bench)
	var rack := PlacementController.footprint(&"tanning_rack")
	check(rack.x > 1.3 and rack.y > 1.4 and rack.z < 0.9, "rack footprint %s" % rack)
	var kiln := PlacementController.footprint(&"kiln")
	check(kiln.x > 1.1 and kiln.x < 1.8 and kiln.z > 1.1 and kiln.z < 1.8, "kiln footprint %s" % kiln)


func test_dismantling_a_station_gains_nothing() -> void:
	for kit: StringName in KITS:
		var recipe := ItemDB.get_recipe(kit)
		check(recipe != null, "%s has a recipe" % kit)
		if recipe == null:
			continue
		var piece := BuildingPiece.new()
		piece.pre_setup({"piece": String(KITS[kit]), "kit": true})
		piece.built = true
		var back := piece.refund(0.5)
		for id: StringName in back:
			check(int(back[id]) < int(recipe.ingredients.get(id, 0)), "%s gives back less %s than the kit took" % [KITS[kit], id])
		piece.free()


func test_a_kit_becomes_a_built_piece_that_saves_and_dismantles() -> void:
	var s: GameSession = await _boot()
	var offset := Vector3(5, 0, 0)
	for kit: StringName in KITS:
		var piece := _confirm_at(s, kit, offset)
		offset.z += 4.0
		eq(s.player.inventory.count_of(kit), 0, "%s is spent" % kit)
		check(not s.player.placement.active, "the placement ends")
		check(piece != null, "%s stands" % KITS[kit])
		if piece == null:
			continue
		check(piece.built and piece.piece_id == KITS[kit], "%s is finished" % KITS[kit])
		check(ForestWorld.is_player_structure(piece.structure_id), "it is the player's own")
		near(piece.health, piece.max_health, 0.01, "it is whole")
		var saved: Dictionary = JSON.parse_string(JSON.stringify(piece.save_state()))
		var again := s.world.spawn_structure(&"piece", piece.global_transform.translated(Vector3(0, 0, 40)), saved) as BuildingPiece
		check(again.built and again.piece_id == KITS[kit], "%s comes back from a save" % KITS[kit])
		var offers: Array = piece.get_interactions(s.player).filter(func(o: Dictionary) -> bool: return o.op == &"dismantle")
		eq(offers.size(), 1, "it can be dismantled")
		piece.perform_interaction(s.player, &"alt_interact")
		check(piece.is_queued_for_deletion(), "it comes down")
		eq(s.player.inventory.count_of(kit), 0, "the kit does not come back")
	await _teardown(s)


func test_the_world_save_keeps_a_placed_station() -> void:
	var s: GameSession = await _boot()
	var piece := _confirm_at(s, &"workbench_kit", Vector3(5, 0, 0))
	var id := piece.structure_id
	s.world.day_night.day = 3   # past the opening: a save made during it goes on with it
	var save: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))
	await _teardown(s)
	Game.pending_save = save
	s = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	var loaded := s.world.get_piece(id)
	check(loaded != null and loaded.built and loaded.piece_id == &"workbench", "the bench is there after loading")
	check(s.get_node_or_null("FirstNight") == null, "loading does not start the first night again")
	check(not FirstNight.limits_lists(s.player), "a loaded game has open lists")
	await _teardown(s)


func test_an_unplaceable_spot_keeps_the_kit() -> void:
	var s: GameSession = await _boot()
	var pc := _begin(s, &"workbench_kit")
	pc.valid = false
	pc.confirm()
	eq(s.player.inventory.count_of(&"workbench_kit"), 1, "a refused spot spends nothing")
	pc.cancel()
	await _teardown(s)


func test_copper_tools_are_held_like_stone_ones() -> void:
	for id: StringName in COPPER:
		var stone: StringName = COPPER[id]
		check(HandModels.model_path(id) != "", "%s has a model" % id)
		for heavy: bool in [false, true]:
			eq(Player.move_for(id, heavy), Player.move_for(stone, heavy), "%s swings like %s" % [id, stone])
		eq(HandModels.profile(id).has_aim, HandModels.profile(stone).has_aim, "%s aims like %s" % [id, stone])
		check(HandModels.model_path(id) != HandModels.model_path(stone), "%s has a model of its own" % id)
		check(absf(HandModels.grip_curl(id)) < 35.0, "the fist closes round %s" % id)
		var held := HandModels.build(id)
		var metal := 0
		for mi: MeshInstance3D in held.get_node("Model").find_children("SM_*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(i) as BaseMaterial3D
				if mat != null and mat.metallic_texture != null:
					metal += 1
		check(metal > 0, "%s has a copper striking part" % id)
		held.free()


func test_a_copper_spear_aims_and_flies() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	p.equip_id(&"stone_axe")
	p.inventory.add_item(&"copper_spear")
	p.equip_id(&"copper_spear")
	var press := InputEventAction.new()
	press.action = &"secondary_action"
	press.pressed = true
	p._unhandled_input(press)
	check(p.aiming, "the copper spear is raised to throw")
	p.throw_spear()
	check(p.inventory.hand == null, "it leaves the hand")
	var thrown: Array = s.world.pickups_root.get_children().filter(func(n: Node) -> bool:
		return n is ThrownSpear and (n as ThrownSpear).stack.id == &"copper_spear")
	eq(thrown.size(), 1, "a copper spear is in the air")
	p.inventory.add_item(&"fishing_spear")
	p.equip_id(&"fishing_spear")
	p.throw_spear()
	check(p.inventory.hand != null, "a fishing spear is still not thrown")
	await _teardown(s)
