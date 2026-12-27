extends TestCase


func test_stacking_and_overflow() -> void:
	var inv := Inventory.new(3)
	eq(inv.add_item(&"stick", 25), 0, "25 sticks fit in one stack (limit 30)")
	eq(inv.add_item(&"stick", 70), 5, "overflow beyond 3×30 returned")
	eq(inv.count_of(&"stick"), 90, "total sticks")
	eq(inv.free_slots(), 0, "all slots used")


func test_durability_items_do_not_stack() -> void:
	var inv := Inventory.new(4)
	eq(inv.add_item(&"stone_axe", 2), 0, "two axes fit")
	check(inv.get_slot(0).count == 1 and inv.get_slot(1).count == 1, "axes in separate slots")
	eq(inv.get_slot(0).durability, ItemDB.get_item(&"stone_axe").max_durability, "fresh durability")


func test_remove_all_or_nothing() -> void:
	var inv := Inventory.new(4)
	inv.add_item(&"fiber", 5)
	check(not inv.remove_item(&"fiber", 6), "cannot remove more than owned")
	eq(inv.count_of(&"fiber"), 5, "nothing removed on failure")
	check(inv.remove_item(&"fiber", 5), "remove exact")
	eq(inv.free_slots(), 4, "slot freed")


func test_equip_and_wear() -> void:
	var inv := Inventory.new(4)
	inv.add_item(&"flint_knife")
	check(inv.equip_slot(0), "knife equips")
	check(inv.get_slot(0) == null and inv.hand != null, "moved to hand")
	check(inv.has_tag(&"tool_knife"), "hand counts for tool tags")
	eq(inv.count_of(&"flint_knife"), 0, "hand excluded from consumable counts")
	var dur := inv.hand.durability
	check(not inv.wear_hand(1), "does not break on first use")
	eq(inv.hand.durability, dur - 1, "durability decreases")
	check(inv.wear_hand(10000), "breaks when worn out")
	check(inv.hand == null, "broken tool removed")
	inv.add_item(&"berries", 3)
	check(not inv.equip_slot(0), "food is not equippable")


func test_bag_grows_and_is_saved() -> void:
	var inv := Inventory.new()
	eq(inv.size, 24, "the first bag")
	check(not inv.enlarge(), "nothing to sew from")
	inv.add_item(&"hide", 3)
	inv.add_item(&"rope", 1)
	check(inv.enlarge(), "a bigger bag is sewn")
	eq(inv.size, 30, "it holds more")
	eq(inv.count_of(&"hide"), 1, "two hides went into it")
	inv.slots[29] = ItemStack.new(&"stone", 4)
	var back := Inventory.new()
	back.from_dict(JSON.parse_string(JSON.stringify(inv.to_dict())))
	eq(back.size, 30, "the bag is saved")
	eq(back.count_of(&"stone"), 4, "with what lies in its new slots")
	back.from_dict({"slots": []})
	eq(back.size, 24, "an older save has the first bag")
	inv.bag = Inventory.BAGS.size()
	check(inv.next_bag().is_empty() and not inv.can_enlarge(), "there is a biggest one")


func test_swap_merges_stacks() -> void:
	var inv := Inventory.new(4)
	inv.add_item(&"stone", 15)
	inv.slots[1] = ItemStack.new(&"stone", 10)
	inv.swap_slots(1, 0)
	eq(inv.get_slot(0).count, 20, "merged up to stack limit")
	eq(inv.get_slot(1).count, 5, "remainder stays")


func test_serialization_roundtrip() -> void:
	var inv := Inventory.new(6)
	inv.add_item(&"stone", 7)
	inv.add_item(&"stone_axe")
	inv.equip_slot(1)
	inv.wear_hand(5)
	var json := JSON.stringify(inv.to_dict())
	var inv2 := Inventory.new(6)
	inv2.from_dict(JSON.parse_string(json))
	eq(inv2.count_of(&"stone"), 7, "stones restored")
	eq(inv2.hand.id, &"stone_axe", "hand restored")
	eq(inv2.hand.durability, ItemDB.get_item(&"stone_axe").max_durability - 5, "durability restored")


func test_weapon_wheel_and_cycling() -> void:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	var p := s.player
	p.inventory.clear()
	p.inventory.hand = null
	for id: StringName in [&"torch", &"spear", &"stone_axe"]:
		p.inventory.add_item(id)
	p.inventory.add_item(&"berries", 5)
	var ids := p.equippable_choices()
	eq(ids.size(), 3, "only things you can hold are on the wheel")
	eq(ItemDB.get_item(ids[0]).category, &"weapon", "weapons come first")
	p.equip_id(&"stone_axe")
	eq(p.inventory.hand.id, &"stone_axe", "picked from the wheel")
	p.cycle_weapon(1)
	check(p.inventory.hand.id != &"stone_axe", "mouse wheel cycles to the next weapon")
	s.weapon_wheel.open()
	check(s.weapon_wheel.visible and Engine.time_scale < 1.0, "the wheel slows time")
	s.weapon_wheel._sel = 0
	s.weapon_wheel.close(true)
	check(p.inventory.hand == null and is_equal_approx(Engine.time_scale, 1.0), "bare hands sector puts the weapon away, time back to normal")
	s.queue_free()
	await tree.process_frame


## The bag's page lies still when nothing changes: rebuilt every frame, its buttons went before a click was over.
func test_bag_page_rests_and_drops() -> void:
	Game.pending_save = {}
	var s: GameSession = load("res://scenes/game.tscn").instantiate()
	tree.root.add_child(s)
	for i in 4:
		await tree.physics_frame
	s.world.story.active = false
	s.world.wildlife.enabled = false
	for id: StringName in [&"stick", &"stone", &"fiber", &"flint"]:
		s.player.inventory.add_item(id, 5)
	var page := s.inventory_screen
	page.open()
	for i in 30:
		await tree.process_frame
	for slot in 4:
		page._select(slot)
		for i in 10:
			await tree.process_frame
		var built := [0]
		var count := func(_c: Node) -> void: built[0] += 1
		page._detail_buttons.child_entered_tree.connect(count)
		for i in 20:
			await tree.process_frame
		page._detail_buttons.child_entered_tree.disconnect(count)
		check(built[0] == 0, "the page is not rebuilt while nothing changes (slot %d)" % slot)
	page._select(0)
	for i in 5:
		await tree.process_frame
	var had := s.player.inventory.get_slot(0).count
	(page._detail_buttons.get_child(-2) as Button).pressed.emit()
	eq(s.player.inventory.get_slot(0).count, had - 1, "the small button drops one piece")
	for i in 5:
		await tree.process_frame
	(page._detail_buttons.get_child(-1) as Button).pressed.emit()
	check(s.player.inventory.get_slot(0) == null, "the big one drops the stack")
	s.queue_free()
	await tree.process_frame
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
