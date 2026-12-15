class_name FirstNightKit
extends RefCounted
## First-night craft gate: what the HUD and the opening missions ask for before the sunrise of day 2.
## Other recipes and pieces stay in the tables. This only says which of them the night allows.


const RECIPES := [&"stone_axe", &"bandage", &"flint_knife", &"torch", &"spear", &"club", &"rope", &"meat_skewer", &"fish_skewer"]
const PIECES := [&"campfire", &"canopy", &"leaf_bed"]


## True when id is one of RECIPES, ItemDB still has that row, and the kit itself supplies its station and its tool.
func allowed_recipe(id: StringName) -> bool:
	if not RECIPES.has(id):
		return false
	var recipe := ItemDB.get_recipe(id)
	if recipe == null or ItemDB.get_item(recipe.result) == null:
		return false
	if recipe.station != &"" and not allowed_piece(recipe.station):
		return false
	return recipe.required_tag == &"" or _makes_tool(recipe.required_tag)


func _makes_tool(tag: StringName) -> bool:
	for id: StringName in RECIPES:
		var recipe := ItemDB.get_recipe(id)
		var made := ItemDB.get_item(recipe.result) if recipe != null else null
		if made != null and made.has_tag(tag):
			return true
	return false


## True when id is one of PIECES and ItemDB still defines it.
func allowed_piece(id: StringName) -> bool:
	if not PIECES.has(id):
		return false
	return not ItemDB.get_piece(id).is_empty()
