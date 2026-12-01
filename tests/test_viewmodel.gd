extends TestCase
## Viewmodel motion: mass changes the lag, the return does not bounce, a wall tucks the tip back.

const Motion := preload("res://player/viewmodel_motion.gd")


class MeleeTestPlayer extends Player:
	func _ready() -> void:
		pass


func test_heavy_tool_lags_a_light_one() -> void:
	var knife = Motion.new()
	var club = Motion.new()
	var look := Vector2(0.08, 0.0)
	knife.add_look(look, 0.35)
	club.add_look(look, 1.3)
	for _i in 10:
		_idle(knife, 0.35)
		_idle(club, 1.3)
	check(absf(club.lag.x) > absf(knife.lag.x), "after a turn the club is still further behind the knife")


func test_offset_settles_without_crossing_zero() -> void:
	var m = Motion.new()
	m.lag = Vector2(0.08, 0.0)
	var prev: float = m.lag.x
	for _i in 40:
		_idle(m, 1.15)
		check(m.lag.x > 0.0, "a resting offset does not swing past centre")
		check(m.lag.x < prev + 0.0001, "the offset only shrinks")
		prev = m.lag.x
	check(m.lag.x < 0.01, "the axe has settled")


func test_a_hard_look_stays_on_screen() -> void:
	var m = Motion.new()
	m.add_look(Vector2(4.0, -3.0), 1.3)
	for _i in 8:
		_idle(m, 1.3)
	check(m.pos.length() < 0.05, "position stays a few centimetres (%s)" % m.pos)
	check(m.rot.length() < 8.0, "rotation stays a few degrees (%s)" % m.rot)


func test_wall_tucks_the_tip_back() -> void:
	var clear = Motion.new()
	var blocked = Motion.new()
	for _i in 20:
		_step(clear, 0.8, 1.0)
		_step(blocked, 0.8, 0.2)
	check(clear.pos.z < 0.01, "open ground leaves the item where the pose put it")
	check(blocked.pos.z > 0.12, "a wall pulls the item back toward the camera")
	check(blocked.tuck > clear.tuck, "the tuck only comes up when the ray hits")


func test_each_held_item_has_its_own_weight() -> void:
	var knife: Dictionary = HandModels.feel(&"flint_knife")
	var axe: Dictionary = HandModels.feel(&"stone_axe")
	var spear: Dictionary = HandModels.feel(&"spear")
	check(float(knife.mass) < float(axe.mass), "a knife is lighter than an axe")
	check(float(spear.length) > float(axe.length), "a spear reaches further than an axe")
	check(float(knife.sprint) < float(axe.sprint), "a knife does not drop like an axe at a run")


func test_melee_refreshes_aim_at_contact() -> void:
	var p := MeleeTestPlayer.new()
	tree.root.add_child(p)
	p.set_process(false)
	p.set_physics_process(false)
	p.ray = RayCast3D.new()
	p.ray.collision_mask = 1
	p.add_child(p.ray)
	var target := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	target.add_child(shape)
	tree.root.add_child(target)
	target.global_position = Vector3(0, 0, -1.5)
	await tree.physics_frame
	p.ray.target_position = Vector3(2.7, 0, 0)
	p.ray.force_raycast_update()
	check(not p.ray.is_colliding(), "the previous aim does not hit the target")
	p.ray.target_position = Vector3(0, 0, -2.7)
	check(p._resolve_swing(), "the strike uses the current aim rather than the previous ray result")
	p.queue_free()
	target.queue_free()
	await tree.process_frame


func _idle(m, mass: float) -> void:
	_step(m, mass, 1.0)


func _step(m, mass: float, hit_ratio: float) -> void:
	m.step(1.0 / 60.0, mass, 1.0, 1.0, 1.0, 1.0, 1.0, false, false, 0.0, false, false, false, false, 0.0, 0.0, hit_ratio)
