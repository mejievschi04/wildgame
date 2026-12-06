extends TestCase
## A snare has to meet the body, not the feet, and a bear is too big for the loop.


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	for a in s.world.wildlife.living():
		a.queue_free()
	await tree.process_frame
	return s


func _walk_into(animal: Animal, at: Vector3) -> void:
	animal.set_physics_process(false)
	animal.global_position = at + Vector3(0, 0.2, -2.4)
	animal.velocity = Vector3(0, 0, 6)
	for i in 30:
		animal.move_and_slide()
		await tree.physics_frame


func test_snare_catches_a_deer_and_not_a_bear() -> void:
	var s: GameSession = await _boot()
	var origin := s.player.global_position
	var snare: BuildingPiece = s.world.spawn_structure(&"piece",
		Transform3D(Basis(), s.world.ground_point(origin.x + 8.0, origin.z)),
		{"piece": "snare", "built": true})
	var deer := s.world.wildlife.spawn(&"deer", snare.global_position + Vector3(0, 0.2, -4))
	await _walk_into(deer, snare.global_position)
	check(deer.is_dead(), "a deer that steps into the snare is caught")
	check(not is_instance_valid(snare) or snare.health <= 0.0, "the loop breaks on the catch")
	var again: BuildingPiece = s.world.spawn_structure(&"piece",
		Transform3D(Basis(), s.world.ground_point(origin.x + 8.0, origin.z + 6.0)),
		{"piece": "snare", "built": true})
	var bear := s.world.wildlife.spawn(&"bear", again.global_position + Vector3(0, 0.2, -4))
	var hp := bear.health
	await _walk_into(bear, again.global_position)
	check(not bear.is_dead() and bear.health == hp, "a bear walks through a deer snare")
	check(again.health > 0.0, "the snare is still set")
	s.queue_free()
	await tree.process_frame


func test_noose_and_deadfall_take_a_bear() -> void:
	var s: GameSession = await _boot()
	var origin := s.player.global_position
	var noose: BuildingPiece = s.world.spawn_structure(&"piece",
		Transform3D(Basis(), s.world.ground_point(origin.x + 8.0, origin.z)),
		{"piece": "noose", "built": true})
	var bear := s.world.wildlife.spawn(&"bear", noose.global_position + Vector3(0, 0.2, -4))
	await _walk_into(bear, noose.global_position)
	check(bear.is_dead(), "a bear steps into the noose")
	check(not is_instance_valid(noose) or noose.health <= 0.0, "the noose snaps")
	var fall: BuildingPiece = s.world.spawn_structure(&"piece",
		Transform3D(Basis(), s.world.ground_point(origin.x + 8.0, origin.z + 8.0)),
		{"piece": "deadfall", "built": true})
	var another := s.world.wildlife.spawn(&"bear", fall.global_position + Vector3(0, 0.2, -4))
	await _walk_into(another, fall.global_position)
	check(another.is_dead(), "the deadfall drops on a bear")
	check(not is_instance_valid(fall) or fall.health <= 0.0, "the deadfall is spent")
	var roof: BuildingPiece = s.world.spawn_structure(&"piece",
		Transform3D(Basis(), s.world.ground_point(origin.x - 6.0, origin.z)),
		{"piece": "leaf_roof", "built": true})
	check(roof.is_cover() and roof.warmth() > 0.0, "a leaf roof is a warm cover")
	check(s.player.build.find_sockets("gable", roof.global_position).size() >= 2, "a gable fits either leaf roof")
	var logs := ItemDB.get_piece(&"log_wall")
	check(bool(logs.get("support", false)) and str(logs.get("class", "")) == "wall", "a log wall holds a roof")
	s.queue_free()
	await tree.process_frame
