extends TestCase

const RECIPES := [&"stone_axe", &"bandage", &"flint_knife", &"torch", &"spear", &"club", &"rope", &"meat_skewer", &"fish_skewer"]
const PIECES := [&"campfire", &"canopy", &"leaf_bed"]


func test_open_night_limits_lists() -> void:
	var session := Node.new()
	tree.root.add_child(session)
	var night := FirstNight.new()
	night.name = "FirstNight"
	session.add_child(night)
	var who := Node.new()
	session.add_child(who)
	check(FirstNight.limits_lists(who), "an open night limits the lists")
	night._won = true
	check(not FirstNight.limits_lists(who), "a won night opens the lists")
	session.remove_child(night)
	night.free()
	check(not FirstNight.limits_lists(who), "without the night the lists stay open")
	session.free()


func test_lists_the_first_night_set() -> void:
	eq(FirstNightKit.RECIPES, RECIPES, "the recipes the HUD and the opening missions ask for")
	eq(FirstNightKit.RECIPES[0], &"stone_axe", "stone axe is first")
	eq(FirstNightKit.RECIPES[1], &"bandage", "bandage is second")
	eq(FirstNightKit.PIECES, PIECES, "the pieces the HUD and the opening missions ask for")
	eq(FirstNightKit.PIECES[0], &"campfire", "campfire is first")
	eq(FirstNightKit.PIECES[1], &"canopy", "canopy is second")


func test_allowed_recipe_accepts_only_the_kit() -> void:
	var kit := FirstNightKit.new()
	for id: StringName in RECIPES:
		check(kit.allowed_recipe(id), "%s allowed" % id)
	for id in [&"bow", &"bone_knife", &"workbench_kit", &"waterskin", &"campfire", &"canopy", &""]:
		check(not kit.allowed_recipe(StringName(id)), "%s is not a kit recipe" % id)
	var listed := 0
	for recipe: RecipeData in ItemDB.all_recipes():
		if kit.allowed_recipe(recipe.id):
			listed += 1
	eq(listed, RECIPES.size(), "no other table recipe is allowed")


func test_allowed_piece_accepts_only_the_kit() -> void:
	var kit := FirstNightKit.new()
	for id: StringName in PIECES:
		check(kit.allowed_piece(id), "%s allowed" % id)
	for id in [&"hut", &"bonfire", &"lookout", &"workbench", &"stone_axe", &"bandage", &""]:
		check(not kit.allowed_piece(StringName(id)), "%s is not a kit piece" % id)
	var listed := 0
	for id: StringName in ItemDB.piece_order:
		if kit.allowed_piece(id):
			listed += 1
	eq(listed, PIECES.size(), "no other table piece is allowed")


func test_axe_and_bandage_are_hand_recipes() -> void:
	var axe := ItemDB.get_recipe(&"stone_axe")
	check(axe != null, "stone axe row")
	eq(axe.ingredients.size(), 3, "axe ingredient count")
	eq(int(axe.ingredients[&"stick"]), 1, "axe stick")
	eq(int(axe.ingredients[&"stone"]), 1, "axe stone")
	eq(int(axe.ingredients[&"fiber"]), 3, "axe fiber")
	eq(axe.station, &"", "axe needs no station")
	eq(axe.required_tag, &"", "axe needs no tool")
	var bandage := ItemDB.get_recipe(&"bandage")
	check(bandage != null, "bandage row")
	eq(bandage.ingredients.size(), 1, "bandage ingredient count")
	eq(int(bandage.ingredients[&"fiber"]), 4, "bandage is four fiber")
	eq(bandage.station, &"", "bandage needs no station")
	eq(bandage.required_tag, &"", "bandage needs no tool")
	var inv := Inventory.new(8)
	inv.add_item(&"stick", 1)
	inv.add_item(&"stone", 1)
	inv.add_item(&"fiber", 7)
	var made := Crafting.craft(axe, inv, [])
	check(made.ok, "axe crafted")
	eq(inv.count_of(&"stone_axe"), 1, "axe produced")
	eq(inv.count_of(&"fiber"), 4, "axe spent three fiber")
	made = Crafting.craft(bandage, inv, [])
	check(made.ok, "bandage crafted")
	eq(inv.count_of(&"bandage"), 1, "bandage produced")
	eq(inv.count_of(&"fiber"), 0, "bandage spent four fiber")


func test_campfire_is_the_station_and_canopy_is_the_shelter() -> void:
	var fire := ItemDB.get_piece(&"campfire")
	eq(str(fire.get("structure", "")), "campfire", "campfire piece spawns the campfire station")
	var canopy := ItemDB.get_piece(&"canopy")
	eq(str(canopy.get("class", "")), "shelter", "canopy class")
	near(float(canopy.get("shelter", 0.0)), 4.0, 0.001, "canopy shelter value")
	check(int((canopy.get("cost", {}) as Dictionary).get("log", 0)) > 0, "canopy costs carried logs")
