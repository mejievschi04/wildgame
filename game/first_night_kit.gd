class_name FirstNightKit
extends RefCounted
## First-night craft gate: stone axe, bandage, campfire, canopy.
## Other recipes and pieces stay in the tables. This only says which of them the night allows.


const RECIPES := [&"stone_axe", &"bandage"]
const PIECES := [&"campfire", &"canopy"]


## True when id is one of RECIPES, ItemDB still has that row, and Crafting can make it by hand.
func allowed_recipe(id: StringName) -> bool:
	if not RECIPES.has(id):
		return false
	var recipe := ItemDB.get_recipe(id)
	if recipe == null or ItemDB.get_item(recipe.result) == null:
		return false
	var inv := Inventory.new()
	for ing: StringName in recipe.ingredients.keys():
		var need := int(recipe.ingredients[ing])
		if need > 0 and inv.add_item(ing, need) != 0:
			return false
	return bool(Crafting.check(recipe, inv, []).ok)


## True when id is one of PIECES and ItemDB still defines it.
func allowed_piece(id: StringName) -> bool:
	if not PIECES.has(id):
		return false
	return not ItemDB.get_piece(id).is_empty()
