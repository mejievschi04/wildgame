extends TestCase
## Building system: sockets, staged delivery, support/collapse, refunds, shelter, storage, persistence.


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	return s


## Stands in for the player's shoulder (Player: carried_logs, can_carry_log, pick_up_log, take_carried_logs).
class LogCarrier extends Node3D:
	var inventory := Inventory.new(24)
	var carried_logs := 0

	func can_carry_log() -> bool:
		return carried_logs < 2

	func pick_up_log(l: LogPiece) -> bool:
		if not can_carry_log():
			return false
		carried_logs += 1
		l.queue_free()
		return true

	func take_carried_logs(n: int) -> int:
		var k := mini(n, carried_logs)
		carried_logs -= k
		return k

	func give_item(id: StringName, count: int, _durability: int = -1) -> void:
		inventory.add_item(id, count)


func _logs_near(at: Vector3, radius: float) -> Array:
	return tree.get_nodes_in_group("pickup").filter(func(n: Node) -> bool:
		return n is LogPiece and not n.is_queued_for_deletion() and (n as Node3D).global_position.distance_to(at) < radius)


func _teardown(s: GameSession) -> void:
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Flat spot a few metres from the player, foundation base at terrain height.
func _foundation(s: GameSession, offset: Vector3 = Vector3(4, 0, 4), built: bool = true) -> BuildingPiece:
	var w := s.world
	var pos := s.player.global_position + offset
	var y := w.height_at(pos.x, pos.z) - 0.05
	var f: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis(), Vector3(pos.x, y, pos.z)), {"piece": "foundation"})
	if built:
		f.complete()
	return f


## Player-built pieces only (camps, regional bases and the starting camp bring their own).
func _mine() -> Array:
	return tree.get_nodes_in_group("building").filter(func(n: Node) -> bool:
		var id := String(n.name)
		return not id.begins_with("camp_") and not id.begins_with("base_") \
			and not id.begins_with("player_camp_") and not id.begins_with("city_"))


func _place(s: GameSession, id: StringName, mode: String, near: Vector3, pick: int = 0) -> BuildingPiece:
	var bc := s.player.build
	bc.piece_id = id
	bc.def = ItemDB.get_piece(id)
	var sockets := bc.find_sockets(mode, near)
	var sock: Dictionary = sockets[pick]
	var p: BuildingPiece = s.world.spawn_structure(&"piece", sock.xform, {"piece": String(id), "on": sock.supports})
	p.complete()
	return p


func test_piece_data_and_translations() -> void:
	check(ItemDB.pieces.size() >= 10, "pieces loaded")
	for id: StringName in ItemDB.piece_order:
		check(Loc.has_key("BUILD_%s" % String(id).to_upper()), "name for %s" % id)
		check(Loc.has_key("BUILD_%s_DESC" % String(id).to_upper()), "desc for %s" % id)
		check(not ItemDB.piece_cost(id).is_empty(), "cost for %s" % id)


func test_staged_delivery() -> void:
	var s: GameSession = await _boot()
	var p := LogCarrier.new()
	var f := _foundation(s, Vector3(4, 0, 4), false)
	check(not f.built and f.collision_layer == 4, "blueprint is soft (walk-through)")
	var opts := f.get_interactions(p)
	check(not opts[0].enabled, "needs a hammer tool to build")
	p.inventory.add_item(&"stone", 1)
	p.inventory.add_item(&"stick", 2)
	check(f.get_interactions(p)[0].enabled and f.get_interactions(p)[0].op == &"deliver", "can deliver with tool + some material")
	f.perform_interaction(p, &"interact")
	check(not f.built, "partial delivery keeps blueprint")
	eq(int(f.delivered.get(&"stick", 0)), 2, "sticks delivered")
	eq(p.inventory.count_of(&"stick"), 0, "sticks taken from inventory")
	p.inventory.add_item(&"stick", 5)
	p.inventory.add_item(&"log", 3)
	f.perform_interaction(p, &"interact")
	eq(p.inventory.count_of(&"stick"), 3, "only the missing sticks consumed")
	eq(p.inventory.count_of(&"log"), 3, "a log in the pack is never taken by a blueprint")
	eq(int(f.delivered.get(&"log", 0)), 0, "no log delivered from the pack")
	var need: Dictionary = f.get_interactions(p)[0]
	check(not f.built and not need.enabled and need.text == Loc.t("ACT_NEED_LOGS", {"n": 3}), "asks for carried logs: %s" % need.text)
	p.carried_logs = 2
	var lay: Dictionary = f.get_interactions(p)[0]
	check(lay.enabled and lay.op == &"place_log" and lay.text == Loc.t("ACT_PLACE_LOG", {"n": 0, "m": 3}), "lays a carried log in")
	f.perform_interaction(p, &"interact")
	f.perform_interaction(p, &"interact")
	eq(int(f.delivered.get(&"log", 0)), 2, "two logs laid in")
	eq(p.carried_logs, 0, "off the shoulder")
	check(not f.built, "one log still missing")
	p.carried_logs = 1
	f.perform_interaction(p, &"interact")
	check(f.built and f.collision_layer == 1, "completed foundation is solid")
	eq(p.inventory.count_of(&"log"), 3, "the pack logs are still there")
	var bare := LogCarrier.new()
	var f2 := _foundation(s, Vector3(-4, 0, 4), false)
	bare.carried_logs = 1
	check(f2.get_interactions(bare)[0].enabled, "a log needs no tool to be laid in")
	p.free()
	bare.free()
	await _teardown(s)


func test_camp_blueprints_become_structures() -> void:
	var s: GameSession = await _boot()
	for entry in [[&"campfire", &"campfire"], [&"bonfire", &"bonfire"], [&"leaf_bed", &"bed"]]:
		var p: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), s.player.global_position + Vector3(8, 0, 0)), {"piece": entry[0]})
		var id := p.structure_id
		var inv := Inventory.new(12)
		for item: StringName in p.cost().keys():
			if item == BuildingPiece.LOG:
				p.delivered[item] = int(p.cost()[item])  # logs come on the shoulder, not from the pack
			else:
				inv.add_item(item, int(p.cost()[item]))
		check(p.deliver_from(inv), "camp blueprint accepts its materials")
		await tree.process_frame
		var finished := s.world.structures_root.get_node_or_null(id)
		check(finished != null and finished.get("structure_type") == entry[1], "camp blueprint becomes its functional structure")
	await _teardown(s)


func test_sockets_and_occupancy() -> void:
	var s: GameSession = await _boot()
	var f := _foundation(s)
	var bc := s.player.build
	bc.piece_id = &"wall"
	bc.def = ItemDB.get_piece(&"wall")
	eq(bc.find_sockets("edge", f.global_position).size(), 4, "4 edge sockets")
	eq(bc.find_sockets("corner", f.global_position).size(), 4, "4 corner sockets")
	var sock: Dictionary = bc.find_sockets("edge", f.global_position)[0]
	var aim: Vector3 = sock.xform.origin
	var res := bc.evaluate(aim, Vector3.UP, null, 0.0)
	check(res.valid, "free edge socket is valid: %s" % res.reason)
	_place(s, &"wall", "edge", f.global_position, 0)
	res = bc.evaluate(aim, Vector3.UP, null, 0.0)
	check(not res.valid, "occupied socket rejected")
	# Roof needs 2 supports.
	bc.piece_id = &"roof"
	bc.def = ItemDB.get_piece(&"roof")
	var top := f.global_position + Vector3.UP * (BuildingPiece.FOUNDATION_H + BuildingPiece.WALL_H)
	res = bc.evaluate(top, Vector3.UP, null, 0.0)
	check(not res.valid, "roof with one wall is unsupported")
	_place(s, &"pillar", "corner", f.global_position, 0)
	bc.piece_id = &"roof"
	bc.def = ItemDB.get_piece(&"roof")
	res = bc.evaluate(top, Vector3.UP, null, 0.0)
	check(res.valid and res.supports.size() == 2, "roof with wall + pillar is supported")
	# Foundation snapping next to an existing one.
	bc.piece_id = &"foundation"
	bc.def = ItemDB.get_piece(&"foundation")
	res = bc.evaluate(f.global_position + Vector3(2.3, 0, 0.2), Vector3.UP, null, 0.0)
	check(res.xform.origin.distance_to(f.global_position + Vector3(2, 0, 0)) < 0.01, "foundation snaps to neighbour grid")
	res = bc.evaluate(f.global_position, Vector3.UP, null, 0.0)
	check(not res.valid, "cannot stack a foundation on another")
	var room := _foundation(s, Vector3(22, 0, 18))  # (on dry ground: the river runs to the north-east)
	_place(s, &"wall", "edge", room.global_position, 0)
	var deck := room.global_position + Vector3(0, BuildingPiece.FOUNDATION_H, 0)
	bc.piece_id = &"leaf_bed"
	bc.def = ItemDB.get_piece(&"leaf_bed")
	res = bc.evaluate(deck, Vector3.UP, room, 0.0)
	check(res.valid, "a bed sits on the wooden floor: %s" % res.reason)
	bc.piece_id = &"campfire"
	bc.def = ItemDB.get_piece(&"campfire")
	res = bc.evaluate(deck, Vector3.UP, room, 0.0)
	check(res.valid, "a fire sits on the wooden floor: %s" % res.reason)
	for id in [&"storage", &"chest", &"smoker", &"drying_rack", &"fence", &"snare", &"garden_bed"]:
		bc.piece_id = id
		bc.def = ItemDB.get_piece(id)
		res = bc.evaluate(deck, Vector3.UP, room, 0.0)
		check(res.valid, "%s sits on the wooden floor: %s" % [id, res.reason])
	await _teardown(s)


func test_built_walls_stop_a_body() -> void:
	var s: GameSession = await _boot()
	var f := _foundation(s, Vector3(22, 0, 18))
	var wall := _place(s, &"wall", "edge", f.global_position, 0)
	await tree.physics_frame
	check(wall.built and wall.collision_layer == 1, "a finished wall is solid")
	var from := f.global_position + Vector3(0, BuildingPiece.FOUNDATION_H, 0)
	var toward := wall.global_position - from
	toward.y = 0.0
	var dir := toward.normalized()
	var body := CharacterBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	cs.shape = capsule
	cs.position.y = 0.9
	body.add_child(cs)
	s.add_child(body)
	body.global_position = from + Vector3(0, 0.05, 0)
	for i in 40:
		body.velocity = dir * 4.0
		body.move_and_slide()
		await tree.physics_frame
	var moved := body.global_position - from
	moved.y = 0.0
	check(moved.dot(dir) < 0.85, "a body is stopped by the wall (moved %.2f m)" % moved.dot(dir))
	var house: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), f.global_position + Vector3(0, 0, 16)), {"piece": "house"})
	house.complete()
	await tree.physics_frame
	body.global_position = house.global_position + Vector3(0, 0.15, 0)
	for i in 40:
		body.velocity = Vector3(4, 0, 0)
		body.move_and_slide()
		await tree.physics_frame
	check(body.global_position.x < house.global_position.x + 2.2,
		"a house wall stops a body (x %.2f)" % body.global_position.x)
	body.queue_free()
	await _teardown(s)


func test_collapse_cascade_and_refunds() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var f := _foundation(s)
	var wall := _place(s, &"wall", "edge", f.global_position, 0)
	_place(s, &"doorway", "edge", f.global_position, 1)
	_place(s, &"door", "doorway", f.global_position, 0)
	var roof := _place(s, &"roof", "top", f.global_position, 0)
	check(roof.supported_by.size() == 2, "roof rests on wall + doorway")
	# Dismantling one wall keeps the roof (still 1 support).
	var sticks_before := p.inventory.count_of(&"stick")
	wall.perform_interaction(p, &"alt_interact")
	await tree.process_frame
	eq(p.inventory.count_of(&"stick") - sticks_before, 3, "dismantle refunds 50 %")
	check(is_instance_valid(roof) and not roof.is_queued_for_deletion(), "roof survives with one support")
	# Removing the foundation collapses everything on it.
	s.world.remove_piece(f, 0.25, null)
	await tree.process_frame
	await tree.process_frame
	eq(_mine().size(), 0, "doorway, door and roof collapsed")
	check(tree.get_nodes_in_group("pickup").size() > 0, "collapse drops some materials")
	await _teardown(s)


func test_shelter_insulation() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var f := _foundation(s, Vector3(0, 0, 0))
	var inside := f.global_position + Vector3.UP * 0.8
	eq(s.world.get_shelter_at(inside), 0.0, "bare floor gives no shelter")
	_place(s, &"wall", "edge", f.global_position, 0)
	_place(s, &"wall", "edge", f.global_position, 1)
	_place(s, &"wall", "edge", f.global_position, 2)
	_place(s, &"roof", "top", f.global_position, 0)
	near(s.world.get_shelter_at(inside), 11.0, 0.01, "roof + 3 walls shelter")
	var lt: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), p.global_position + Vector3(-8, 0, 0)), {"piece": "hut"})
	lt.complete()
	near(s.world.get_shelter_at(lt.global_position + Vector3(0, 0.8, 0.2)), 8.0, 0.01, "hut shelter")
	s.world.weather.set_state(&"rain", true)
	check(s.world.weather.rain_at(lt.global_position + Vector3(0, 1.0, 0.2)) < 0.01, "no rain inside the hut")
	var Detail := load("res://world/settlement_detail.gd")
	var at := Vector2(p.global_position.x + 16.0, p.global_position.z + 4.0)
	var house: StaticBody3D = Detail.place(s.world, s.world.structures_root, "TestHouse", "player", "House", at, 0.0)
	await tree.physics_frame
	check(house != null and house.is_in_group("roofed"), "a generated house counts as a roof")
	check(house.find_child("Interior", true, false) != null, "generated house has a lined interior")
	check(s.world.weather.rain_at(house.global_position + Vector3(0, 1.2, 0)) < 0.01, "no rain inside a generated house")
	await _teardown(s)


func test_storage_door_rack_persist() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var box: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), p.global_position + Vector3(3, 0, -3)), {"piece": "storage"})
	box.complete()
	box.storage.add_item(&"flint", 7)
	var f := _foundation(s, Vector3(-5, 0, 5))
	_place(s, &"doorway", "edge", f.global_position, 0)
	var door := _place(s, &"door", "doorway", f.global_position, 0)
	door.perform_interaction(p, &"interact")
	check(door.door_open, "door opens")
	var rack: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), p.global_position + Vector3(-3, 0, -4)), {"piece": "drying_rack"})
	rack.complete()
	p.inventory.add_item(&"meat_raw", 2)
	rack.perform_interaction(p, &"interact")
	eq(rack.drying.size(), 1, "meat hung")
	rack.simulate(BuildingPiece.DRY_TIME + 1.0)
	var heard: Array[StringName] = []
	var on_craft := func(id: StringName) -> void: heard.append(id)
	Events.crafted.connect(on_craft)
	rack.perform_interaction(p, &"interact")
	Events.crafted.disconnect(on_craft)
	eq(p.inventory.count_of(&"meat_dried"), 1, "dried meat taken")
	check(&"meat_dried" in heard, "taking dried meat is a craft")
	var bp: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), p.global_position + Vector3(6, 0, 0)), {"piece": "fence"})
	bp.delivered[&"stick"] = 2
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))
	await _teardown(s)

	Game.pending_save = data
	var s2: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s2)
	for i in 3:
		await tree.physics_frame
	var pieces := _mine()
	eq(pieces.size(), 6, "all pieces restored")
	var found_box := false
	var found_door := false
	var found_bp := false
	for pc: BuildingPiece in pieces:
		if pc.piece_id == &"storage":
			found_box = pc.storage.count_of(&"flint") == 7
		if pc.piece_id == &"door":
			found_door = pc.door_open and pc.supported_by.size() == 1
		if pc.piece_id == &"fence":
			found_bp = not pc.built and int(pc.delivered.get(&"stick", 0)) == 2
	check(found_box, "storage contents restored")
	check(found_door, "door state + support restored")
	check(found_bp, "blueprint progress restored")
	await _teardown(s2)


func test_repair() -> void:
	var s: GameSession = await _boot()
	var f := _foundation(s)
	f.damage(150.0)
	near(f.health, 150.0, 0.01, "damaged")
	s.player.inventory.add_item(&"wood", 1)
	check(f.repair(s.player.inventory), "repaired with 1 wood")
	near(f.health, 270.0, 0.01, "+40 % health")
	f.damage(1000.0)
	await tree.process_frame
	eq(_mine().size(), 0, "destroyed piece removed")
	await _teardown(s)


func test_new_pieces_tiers_translated() -> void:
	for id: StringName in [&"window_wall", &"half_wall", &"gable", &"palisade"]:
		check(ItemDB.pieces.has(id), "piece %s exists" % id)
	for id: StringName in ItemDB.piece_order:
		var tiers: Array = ItemDB.get_piece(id).get("tiers", [])
		for t in tiers.size():
			check(Loc.has_key("BUILD_%s_T%d" % [String(id).to_upper(), t + 1]), "tier name for %s T%d" % [id, t + 1])
		var v := BuildingPiece.build_visual(id, 0, 1)
		check(int(v.get_meta("stages", 0)) >= 1 and not BuildingVisuals.stage_nodes(v).is_empty(), "%s has construction stages" % id)
		for t in tiers.size():
			var vt := BuildingPiece.build_visual(id, t + 1, 1)
			check(not BuildingVisuals.stage_nodes(vt).is_empty(), "%s T%d has a visual" % [id, t + 1])
			vt.free()
		v.free()


func test_construction_stages_follow_delivery() -> void:
	var s: GameSession = await _boot()
	var p := LogCarrier.new()
	var f := _foundation(s, Vector3(4, 0, 4), false)
	eq(f.stage_count(), 7, "foundation goes up in 7 stages, one per load")
	eq(f.stages_done(), 0, "fresh blueprint: nothing built yet")
	p.inventory.add_item(&"stone", 1)
	p.inventory.add_item(&"stick", 4)
	f.perform_interaction(p, &"interact")
	eq(f.stages_done(), 4, "delivered sticks raise the first stages")
	var looks := BuildingVisuals.stage_nodes(f._visual)
	var first: MeshInstance3D = (looks[0][0] as Node).find_children("*", "MeshInstance3D", true, false)[0]
	var last: MeshInstance3D = (looks[6][0] as Node).find_children("*", "MeshInstance3D", true, false)[0]
	check(first.material_override == null, "built stage shows real materials")
	check(last.material_override == BuildingPiece._blueprint_mat(), "unbuilt stage is still a plan")
	p.carried_logs = 2
	f.perform_interaction(p, &"interact")
	eq(f.stages_done(), 5, "every log laid in raises one more stage")
	f.perform_interaction(p, &"interact")
	eq(f.stages_done(), 6, "and the next")
	p.carried_logs = 1
	f.perform_interaction(p, &"interact")
	check(f.built and f.stages_done() == 7, "completed: all stages")
	for id: StringName in [&"log_wall", &"log_roof", &"palisade", &"platform"]:
		var logs := int(ItemDB.piece_cost(id).get(&"log", 0))
		var v := BuildingPiece.build_visual(id, 0, 1)
		check(int(v.get_meta("stages", 1)) > logs, "%s shows each delivered log (%d stages for %d logs)" % [id, int(v.get_meta("stages", 1)), logs])
		v.free()
	p.free()
	await _teardown(s)


func test_upgrade_wall_through_tiers() -> void:
	var s: GameSession = await _boot()
	var p := LogCarrier.new()
	var f := _foundation(s)
	var wall := _place(s, &"wall", "edge", f.global_position, 0)
	near(wall.max_health, 150.0, 0.01, "wattle wall health")
	var opts := wall.get_interactions(p)
	check(not opts[0].enabled and opts[0].op == &"upgrade", "upgrade needs hammer + materials")
	p.inventory.add_item(&"stone", 1)
	p.inventory.add_item(&"log", 4)
	check(not wall.get_interactions(p)[0].enabled, "logs in the pack do not count toward an upgrade")
	p.carried_logs = 2
	check(wall.get_interactions(p)[0].op == &"place_log_upgrade", "carried logs are laid in toward the upgrade")
	wall.perform_interaction(p, &"interact")
	wall.perform_interaction(p, &"interact")
	eq(int(wall.upgrade_delivered.get(&"log", 0)), 2, "two logs laid in")
	eq(wall.tier, 0, "still wattle until every log is in")
	p.carried_logs = 2
	wall.perform_interaction(p, &"interact")
	wall.perform_interaction(p, &"interact")
	eq(wall.tier, 1, "the last log rebuilds it as a log wall")
	check(wall.upgrade_delivered.is_empty(), "laid logs used up")
	near(wall.max_health, 300.0, 0.01, "log wall is twice as strong")
	eq(p.inventory.count_of(&"log"), 4, "pack logs untouched")
	eq(wall.display_name(), Loc.t("BUILD_WALL_T1"), "named as a log wall")
	var shape := wall.get_children().filter(func(n: Node) -> bool: return n is CollisionShape3D)[0] as CollisionShape3D
	near((shape.shape as BoxShape3D).size.z, BuildingPiece.WALL_THICK, 0.001, "wall collision stays thick enough to stop a body")
	p.inventory.add_item(&"stone", 10)
	p.carried_logs = 1
	wall.perform_interaction(p, &"interact")
	eq(int(wall.upgrade_delivered.get(&"log", 0)), 0, "log laid in and used")
	eq(wall.tier, 2, "now a stone wall")
	eq(p.inventory.count_of(&"stone"), 1, "the stone came from the pack")
	check(wall.get_interactions(p)[0].op != &"upgrade", "no tier above stone")
	var refund := wall.refund(0.5)
	check(int(refund.get(&"stone", 0)) == 5 and int(refund.get(&"log", 0)) == 2, "dismantling returns part of every tier (%s)" % refund)
	p.free()
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))
	await _teardown(s)
	Game.pending_save = data
	var s2: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s2)
	for i in 3:
		await tree.physics_frame
	var found := false
	for pc: BuildingPiece in _mine():
		if pc.piece_id == &"wall":
			found = pc.tier == 2 and is_equal_approx(pc.max_health, 525.0)
	check(found, "stone wall restored from the save")
	await _teardown(s2)


func test_gable_needs_a_roof_and_keeps_warmth() -> void:
	var s: GameSession = await _boot()
	var f := _foundation(s, Vector3(0, 0, 0))
	var bc := s.player.build
	bc.piece_id = &"gable"
	bc.def = ItemDB.get_piece(&"gable")
	var top := f.global_position + Vector3.UP * (BuildingPiece.FOUNDATION_H + BuildingPiece.WALL_H)
	check(not bc.evaluate(top + Vector3(1, 0, 0), Vector3.UP, null, 0.0).valid, "no gable without a roof")
	_place(s, &"wall", "edge", f.global_position, 0)
	_place(s, &"wall", "edge", f.global_position, 1)
	_place(s, &"wall", "edge", f.global_position, 2)
	var roof := _place(s, &"roof", "top", f.global_position, 0)
	var inside := f.global_position + Vector3.UP * 0.8
	var before := s.world.get_shelter_at(inside)
	bc.piece_id = &"gable"
	bc.def = ItemDB.get_piece(&"gable")
	eq(bc.find_sockets("gable", roof.global_position).size(), 2, "a gable socket at each end of the ridge")
	var g := _place(s, &"gable", "gable", roof.global_position, 0)
	check(g.supported_by == [roof.structure_id], "gable rests on the roof")
	check(s.world.get_shelter_at(inside) > before, "closed gable keeps the room warmer")
	s.world.remove_piece(roof, 0.25, null)
	await tree.process_frame
	check(not is_instance_valid(g) or g.is_queued_for_deletion(), "gable falls with its roof")
	await _teardown(s)


func test_building_levels_the_pad_and_stays_solid() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var pos := s.player.global_position + Vector3(8, 0, -7)
	var y := w.height_at(pos.x, pos.z)
	var gx := clampi(int((pos.x + ForestWorld.HALF) / ForestWorld.BAKE_CELL), 1, ForestWorld.BAKE_N - 2)
	var gz := clampi(int((pos.z + ForestWorld.HALF) / ForestWorld.BAKE_CELL), 1, ForestWorld.BAKE_N - 2)
	var bump := gz * ForestWorld.BAKE_N + gx
	var natural := ForestWorld._bake[bump]
	ForestWorld._bake[bump] = y + 1.6
	var house: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis(), Vector3(pos.x, y, pos.z)), {"piece": "house"})
	var stick: ResourceNode = w._spawn_node(&"sticks", pos.x + 0.4, pos.z + 0.3)
	house.complete()
	await tree.physics_frame
	check(not is_instance_valid(stick) or stick.is_queued_for_deletion(), "the house clears what stood under it")
	check(w.blocks_flora(pos.x, pos.z), "nothing new grows under the house")
	var bush := ResourceNode.new()
	bush.setup("floor_bush", &"bush")
	w.add_child(bush)
	bush.global_position = Vector3(pos.x, y + 0.2, pos.z)
	bush.cut_down()
	bush.simulate(bush.regrow_seconds + 5.0)
	check(bush._cut and bush.remaining == 0, "a bush under the floor stays cut")
	w.spawn_scattered_resource(w, "pad_shrub", &"shrub", BoxMesh.new(), Transform3D(Basis(), bush.global_position))
	check(not w._nodes.has("pad_shrub"), "a shrub is not planted back under the floor")
	bush.global_position = Vector3(pos.x + 40.0, bush.global_position.y, pos.z)
	bush._cut = true
	bush.remaining = 0
	bush.regrow_left = bush.regrow_seconds
	bush.simulate(bush.regrow_seconds + 5.0)
	check(not bush._cut and bush.remaining == bush.capacity, "a bush in the open still grows back")
	bush.queue_free()
	var h0 := w.height_at(pos.x, pos.z)
	var flat := true
	var under := true
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var h := w.height_at(pos.x + sx, pos.z + sz)
			if absf(h - h0) > 0.03:
				flat = false
			if h > y + 0.02:
				under = false
	check(flat, "terrain under the house is flat (%.3f)" % h0)
	check(under, "terrain stays below the floor")
	var space: PhysicsDirectSpaceState3D = s.player.get_world_3d().direct_space_state
	var from := house.global_position + Vector3(0.2, 1.1, 0.2)
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -2.0, 0), 1))
	check(hit.get("collider") == house, "the floor stops you")
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.transform = Transform3D(Basis(), house.global_position + Vector3(0, BuildingPiece.FLOOR_TOP + 0.9, 0))
	q.collision_mask = 1
	var buried := false
	for h: Dictionary in space.intersect_shape(q, 8):
		var c: Object = h.collider
		if c is Node and (c as Node).is_in_group("terrain"):
			buried = true
	check(not buried, "standing on the floor does not intersect the ground")
	var f := _foundation(s, Vector3(-9, 0, 6))
	_place(s, &"wall", "edge", f.global_position, 0)
	_place(s, &"pillar", "corner", f.global_position, 0)
	var roof := _place(s, &"roof", "top", f.global_position, 0)
	await tree.physics_frame
	var inside := f.global_position + Vector3(0, 1.2, 0)
	var up: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(inside, inside + Vector3.UP * 6.0, 1))
	check(up.get("collider") == roof, "the flat roof covers the bay")
	await _teardown(s)
	ForestWorld._bake[bump] = natural  # the bump was this test's own, not the world's


func test_storey_stairs_and_ladder() -> void:
	var s: GameSession = await _boot()
	var f := _foundation(s, Vector3(6, 0, 8))
	_place(s, &"wall", "edge", f.global_position, 0)
	_place(s, &"pillar", "corner", f.global_position, 0)
	var bc := s.player.build
	bc.piece_id = &"platform"
	bc.def = ItemDB.get_piece(&"platform")
	var aim := f.global_position + Vector3.UP * (BuildingPiece.FOUNDATION_H + BuildingPiece.WALL_H)
	var res: Dictionary = bc.evaluate(aim, Vector3.UP, null, 0.0)
	check(res.valid, "platform rests on two supports: %s" % res.reason)
	var plat := _place(s, &"platform", "top", f.global_position, 0)
	check(plat.supported_by.size() >= 2, "platform keeps its supports")
	bc.piece_id = &"roof"
	bc.def = ItemDB.get_piece(&"roof")
	res = bc.evaluate(aim, Vector3.UP, null, 0.0)
	check(not res.valid, "a roof cannot share the bay with the upper floor")
	bc.piece_id = &"wall"
	bc.def = ItemDB.get_piece(&"wall")
	var high := 0
	for sock: Dictionary in bc.find_sockets("edge", plat.global_position):
		if (sock.xform as Transform3D).origin.y > plat.global_position.y + 0.05:
			high += 1
	eq(high, 4, "the next storey's walls snap to the upper floor")
	var f2 := _foundation(s, Vector3(-7, 0, 8))
	var wall := _place(s, &"wall", "edge", f2.global_position, 0)
	_place(s, &"pillar", "corner", f2.global_position, 0)
	bc.piece_id = &"stairs"
	bc.def = ItemDB.get_piece(&"stairs")
	var face := PI * 0.5
	res = bc.evaluate(f2.global_position + Vector3.UP * 3.0, Vector3.UP, null, face)
	check(res.valid, "stairs rest on the bay: %s" % res.reason)
	check((res.xform as Transform3D).basis.z.dot(Basis(Vector3.UP, face).z) > 0.99, "stairs face the chosen edge")
	bc.piece_id = &"ladder"
	bc.def = ItemDB.get_piece(&"ladder")
	check(bc.find_sockets("face", wall.global_position).size() >= 2, "a ladder socket on each face of the wall")
	var lad := _place(s, &"ladder", "face", wall.global_position, 0)
	var p := s.player
	p.global_position = lad.global_position + lad.global_transform.basis.z * 0.42 + Vector3.UP * 0.2
	p.velocity = Vector3.ZERO
	var y0 := p.global_position.y
	Input.action_press(&"move_forward")
	for i in 25:
		await tree.physics_frame
	Input.action_release(&"move_forward")
	check(p.global_position.y > y0 + 0.45, "holding forward climbs the ladder (%.2f)" % (p.global_position.y - y0))
	await _teardown(s)


func test_log_is_shouldered_not_packed() -> void:
	var s: GameSession = await _boot()
	var p := LogCarrier.new()
	var at := s.player.global_position + Vector3(3, 0, 3)
	var l := s.world.spawn_log(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), at))
	check(l is LogPiece and l.stack.id == &"log", "a world log is a log")
	check(l.global_position.y >= s.world.ground_y(at) + TreeNode.LOG_R, "it lies on the ground, not in it")
	var opt: Dictionary = l.get_interactions(p)[0]
	check(opt.enabled and opt.text == Loc.t("ACT_TAKE_LOG"), "offered to shoulder")
	l.perform_interaction(p, &"interact")
	eq(p.carried_logs, 1, "on the shoulder")
	check(l.is_queued_for_deletion(), "gone from the ground")
	eq(p.inventory.count_of(&"log") + p.inventory.count_of(&"wood"), 0, "nothing went into the pack")
	p.carried_logs = 2
	var full := s.world.spawn_log(Transform3D(Basis(), at + Vector3(1, 0, 0)))
	opt = full.get_interactions(p)[0]
	check(not opt.enabled and opt.text == Loc.t("ACT_HANDS_FULL"), "hands full at two logs")
	full.perform_interaction(p, &"interact")
	check(not full.is_queued_for_deletion() and p.carried_logs == 2, "a third log stays where it lies")
	check(s.world.spawn_pickup(ItemStack.new(&"log", 1), at + Vector3(0, 0, 2)) is LogPiece, "a log dropped as a pickup lies as a real log")
	check(LogPiece.generic_mesh() != null and LogPiece.generic_mesh() == LogPiece.generic_mesh(), "generic log mesh is shared")
	p.free()
	await _teardown(s)


func test_axe_splits_a_log_into_wood() -> void:
	var s: GameSession = await _boot()
	var at := s.player.global_position + Vector3(3, 0, -3)
	var l := s.world.spawn_log(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), at))
	var before := tree.get_nodes_in_group("pickup")
	check(not l.on_hit(s.player, null), "bare hands do not split a log")
	var axe := ItemDB.get_item(&"stone_axe")
	for i in LogPiece.SPLIT_HITS - 1:
		check(l.on_hit(s.player, axe), "the axe bites")
	check(not l.is_queued_for_deletion(), "not split yet")
	l.on_hit(s.player, axe)
	check(l.is_queued_for_deletion(), "split on the last blow")
	var billets := tree.get_nodes_in_group("pickup").filter(func(n: Node) -> bool:
		return not n in before and not n is LogPiece and (n as WorldPickup).stack.id == &"wood")
	eq(billets.size(), LogPiece.SPLIT_BILLETS, "split into billets of wood")
	for b: Node3D in billets:
		check(b.global_position.distance_to(l.global_position) < 1.5, "the billets lie where the log was")
	await _teardown(s)


func test_log_survives_save_and_load() -> void:
	var s: GameSession = await _boot()
	var at := s.player.global_position + Vector3(5, 0, 2)
	var l := s.world.spawn_log(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), at), &"pine")
	var pos := l.global_position
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.build_save()))
	await _teardown(s)
	Game.pending_save = data
	var s2: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s2)
	for i in 3:
		await tree.physics_frame
	var back := _logs_near(pos, 1.5)
	eq(back.size(), 1, "the log is restored as a log")
	if not back.is_empty():
		var r: LogPiece = back[0]
		eq(r.stack.id, &"log", "still a log, not pack wood")
		eq(r.species, &"pine", "with its bark")
	await _teardown(s2)


func test_dismantled_blueprint_drops_its_logs() -> void:
	var s: GameSession = await _boot()
	var p := LogCarrier.new()
	var f := _foundation(s, Vector3(6, 0, -4), false)
	p.carried_logs = 2
	f.perform_interaction(p, &"interact")
	f.perform_interaction(p, &"interact")
	eq(int(f.delivered.get(&"log", 0)), 2, "two logs laid in")
	var at := f.global_position
	var before := _logs_near(at, 3.0).size()
	f.perform_interaction(p, &"alt_interact")
	await tree.process_frame
	eq(_logs_near(at, 3.0).size() - before, 2, "the laid logs fall out as real logs")
	eq(p.inventory.count_of(&"log"), 0, "not into the pack")
	p.free()
	await _teardown(s)


func test_finished_wall_stays_solid_after_sim_bubble() -> void:
	var s: GameSession = await _boot()
	var f := _foundation(s, Vector3(22, 0, 18))
	var bc := s.player.build
	bc.piece_id = &"wall"
	bc.def = ItemDB.get_piece(&"wall")
	var sock: Dictionary = bc.find_sockets("edge", f.global_position)[0]
	var wall: BuildingPiece = s.world.spawn_structure(&"piece", sock.xform, {"piece": "wall", "on": sock.supports})
	check(not wall.built and wall.collision_layer == 4, "the blueprint starts soft")
	await tree.create_timer(0.55).timeout
	eq(wall.collision_layer, 4, "the bubble keeps a blueprint soft")
	wall.complete()
	await tree.create_timer(0.65).timeout
	eq(wall.collision_layer, 1, "after the bubble tick the finished wall is solid")
	var from := f.global_position + Vector3(0, BuildingPiece.FOUNDATION_H, 0)
	var toward := wall.global_position - from
	toward.y = 0.0
	var dir := toward.normalized()
	var body := CharacterBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	cs.shape = capsule
	cs.position.y = 0.9
	body.add_child(cs)
	s.add_child(body)
	body.global_position = from + Vector3(0, 0.05, 0)
	for i in 40:
		body.velocity = dir * 4.0
		body.move_and_slide()
		await tree.physics_frame
	var moved := body.global_position - from
	moved.y = 0.0
	check(moved.dot(dir) < 0.85, "a body is stopped by the wall after the bubble (moved %.2f m)" % moved.dot(dir))
	var lad: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), f.global_position + Vector3(6, 0, 0)), {"piece": "ladder"})
	lad.complete()
	var trap: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), f.global_position + Vector3(-6, 0, 0)), {"piece": "snare"})
	trap.complete()
	await tree.create_timer(0.55).timeout
	eq(lad.collision_layer, 4, "a finished ladder stays soft")
	eq(trap.collision_layer, 4, "a finished snare stays soft")
	body.queue_free()
	await _teardown(s)


## The relief is shared by every world of the process: what a session levels or digs must not reach the next one.
func test_levelled_ground_goes_back_with_the_world() -> void:
	ForestWorld._load_bake()
	var before := ForestWorld._bake.duplicate()
	var s: GameSession = await _boot()
	var w := s.world
	var dig := w.get_node("GroundDig") as GroundDig
	var at := Vector2.INF
	for i in 60:
		var c := ForestWorld.SPAWN + Vector2.from_angle(i * 0.7) * (14.0 + i * 0.5)
		if dig._why_at(c.x, c.y, false) == &"" and dig._why_at(c.x + 4.0, c.y, false) == &"":
			at = c
			break
	check(at != Vector2.INF, "open ground by the camp")
	var y := w.height_at(at.x, at.y)
	for i in 3:
		check(dig.dig_at(at.x, at.y), "a scoop comes up")
	check(w.height_at(at.x, at.y) < y - 0.3, "there is a hole")
	var f: BuildingPiece = w.spawn_structure(&"piece", Transform3D(Basis(), Vector3(at.x, y + 0.6, at.y)), {"piece": "foundation"})
	f.complete()
	check(w.height_at(at.x, at.y) > y + 0.1, "the pad is raised over the hole (%.2f)" % (w.height_at(at.x, at.y) - y))
	check(dig.dig_at(at.x + 4.0, at.y), "and he digs again into its slope")
	check(ForestWorld._bake != before, "the shared relief is changed while the world stands")
	await _teardown(s)
	check(ForestWorld._bake == before, "it is exactly as it was once the world is gone")
	check(ForestWorld._natural.is_empty() and ForestWorld._relief_owner == null, "nothing is left to put back")


func test_a_new_world_takes_over_the_relief() -> void:
	ForestWorld._load_bake()
	var before := ForestWorld._bake.duplicate()
	var old := ForestWorld.new()
	var fresh := ForestWorld.new()
	var c := ForestWorld.SPAWN
	var pad := Transform3D(Basis(), Vector3(c.x, 0.0, c.y))
	var h := ForestWorld.bake_height(c.x, c.y)
	old.level_ground(pad, Vector2(2, 2), h + 1.0)
	near(ForestWorld.bake_height(c.x, c.y), h + 1.0, 0.01, "the first world levels")
	fresh._claim_relief()
	check(ForestWorld._bake == before, "the next one starts on natural ground")
	fresh.level_ground(pad, Vector2(2, 2), h + 2.0)
	check(ForestWorld._relief_owner == fresh, "and the late exit of the first leaves its ground alone")
	fresh._release_relief()
	check(ForestWorld._bake == before, "natural again after the second")
	old.free()
	fresh.free()


func _dropped(id: StringName, at: Vector3) -> int:
	var n := 0
	for p: WorldPickup in tree.get_nodes_in_group("pickup"):
		if not p.is_queued_for_deletion() and p.stack.id == id and p.global_position.distance_to(at) < 3.0:
			n += p.stack.count
	return n


func test_hung_meat_comes_back_when_the_rack_goes() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var at := s.world.ground_point(ForestWorld.SPAWN.x + 12.0, ForestWorld.SPAWN.y + 12.0)
	for id: StringName in [&"drying_rack", &"smoker"]:
		var made: StringName = &"meat_cooked" if id == &"smoker" else &"meat_dried"
		for falls in [false, true]:
			var piece: BuildingPiece = s.world.spawn_structure(&"piece", Transform3D(Basis(), at), {"piece": String(id)})
			piece.complete()
			piece.drying = [{"id": &"meat_raw", "t": piece._cure_time()}, {"id": &"meat_raw", "t": 1.0},
				{"id": &"meat_raw", "t": 0.0}]
			var carried := [p.inventory.count_of(made), p.inventory.count_of(&"meat_raw")]
			var lying := [_dropped(made, at), _dropped(&"meat_raw", at)]
			var to: Node = null if falls else p
			s.world.remove_piece(piece, 0.25 if falls else 0.5, to)
			s.world.remove_piece(piece, 0.25 if falls else 0.5, to)
			var how := "%s %s" % [id, "collapses" if falls else "is dismantled"]
			eq(p.inventory.count_of(made) - int(carried[0]), 0 if falls else 1, "%s: cured meat in the pack" % how)
			eq(p.inventory.count_of(&"meat_raw") - int(carried[1]), 0 if falls else 2, "%s: raw meat in the pack" % how)
			eq(_dropped(made, at) - int(lying[0]), 1 if falls else 0, "%s: cured meat on the ground" % how)
			eq(_dropped(&"meat_raw", at) - int(lying[1]), 2 if falls else 0, "%s: raw meat on the ground" % how)
			await tree.process_frame
	await _teardown(s)
