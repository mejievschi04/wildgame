extends TestCase
## In the water: he floats with his eyes over the surface, goes under when he means to, and comes back up.

const AT := Vector2(150.0, 90.0)  # the middle of the lake


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	await _physics(5)
	var w := s.world
	s.player.global_position = Vector3(AT.x, ForestWorld.WATER_LEVEL - 1.2, AT.y)
	s.player.velocity = Vector3.ZERO
	s.player.head.rotation.x = 0.0
	s.player.input_enabled = true
	return s


func _physics(n: int) -> void:
	for i in n:
		await tree.physics_frame


func _eye_over_water(p: Player) -> float:
	return p.global_position.y + Player.EYE_STAND - ForestWorld.WATER_LEVEL


func test_a_swimmer_floats_and_a_diver_comes_back_up() -> void:
	var s := await _boot()
	var p := s.player
	await _physics(240)
	check(p.swimming, "he swims in the middle of the river")
	check(_eye_over_water(p) > 0.3, "left alone he floats with his eyes over the water (%.2f)" % _eye_over_water(p))
	check(not p.diving, "floating is not diving")
	Input.action_press("crouch")
	p._crouching = true  # (with "toggle crouch" the key only flips this)
	await _physics(90)
	var low := p.global_position.y
	check(p.diving, "he dives on purpose")
	check(_eye_over_water(p) < 0.15, "and goes down (%.2f)" % _eye_over_water(p))
	Input.action_release("crouch")
	p._crouching = false
	await _physics(300)
	check(p.global_position.y > low + 0.3, "he comes up again by himself")
	check(not p.diving, "and breathes")
	var view := s.world.find_children("*", "Underwater", true, false)
	eq(view.size(), 1, "one underwater view")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func test_the_surface_is_found_from_both_sides() -> void:
	var s := await _boot()
	await _physics(5)
	var view: Underwater = s.world.find_children("*", "Underwater", true, false)[0]
	var x := AT.x
	var top := ForestWorld.WATER_LEVEL + 0.025
	check(absf(view.surface_at(Vector3(x, top - 0.8, AT.y)) - top) < 0.02, "from under the water")
	check(absf(view.surface_at(Vector3(x, top + 0.2, AT.y)) - top) < 0.02, "from just over it")
	check(is_nan(view.surface_at(Vector3(x, top + 2.0, AT.y))), "not from the air")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
