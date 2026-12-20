extends TestCase
## Integration: boots a real GameSession headless and drives the Phase 1 loop through public APIs.

var session: GameSession


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 5:
		await tree.physics_frame
	return s


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func test_session_boots_and_player_stands() -> void:
	var s: GameSession = await _boot()
	for i in 60:
		await tree.physics_frame
	var p := s.player
	check(p.is_on_floor(), "player lands on terrain (y=%.2f)" % p.global_position.y)
	check(p.global_position.y > ForestWorld.WATER_LEVEL, "spawn is dry land")
	check(s.world.chapter != null and s.world.chapter.active_id() == "mq01", "he wakes into the first quest")
	check(p.stats.has_condition(&"bleeding"), "he wakes wounded")
	var camp := ForestWorld.SPAWN
	var at := Vector2(p.global_position.x, p.global_position.z)
	check(s.world.water_distance(at.x, at.y) < s.world.water_distance(camp.x, camp.y), "he wakes nearer the river than the camp")
	for kind: StringName in [&"stones", &"sticks"]:
		var found := false
		for pile: ResourceNode in tree.get_nodes_in_group("gather_pile"):
			if pile.kind != kind:
				continue
			var flat := Vector2(pile.global_position.x - camp.x, pile.global_position.z - camp.y)
			if flat.length() < 16.0:
				found = true
				break
		check(found, "starter %s is still at camp" % kind)
	# Sample both triangles off-grid on the bank, where the landform curves sharply.
	var z := ForestWorld.SPAWN.y
	for xz: Vector2 in [Vector2(s.world.river_x(z + 13) - 20, z + 13),
			Vector2(s.world.river_x(z + 17) - 17, z + 17)]:
		var top := Vector3(xz.x, 300.0, xz.y)
		var ray := PhysicsRayQueryParameters3D.create(top, Vector3(xz.x, -10.0, xz.y), 1)
		var hit := s.world.get_world_3d().direct_space_state.intersect_ray(ray)
		check(hit.get("collider") == s.world.get_node("TerrainBody"), "bank ray hits terrain")
		if not hit.is_empty():
			near(s.world.height_at(xz.x, xz.y), hit.position.y, 0.01, "placement matches terrain collision")
	var n := tree.get_nodes_in_group("resource_node").size()
	check(n > 400, "forest scattered (%d nodes)" % n)
	check("JOURNAL_START" in s.world.journal, "intro journal entry")
	await _teardown(s)


func test_wilderness_resources_survive_streaming() -> void:
	var s: GameSession = await _boot()
	var v := s.world.get_node("Vegetation") as Vegetation
	var region := Vector2(-2600, -2400)   # the Ancient Dense Forest
	s.player.global_position = s.world.ground_point(region.x, region.y) + Vector3.UP
	v._stream_near(region)
	await tree.physics_frame
	await tree.physics_frame
	var trunk: TreeNode
	var stone: ResourceNode
	for n: ResourceNode in tree.get_nodes_in_group("resource_node"):
		if not n.node_id.begins_with("region_"):
			continue
		if n is TreeNode:
			trunk = n
		elif n.kind == &"stones":
			stone = n
	check(trunk != null and stone != null, "harvestable trees and stones outside the starter valley")
	if trunk and stone:
		var id := trunk.node_id
		var stone_id := stone.node_id
		var pos := trunk.global_position + Vector3.UP
		var ray := PhysicsRayQueryParameters3D.create(pos + Vector3.RIGHT * 0.8, pos, 1)
		var hit := s.world.get_world_3d().direct_space_state.intersect_ray(ray)
		check(hit.get("collider") == trunk, "wilderness trunk blocks the player's collision layer")
		for i in trunk.fell_hits:
			trunk.on_hit(s.player, ItemDB.get_item(&"stone_axe"))
		check(trunk.stage == TreeNode.Stage.FALLING, "wilderness tree can be felled")
		trunk.complete_fall()
		stone.perform_interaction(s.player, &"interact")
		v._stream_near(ForestWorld.SPAWN)
		var saved := s.world.collect_save()
		v._stream_near(region)
		check(s.world.get_node_by_save_id(id) == trunk and trunk.stage == TreeNode.Stage.FALLEN, "felled tree persists on return")
		await _teardown(s)
		s = await _boot()
		s.world.apply_save(saved)
		check(s.world.collect_save().nodes.has(id), "saving before revisiting preserves distant progress")
		v = s.world.get_node("Vegetation")
		v._stream_near(region)
		var loaded := s.world.get_node_by_save_id(id) as TreeNode
		var pile := s.world.get_node_by_save_id(stone_id) as ResourceNode
		check(loaded != null and loaded.stage == TreeNode.Stage.FALLEN, "distant felled tree restored")
		check(pile != null and pile.remaining == pile.capacity - 1, "distant gathering restored")
	await _teardown(s)


func test_generated_stones_and_grass_can_be_harvested() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var v := w.get_node("Vegetation") as Vegetation
	var stone: ResourceNode
	var grass: ResourceNode
	var boulder: ResourceNode
	var here := s.player.global_position
	for n: ResourceNode in tree.get_nodes_in_group("scattered_resource"):
		if not n.node_id.begins_with("region_"):
			continue
		if n.global_position.distance_to(here) > 70.0:
			continue
		match n.kind:
			&"loose_stone": stone = n
			&"wild_grass": grass = n
			&"rock": boulder = n
	check(stone != null and grass != null and boulder != null, "chunks contain harvestable stones, grass and boulders")
	check(not w.meadow_grass.is_in_group("interactable"), "meadow grass is decorative")
	if stone and grass and boulder:
		var stone_id := stone.node_id
		var grass_id := grass.node_id
		var grass_time := grass.regrow_seconds
		var stones_before := s.player.inventory.count_of(&"stone")
		var fiber_before := s.player.inventory.count_of(&"fiber")
		stone.perform_interaction(s.player, &"interact")
		grass.perform_interaction(s.player, &"interact")
		eq(s.player.inventory.count_of(&"stone"), stones_before + 1, "a loose stone yields one stone")
		eq(s.player.inventory.count_of(&"fiber"), fiber_before + 1, "wild grass yields one fiber")
		eq(stone.remaining, 0, "loose stone is used up")
		eq(grass.remaining, 0, "tuft is cut")
		var mined := s.player.inventory.count_of(&"stone")
		check(boulder.get_interactions(s.player).is_empty(), "a boulder has no mining prompt")
		check(not boulder.on_hit(s.player, ItemDB.get_item(&"stone")), "a boulder is not mined with a stone")
		check(not boulder.on_hit(s.player, ItemDB.get_item(&"stone_axe")), "an axe does not extract stone")
		eq(boulder.remaining, boulder.capacity, "a boulder keeps its stone")
		eq(s.player.inventory.count_of(&"stone"), mined, "the boulder gives no stone")
		var back_at := Vector2(stone.global_position.x, stone.global_position.z)
		v._stream_near(back_at + Vector2(900, 0))
		var saved := w.collect_save()
		check(saved.nodes.has(stone_id) and saved.nodes.has(grass_id), "unloaded scatter state is saved")
		w.apply_save(saved)
		v._stream_near(back_at)
		var back := w.get_node_by_save_id(stone_id) as ResourceNode
		check(back != null, "loose stone returns after streaming")
		if back != null:
			eq(back.remaining, 0, "stone stays depleted")
		var restored := w.get_node_by_save_id(grass_id) as ResourceNode
		check(restored != null, "grass returns after streaming")
		if restored != null:
			eq(restored.remaining, 0, "grass depletion survives streaming and load")
			restored.simulate(grass_time)
			eq(restored.remaining, restored.capacity, "grass grows back")
	# A water surface obscures the normal ray, but the player can still target a stone below it.
	var origin := Vector3(0, 150, 0)
	var water := WaterBody.new()
	water.setup(2.0, origin.y)
	w.add_child(water)
	var mesh := BoxMesh.new()
	w.spawn_scattered_resource(w, "test_submerged_stone", &"loose_stone", mesh,
		Transform3D(Basis.IDENTITY, origin - Vector3.UP * 0.65))
	await tree.physics_frame
	await tree.physics_frame
	s.player.ray.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), origin + Vector3.UP * 0.6)
	s.player.ray.force_raycast_update()
	check(s.player.ray.get_collider() == water, "the normal ray hits water first")
	s.player._update_interaction(0.0)
	check(s.player.look_target == w.get_node_by_save_id("test_submerged_stone"), "the underwater stone gets the gather prompt")
	await _teardown(s)


func test_terrain_and_tree_textures() -> void:
	for suffix in ["albedo", "normal", "arm"]:
		var atlas := load("res://assets/textures/terrain/T_Terrain_%s.jpg" % suffix) as TextureLayered
		check(atlas != null and atlas.get_layered_type() == TextureLayered.LAYERED_TYPE_2D_ARRAY
			and atlas.get_layers() == 10, "ten terrain layers in %s" % suffix)
	for species: StringName in [&"spruce", &"pine", &"alder"]:
		for path: String in AssetLib.TREES[species]:
			var mesh := AssetLib.mesh(path)
			var bark := false
			var foliage := false
			for surface in mesh.get_surface_count():
				var mat := mesh.surface_get_material(surface)
				if mat is BaseMaterial3D:
					bark = bark or mat.albedo_texture != null
				elif mat is ShaderMaterial:
					# trees are tuned: bark gets the bark shader, leaves the foliage shader, both textured
					var textured: bool = mat.get_shader_parameter("albedo_tex") is Texture2D
					if (mat as ShaderMaterial).shader == AssetLib.BARK_SHADER:
						bark = bark or textured
					else:
						foliage = foliage or textured
			check(bark and foliage, "textured bark and foliage in %s" % path.get_file())


func test_world_generation_deterministic() -> void:
	var s1: GameSession = await _boot()
	var a: Vector3 = s1.world.get_node_by_save_id("tree_pine_050").global_position
	await _teardown(s1)
	var s2: GameSession = await _boot()
	var b: Vector3 = s2.world.get_node_by_save_id("tree_pine_050").global_position
	check(a.is_equal_approx(b), "same seed → same node positions")
	await _teardown(s2)


func test_core_loop_gather_craft_fire_cook() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var w := s.world
	# Gather by hand.
	var sticks: ResourceNode = w.get_node_by_save_id("sticks_000")
	sticks.perform_interaction(p, &"interact")
	eq(p.inventory.count_of(&"stick"), 2, "gathered sticks")
	var stones: ResourceNode = w.get_node_by_save_id("stones_000")
	for i in 3:
		stones.perform_interaction(p, &"interact")
	eq(stones.remaining, 0, "stone pile depleted")
	check(stones.get_interactions(p)[0].enabled == false, "depleted pile not interactable")
	# Tool-gated harvesting.
	var tree_node: TreeNode = w.get_node_by_save_id("tree_pine_000")
	check(not tree_node.on_hit(p, null), "cannot chop barehanded")
	p.inventory.add_item(&"fiber", 10)
	p.inventory.add_item(&"stone", 6)
	p.inventory.add_item(&"stick", 6)
	var res := Crafting.craft(ItemDB.get_recipe(&"stone_axe"), p.inventory, [])
	check(res.ok, "crafted axe")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"stone_axe"))
	var axe := p.inventory.hand.get_data()
	for i in tree_node.fell_hits:
		check(tree_node.on_hit(p, axe), "chop with axe")
	eq(tree_node.stage, TreeNode.Stage.FALLING, "tree starts falling after enough hits")
	tree_node.complete_fall()
	for i in TreeNode.LIMB_HITS:
		check(tree_node.on_hit(p, axe), "lop off the crown")
	check(tree_node.on_hit(p, axe), "buck the fallen trunk")
	var before := tree.get_nodes_in_group("pickup")
	for l: Node in before:
		if l is LogPiece:
			for i in LogPiece.SPLIT_HITS:
				l.on_hit(p, axe)  # the log rolls off the trunk; split it into billets
	for w2: Node in tree.get_nodes_in_group("pickup"):
		if not w2 in before and not w2 is LogPiece and (w2 as WorldPickup).stack.id == &"wood":
			w2.perform_interaction(p, &"interact")
	eq(p.inventory.count_of(&"wood"), LogPiece.SPLIT_BILLETS, "split log gives wood")
	# Campfire: place, fuel, ignite, warmth, cook.
	var fire: Campfire = w.spawn_structure(&"campfire", Transform3D(Basis(), p.global_position + Vector3(1.5, 0, 0)))
	fire.perform_interaction(p, &"interact")  # add fuel (stick)
	check(fire.fuel > 0.0 and not fire.lit, "fuel added, not lit yet")
	fire.perform_interaction(p, &"interact")  # ignite
	check(fire.lit, "fire lit")
	check("JOURNAL_FIRE" in w.journal, "fire journal entry")
	fire.simulate(Campfire.IGNITE_TIME + 1.0)  # a fresh fire catches before it gives its full heat
	check(w.get_warmth_at(p.global_position) > 10.0, "fire warms the player")
	check(&"campfire" in w.get_stations_near(p.global_position), "lit fire is a crafting station")
	p.inventory.add_item(&"meat_raw", 1)
	var cook_opt := fire.get_interactions(p).filter(func(o: Dictionary) -> bool: return o.get("op") == &"cook")
	check(not cook_opt.is_empty(), "cook option offered")
	fire.perform_interaction(p, cook_opt[0].action)
	fire.add_fuel(300.0)
	fire.simulate(45.0)
	fire.perform_interaction(p, &"interact")  # take cooked
	eq(p.inventory.count_of(&"meat_cooked"), 1, "meat cooked")
	fire.simulate(Campfire.MAX_FUEL + 10.0)
	check(not fire.lit, "fire burns out")
	fire.state = Campfire.FireState.EMBERS
	fire.ember_heat = 0.5
	check(&"campfire" in w.get_stations_near(p.global_position), "hot embers are still a crafting station")
	fire.ember_heat = 0.1
	check(not (&"campfire" in w.get_stations_near(p.global_position)), "cold embers are not a station")
	var rack: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis(), p.global_position), {"piece": "drying_rack"})
	rack.complete()
	check(&"drying_rack" in w.get_stations_near(p.global_position), "a built drying rack is a station")
	await _teardown(s)


func test_water_and_waterskin() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var water: WaterBody = s.world.get_node("Water")
	p.stats.thirst = 40.0
	water.perform_interaction(p, &"interact")
	check(p.stats.thirst > 50.0, "drinking restores hydration")
	p.inventory.add_item(&"waterskin_empty")
	water.perform_interaction(p, &"alt_interact")
	eq(p.inventory.count_of(&"waterskin_raw"), 1, "waterskin filled")
	var i := p.inventory.first_slot_of(&"waterskin_raw")
	p.consume_slot(i)
	eq(p.inventory.count_of(&"waterskin_empty"), 1, "container returned after drinking")
	await _teardown(s)


func test_sleep_skips_to_morning() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var w := s.world
	w.day_night.time_hours = 22.0
	var fire: Campfire = w.spawn_structure(&"campfire", Transform3D(Basis(), p.global_position + Vector3(1.2, 0, 0)))
	fire.add_fuel(Campfire.MAX_FUEL)
	fire.ignite()
	var bed: Node3D = w.spawn_structure(&"bed", Transform3D(Basis(), p.global_position + Vector3(-1.5, 0, 0)))
	check(p.can_sleep().ok, "can sleep when warm at night")
	p.sleep_at(bed)
	check(w.day_night.day == 2, "a new day started")
	check(w.day_night.time_hours >= 6.0 and w.day_night.time_hours < 7.0, "woke in the morning (%.2f)" % w.day_night.time_hours)
	check(p.stats.rest > 95.0, "rested")
	check(fire.fuel < Campfire.MAX_FUEL, "fire burned during the night")
	await _teardown(s)


func test_cold_blocks_sleep() -> void:
	var s: GameSession = await _boot()
	s.world.day_night.time_hours = 2.0
	check(s.world.structures_root.get_node_or_null("player_camp_fire") == null, "no fire is built at the start")
	check(not s.player.can_sleep().ok, "cannot sleep in the freezing night without fire")
	await _teardown(s)


func test_save_and_restore_world_state() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var w := s.world
	var bush: ResourceNode = w.get_node_by_save_id("bush_000")
	var berries := p.inventory.count_of(&"berries")
	var fiber := p.inventory.count_of(&"fiber")
	var fruit := bush.bears_fruit()
	bush.perform_interaction(p, &"interact")
	var picked := bush.remaining
	eq(picked, bush.capacity - 1, "a bush is picked by hand")
	check(bush._visual.visible, "picking leaves the bush standing")
	eq(p.inventory.count_of(&"fiber"), fiber + 1, "fiber from the bush")
	eq(p.inventory.count_of(&"berries"), berries + (1 if fruit else 0),
		"berries only from a bush that is carrying them")
	var shrub := ResourceNode.new()
	shrub.setup("test_shrub", &"shrub")
	check(not shrub.bears_fruit(), "a shrub carries no fruit")
	shrub.perform_interaction(p, &"interact")
	eq(shrub.remaining, shrub.capacity, "a shrub is not picked by hand")
	var berries_after := p.inventory.count_of(&"berries")
	check(shrub.on_hit(p, ItemDB.get_item(&"stone_axe")), "a shrub is cut with a blade")
	eq(shrub.remaining, 0, "the cut takes the whole shrub")
	eq(p.inventory.count_of(&"berries"), berries_after, "cutting a shrub gives no berries")
	check(shrub.get_interactions(p).is_empty(), "a cut shrub is not gathered")
	shrub.free()
	var wild := ResourceNode.new()
	wild.setup("test_bush_cut", &"bush")
	var sticks := p.inventory.count_of(&"stick")
	check(not wild.on_hit(p, null), "a bush is not cut bare-handed")
	check(wild.on_hit(p, ItemDB.get_item(&"stone_axe")), "a bush is cut down with a blade")
	check(wild._cut and wild.remaining == 0, "the cut bush is gone")
	eq(p.inventory.count_of(&"stick"), sticks + 1, "its stems give a stick")
	check(not wild.on_hit(p, ItemDB.get_item(&"stone_axe")), "a cut bush cannot be cut again")
	wild.simulate(wild.regrow_seconds + 1.0)
	check(not wild._cut and wild.remaining == wild.capacity, "a cut bush grows back")
	wild.free()
	w.spawn_structure(&"campfire", Transform3D(Basis(), p.global_position + Vector3(2, 0, 0)), {"fuel": 120.0, "lit": true})
	w.spawn_pickup(ItemStack.new(&"flint", 3), p.global_position + Vector3(0, 1, 2))
	w.day_night.time_hours = 18.25
	p.stats.hunger = 42.0
	p.inventory.add_item(&"flint_knife")
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))  # through JSON like real saves
	await _teardown(s)

	Game.pending_save = data
	var s2: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s2)
	for i in 3:
		await tree.physics_frame
	var bush2: ResourceNode = s2.world.get_node_by_save_id("bush_000")
	eq(bush2.remaining, picked, "a picked bush stays picked")
	near(s2.world.day_night.time_hours, 18.25, 0.05, "time restored")
	near(s2.player.stats.hunger, 42.0, 0.5, "stats restored")
	eq(s2.player.inventory.count_of(&"flint_knife"), 1, "inventory restored")
	var fires := tree.get_nodes_in_group("campfire").filter(func(n: Campfire) -> bool: return n.structure_id.begins_with("s_"))
	check(fires.size() == 1 and (fires[0] as Campfire).lit, "lit campfire restored")
	eq(tree.get_nodes_in_group("pickup").size(), 1, "pickup restored")
	await _teardown(s2)


func _region_flint() -> Array[ResourceNode]:
	var out: Array[ResourceNode] = []
	for n: ResourceNode in tree.get_nodes_in_group("resource_node"):
		if n.kind == &"flint" and n.node_id.begins_with("region_") and not n.is_queued_for_deletion():
			out.append(n)
	return out


func test_start_valley_flint_lies_on_the_river_bank() -> void:
	var s: GameSession = await _boot()
	var found := 0
	var near_camp := 0
	for n: ResourceNode in tree.get_nodes_in_group("resource_node"):
		if n.kind != &"flint" or n.is_queued_for_deletion():
			continue
		var flat := Vector2(n.global_position.x, n.global_position.z)
		if flat.distance_to(ForestWorld.SPAWN) > 240.0:
			continue
		found += 1
		check(s.world.height_at(flat.x, flat.y) >= 0.6, "valley flint sits on dry ground")
		check(s.world.river_distance(flat.x, flat.y) < 36.0, "valley flint stays by the river")
		if flat.distance_to(ForestWorld.SPAWN) < 160.0:
			near_camp += 1
	check(found >= 8, "the start valley river bank has flint veins (%d)" % found)
	check(near_camp >= 2, "flint is on the bank east of the camp (%d)" % near_camp)
	await _teardown(s)


func test_flint_beyond_the_start_valley() -> void:
	var s: GameSession = await _boot()
	var v := s.world.get_node("Vegetation") as Vegetation
	var kharum: Vector2 = ForestWorld.REGIONS[&"kharum"] + Vector2(-160, 95)
	s.player.global_position = s.world.ground_point(kharum.x, kharum.y) + Vector3.UP
	v._stream_near(kharum)
	await tree.physics_frame
	var mountain := _region_flint().size()
	check(mountain >= 3, "the Stone Spine has flint outcrops (%d)" % mountain)
	var z := -1800.0   # the main river in the North Pass valley (it runs through the lake further south)
	var bank := Vector2(s.world.river_x(z) - 12.0, z)
	s.player.global_position = s.world.ground_point(bank.x, bank.y) + Vector3.UP
	v._stream_near(bank)
	await tree.physics_frame
	var near_river := 0
	for n in _region_flint():
		if n.global_position.distance_to(s.player.global_position) < 200.0 \
				and s.world.river_distance(n.global_position.x, n.global_position.z) < 25.0:
			near_river += 1
	check(near_river >= 1, "flint on the far river banks (%d)" % near_river)
	await _teardown(s)


func test_flint_regrows_and_boulders_are_not_mined() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var hammer := ItemDB.get_item(&"stone_axe")
	var flint := ResourceNode.new()
	flint.setup("test_flint", &"flint")
	s.world.add_child(flint)
	for i in flint.capacity:
		flint.on_hit(p, hammer)
	check(flint.remaining == 0, "flint outcrop worked out")
	flint.simulate(float(ItemDB.get_node_kind(&"flint").regrow) + 1.0)
	check(flint.remaining == flint.capacity, "flint outcrop regrows")
	var rock := ResourceNode.new()
	rock.setup("test_rock", &"rock")
	s.world.add_child(rock)
	var stones := p.inventory.count_of(&"stone")
	var flints := p.inventory.count_of(&"flint")
	check(not rock.on_hit(p, hammer), "a rock outcrop is not a stone mine")
	eq(p.inventory.count_of(&"stone"), stones, "the outcrop gives no stone")
	eq(p.inventory.count_of(&"flint"), flints, "the outcrop gives no flint")
	eq(rock.remaining, rock.capacity, "the outcrop is not chipped")
	check(not ItemDB.get_node_kind(&"rock").has("hit_yield"), "rock has no extraction yield")
	await _teardown(s)


## The coast, mountain regions, connected rivers and occupied settlements share the map's geometry.
func test_relief_creeks_and_fords() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	# the C3 world: no sea, a ring of mountains closes it; the three clans and the ruins in their own lands
	check(not w.has_node("SouthwestSea"), "no sea on the C3 world")
	for edge: Vector2 in [Vector2(0, -3950), Vector2(3950, 0), Vector2(0, 3950), Vector2(-3950, 0)]:
		check(w.height_at(edge.x, edge.y) > 80.0, "mountains close the world at %s (%.0f m)" % [edge, w.height_at(edge.x, edge.y)])
	var frosttusk := Camps.site(Camps.REGIONAL_BASES["north"])
	var skyrang := Camps.site(Camps.REGIONAL_BASES["kharum"])
	var bloodleaf := Camps.site(Camps.REGIONAL_BASES["varkai"])
	var arun := Camps.site(Camps.RUINS["aruun"])
	check(frosttusk.y < -1500.0 and frosttusk.y > -ForestWorld.PLAYABLE_Z, "Frosttusk stands in the north of the playable valley")
	check(skyrang.x > 2000.0 and ForestWorld.steppe_at(skyrang.x, skyrang.y) > 0.5, "Skyrang in the eastern steppe")
	check(bloodleaf.x > 0.0 and bloodleaf.y > 0.0 and ForestWorld.jungle_at(bloodleaf.x, bloodleaf.y) > 0.5, "Bloodleaf in the south-eastern jungle")
	check(arun.x < 0.0 and arun.y > 0.0 and ForestWorld.sand_at(arun.x, arun.y) > 0.5, "the Ruins of Arun in their sandy south-western basin")
	check(ForestWorld.SPAWN.x < -2500.0, "the player starts in the western valley")
	# creeks
	check(w.creeks.size() >= 3, "creeks traced (%d)" % w.creeks.size())
	var dry := 0
	var samples := 0
	for pts: PackedVector3Array in w.creeks:
		for i in pts.size() - 1:
			check(pts[i + 1].y <= pts[i].y + 0.001, "creek water only flows downhill")
			if i % 3 == 0:
				samples += 1
				if w.height_at(pts[i].x, pts[i].z) >= pts[i].y:
					dry += 1
		var mouth := pts[pts.size() - 1]
		check(mouth.y < 0.01 or w.creek_level_at(mouth.x, mouth.z) <= mouth.y + 0.5, "creek ends in other water")
	check(dry <= samples / 20, "creek beds hold water (%d of %d dry)" % [dry, samples])
	var creek_water := 0
	for c in w.get_children():
		if c is WaterBody and String(c.name).begins_with("Creek"):
			creek_water += 1
	check(creek_water > 50, "creeks are drinkable (%d water volumes)" % creek_water)
	var mid := w.creeks[0][w.creeks[0].size() / 2]
	check(w.creek_distance(mid.x, mid.z) < 1.0 and w.water_distance(mid.x, mid.z) < 8.0, "water_distance sees creeks")
	var narrow := 0
	var probes := 0
	for pts: PackedVector3Array in w.creeks:
		for i in range(2, pts.size() - 3, 4):
			var t := Vector2(pts[i + 1].x - pts[i - 1].x, pts[i + 1].z - pts[i - 1].z).normalized()
			var side := Vector2(t.y, -t.x) * 9.0
			probes += 1
			if w.height_at(pts[i].x + side.x, pts[i].z + side.y) > pts[i].y and w.height_at(pts[i].x - side.x, pts[i].z - side.y) > pts[i].y:
				narrow += 1
	check(narrow >= probes * 9 / 10, "creeks are narrow: dry ground 9 m from the centre (%d of %d)" % [narrow, probes])
	check(absf(w.creek_level_at(mid.x, mid.z) - mid.y) < 0.5, "creek level query")
	# the rivers hold water along their whole course; the Great Freshwater Lake is water
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		var pts: Array = river.points
		for k in range(1, pts.size() - 1):
			var z := lerpf(float(pts[k][0]), float(pts[k + 1][0]), 0.5)
			check(w.height_at(ForestWorld.Layout.river_x(river, z), z) < ForestWorld.WATER_LEVEL,
				"%s holds water at z %.0f" % [river.name, z])
	var lake: Vector4 = ForestWorld.LAKES[0]
	check(w.height_at(lake.x, lake.y) < -1.0, "the lake is deep in the middle")
	await _teardown(s)


func test_waterfalls_feed_the_rivers() -> void:
	var s := await _boot()
	var w := s.world
	eq(w.waterfalls.size(), ForestWorld.Layout.data.rivers.size(), "one spring per river")
	for wf: Waterfall in w.waterfalls + [w.crossing_falls]:
		var feeder := w.creeks[wf.upper_index]
		var outlet := w.creeks[wf.lower_index]
		check(feeder[0].distance_to(wf.lip) > 250.0, "long upstream valley at %s" % wf.name)
		check(not wf.has_node("Outcrop"), "cliff belongs to the terrain")
		for reach: PackedVector3Array in [feeder, outlet]:
			for i in range(1, reach.size() - 1):
				for step in 4:
					var p := reach[i].lerp(reach[i + 1], step * 0.25)
					check(w.height_at(p.x, p.z) < p.y, "open channel at %s %s" % [wf.name, p])
		check(outlet[-1].y == ForestWorld.WATER_LEVEL and w.height_at(outlet[-1].x, outlet[-1].z) < 0.0,
				"outlet joins the main river at %s" % wf.name)
		var fall: PackedVector3Array = wf.get_node("Fall").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var previous := INF
		for i in feeder.size():
			check(feeder[i].y <= previous + 0.01, "feeder runs downhill at %s" % wf.name)
			previous = feeder[i].y
		var surface := w.get_node("Creek%d_Surface" % wf.upper_index) as MeshInstance3D
		var vertices: PackedVector3Array = surface.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var mouth := (vertices[-1] + vertices[-2]) * 0.5
		var start := (fall[0] + fall[1]) * 0.5
		check(mouth.distance_to(start) < 0.01, "feeder joins the lip at %s" % wf.name)
		var impact := (fall[-4] + fall[-1]) * 0.5
		check(Vector2(impact.x, impact.z).distance_to(Vector2(wf.foot.x, wf.foot.z)) < 0.01,
				"spray and falling water meet at %s" % wf.name)
		check(w.height_at(impact.x, impact.z) < impact.y and impact.y < ForestWorld.WATER_LEVEL,
				"fall enters the plunge pool at %s" % wf.name)
	await _teardown(s)


## Every river runs in its own bed from the waterfall that feeds it: the bed under the river's line stays below the
## water from the plunge pool on, for hundreds of metres and across terrain chunks (TerrainLod draws ~66 m chunks),
## with no buried stretch. One river per waterfall; each one is checked, not just the first.
func test_rivers_run_on_from_every_waterfall() -> void:
	var s := await _boot()
	var w := s.world
	var rivers: Array = ForestWorld.Layout.data.rivers
	check(rivers.size() >= 2, "more than one river (and waterfall) to check")
	for river: Dictionary in rivers:
		var z0 := float(river.points[0][0])
		var worst := -INF
		var worst_at := 0.0
		var along := 4.0
		while along <= 600.0:
			var z := z0 + along
			var y := w.height_at(ForestWorld.Layout.river_x(river, z), z)
			if y > worst:
				worst = y
				worst_at = along
			along += 2.0
		check(worst < ForestWorld.WATER_LEVEL - 0.5,
				"%s: bed under the water for 600 m below its fall (highest %.2f m at +%.0f m)" % [river.name, worst, worst_at])
	# the plunge pool sits in that same bed: the fall's foot is on the river, in water
	for wf in w.waterfalls:
		var ground := w.height_at(wf.foot.x, wf.foot.z)
		check(ground < ForestWorld.WATER_LEVEL - 0.5, "%s: plunge pool is open water (ground %.2f m)" % [wf.name, ground])
	await _teardown(s)


## Building the world twice gives the same ground and the same falls: the river-head cut is deterministic and
## running it again changes nothing (the bake is shared between the menu backdrop and every session of a run).
func test_river_heads_are_deterministic() -> void:
	var s := await _boot()
	var w := s.world
	var probe := PackedFloat32Array()
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		var z0 := float(river.points[0][0])
		for k in 40:
			var z := z0 - 30.0 + k * 5.0
			var cx := ForestWorld.Layout.river_x(river, maxf(z, z0))
			for off: float in [-30.0, -12.0, 0.0, 12.0, 30.0]:
				probe.append(w.height_at(cx + off, z))
	var feet: Array[Vector3] = []
	for wf in w.waterfalls:
		feet.append(wf.foot)
	ForestWorld._cut_river_heads()
	var i := 0
	var moved := 0
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		var z0 := float(river.points[0][0])
		for k in 40:
			var z := z0 - 30.0 + k * 5.0
			var cx := ForestWorld.Layout.river_x(river, maxf(z, z0))
			for off: float in [-30.0, -12.0, 0.0, 12.0, 30.0]:
				if absf(w.height_at(cx + off, z) - probe[i]) > 0.0001:
					moved += 1
				i += 1
	eq(moved, 0, "cutting the heads a second time changes no ground")
	var again := Waterfall.new()
	w.add_child(again)
	var river0: Dictionary = ForestWorld.Layout.data.rivers[0]
	again.build(w, ForestWorld._heads[river0.name])
	check(again.foot.distance_to(feet[0]) < 0.001 and again.lip.distance_to(w.waterfalls[0].lip) < 0.001,
			"a waterfall rebuilt from the same river lands on the same lip and foot")
	again.queue_free()
	await _teardown(s)


func test_river_bends_and_north_ridge() -> void:
	var s := await _boot()
	var w := s.world
	var x := -3149.0
	var z := -648.0
	var outer := w.height_at(x - 7, z)
	var shelf := w.height_at(x + 10, z)
	var fast := w.water_current(x - 7, z)
	var slow := w.water_current(x + 4, z)
	print("West bend: outer=", outer, " shelf=", shelf, " current=", fast, " / ", slow)
	check(outer < -2.5 and shelf > 0.0, "deep cut bank opposite an exposed gravel bar")
	check(fast.y > 1.5 and slow.y > 0 and slow.y < 0.8, "current follows the outside pool")
	check(w.height_at(-3126.8, -774.24) < -0.5, "valley brook outlet remains open")
	var old := Vector3(x + 10, -0.75, z)
	check(is_equal_approx(w.restored_position(old, {}).y, shelf), "old position clears raised gravel")
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		var bend: ForestWorld.RiverBend = ForestWorld.bends[river.name]
		for row in range(-4000,4000,97):
			var axis := ForestWorld.Layout.river_x(river, row)
			for offset: float in [-64.0, -6.1, -5.9, 0.0, 5.9, 6.1, 64.0]:
				var point := Vector2(axis + offset, row)
				var mid := ((point / Vegetation.CHUNK).floor() + Vector2.ONE * 0.5) * Vegetation.CHUNK
				var candidates := w.rivers_near_square(mid, Vegetation.CHUNK * 0.5, 6.0)
				eq(w.distance_to_rivers(point.x, point.y, candidates) < 6.0, w.water_distance(point.x, point.y) < 6.0,
					"forest clearance agrees with full river search at %s" % point)
		var center := ForestWorld.Layout.river_x(river, bend.middle)
		check(w.height_at(center - 7, bend.middle) < -2.5, "%s has a deep pool" % river.name)
		check(w.height_at(center + 12, bend.middle) > 0, "%s has an exposed bar" % river.name)
		check(w.water_current(center - 7, bend.middle).y > w.water_current(center + 4, bend.middle).y + 0.9,
				"%s slows by the gravel" % river.name)
		for at in range(int(bend.middle - bend.span), int(bend.middle + bend.span) + 1):
			var cx := ForestWorld.Layout.river_x(river, at)
			check(w.height_at(cx, at) < -0.5, "open channel at z=%d" % at)
		var surface := w.get_node("%s_Surface" % river.name) as MeshInstance3D
		var arrays := surface.mesh.surface_get_arrays(0)
		var wakes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var peak := 0.0
		for uv in wakes:
			peak = maxf(peak, uv.y)
		check(peak > 0.8, "rock wakes reach the shader")
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var invalid := 0
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			if (vertices[indices[i+1]] - a).cross(vertices[indices[i+2]] - a).y >= 0:
				invalid += 1
		eq(invalid, 0, "%s has consistent winding at changes of resolution" % river.name)
	var summit := w.height_at(200, -3704)
	check(summit > 900, "northern summit above the old rounded ridge")
	var prior := Vector3(200, 777, -3704)
	check(is_equal_approx(w.restored_position(prior, {}).y, summit), "old saves clear the raised summit")
	var ray := PhysicsRayQueryParameters3D.create(Vector3(200, summit+5, -3704), Vector3(200, summit-5, -3704), 1)
	var hit := w.get_world_3d().direct_space_state.intersect_ray(ray)
	check(not hit.is_empty() and absf(hit.position.y - summit) < 0.03, "summit collision agrees with terrain")
	await _teardown(s)


## The terrain is drawn from the bake: full-resolution chunks around the camera over a coarse far mesh, and its
## collision (one heightmap) agrees with height_at() everywhere, near or far from the player.
func test_terrain_lod_and_collision() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var lod := w.terrain_lod
	check(lod != null and lod.far_mesh != null, "terrain has a far mesh")
	var p := s.player.global_position
	check(lod.is_full_resolution(p.x, p.z), "full-resolution terrain under the player")
	check(not lod.is_full_resolution(p.x + 1500.0, p.z), "coarse terrain far away")
	var space := w.get_world_3d().direct_space_state
	var r := RandomNumberGenerator.new()
	r.seed = 7
	var worst := 0.0
	for i in 200:
		var x := r.randf_range(-1950.0, 1950.0)
		var z := r.randf_range(-1950.0, 1950.0)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 400.0, z), Vector3(x, -50.0, z), 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or not (hit.collider as Node).is_in_group("terrain"):
			continue
		worst = maxf(worst, absf(hit.position.y - w.height_at(x, z)))
	check(worst < 0.02, "collision matches height_at (worst %.3f m)" % worst)
	# Reverse a one-chunk crossing. Reuse the old edge until its ground changes.
	var origin := lod._center
	var edge := origin - Vector2i(lod.RADIUS, 0)
	var previous: Mesh = lod._chunks[edge].mesh
	for target: Vector2i in [origin + Vector2i.RIGHT, origin]:
		lod._recenter(target)
		while not lod._queue.is_empty():
			lod._build_next()
		lod._finish_window()
		check(lod._recent.size() <= lod.CACHE_LIMIT, "terrain cache remains bounded")
	check(lod._chunks[edge].mesh == previous, "backtracking reuses the previous edge mesh")
	var cached: Vector2i = lod._recent.keys()[0]
	var center := (Vector2(cached) + Vector2.ONE * 0.5) * lod.CHUNK * ForestWorld.BAKE_CELL - Vector2.ONE * ForestWorld.HALF
	lod.rebuild_around(Vector3(center.x, 0, center.y))
	check(not lod._recent.has(cached), "local terrain edits invalidate cached meshes")
	# camp sites are cut flat into the bake
	for base: Dictionary in Camps.REGIONAL_BASES.values():
		var c := Camps.site(base)
		var lo := INF
		var hi := -INF
		for k in 8:
			var a := TAU * k / 8.0
			var h := w.height_at(c.x + cos(a) * 8.0, c.y + sin(a) * 8.0)
			lo = minf(lo, h)
			hi = maxf(hi, h)
		check(hi - lo < 0.6, "regional base at %s is level (%.2f m)" % [c, hi - lo])
	# walking away streams a new window in and the far mesh's hole follows it
	s.player.global_position = w.ground_point(p.x + 400.0, p.z) + Vector3.UP
	for i in 60:
		await tree.process_frame
	var cam := s.player.get_viewport().get_camera_3d()
	check(lod.is_full_resolution(cam.global_position.x, cam.global_position.z), "chunks stream in around the camera")
	var hole: Vector4 = lod.far_material.get_shader_parameter("hole")
	check(cam.global_position.x > hole.x and cam.global_position.x < hole.z, "the far mesh's hole follows the camera")
	await _teardown(s)


## Caves (world/cave/, baked by tools/gen_cave.py): every cave of world/cave/defs is under its hill, roofed, sheltered,
## dark deep in, opens onto open sky at its mouth, and no resource node grows inside one.
func test_caves() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var cs := w.cave_system
	check(cs != null and cs.caves.size() >= 3, "caves built (%d)" % (cs.caves.size() if cs else 0))
	if cs == null:
		await _teardown(s)
		return
	var space := w.get_world_3d().direct_space_state
	for cave: UndergroundCave in cs.caves:
		var mouth: Array = cave.meta.route[0]  # (a cave further than its unload distance from the camera goes again)
		s.player.global_position = Vector3(float(mouth[0]), w.height_at(float(mouth[0]), float(mouth[2])) + 1.0, float(mouth[2]))
		await tree.process_frame
		await tree.process_frame
		cave.load_now()
		await tree.physics_frame
		var inside := Vector3.INF
		for r: Dictionary in cave.rooms:
			var a: Array = r.aabb
			var c := Vector3((float(a[0]) + float(a[3])) * 0.5, float(a[1]) + 0.3, (float(a[2]) + float(a[5])) * 0.5)
			while c.y < float(a[4]):
				var f := cave.floor_at(c)
				if not is_nan(f):
					c.y = f + 1.2
					break
				c.y += 0.5
			if c.y < float(a[4]) and cave.in_cave_air(c) and cave.sky_at(c) < 0.05:
				inside = c
				break
		check(inside != Vector3.INF, "%s: a dark room deep in" % cave.def.id)
		if inside == Vector3.INF:
			continue
		var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(inside, inside + Vector3.UP * 60.0, 1))
		check(not up.is_empty(), "%s: a rock ceiling overhead" % cave.def.id)
		check(w.height_at(inside.x, inside.z) > inside.y + 2.0, "%s: from above, the hill stands over it" % cave.def.id)
		check(w.cave_at(inside) == cave, "%s: inside is inside" % cave.def.id)
		check(w.get_shelter_at(inside) >= 7.0, "%s: shelters from the weather" % cave.def.id)
		check(not cave.openings.is_empty(), "%s: has a way in" % cave.def.id)
		for o: Vector3 in cave.openings:  # (x, radius, z) of the hillside cut open over a mouth
			check(o.y >= 1.5, "%s: the mouth at (%.0f, %.0f) is wide enough to walk in (r %.1f)" % [cave.def.id, o.x, o.z, o.y])
	for n: Node in w.get_tree().get_nodes_in_group("resource_node"):
		if not w.is_ancestor_of(n):
			continue
		var p := (n as Node3D).global_position
		if w.cave_at(p + Vector3.UP) != null:
			check(String((n as Node).name).begins_with("region_cave") or String(n.get("save_id")).begins_with("region_cave"), "only the caves' own finds lie inside a cave (%s)" % n.name)
	await _teardown(s)


## The player is a Homo sapiens man: a body seen from inside (no head in the way), a full body casting the shadow,
## clips that follow the movement, and the right arm making way for a held item's own hand.
func test_player_body() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var body := p.body
	check(body != null and body.visible_model != null and body.shadow_model != null, "the player has a body")
	for i in 10:
		await tree.process_frame
	for i in 180:  # the session drops him from just above the ground: let him land before the clips are read
		if p.is_on_floor():
			break
		await tree.physics_frame
	var sk := body.visible_model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var trim := sk.get_node("BodyTrim") as PlayerBody.BodyTrim
	check(sk.find_bone("head") in trim.hidden, "no head in front of the camera")
	check(body.clip == "idle", "standing still: idle (%s)" % body.clip)
	for i in 4:
		p.velocity = -p.global_transform.basis.z * Player.WALK_SPEED
		body._physics_process(1.0 / 60.0)
	check(body.clip == "run", "walking forward moves the legs (%s)" % body.clip)
	p.velocity = Vector3.ZERO
	p._crouching = true
	body._physics_process(1.0 / 60.0)
	check(body.clip == "player_crouch_idle", "crouching (%s)" % body.clip)
	p._crouching = false
	p.inventory.add_item(&"stone_axe")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"stone_axe"))
	for i in 3:
		await tree.process_frame
	check(sk.find_bone("upperarm_r") in trim.hidden, "the held axe's hand replaces the body's right arm")
	check(not sk.find_bone("upperarm_l") in trim.hidden, "the left arm stays")
	await _teardown(s)


func test_world_map_fog_and_waypoint() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	check(MapData.explored(w.map_fog, ForestWorld.SPAWN.x, ForestWorld.SPAWN.y), "the start valley is on the map from the start")
	var red := Camps.site(Camps.REGIONAL_BASES["varkai"])
	check(not MapData.explored(w.map_fog, red.x, red.y), "the Bloodleaf clan's jungle is still unexplored")
	s.player.global_position = w.ground_point(600.0, 300.0) + Vector3.UP
	for i in 40:
		await tree.process_frame
	await tree.create_timer(0.6).timeout
	check(MapData.explored(w.map_fog, 600.0, 300.0), "walking somewhere reveals it on the map")
	w.waypoint = w.ground_point(250.0, 150.0)
	var img := w.get_map_image()
	check(img != null and img.get_width() >= 1600, "the painted map is ready")
	var uv := MapData.to_uv(w.river_x(0.0), 0.0)
	var river_px := img.get_pixel(clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1),
			clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1))
	var land_uv := MapData.to_uv(ForestWorld.SPAWN.x + 60.0, ForestWorld.SPAWN.y)   # the valley's meadow
	var land_px := img.get_pixel(clampi(int(land_uv.x * img.get_width()), 0, img.get_width() - 1),
			clampi(int(land_uv.y * img.get_height()), 0, img.get_height() - 1))
	check(river_px.b > river_px.r and land_px.r > land_px.b, "river and land are visually distinct")
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))
	await _teardown(s)
	Game.pending_save = data
	var s2: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s2)
	for i in 3:
		await tree.physics_frame
	check(MapData.explored(s2.world.map_fog, 600.0, 300.0), "explored land survives a save")
	check(s2.world.waypoint.distance_to(Vector3(250.0, s2.world.waypoint.y, 150.0)) < 0.1, "waypoint survives a save")
	s2.open_map()
	await tree.process_frame
	check(s2.map_screen.visible, "M opens the map")
	s2.map_screen.close()
	await _teardown(s2)


func test_map_shift_click_teleport() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	p.set_physics_process(false)
	var map := s.map_screen
	s.open_map()
	await tree.process_frame
	check(map._map_px().x > map._map_px().y, "the map opens in landscape format")
	check(map._uv_to_screen(Vector2.ZERO).is_zero_approx(), "northwest corner is visible")
	check(map._uv_to_screen(Vector2.ONE).is_equal_approx(map._view.size), "southeast corner is visible")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = map._view.size * Vector2(0.3, 0.7)
	var before := map._screen_to_uv(wheel.position)
	map._on_input(wheel)
	check(map._zoom > MapScreen.MIN_ZOOM and map._screen_to_uv(wheel.position).is_equal_approx(before),
			"zoom preserves the location under the cursor")
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	map._on_input(wheel)

	var site := Camps.site(Camps.REGIONAL_BASES["varkai"])
	var original := p.global_position
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = map._world_to_screen(site.x, site.y)
	click.pressed = true
	map._on_input(click)
	click.pressed = false
	map._on_input(click)
	eq(p.global_position, original, "ordinary map click keeps the player in place")
	near(s.world.waypoint.x, site.x, 0.01, "ordinary click still places a waypoint")

	p.velocity = Vector3(4.0, -30.0, -2.0)
	p._fall_speed = 30.0
	click.shift_pressed = true
	click.pressed = true
	map._on_input(click)
	click.pressed = false
	map._on_input(click)
	var at := Vector2(p.global_position.x, p.global_position.z)
	check(site.distance_to(at) <= 10.01, "Shift+click reaches the selected base")
	check(p.global_position.y >= s.world.height_at(at.x, at.y), "arrival is above ground")
	eq(p.velocity, Vector3.ZERO, "teleport clears momentum")
	near(p._fall_speed, 0.0, 0.01, "teleport clears pending fall damage")
	check(MapData.explored(s.world.map_fog, at.x, at.y), "arrival reveals the map")
	check(p.input_enabled, "teleport returns control to the player")
	await _teardown(s)


func test_map_signs_follow_the_world_and_the_fog() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var map := s.map_screen
	var ids := func() -> Array: return MapMarkers.collect(s.player).map(func(m: Dictionary) -> String: return m.id)
	check(not "varkai" in ids.call(), "an unseen clan is not on the map")
	check(not "aruun" in ids.call(), "nor are the unseen ruins")
	var red := Camps.site(Camps.REGIONAL_BASES["varkai"])
	w.reveal_map(red.x, red.y, MapData.REVEAL_RADIUS)
	check("varkai" in ids.call(), "a walked one is")
	var before: int = ids.call().size()
	var at := s.player.global_position + Vector3(4, 0, 4)
	w.spawn_structure(&"campfire", Transform3D(Basis(), w.ground_point(at.x, at.z)))
	eq(ids.call().size(), before + 1, "a fire the player lays appears")
	w.missions.take("fetch")
	check("errand_fetch" in ids.call(), "a taken errand is marked")
	w.missions.offer_side("sq01_lost_child")
	w.missions.take_side("sq01_lost_child")
	for m in MapMarkers.collect(s.player):
		check(m.name != "" and not String(m.name).begins_with("MAP_"), "%s has a name (%s)" % [m.id, m.name])
		check(Loc.has_key("MAP_LEGEND_" + String(m.kind).to_upper()), "legend word for %s" % m.kind)
		check(MapIcons.SVG.has(m.icon), "sign for %s" % m.icon)
		if m.id == "sq01_lost_child":
			var off: float = w.missions.side_place(m.id).distance_to(m.at)
			check(m.area > 0.0 and off > 20.0 and off < m.area, "a search shows the stretch of land, not the spot (%.0f m)" % off)

	s.open_map()
	for i in 600:
		if map._ground.material != null:
			break
		await tree.process_frame
	check(map._ground.material != null, "the ground is painted from the session's terrain")
	map.reset_view()
	var clan := map._find("varkai")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = map._world_to_screen(clan.at.x, clan.at.y)
	press.pressed = true
	map._on_input(press)
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(30, 0)
	map._on_input(move)
	press.pressed = false
	map._on_input(press)
	eq(map._selected, "", "a drag that starts on a sign does not pick it")
	eq(w.waypoint, Vector3.INF, "nor sets a waypoint")
	press.pressed = true
	map._on_input(press)
	press.pressed = false
	map._on_input(press)
	eq(map._selected, "varkai", "a click does")
	check(map._card.visible and map._card_name.text == clan.name and map._card_desc.text != "", "its name and words are shown")
	eq(w.waypoint, Vector3.INF, "picking leaves the waypoint alone")
	map._mark_selected()
	near(w.waypoint.x, red.x, 0.01, "the card's button marks it")
	map._zoom = 4.0
	map.centre_on_player()
	var here := map._world_to_screen(s.player.global_position.x, s.player.global_position.z)
	check(Rect2(Vector2.ZERO, map._view.size).has_point(here), "the player is in view after centring")
	map.reset_view()
	check(map._uv_to_screen(Vector2.ZERO).is_zero_approx(), "reset shows the whole valley")
	map.close()
	await _teardown(s)


func test_map_atlas_matches_the_ground() -> void:
	ForestWorld._load_bake()
	var canopy := Image.create(8, 8, false, Image.FORMAT_L8)
	var none: Array[PackedVector3Array] = []
	var images := MapAtlas.build(ForestWorld._bake, none, canopy)
	for p: Vector2 in [ForestWorld.SPAWN, ForestWorld.REGIONS[&"steppe"], ForestWorld.REGIONS[&"kharum"]]:
		var uv := ((p / ForestWorld.SIZE + Vector2(0.5, 0.5)) * (ForestWorld.BAKE_N - 1) + Vector2(0.5, 0.5)) / ForestWorld.BAKE_N
		var h: float = images.height.get_pixelv(Vector2i(uv * MapAtlas.RES)).r
		near(h, ForestWorld.bake_height(p.x, p.y), 5.0, "map height at %s" % p)
	var river: Dictionary = ForestWorld.Layout.data.rivers[0]
	var on := MapData.to_uv(ForestWorld.Layout.river_x(river, 500.0), 500.0) * MapAtlas.RES
	check(images.water.get_pixelv(Vector2i(on)).r > 0.9, "the river runs where the world has it")


func test_dry_twig_bushes_give_sticks_and_stand_out_of_the_grass() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var near: Array = []
	for n: Node in tree.get_nodes_in_group("resource_node"):
		if n is ResourceNode and (n as ResourceNode).kind == &"deadwood":
			if (n as Node3D).global_position.distance_to(p.global_position) < 15.0:
				near.append(n)
	check(near.size() >= 2, "dry twig bushes in sight of the start (%d)" % near.size())
	var bush: ResourceNode = near[0]
	var mi := bush.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	check(mi.get_aabb().size.y * mi.scale.y > 0.8, "taller than the meadow grass (%.2f m)" % (mi.get_aabb().size.y * mi.scale.y))
	var opts: Array = bush.get_interactions(p)
	check(opts[0].enabled and float(opts[0].hold) > 0.0, "a hold-to-gather action")
	for i in bush.capacity:
		bush.perform_interaction(p, &"interact")
	eq(p.inventory.count_of(&"stick"), 2 * bush.capacity, "two sticks per gather")
	eq(bush.remaining, 0, "picked bare")
	check(bush.get_interactions(p)[0].enabled == false, "nothing more to break off")
	await _teardown(s)


func test_landmarks_spread_across_the_wilds() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var placed: Array = w.landmarks.placed
	check(placed.size() > 100, "a landmark every few hundred metres (%d)" % placed.size())
	var kinds := {}
	for e: Array in placed:
		kinds[e[0]] = true
		var p: Vector3 = e[1]
		check(Vector2(p.x, p.z).distance_to(ForestWorld.SPAWN) > Landmarks.KEEP_CLEAR, "clear of the start")
		check(p.y > ForestWorld.WATER_LEVEL + 1.0 and w.water_distance(p.x, p.z) >= 25.0, "on dry ground away from water")
		for c: Vector2 in w._camp_sites:
			check(Vector2(p.x, p.z).distance_to(c) > Landmarks.KEEP_CLEAR, "clear of the clans' camps")
	eq(kinds.size(), Landmarks.KINDS.size(), "every kind appears somewhere")
	# nearest neighbour spacing: no clumps
	var close := 0
	for i in placed.size():
		for j in range(i + 1, placed.size()):
			if (placed[i][1] as Vector3).distance_to(placed[j][1]) < 60.0:
				close += 1
	check(close == 0, "no two landmarks within 60 m (%d)" % close)
	await _teardown(s)


func test_solid_stones_block_and_gravel_stays_soft() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	await tree.physics_frame
	await tree.physics_frame
	var space := p.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	var rock: ResourceNode = null
	var flint: ResourceNode = null
	var loose: ResourceNode = null
	var large_soft := 0
	for n in tree.get_nodes_in_group("resource_node"):
		if not n is ResourceNode:
			continue
		var r := n as ResourceNode
		if r.global_position.distance_to(p.global_position) > 90.0:
			continue
		if r.kind == &"rock" and rock == null:
			rock = r
		elif r.kind == &"flint" and flint == null:
			flint = r
		elif r.kind == &"loose_stone":
			if loose == null:
				loose = r
			var span := 0.0
			if r._scattered_mesh:
				span = maxf(r._scattered_bounds.size.x, r._scattered_bounds.size.z)
			if span >= 1.05:
				large_soft += 1
	check(rock != null and flint != null and loose != null, "near stones include rock, flint and gravel")
	eq(large_soft, 0, "no large boulder is left as walk-through gravel")
	if rock:
		eq(rock.collision_layer, 1, "rock is solid")
		check(rock._shape != null and not rock._shape.disabled, "rock shape is active")
		if rock._shape and rock._shape.shape is BoxShape3D:
			check((rock._shape.shape as BoxShape3D).size.length() > 0.3, "rock hull has size")
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = cap
		q.transform = Transform3D(Basis(), rock.global_position + Vector3(0, 0.9, 0))
		q.collision_mask = 1
		var hit_rock := false
		for h in space.intersect_shape(q, 16):
			if h.collider == rock:
				hit_rock = true
		check(hit_rock, "a capsule meets the rock")
	if flint:
		eq(flint.collision_layer, 1, "flint is solid")
		check(flint._shape != null and not flint._shape.disabled, "flint shape is active")
		var qf := PhysicsShapeQueryParameters3D.new()
		qf.shape = cap
		qf.transform = Transform3D(Basis(), flint.global_position + Vector3(0, 0.9, 0))
		qf.collision_mask = 1
		var hit_flint := false
		for h in space.intersect_shape(qf, 16):
			if h.collider == flint:
				hit_flint = true
		check(hit_flint, "a capsule meets the flint")
	if loose:
		eq(loose.collision_layer, 4, "loose stone stays soft")
		var ql := PhysicsShapeQueryParameters3D.new()
		ql.shape = cap
		ql.transform = Transform3D(Basis(), loose.global_position + Vector3(0, 0.9, 0))
		ql.collision_mask = 1
		var hit_loose := false
		for h in space.intersect_shape(ql, 16):
			if h.collider == loose:
				hit_loose = true
		check(not hit_loose, "a body walks through loose gravel")
	var veg := s.world.get_node("Vegetation") as Vegetation
	var outcrop: Vegetation.OutcropRocks = null
	for body in veg.find_children("Outcrops", "StaticBody3D", true, false):
		if body is Vegetation.OutcropRocks and (body as Vegetation.OutcropRocks).rock_count() > 0:
			outcrop = body
			break
	check(outcrop != null, "near chunks have solid outcrops")
	if outcrop:
		eq(outcrop.collision_layer, 1, "outcrop is solid")
		var hulls := 0
		for c in outcrop.get_children():
			if c is CollisionShape3D:
				var cs := c as CollisionShape3D
				check(not cs.disabled and cs.shape != null, "outcrop shape is active")
				if cs.shape is ConvexPolygonShape3D:
					check((cs.shape as ConvexPolygonShape3D).points.size() >= 4, "outcrop hull is present")
					hulls += 1
		check(hulls > 0, "outcrop has hulls")
	await _teardown(s)
