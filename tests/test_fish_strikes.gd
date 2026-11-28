extends TestCase


func test_targeted_fishing() -> void:
	Game.pending_save = {}
	var session: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(session)
	var player := session.player
	player.set_physics_process(false)
	player.position.y += 50.0
	var origin := player.ray.global_position
	var direction := -player.ray.global_basis.z
	for id: StringName in [&"digging_stick", &"spear", &"fishing_spear"]:
		var fish := Player.CatchableFish.new()
		session.add_child(fish)
		fish.global_position = origin + direction * 1.5 - Vector3.UP * 0.05
		await tree.physics_frame
		var before := player.inventory.count_of(&"fish_raw")
		player.inventory.hand = ItemStack.new(&"stone_axe", 1)
		player._resolve_swing()
		eq(player.inventory.count_of(&"fish_raw"), before, "axe cannot catch the fish")
		player.inventory.hand = ItemStack.new(id, 1)
		check(player._resolve_swing(), "aimed hit with %s" % id)
		player._resolve_swing()
		eq(player.inventory.count_of(&"fish_raw"), before + 1, "one reward for the struck fish")
	var fish := Player.CatchableFish.new()
	session.add_child(fish)
	fish.global_position = origin + direction * 4.0 - Vector3.UP * 0.05
	await tree.physics_frame
	var before := player.inventory.count_of(&"fish_raw")
	var projectile := ThrownSpear.new()
	session.add_child(projectile)
	projectile.launch(ItemStack.new(&"spear", 1), origin, direction * 20.0, player)
	projectile._sweep(origin, origin + direction * 5.0)
	eq(player.inventory.count_of(&"fish_raw"), before + 1, "thrown spear catches the fish")
	check(not projectile.flying, "spear stops on impact")
	session.queue_free()
	await tree.process_frame
