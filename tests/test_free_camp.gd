extends TestCase
## A camp on dry ground, away from the story: he sleeps, cooks, and stores there, and a death brings him
## back to the last bed he placed. A freed post is home only while that bed does not exist.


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


func _eval(s: GameSession, id: StringName, at: Vector3) -> Dictionary:
	var bc := s.player.build
	bc.piece_id = id
	bc.def = ItemDB.get_piece(id)
	return bc.evaluate(at, Vector3.UP, null, 0.0)


## Fire, bed, and store, a few metres apart, each accepted on this ground.
func _camp_site(s: GameSession, at: Vector3) -> bool:
	var fire: Dictionary = _eval(s, &"campfire", at)
	var bed: Dictionary = _eval(s, &"leaf_bed", at + Vector3(3.4, 0, 0))
	var store: Dictionary = _eval(s, &"storage", at + Vector3(0, 0, 3.2))
	return fire.valid and bed.valid and store.valid


func _find_camp(s: GameSession) -> Vector3:
	var w := s.world
	var seeds: Array[Vector2] = [
		Vector2(800, -400), Vector2(1200, 200), Vector2(-800, 400), Vector2(200, -800),
		Vector2(-1500, 800), Vector2(2400, -200), Vector2(-2000, 200), Vector2(0, 0),
		Vector2(1500, 1100), Vector2(-500, -1200), Vector2(600, 600), Vector2(-2400, -200),
	]
	for origin: Vector2 in seeds:
		for ring in [0.0, 28.0, 60.0, 110.0, 170.0]:
			var steps := 1 if ring == 0.0 else 8
			for i in steps:
				var a := TAU * float(i) / float(steps)
				var xz: Vector2 = origin + Vector2(cos(a), sin(a)) * float(ring)
				if not ForestWorld.in_playable(xz.x, xz.y, 40.0):
					continue
				if w.water_distance(xz.x, xz.y) < 14.0:
					continue
				if w.height_at(xz.x, xz.y) <= ForestWorld.WATER_LEVEL + 1.0:
					continue
				if w.normal_at(xz.x, xz.y).y < 0.9:
					continue
				if w.in_cave_cut(xz.x, xz.y, 8.0):
					continue
				if xz.distance_to(ForestWorld.SPAWN) < 200.0:
					continue
				if not _clear_of_settlements(xz):
					continue
				var at := w.ground_point(xz.x, xz.y)
				if _camp_site(s, at):
					return at
	return Vector3.INF


func _clear_of_settlements(xz: Vector2) -> bool:
	for id: String in Camps.settlements():
		if xz.distance_to(Camps.site(Camps.settlements()[id])) < 90.0:
			return false
	return true


## Above the water, still inside the wet reach. A creek counts once you are a metre off its centre;
## the river's bank is a few metres out. The old height check would have allowed either.
func _wet_bank(w: ForestWorld) -> Vector3:
	var found := _wet_at(w, _creek_sides(w))
	if found != Vector3.INF:
		return found
	return _wet_at(w, _river_sides(w))


func _wet_at(w: ForestWorld, spots: Array[Vector2]) -> Vector3:
	for xz: Vector2 in spots:
		if not ForestWorld.in_playable(xz.x, xz.y, 20.0):
			continue
		if w.height_at(xz.x, xz.y) <= ForestWorld.WATER_LEVEL + 0.45:
			continue
		if w.water_distance(xz.x, xz.y) >= 8.0:
			continue
		if w.normal_at(xz.x, xz.y).y < 0.78:
			continue
		return w.ground_point(xz.x, xz.y)
	return Vector3.INF


func _creek_sides(w: ForestWorld) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for pts: PackedVector3Array in w.creeks:
		for i in range(4, pts.size() - 4, 10):
			var ahead := Vector2(pts[i + 1].x - pts[i - 1].x, pts[i + 1].z - pts[i - 1].z)
			if ahead.length() < 0.2:
				continue
			var side := Vector2(ahead.y, -ahead.x).normalized()
			for dist in [0.35, 0.6, 0.85]:
				for sign_n in [-1.0, 1.0]:
					out.append(Vector2(pts[i].x, pts[i].z) + side * float(dist) * float(sign_n))
	return out


func _river_sides(w: ForestWorld) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		var pts: Array = river.points
		for k in range(1, pts.size() - 1, 2):
			var z := lerpf(float(pts[k][0]), float(pts[k + 1][0]), 0.5)
			var cx := ForestWorld.Layout.river_x(river, z)
			for dx in [4.0, 5.5, 6.5, 7.5]:
				out.append(Vector2(cx + dx, z))
				out.append(Vector2(cx - dx, z))
	return out


## Flat dry ground past the valley edge. The terrain square (8.4 km) runs on past the walls; the camp does not.
func _outside_valley(w: ForestWorld) -> Vector3:
	for depth: float in [20.0, 60.0, 100.0, 150.0, 190.0]:
		var dx := ForestWorld.PLAYABLE_X + depth
		var dz := ForestWorld.PLAYABLE_Z + depth
		var t := -ForestWorld.HALF + 50.0
		while t < ForestWorld.HALF - 50.0:
			for p: Vector2 in [Vector2(t, -dz), Vector2(t, dz), Vector2(-dx, t), Vector2(dx, t)]:
				if ForestWorld.in_playable(p.x, p.y):
					continue
				if w.height_at(p.x, p.y) <= ForestWorld.WATER_LEVEL + 1.0:
					continue
				if w.water_distance(p.x, p.y) < 8.0:
					continue
				if w.normal_at(p.x, p.y).y < 0.85:
					continue
				return w.ground_point(p.x, p.y)
			t += 50.0
	return Vector3.INF


func _finish(s: GameSession, id: StringName, at: Vector3) -> Node:
	var placed: Dictionary = _eval(s, id, at)
	var piece: BuildingPiece = s.world.spawn_structure(&"piece", placed.xform, {"piece": String(id)})
	var sid := piece.structure_id
	piece.complete()
	await s.get_tree().process_frame
	return s.world.structures_root.get_node_or_null(sid)


func _perform(node: Node, player: Player, op: StringName) -> bool:
	for o: Dictionary in node.get_interactions(player):
		if o.get("op", &"") == op and o.get("enabled", false):
			node.perform_interaction(player, o.action)
			return true
	return false


func test_a_free_camp_on_dry_ground_is_home() -> void:
	var s: GameSession = await _boot()
	var w := s.world
	var p := s.player
	w.campaign.ford = "held"
	var post: Vector3 = w.campaign.respawn_at()
	check(post != Vector3.INF, "a held ford is still a place he can come to")
	check(s.respawn_spot().distance_to(post) < 0.25, "with no bed of his own, the post is home")
	w.campaign.ford = ""

	var wet := _wet_bank(w)
	check(wet != Vector3.INF, "a wet bank stands above the water")
	if wet != Vector3.INF:
		var refused: Dictionary = _eval(s, &"campfire", wet)
		check(not refused.valid, "a camp does not stick on the wet bank")
		eq(refused.reason, Loc.t("BUILD_INVALID_WATER"), "the wet bank is water")

	var outside := _outside_valley(w)
	check(outside != Vector3.INF, "flat ground continues past the valley")
	if outside != Vector3.INF:
		var past: Dictionary = _eval(s, &"leaf_bed", outside)
		check(not past.valid, "a camp does not stick outside the valley")
		eq(past.reason, Loc.t("BUILD_INVALID_GROUND"), "past the valley the ground is refused")

	var at := _find_camp(s)
	check(at != Vector3.INF, "dry ground in the valley accepts a camp")
	if at == Vector3.INF:
		await _teardown(s)
		return

	var fire := (await _finish(s, &"campfire", at)) as Campfire
	var bed := (await _finish(s, &"leaf_bed", at + Vector3(3.4, 0, 0))) as Node3D
	var store := (await _finish(s, &"storage", at + Vector3(0, 0, 3.2))) as BuildingPiece
	check(fire != null and fire.is_lit() == false, "the fire he laid is there, unlit")
	check(bed != null and str(bed.get("structure_type")) == "bed", "the bed he laid is a bed")
	check(store != null and store.built and store.storage != null, "the store he laid keeps goods")
	check(ForestWorld.is_player_structure(str(bed.get("structure_id"))), "the bed is his")
	check(w.water_distance(at.x, at.z) >= 8.0 and ForestWorld.in_playable(at.x, at.z),
		"the camp stands on dry ground in the valley")

	fire.add_fuel(Campfire.MAX_FUEL)
	fire.ignite()
	p.inventory.add_item(&"meat_raw", 1)
	check(_perform(fire, p, &"cook"), "he can cook at the fire")
	eq(fire.cooking.size(), 1, "the meat is on the fire")
	eq(p.inventory.count_of(&"meat_raw"), 0, "the raw meat left his pack")
	eq(store.storage.add_item(&"stick", 4), 0, "four sticks go into the store")

	p.teleport_to(at + Vector3(1.2, 0.4, 1.0))
	w.day_night.time_hours = 22.0
	w.weather.state = &"clear"
	w.weather.state_left = 100000.0
	var sleep: Dictionary = p.can_sleep()
	check(sleep.ok, "he can sleep at the camp (%s)" % sleep.reason)
	var bed_opts: Array = bed.get_interactions(p)
	check(not bed_opts.is_empty() and bed_opts[0].get("enabled", false), "the bed offers sleep")
	p.sleep_at(bed)
	check(w.day_night.time_hours >= 6.0 and w.day_night.time_hours < 8.0, "he slept through to morning")
	check(_perform(fire, p, &"take") and p.inventory.count_of(&"meat_cooked") >= 1, "the meat cooked while he slept")

	w.campaign.ford = "held"
	post = w.campaign.respawn_at()
	var home: Vector3 = s.respawn_spot()
	check(home.distance_to(bed.global_position) < 1.0, "death names the bed, while the ford is still held")
	check(home.distance_to(post) > 30.0, "the ford does not take the bed's place")
	var fell := w.ground_point(at.x + 80.0, at.z + 40.0)
	p.teleport_to(fell + Vector3.UP * 0.4)
	p.stats.damage(500.0, &"wolf")
	check(p.dead, "he dies away from camp")
	s.respawn()
	check(not p.dead, "he comes to")
	check(p.global_position.distance_to(home) < 1.0, "he comes to at the bed")
	check(p.global_position.distance_to(post) > 30.0, "he does not come to at the ford")
	check(p.global_position.distance_to(w.spawn_position()) > 30.0, "he does not come to at the start")
	eq(store.storage.count_of(&"stick"), 4, "the store still holds what he left")
	check(is_instance_valid(fire) and is_instance_valid(bed), "the camp is still standing")
	w.campaign.ford = ""
	await _teardown(s)
