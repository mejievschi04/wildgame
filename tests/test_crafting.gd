extends TestCase


func test_missing_ingredients() -> void:
	var inv := Inventory.new(8)
	inv.add_item(&"stick", 1)
	var res := Crafting.check(ItemDB.get_recipe(&"stone_axe"), inv, [])
	check(not res.ok, "cannot craft without ingredients")
	eq(res.missing.get(&"stone", 0), 1, "stone missing")
	eq(res.missing.get(&"fiber", 0), 3, "fiber missing")


func test_tool_requirement() -> void:
	var inv := Inventory.new(8)
	inv.add_item(&"flint", 2)
	inv.add_item(&"fiber", 1)
	var r := ItemDB.get_recipe(&"flint_knife")
	check(not Crafting.check(r, inv, []).tool_ok, "knife needs a hammerstone")
	inv.add_item(&"stone", 1)
	check(not Crafting.check(r, inv, []).tool_ok, "a stone in the bag is not in the hand")
	check(inv.equip_slot(inv.first_slot_of(&"stone")), "the stone can be held")
	check(Crafting.check(r, inv, []).ok, "a stone in the hand is the hammer")


func test_station_requirement() -> void:
	var inv := Inventory.new(8)
	inv.add_item(&"stick", 1)
	inv.add_item(&"fiber", 3)
	var r := ItemDB.get_recipe(&"torch")
	check(not Crafting.check(r, inv, []).ok, "torch needs a lit campfire")
	check(Crafting.check(r, inv, [&"campfire"]).ok, "near campfire ok")


func test_craft_consumes_and_produces() -> void:
	var inv := Inventory.new(8)
	inv.add_item(&"stick", 3)
	inv.add_item(&"stone", 2)
	inv.add_item(&"fiber", 5)
	var res := Crafting.craft(ItemDB.get_recipe(&"stone_axe"), inv, [])
	check(res.ok, "crafted")
	eq(inv.count_of(&"stone_axe"), 1, "axe produced")
	eq(inv.count_of(&"stick"), 2, "stick consumed")
	eq(inv.count_of(&"stone"), 1, "stone consumed")
	eq(inv.count_of(&"fiber"), 2, "fiber consumed")


func test_full_inventory_reports_leftover() -> void:
	var inv := Inventory.new(2)
	inv.add_item(&"fiber", 4)
	inv.add_item(&"berries", 30)
	var res := Crafting.craft(ItemDB.get_recipe(&"bandage"), inv, [])
	check(res.ok, "crafted even when the freed slot is reused")
	inv = Inventory.new(1)
	inv.add_item(&"fiber", 40)
	res = Crafting.craft(ItemDB.get_recipe(&"bandage"), inv, [])
	check(res.ok and int(res.leftover) == 1, "result reported as leftover when no room")


func test_hunting_material_progression() -> void:
	var inv := Inventory.new(12)
	inv.add_item(&"hide", 1)
	inv.add_item(&"herb", 2)
	inv.add_item(&"flint_knife", 1)
	check(inv.equip_slot(inv.first_slot_of(&"flint_knife")), "the knife is held")
	var leather := ItemDB.get_recipe(&"leather")
	check(Crafting.craft(leather, inv, []).ok, "hide and herbs make leather")
	eq(inv.count_of(&"leather"), 1, "leather produced")
	inv.add_item(&"sinew_cord", 1)
	inv.add_item(&"bone_needle", 1)
	check(inv.equip_slot(inv.first_slot_of(&"bone_needle")), "the needle is held")
	check(Crafting.craft(ItemDB.get_recipe(&"waterskin"), inv, []).ok, "leather and sinew make a waterskin")
	eq(inv.count_of(&"waterskin_empty"), 1, "waterskin produced")
	eq(inv.count_of(&"leather"), 0, "leather consumed")
	eq(inv.count_of(&"sinew_cord"), 0, "sinew cord consumed")


func test_each_product_has_one_recipe() -> void:
	# a later station or a rarer stone gives a second way to these
	const SECOND_WAYS: Array[StringName] = [&"leather_tanned", &"copper_ingot_coal", &"arrow_obsidian", &"amulet_silver", &"amulet_diamond"]
	var results := {}
	for recipe: RecipeData in ItemDB.all_recipes():
		if recipe.id in SECOND_WAYS:
			continue
		check(not results.has(recipe.result), "one recipe for %s" % recipe.result)
		results[recipe.result] = true


func test_splint_treats_fracture() -> void:
	var stats := SurvivalStats.new()
	stats.add_condition(&"fracture")
	stats.consume(ItemDB.get_item(&"splint"))
	check(not stats.has_condition(&"fracture"), "splint treats fracture")


func test_special_arrows_require_normal_arrows() -> void:
	var inv := Inventory.new(12)
	inv.add_item(&"arrow", 4)
	inv.add_item(&"bone", 2)
	inv.add_item(&"sinew_cord", 1)
	inv.add_item(&"flint_knife", 1)
	check(inv.equip_slot(inv.first_slot_of(&"flint_knife")), "the knife is held")
	check(Crafting.craft(ItemDB.get_recipe(&"arrow_heavy"), inv, []).ok, "heavy arrows crafted")
	eq(inv.count_of(&"arrow"), 0, "normal arrows consumed")
	eq(inv.count_of(&"arrow_heavy"), 4, "heavy arrows produced")
	check(ItemDB.get_item(&"arrow_heavy").damage > ItemDB.get_item(&"arrow").damage, "heavy arrows deal more damage")
	eq(ItemDB.get_recipe(&"meat_dried").station, &"drying_rack", "dried meat is made at the rack")


func test_arrow_skill_uses_real_recipes() -> void:
	var book := SkillBook.new()
	book.points = 1
	check(book.learn(&"craft_arrows"), "the arrow skill is learned")
	eq(book.craft_extra(ItemDB.get_recipe(&"arrow")), 4, "plain arrows")
	eq(book.craft_extra(ItemDB.get_recipe(&"arrow_fire")), 4, "fire arrows")
	eq(book.craft_extra(ItemDB.get_recipe(&"arrow_poison")), 4, "poison arrows")
	eq(book.craft_extra(ItemDB.get_recipe(&"arrow_heavy")), 4, "heavy arrows")
	var missing := RecipeData.new()
	missing.id = &"bone_arrow"
	eq(book.craft_extra(missing), 0, "bone_arrow is not a recipe")
