extends TestCase
## Combat realism: hit locations, dismemberment (axe), gore toggle, guard/parry, limp, blood.


func _boot() -> GameSession:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.wildlife.enabled = false
	return s


func _teardown(s: GameSession) -> void:
	Settings.set_value("gameplay", "gore", true, false)
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _npc(s: GameSession, _f: String, i: int) -> HumanNPC:
	if not s.world.camps.npcs.has("npc_base_kharum_0"):
		var c := Camps.site(Camps.REGIONAL_BASES["kharum"])
		s.player.global_position = s.world.ground_point(c.x, c.y) + Vector3(120.0, 1.0, 0.0)
		s.world.camps._spawn_regional_guards("kharum", c, int(Camps.REGIONAL_BASES["kharum"].level))
	return s.world.camps.npcs["npc_base_kharum_%d" % i]


func _bone_pos(n: HumanNPC, bone: String) -> Vector3:
	var sk := n._skel
	return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(bone)).origin


func _mid(n: HumanNPC, a: String, b: String) -> Vector3:
	return _bone_pos(n, a).lerp(_bone_pos(n, b), 0.5)


func _axe() -> ItemData:
	return ItemDB.get_item(&"stone_axe")


func test_hit_regions() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 0)
	await tree.physics_frame
	eq(BodyRegions.region_at(n._skel, _bone_pos(n, "head") + Vector3.UP * 0.08), &"head", "head")
	eq(BodyRegions.region_at(n._skel, _mid(n, "spine_02", "spine_03")), &"torso", "torso")
	eq(BodyRegions.region_at(n._skel, _mid(n, "lowerarm_l", "hand_l")), &"arm_l", "left forearm")
	eq(BodyRegions.region_at(n._skel, _mid(n, "calf_r", "foot_r")), &"leg_r", "right shin")
	await _teardown(s)


func test_headshot_multiplier_and_decapitation() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 0)
	await tree.physics_frame
	var hp := n.health
	n.take_damage(10.0, null, _bone_pos(n, "head") + Vector3.UP * 0.08)
	near(hp - n.health, 25.0, 0.01, "head hit ×2.5")
	n.take_damage(12.0, s.player, _bone_pos(n, "head") + Vector3.UP * 0.08, _axe())
	check(not (&"head" in n.severed) and not n.is_dead(), "a light chop to the head hurts but does not behead")
	n.take_damage(30.0, s.player, _bone_pos(n, "head") + Vector3.UP * 0.08, _axe(), true)
	check(&"head" in n.severed, "a heavy axe blow severs the head")
	check(n.is_dead(), "decapitation kills")
	check(n._severed_mod.hidden.has("head"), "head bone hidden on the body")
	await tree.process_frame
	check(tree.get_nodes_in_group("severed").size() == 1, "head detached as a physics object")
	await _teardown(s)


func test_axe_severs_arm_spear_does_not() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 0)
	await tree.physics_frame
	var arm := _mid(n, "lowerarm_r", "hand_r")
	n.take_damage(60.0, s.player, arm, ItemDB.get_item(&"spear"))
	check(not (&"arm_r" in n.severed), "a spear pierces, it does not cut limbs off")
	var m := _npc(s, "kharum", 1)
	arm = _mid(m, "lowerarm_r", "hand_r")
	m.take_damage(30.0, s.player, arm, _axe())
	m.take_damage(30.0, s.player, arm, _axe())
	check(not (&"arm_r" in m.severed), "light chops wound the forearm but leave it on")
	m.take_damage(30.0, s.player, arm, _axe(), true)
	check(&"arm_r" in m.severed, "a heavy axe blow severs the forearm")
	check(not m.armed, "loses the spear with the arm")
	check(m.bleeding > 0.0, "stump bleeds")
	check(m._severed_mod.hidden.has("lowerarm_r") and m._severed_mod.get_parent() == m._skel and m._severed_mod.active,
		"forearm bone collapsed by the skeleton modifier")
	await _teardown(s)


func test_gore_toggle_disables_dismemberment() -> void:
	var s: GameSession = await _boot()
	Settings.set_value("gameplay", "gore", false, false)
	var n := _npc(s, "kharum", 1)
	await tree.physics_frame
	var leg := _mid(n, "calf_l", "foot_l")
	for i in 4:
		n.take_damage(30.0, s.player, leg, _axe())
	check(n.severed.is_empty(), "no severing with gore off")
	await _teardown(s)


func test_corpse_can_be_dismembered() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 1)
	await tree.physics_frame
	n.take_damage(1000.0, s.player)
	check(n.is_dead() and n.is_in_group("corpse"), "dead")
	var leg := _mid(n, "calf_r", "foot_r")
	for i in 3:
		n.take_damage(25.0, s.player, leg, _axe())
	check(&"leg_r" in n.severed, "a corpse can be dismembered")
	await _teardown(s)


func test_death_goes_limp_and_settles() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 1)
	await tree.physics_frame
	var start := n.global_position
	n.take_damage(1000.0, s.player, _mid(n, "spine_02", "spine_03"))
	n.hit_impulse(60.0, Vector3.FORWARD)
	check(n._ragdoll != null and n._ragdoll.bones.size() >= 15, "the body goes limp on physical bones")
	check(not n.armed, "the spear falls from the hand")
	for i in 150:
		await tree.physics_frame
	var pel := n._ragdoll.pelvis_position()
	check(pel.distance_to(start) < 3.0, "the body falls where it stood, not flung away (%.2f m)" % pel.distance_to(start))
	check(pel.y - s.world.height_at(pel.x, pel.z) < 0.5, "the pelvis lies on the ground")
	# once still the physics let go and the pose is kept: the body must stay down (it used to stand back up)
	for i in 420:
		await tree.physics_frame
	check(n._ragdoll.sim == null, "the ragdoll froze once it lay still")
	var sk := n._skel
	var head := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head")).origin
	var pel2 := n._ragdoll.pelvis_position()
	check(head.y - s.world.height_at(head.x, head.z) < 0.6, "the frozen body is still lying down (head %.2f m up)"
		% (head.y - s.world.height_at(head.x, head.z)))
	check(pel2.distance_to(pel) < 0.5, "it stays where it fell (%.2f m)" % pel2.distance_to(pel))
	await _teardown(s)


func test_block_parry_and_npc_guard() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var n := _npc(s, "kharum", 2)
	var front := p.global_position - p.global_transform.basis.z * 1.5
	p._set_blocking(true)
	p._block_started = Time.get_ticks_msec() / 1000.0
	var hp := p.stats.health
	p.take_hit(20.0, &"human", 0.0, front, n)
	near(p.stats.health, hp, 0.01, "perfect parry: no damage")
	check(n.is_staggered(), "parry staggers the attacker")
	p._block_started -= 1.0
	p.take_hit(20.0, &"human", 0.0, front, n)
	near(hp - p.stats.health, 5.0, 0.01, "regular block takes 25 %")
	p._set_blocking(false)
	p.take_hit(20.0, &"human", 0.0, front, n)
	near(hp - p.stats.health, 25.0, 0.01, "unblocked takes full")
	await tree.physics_frame
	var g := _npc(s, "kharum", 4)
	g.look_at(p.global_position)
	g.rotation.y += PI
	g._guard_t = 1.0
	var ghp := g.health
	g.take_damage(20.0, p, Vector3.INF)
	near(ghp - g.health, 7.0, 0.01, "NPC guard blocks 65 %")
	await _teardown(s)


func test_npc_dodges_out_of_reach() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	var n := _npc(s, "kharum", 1)
	var at := p.global_position - p.global_transform.basis.z * 2.0
	n.global_position = s.world.ground_point(at.x, at.z) + Vector3.UP * 0.1
	n.armed = true
	n._engage(p)
	await tree.physics_frame
	var start := n.global_position.distance_to(p.global_position)
	var away := n.global_position - p.global_position
	away.y = 0.0
	n._dodge_dir = away.normalized()
	n._dodge_t = 0.42
	for i in 30:
		await tree.physics_frame
	var gained := n.global_position.distance_to(p.global_position) - start
	check(gained > 0.6, "a dodge skips it out of reach (%.2f m)" % gained)
	await _teardown(s)


func test_leg_wound_limp_and_blood_trail() -> void:
	var s: GameSession = await _boot()
	var n := _npc(s, "kharum", 3)
	await tree.physics_frame
	n.take_damage(40.0, s.player, _mid(n, "calf_l", "foot_l"), ItemDB.get_item(&"flint_knife"))
	check(n._limp < 1.0, "wounded leg → limp")
	var before := tree.get_nodes_in_group("blood").size()
	var deer := s.world.wildlife.spawn(&"deer", s.player.global_position + Vector3(10, 0.5, 0))
	await tree.physics_frame
	deer.take_damage(10.0, s.player)
	deer._speed = 9.0
	for i in 30:
		deer._blood_trail(0.1)
	check(tree.get_nodes_in_group("blood").size() > before + 2, "wounded animal leaves a blood trail")
	await _teardown(s)


func _button(p: Player, action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	p._unhandled_input(ev)


func _arm_at_rest(p: Player) -> bool:
	return p.swing_rot.length() < 0.01 and p.swing_pos.length() < 0.001 and absf(p.swing_twist) < 0.01


func test_the_player_stands_on_the_ground_and_punches_with_both_hands() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	for i in 30:
		await tree.physics_frame
	check(p.body._offset.y <= 0.001, "the body is never lifted off its feet (%.3f)" % p.body._offset.y)
	var hands := {}
	for k in 2:
		p.stats.stamina = 100.0
		p._swing_cd = 0.0
		p.swing()
		check(p._swinging, "a punch")
		hands[p._left_fist] = true
		for i in 90:
			await tree.physics_frame
	eq(hands.size(), 2, "left and right in turn")
	var arm := p.body._skel.find_bone("upperarm_r")
	check(not arm in p.body._trims[0].hidden, "empty hands at rest: the body has its own arms")
	var cam := Camera3D.new()
	s.world.add_child(cam)
	cam.make_current()
	await tree.process_frame
	await tree.process_frame
	check(not p.body.visible_model.visible, "from outside the headless body is not drawn")
	var skin := p.body.shadow_model.find_children("*", "GeometryInstance3D", true, false)[0] as GeometryInstance3D
	eq(skin.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "the whole man is")
	p.camera.make_current()
	await tree.process_frame
	await tree.process_frame
	check(p.body.visible_model.visible, "and back behind his own eyes")
	cam.queue_free()
	check(p.swing_step.length() < 0.001 and absf(p.swing_reach) < 0.001 and p.swing_cock.length() < 0.01, "and back at rest")
	p.stats.stamina = 100.0
	p._swing_cd = 0.0
	p._reeling = 0.0
	p.swing(true)
	for i in 6:
		await tree.physics_frame
	p._reel(10.0)
	for i in 60:
		await tree.physics_frame
	check(p.swing_step.length() < 0.001 and p.swing_cam.length() < 0.01, "a blow broken off by a hit lets the view come back")
	await _teardown(s)


func test_screen_lowers_a_held_guard() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	_button(p, &"secondary_action", true)
	check(p.blocking, "RMB raises the guard")
	for i in 20:
		await tree.physics_frame
	check(not _arm_at_rest(p), "the arm is up")
	s.open_inventory()
	check(not p.input_enabled and not p.blocking, "the inventory lowers the guard")
	_button(p, &"secondary_action", false)  # not heard: the screen is open
	for i in 30:
		await tree.physics_frame
	check(_arm_at_rest(p), "the arm is back at rest")
	s.inventory_screen.close()
	check(p.input_enabled and not p.blocking, "no guard after the screen closes")
	_button(p, &"secondary_action", true)
	check(p.blocking, "the guard can be raised again")
	await _teardown(s)


func test_screen_lets_the_bowstring_down() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	p.inventory.add_item(&"bow")
	p.equip_id(&"bow")
	p.inventory.add_item(&"arrow", 3)
	var wear: int = p.inventory.hand.durability
	Input.action_press(&"secondary_action")  # still down when the screen opens
	_button(p, &"secondary_action", true)
	_button(p, &"primary_action", true)
	p._tick_draw(Player.BOW_DRAW_TIME)
	check(p.drawing and p.aiming, "the bow is drawn and aimed")
	s.open_inventory()
	check(not p.drawing and not p.aiming, "the inventory lets the string down and ends the aim")
	Input.action_release(&"secondary_action")
	_button(p, &"primary_action", false)
	_button(p, &"secondary_action", false)
	for i in 30:
		await tree.physics_frame
	s.inventory_screen.close()
	await tree.physics_frame
	check(not p.drawing and not p.aiming, "still down after the screen closes")
	eq(p.inventory.count_of(&"arrow"), 3, "no arrow lost")
	eq(p.inventory.hand.durability, wear, "no shot wears the bow")
	await _teardown(s)


func test_screen_cancels_a_charged_blow() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	p.inventory.add_item(&"stone_axe")
	p.equip_id(&"stone_axe")
	_button(p, &"primary_action", true)
	check(p._charging, "holding LMB charges a blow")
	for i in 40:
		await tree.physics_frame
	check(p._charging and not _arm_at_rest(p), "the axe is drawn back")
	var combo := p._combo
	s.open_inventory()
	check(not p._charging, "the inventory cancels the charge")
	_button(p, &"primary_action", false)
	for i in 110:  # past the 1.4 s at which a held charge strikes by itself
		await tree.physics_frame
	check(not p._swinging and p._combo == combo, "no blow is struck behind the screen")
	check(_arm_at_rest(p), "the axe is back at rest")
	s.inventory_screen.close()
	# a blow already under way is not cut short
	p.swing()
	check(p._swinging, "a new blow starts after the screen closes")
	p.input_enabled = false
	p.input_enabled = false
	check(p._swinging, "taking control leaves the blow under way")
	for i in 150:
		await tree.physics_frame
	check(not p._swinging and _arm_at_rest(p), "that blow ends normally")
	p.input_enabled = true
	await _teardown(s)


func test_guard_released_mid_blow_does_not_stick_the_arm() -> void:
	var s: GameSession = await _boot()
	var p := s.player
	_button(p, &"primary_action", true)
	_button(p, &"secondary_action", true)
	_button(p, &"primary_action", false)
	check(p._swinging and p.blocking, "a blow struck with the guard button held")
	_button(p, &"secondary_action", false)
	for i in 150:
		await tree.physics_frame
	check(not p._swinging and _arm_at_rest(p), "the blow ends and frees the arm")
	await _teardown(s)
