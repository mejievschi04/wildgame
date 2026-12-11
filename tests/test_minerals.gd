extends TestCase
## Surface finds (coal, native copper, silver, placer gold, diamond). Picked up by hand.
## They do not use a pickaxe or a struck rock.

const FINDS := {
	&"coal_seam": &"coal",
	&"copper_nugget": &"copper",
	&"silver_flake": &"silver",
	&"gold_nugget": &"gold",
	&"diamond_crystal": &"diamond",
}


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


func _nearest(kind: StringName, at: Vector2) -> ResourceNode:
	var best: ResourceNode
	var best_d := INF
	for n: ResourceNode in tree.get_nodes_in_group("resource_node"):
		if n.kind != kind or n.remaining <= 0 or n.is_queued_for_deletion():
			continue
		var d := Vector2(n.global_position.x, n.global_position.z).distance_to(at)
		if d < best_d:
			best = n
			best_d = d
	return best


func test_surface_finds_are_picked_up() -> void:
	for kind: StringName in FINDS:
		var item := StringName(FINDS[kind])
		var row := ItemDB.get_item(item)
		check(row != null and row.category == &"resource", "%s is a resource" % item)
		var cfg: Dictionary = ItemDB.get_node_kind(kind)
		check(cfg.has("hand_yield") and not cfg.has("hit_tag"), "%s is gathered by hand" % kind)
		check(int(cfg.hand_yield[String(item)]) >= 1, "%s yields %s" % [kind, item])
	check(ItemDB.get_item(&"coal").is_fuel(), "coal burns on a fire")
	check(ItemDB.get_item(&"flint") != null, "flint is already a valley stone")

	var s: GameSession = await _boot()
	var p := s.player
	var stone := ItemDB.get_item(&"stone")
	check(_nearest(&"flint", ForestWorld.SPAWN) != null, "flint still lies in the start valley")
	for kind: StringName in FINDS:
		var node := _nearest(kind, ForestWorld.SPAWN)
		check(node != null, "%s lies in the start valley" % kind)
		if node == null:
			continue
		var flat := Vector2(node.global_position.x, node.global_position.z)
		check(flat.distance_to(ForestWorld.SPAWN) < 260.0, "%s is in the valley, not a distant ridge" % kind)
		check(s.world.height_at(flat.x, flat.y) > ForestWorld.WATER_LEVEL, "%s sits on dry ground" % kind)
		var item := StringName(FINDS[kind])
		var before := p.inventory.count_of(item)
		var act: Dictionary = node.get_interactions(p)[0]
		eq(act.action, &"interact", "%s is picked up" % kind)
		check(not node.on_hit(p, stone), "a stone in the hand does not break %s" % kind)
		node.perform_interaction(p, &"interact")
		eq(p.inventory.count_of(item), before + int(node.cfg.hand_yield[String(item)]), "one %s by hand" % item)

	var v := s.world.get_node("Vegetation") as Vegetation
	var spine: Vector2 = ForestWorld.REGIONS[&"kharum"]
	v._stream_near(spine)
	await tree.physics_frame
	var copper := 0
	var coal := 0
	for n: ResourceNode in tree.get_nodes_in_group("resource_node"):
		if not n.node_id.begins_with("region_") or n.is_queued_for_deletion():
			continue
		if n.kind == &"copper_nugget":
			copper += 1
		elif n.kind == &"coal_seam":
			coal += 1
	check(copper >= 1, "native copper on the Stone Spine (%d)" % copper)
	check(coal >= 1, "coal on the Stone Spine (%d)" % coal)
	await _teardown(s)
