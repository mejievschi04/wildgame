extends TestCase
## Digging and placing a block of ground with a shovel. Stone takes a pick (test_rock_break.gd).


func test_rocks_are_not_ground_tools() -> void:
	var rock: Dictionary = ItemDB.get_node_kind(&"rock")
	eq(str(rock.get("hit_tag", "")), "tool_pick", "a rock takes a pick, not a shovel")
	var loose: Dictionary = ItemDB.get_node_kind(&"loose_stone")
	check((loose.get("hand_yield", {}) as Dictionary).has("stone"), "a loose stone is still picked up by hand")
	for id: StringName in [&"stone", &"coal", &"copper", &"silver", &"gold", &"diamond"]:
		var data := ItemDB.get_item(id)
		check(data != null and GroundDig.action_for(data) == &"", "%s does not dig the ground" % id)
	check(GroundDig.action_for(null) == &"", "empty hands do not dig")
	check(GroundDig.action_for(ItemDB.get_item(&"shovel")) == &"dig", "the shovel digs")
	for id: StringName in [&"digging_stick", &"stone_pick", &"copper_pick"]:
		check(GroundDig.action_for(ItemDB.get_item(id)) == &"", "%s does not dig the ground" % id)
	var recipe := ItemDB.get_recipe(&"digging_stick")
	eq(int(recipe.ingredients[&"stick"]), 1, "a digging stick is one stick, sharpened")
	eq(recipe.ingredients.size(), 1, "and nothing else")
	eq(recipe.required_tag, &"tool_knife", "with a knife in hand")
	for kind: StringName in [&"coal_seam", &"copper_nugget", &"silver_flake", &"gold_nugget", &"diamond_crystal"]:
		var cfg: Dictionary = ItemDB.get_node_kind(kind)
		check(cfg.has("hand_yield") and not cfg.has("hit_tag"), "%s is still picked up by hand" % kind)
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
	p.inventory.add_item(&"shovel")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"shovel"))
	var worn := p.inventory.hand.durability
	check(dig.dig_cell(cell), "took one scoop")
	var y1 := s.world.height_at(center.x, center.y)
	check(y1 < y0 - 0.03 and y1 > y0 - 0.45, "the scoop is a shallow bite, not a metre block")
	check(_mark(dig, "Hole"), "the scoop leaves a visible hole")
	eq(p.inventory.count_of(GroundDig.SOIL), 0, "the earth is thrown out, not put in the pack")
	check(GroundDig.in_hole(center.x, center.y), "nothing grows in the hole")
	var space := s.world.get_world_3d().direct_space_state
	await tree.physics_frame
	await tree.physics_frame
	var down := PhysicsRayQueryParameters3D.create(Vector3(center.x, y0 + 1.0, center.y), Vector3(center.x, y0 - 3.0, center.y), 1)
	var struck := space.intersect_ray(down)
	check(not struck.is_empty(), "there is ground under the hole")
	if not struck.is_empty():
		near((struck.position as Vector3).y, y1, 0.03, "one stands on the bottom of the hole")
	eq(p.inventory.count_of(&"stone"), stones, "digging the ground does not yield stone")
	eq(p.inventory.hand.durability, worn - 1, "the shovel wore")
	check(dig.dig_cell(cell), "took a second scoop")
	var y2 := s.world.height_at(center.x, center.y)
	check(y2 < y1 - 0.03, "the hole got deeper")
	eq(p.inventory.count_of(GroundDig.SOIL), 0, "still no soil in the pack")
	check(not dig.place_cell(cell), "there is no soil to tip out")
	check(dig.place_at(center.x, center.y, true, true), "shovelled one scoop back")
	check(dig.place_at(center.x, center.y, true, true), "shovelled the second scoop back")
	near(s.world.height_at(center.x, center.y), y0, 0.04, "the hole is filled")
	check(not GroundDig.in_hole(center.x, center.y), "the grass may come back")
	check(not _mark(dig, "Hole"), "the filled hole is gone")
	p.inventory.add_item(GroundDig.SOIL)
	check(dig.place_cell(cell), "dumped a handful on open ground")
	var piled := s.world.height_at(center.x, center.y)
	eq(p.inventory.count_of(GroundDig.SOIL), 0, "the soil was spent")
	check(piled > y0 + 0.02 and piled < y0 + 0.45, "loose soil makes a low pile, not a block")
	check(_mark(dig, "Pile"), "the pile is loose ground")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(p.to_dict()))
	dig.load_state({})
	near(s.world.height_at(center.x, center.y), y0, 0.04, "clearing the dig restores the ground")
	p.from_dict(saved)
	near(s.world.height_at(center.x, center.y), piled, 0.04, "a saved pile comes back")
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
	var told: Array[String] = []
	var hear := func(text: String, _kind: StringName) -> void: told.append(text)
	p.look_target = null
	p.ray.force_raycast_update()
	Events.notify.connect(hear)
	check(not GroundDig.try_use(p), "the digging stick leaves the ground alone")
	Events.notify.disconnect(hear)
	near(s.world.height_at(at.x, at.y), y0, 0.02, "not a scoop went down")
	check(Loc.t("NEED_TOOL_DIG") in told, "and he is told what digs")
	p.inventory.add_item(&"shovel")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"shovel"))
	var before := _around(s.world, at)
	check(GroundDig.try_use(p), "the shovel digs the ground in front")
	check(_dropped(s.world, before), "a scoop in front went down")
	eq(p.inventory.count_of(GroundDig.SOIL), 0, "the click put no soil in the pack")
	var dug := _around(s.world, at)
	(s.world.get_node("GroundDig") as GroundDig)._cool = 0.0  # the next stroke
	p._crouching = true
	check(GroundDig.try_use(p), "crouched, the shovel fills the hole")
	p._crouching = false
	check(not _dropped(s.world, before) and not _dropped(s.world, dug), "the ground is back where it was")
	eq(p.inventory.count_of(&"stone"), 1, "the stone was not spent and no stone was mined")
	var rock := _rock()
	if rock:
		var stones := p.inventory.count_of(&"stone")
		check(not rock.on_hit(p, ItemDB.get_item(&"digging_stick")), "a digging stick does not break a rock")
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
	var samples: Array[Vector2] = [at]
	for i in 8:
		var a := TAU * float(i) / 8.0
		samples.append(at + Vector2(cos(a), sin(a)) * 0.45)
		samples.append(at + Vector2(cos(a), sin(a)) * 0.95)
	for p: Vector2 in samples:
		out[p] = world.height_at(p.x, p.y)
	return out


func _dropped(world: ForestWorld, before: Dictionary) -> bool:
	for key in before.keys():
		var p: Vector2 = key
		if world.height_at(p.x, p.y) < float(before[key]) - 0.02:
			return true
	return false


func _wet_point(world: ForestWorld) -> Vector2:
	for lk in ForestWorld.LAKES:
		var v := lk as Vector4
		if world.height_at(v.x, v.y) <= ForestWorld.WATER_LEVEL + 0.2:
			return Vector2(v.x, v.y)
	return Vector2.INF


func _mark(dig: GroundDig, kind: String) -> bool:
	var marks := dig.get_node("Marks")
	for child in marks.get_children():
		if String((child as Node).name) == kind:
			return true
	return false


func test_digging_turns_up_buried_ore() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var dig := s.world.get_node("GroundDig") as GroundDig
	p.inventory.add_item(&"shovel")
	p.inventory.equip_slot(p.inventory.first_slot_of(&"shovel"))
	for pocket: Dictionary in BuriedOre.valley_pockets():
		var id := StringName(pocket["id"])
		var x := float(pocket["x"])
		var z := float(pocket["z"])
		var y0 := s.world.height_at(x, z)
		check(y0 > ForestWorld.WATER_LEVEL + 0.35, "%s lies under dry ground" % id)
		check(not s.world.in_cave_cut(x, z, 1.0), "%s is not in a cave mouth" % id)
		var before := p.inventory.count_of(id)
		var bites := int(round(float(pocket["depth"]) / GroundDig.BITE))
		for i in bites - 1:
			check(dig.dig_at(x, z), "scoop %d toward %s" % [i + 1, id])
		eq(p.inventory.count_of(id), before, "%s is still in the ground" % id)
		check(dig.dig_at(x, z), "the scoop that reaches %s" % id)
		eq(p.inventory.count_of(id), before + int(pocket["count"]), "the shovel turned up %s" % id)
		var hole := s.world.height_at(x, z)
		check(hole < y0 - 0.08, "%s left a hole" % id)
		check(hole > y0 - 1.7, "%s is a dug hole, not a quarried pit" % id)
	var coal := p.inventory.count_of(&"coal")
	var seam: Dictionary = BuriedOre.valley_pockets()[0]
	check(dig.dig_at(float(seam["x"]), float(seam["z"])), "the coal hole can go a little deeper")
	eq(p.inventory.count_of(&"coal"), coal, "the seam does not pay twice")
	await _teardown(s)


func test_many_holes() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var w := s.world
	var dig := w.get_node("GroundDig") as GroundDig
	var at := _open_ground(s)
	p.teleport_to(Vector3(at.x, w.height_at(at.x, at.y) + 0.2, at.y))
	await tree.physics_frame
	# a stick lying between three holes goes down with the ground, once
	var c := at + Vector2(6.0, 0.0)
	var lie := Transform3D(Basis(), Vector3(c.x, w.height_at(c.x, c.y), c.y))
	var stick: Node3D = null
	for n in tree.get_nodes_in_group("resource_node"):
		if n is ResourceNode and (n as ResourceNode).kind == &"sticks":
			stick = n
			break
	check(stick != null, "a stick to lay down")
	if stick:
		stick.global_transform = lie
	var spots: Array[Vector2] = [c + Vector2(1.6, 0.0), c + Vector2(-1.6, 0.0), c + Vector2(0.0, 1.7)]
	for q in spots:
		for i in 4:
			check(dig.dig_at(q.x, q.y), "a scoop")
	if stick:
		near(stick.global_position.y, w.height_at(c.x, c.y), 0.02, "the stick went down with the ground")
	var saved := dig.save_state()
	dig.load_state(saved)
	if stick:
		near(stick.global_position.y, w.height_at(c.x, c.y), 0.02, "loading does not push it down again")
	# the rim of a deep hole, and the second of two holes, are filled and not dug
	var rim := spots[0] + Vector2(0.75, 0.0)
	check(GroundDig.in_hole(rim.x, rim.y) and dig._dug_near(rim.x, rim.y), "the rim belongs to its hole")
	var a := at + Vector2(-6.0, 0.0)
	var b := a + Vector2(0.9, 0.0)
	check(dig.dig_at(a.x, a.y) and dig.dig_at(b.x, b.y), "two holes side by side")
	check(dig.place_at(a.x, a.y, true, true), "the first is filled")
	check(dig._dug_near(b.x - 0.3, b.y), "the second is still a hole")
	check(dig.place_at(b.x - 0.3, b.y, true, true), "and is filled too")
	check(not dig._dug_near(b.x, b.y), "nothing is left of it")
	# more holes than the terrain leaves out at once: the nearest ones are open
	var rows: Array = []
	for i in GroundDig.SHOWN + 6:
		rows.append([at.x + i * 3.0, at.y, 0.25, 0.0])
	dig.load_state({"sites": rows})
	var open := func(x: float) -> bool:
		for h: Vector4 in w._terrain_mat.get_shader_parameter("dug"):
			if absf(h.x - x) < 0.01:
				return true
		return false
	check(open.call(at.x), "the hole beside him is open")
	var far := at.x + (GroundDig.SHOWN + 5) * 3.0
	p.teleport_to(Vector3(far, w.height_at(far, at.y) + 0.2, at.y))
	for i in 3:
		await tree.physics_frame
	check(open.call(far), "so is the last one once he walks there")
	# the first saves kept single bake steps, far apart
	var i0 := GroundDig.cell_of(at.x, at.y)
	var j0 := GroundDig.cell_of(at.x, at.y + 300.0)
	dig.load_state({"v": [[i0.y * ForestWorld.BAKE_N + i0.x, -1], [j0.y * ForestWorld.BAKE_N + j0.x, -1]]})
	for k in 2:
		await tree.physics_frame
	for cell: Vector2i in [i0, j0]:
		var x := -ForestWorld.HALF + cell.x * ForestWorld.BAKE_CELL + 0.01
		var z := -ForestWorld.HALF + cell.y * ForestWorld.BAKE_CELL + 0.01
		var y := w.height_at(x, z)
		var ray := PhysicsRayQueryParameters3D.create(Vector3(x, y + 0.7, z), Vector3(x, y - 3.0, z), 1)
		var hit := w.get_world_3d().direct_space_state.intersect_ray(ray)
		check(not hit.is_empty() and absf((hit.position as Vector3).y - y) < 0.05, "an old step is solid where it is seen")
	await _teardown(s)


func _rock() -> ResourceNode:
	for n in tree.get_nodes_in_group("resource_node"):
		if n is ResourceNode and (n as ResourceNode).kind == &"rock":
			return n
	return null
