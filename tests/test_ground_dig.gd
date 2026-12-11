extends TestCase
## Digging and placing a block of ground. Rocks stay scenery; ore is not a digging tool.


func test_rocks_are_not_ground_tools() -> void:
	var rock: Dictionary = ItemDB.get_node_kind(&"rock")
	check(not rock.has("hit_tag") and not rock.has("hit_yield") and not rock.has("hit_bonus"),
		"a rock has nothing to mine")
	var loose: Dictionary = ItemDB.get_node_kind(&"loose_stone")
	check((loose.get("hand_yield", {}) as Dictionary).has("stone"), "a loose stone is still picked up by hand")
	for id: StringName in [&"stone", &"coal", &"copper", &"silver", &"gold", &"diamond"]:
		var data := ItemDB.get_item(id)
		check(data != null and GroundDig.action_for(data) == &"", "%s does not dig the ground" % id)
	check(GroundDig.action_for(null) == &"", "empty hands do not dig")
	check(GroundDig.action_for(ItemDB.get_item(&"digging_stick")) == &"dig", "the digging stick digs")
	GroundDig.ensure_items()
	var soil := ItemDB.get_item(GroundDig.SOIL)
	check(soil != null and GroundDig.action_for(soil) == &"place", "soil is placed back")
	eq(soil.display_name(), "Земля", "soil has a name")


func test_dig_and_place_a_block() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var dig := s.world.get_node("GroundDig") as GroundDig
	check(dig != null, "digging is on the world")
	p.input_enabled = true
	var at := _open_ground(s)
	p.teleport_to(Vector3(at.x, s.world.height_at(at.x, at.y) + 0.2, at.y))
	await tree.physics_frame
	var cell := GroundDig.cell_of(at.x + ForestWorld.BAKE_CELL * 2.0, at.y + ForestWorld.BAKE_CELL)
	var center := GroundDig.center_of(cell)
	var y0 := s.world.height_at(center.x, center.y)
	var stones := p.inventory.count_of(&"stone")
	p.inventory.add_item(&"digging_stick")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"digging_stick"))
	var worn := p.inventory.hand.durability
	check(dig.dig_cell(cell), "dug a block in front")
	near(s.world.height_at(center.x, center.y), y0 - GroundDig.STEP, 0.02, "the ground dropped one block")
	eq(p.inventory.count_of(GroundDig.SOIL), 1, "the block is soil in the pack")
	eq(p.inventory.count_of(&"stone"), stones, "digging the ground does not yield stone")
	eq(p.inventory.hand.durability, worn - 1, "the digging stick wore")
	check(dig.dig_cell(cell), "dug a second block")
	near(s.world.height_at(center.x, center.y), y0 - 2.0 * GroundDig.STEP, 0.02, "two blocks down")
	eq(p.inventory.count_of(GroundDig.SOIL), 2, "two soil")
	check(dig.place_cell(cell), "placed one back")
	check(dig.place_cell(cell), "placed the second back")
	near(s.world.height_at(center.x, center.y), y0, 0.02, "the ground is as it was")
	eq(p.inventory.count_of(GroundDig.SOIL), 0, "the soil was spent")
	p.inventory.add_item(GroundDig.SOIL)
	check(dig.place_cell(cell), "stacked a block on open ground")
	near(s.world.height_at(center.x, center.y), y0 + GroundDig.STEP, 0.02, "the stack stands one block up")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(p.to_dict()))
	dig.load_state({})
	near(s.world.height_at(center.x, center.y), y0, 0.02, "clearing the dig restores the ground")
	p.from_dict(saved)
	near(s.world.height_at(center.x, center.y), y0 + GroundDig.STEP, 0.02, "a saved dig comes back")
	var feet := GroundDig.cell_of(p.global_position.x, p.global_position.z)
	var feet_y := s.world.height_at(p.global_position.x, p.global_position.z)
	check(not dig.place_cell(feet), "soil is not placed inside the body")
	near(s.world.height_at(p.global_position.x, p.global_position.z), feet_y, 0.02, "the ground underfoot stayed")
	await _teardown(s)


func test_click_digs_only_the_ground() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	p.input_enabled = true
	var at := _open_ground(s)
	p.teleport_to(Vector3(at.x, s.world.height_at(at.x, at.y) + 0.2, at.y))
	p.head.rotation.x = deg_to_rad(-70.0)
	await tree.physics_frame
	await tree.physics_frame
	p.inventory.add_item(&"stone")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"stone"))
	var y0 := s.world.height_at(at.x, at.y)
	check(not GroundDig.try_use(p), "a stone in hand does not dig")
	near(s.world.height_at(at.x, at.y), y0, 0.02, "the ground ignored the stone")
	p.inventory.add_item(&"digging_stick")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"digging_stick"))
	var before := _around(s.world, at)
	check(GroundDig.try_use(p), "the digging stick digs the ground in front")
	check(_dropped(s.world, before), "a block in front went down")
	eq(p.inventory.count_of(GroundDig.SOIL), 1, "the click put soil in the pack")
	eq(p.inventory.count_of(&"stone"), 1, "the stone was not spent and no stone was mined")
	var rock := _rock()
	if rock:
		var stones := p.inventory.count_of(&"stone")
		check(not rock.on_hit(p, ItemDB.get_item(&"digging_stick")), "a rock takes no swing")
		eq(p.inventory.count_of(&"stone"), stones, "the rock gave no stone")
	var wet := _wet_point(s.world)
	check(wet != Vector2.INF, "the world has water to refuse")
	if wet != Vector2.INF:
		var soaked := GroundDig.cell_of(wet.x, wet.y)
		var dig := s.world.get_node("GroundDig") as GroundDig
		check(not dig.dig_cell(soaked), "water is not dug")
	var spot := s.world.ground_point(at.x + 8.0, at.y - 6.0)
	s.world.spawn_structure(&"campfire", Transform3D(Basis(), spot))
	var under := GroundDig.cell_of(spot.x, spot.z)
	var dig2 := s.world.get_node("GroundDig") as GroundDig
	check(not dig2.dig_cell(under), "a campfire's ground is left alone")
	await _teardown(s)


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


func _open_ground(s: GameSession) -> Vector2:
	var origin := Vector2(s.player.global_position.x, s.player.global_position.z)
	for i in range(2, 18):
		var at := origin + Vector2(float(i) * 5.0, float(i) * 2.0)
		var y := s.world.height_at(at.x, at.y)
		if y <= ForestWorld.WATER_LEVEL + 0.6:
			continue
		if s.world.in_cave_cut(at.x, at.y, 2.0):
			continue
		if s.world.submersion_depth(Vector3(at.x, y + 0.4, at.y)) > 0.05:
			continue
		return at
	return origin + Vector2(12.0, 8.0)


func _around(world: ForestWorld, at: Vector2) -> Dictionary:
	var out := {}
	var base := GroundDig.cell_of(at.x, at.y)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var c: Vector2i = base + Vector2i(dx, dz)
			var ctr := GroundDig.center_of(c)
			out[c] = world.height_at(ctr.x, ctr.y)
	return out


func _dropped(world: ForestWorld, before: Dictionary) -> bool:
	for c: Vector2i in before.keys():
		var ctr := GroundDig.center_of(c)
		if world.height_at(ctr.x, ctr.y) < float(before[c]) - 0.5:
			return true
	return false


func _wet_point(world: ForestWorld) -> Vector2:
	for lk in ForestWorld.LAKES:
		var v := lk as Vector4
		if world.height_at(v.x, v.y) <= ForestWorld.WATER_LEVEL + 0.2:
			return Vector2(v.x, v.y)
	return Vector2.INF


func _rock() -> ResourceNode:
	for n in tree.get_nodes_in_group("resource_node"):
		if n is ResourceNode and (n as ResourceNode).kind == &"rock":
			return n
	return null
