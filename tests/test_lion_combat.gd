extends TestCase
## The cave lion's own fighting (world/lion_fighter.gd, docs/LION_COMBAT.md): only the lion gets it, its clips are
## there, the leap is a capped ballistic arc, holds and rides go by size, reactions go by force.

## Every clip the lion's fighting plays (library "x" of AN_Lion_Textured_attacks.tres; roar is the rig's own roar).
const CLIPS := ["combat_idle", "combat_walk", "strafe_left", "strafe_right", "crouch_approach", "swipe_left",
	"swipe_right", "double_swipe", "bite_front", "bite_left", "bite_right", "running_attack", "pounce_start",
	"pounce_air", "pounce_land", "pounce_miss", "rear_up", "rear_swipe_left", "rear_swipe_right", "rear_shove",
	"rear_land", "grapple_start", "grapple_hold", "grapple_release", "takedown", "ground_pin", "dodge_left",
	"dodge_right", "jump_back", "hit_front", "hit_left", "hit_right", "heavy_stagger", "fall_left", "fall_right",
	"get_up", "get_up_right", "roar", "exhausted_idle"]


func _spawn(species: StringName, pos: Vector3, seed: int) -> Animal:
	var an := Animal.new()
	an.setup(species, null, pos, seed)
	tree.root.add_child(an)
	an.set_physics_process(false)
	return an


func test_only_the_lion_fights_its_own_way() -> void:
	var lion := _spawn(&"lion", Vector3.ZERO, 1)
	var wolf := _spawn(&"wolf", Vector3(20, 0, 0), 2)
	var sabre := _spawn(&"smilodon", Vector3(-20, 0, 0), 3)
	await tree.process_frame
	check(lion.lion != null, "the lion has its LionFighter")
	check(wolf.lion == null, "the wolf keeps the shared fighting")
	check(sabre.lion == null, "the smilodon keeps the shared fighting")
	for key in ["paw_l", "paw_r", "jaw", "chest"]:
		check(lion.lion.points.has(key) and lion.lion.points[key] is BoneAttachment3D, "hit sphere on the %s" % key)
	check(lion.lion.body != null, "the procedural body layer is on the rig")
	for c: String in CLIPS:
		check(lion._anim.has_animation("x/" + c), "lion clip x/%s exists" % c)
	for n in [lion, wolf, sabre]:
		n.queue_free()


func test_moves_are_measured_by_their_leading_part() -> void:
	var lion := _spawn(&"lion", Vector3.ZERO, 4)
	await tree.process_frame
	var tbl: Dictionary = AnimalAnatomy.STRIKES[&"lion"]
	eq(String(tbl["x/swipe_left"].bone), "hand.L", "a left swipe leads with the left paw")
	eq(String(tbl["x/swipe_right"].bone), "hand.R", "a right swipe leads with the right paw")
	eq(String(tbl["x/bite_front"].bone), "jaw", "a bite leads with the jaw")
	check(float((tbl["x/swipe_left"].at as Vector3).x) < float((tbl["x/swipe_right"].at as Vector3).x),
		"the left paw lands to the left of the right paw")
	lion.queue_free()


func test_leap_is_ballistic_and_capped() -> void:
	var lion := _spawn(&"lion", Vector3.ZERO, 5)
	await tree.process_frame
	var l := lion.lion
	lion._speed = 0.0
	var short_v := l._takeoff_speed(3.0)
	var far := l._takeoff_speed(40.0)
	near(far, LionFighter.LEAP_STAND, 0.01, "from a stand no leap is faster than its standing bound")
	check(short_v < far, "a short leap needs less speed")
	var ang := deg_to_rad(LionFighter.LEAP_ANGLE)
	var reach := far * far * sin(2.0 * ang) / lion._gravity
	check(reach < 9.0, "a standing leap carries well under 9 m (%.1f m)" % reach)
	lion._speed = 11.0
	check(l._takeoff_speed(40.0) <= LionFighter.LEAP_MAX + 0.001, "a run-up adds speed only up to the cap")
	lion.queue_free()


func test_holds_and_rides_go_by_size() -> void:
	var lion := _spawn(&"lion", Vector3.ZERO, 6)
	var deer := _spawn(&"deer", Vector3(6, 0, 0), 7)
	var bison := _spawn(&"bison", Vector3(12, 0, 0), 8)
	var rhino := _spawn(&"rhino", Vector3(-12, 0, 0), 9)
	var mammoth := _spawn(&"mammoth", Vector3(0, 0, 25), 10)
	var other := _spawn(&"lion", Vector3(0, 0, -8), 11)
	await tree.process_frame
	var l := lion.lion
	check(l.grapple_ok(deer), "a deer can be grappled")
	check(l.grapple_ok(other), "another lion can be grappled")
	check(not l.grapple_ok(bison) and not l.grapple_ok(rhino) and not l.grapple_ok(mammoth), "no bull, rhino or mammoth is held")
	check(l.can_mount(bison), "a bison is ridden")
	check(not l.can_mount(rhino) and not l.can_mount(mammoth) and not l.can_mount(deer), "a rhino, a mammoth or a deer is not ridden")
	eq(l.takedown_chance(mammoth), 0.0, "a mammoth is never taken down")
	eq(l.takedown_chance(rhino), 0.0, "a rhino is never taken down")
	check(l.takedown_chance(deer) > l.takedown_chance(other), "a deer goes down more easily than another lion")
	check(l.rear_ok(other) and not l.rear_ok(deer), "it rears against a cat, not against a deer")
	for n in [lion, deer, bison, rhino, mammoth, other]:
		n.queue_free()


func test_reactions_by_force() -> void:
	var lion := _spawn(&"lion", Vector3.ZERO, 12)
	await tree.process_frame
	var l := lion.lion
	var right := AnimalAnatomy.facing_of(lion).cross(Vector3.UP)
	check(l.react(0.3, right), "a light blow is the lion's own reaction")
	eq(l.react_clip, "x/hit_left", "a blow from its left pushes it right: hit_left")
	l._steady_until = 0.0
	check(l.react(2.0, -AnimalAnatomy.facing_of(lion)), "a heavy blow")
	eq(l.react_clip, "x/heavy_stagger", "a heavy blow staggers it")
	l._steady_until = 0.0
	lion._stagger_t = 0.0
	check(l.react(3.0, right), "a blow that knocks it off its feet")
	eq(l.react_clip, "x/fall_right", "pushed right, it falls on its right side")
	check(not l.react(Animal.KNOCK_OVER + 1.0, right), "a blow that bowls it right over is left to the ragdoll")
	lion.queue_free()


func test_swept_contact() -> void:
	var lion := _spawn(&"lion", Vector3.ZERO, 13)
	var deer := _spawn(&"deer", Vector3(0, 0, -30), 14)
	await tree.process_frame
	var l := lion.lion
	l.after_pose()
	check(l.touching(deer) == Vector3.INF, "nothing touches a deer 30 m off")
	# the paw passed through the deer's body between two frames: the sweep still catches it
	var paw: Vector3 = (l.points["paw_r"] as BoneAttachment3D).global_position
	var body := AnimalAnatomy.body_of(deer)
	var centre: Vector3 = ((body[0] as Vector3) + (body[1] as Vector3)) * 0.5
	deer.global_position += (paw + Vector3(0, 0, -0.3)) - centre
	l._prev["paw_r"] = paw + Vector3(0, 0, -0.6)
	l.lead = "paw_r"
	check(l.touching(deer) != Vector3.INF, "a paw swept through the body between frames lands")
	lion.queue_free()
	deer.queue_free()
