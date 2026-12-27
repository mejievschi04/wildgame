class_name SkillBook
extends RefCounted
## Far Cry Primal style: four trees, one point per level, each skill spent once.
## XP comes from the things you already do (gather, skin, hunt, craft, build).

signal changed
signal leveled(level: int)

const XP := {
	&"gather": 4,
	&"skin": 8,
	&"butcher": 10,
	&"craft": 6,
	&"kill": 12,
	&"kill_danger": 28,
	&"build": 10,
}

var level := 1
var xp := 0
var points := 0
var known: Array[StringName] = []
var _defs: Dictionary = {}
var _trees: Array[String] = []
var _order: Array[StringName] = []


func _init() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/skills.json"))
	if parsed is Dictionary:
		for t in parsed.get("trees", []):
			_trees.append(str(t))
		for row in parsed.get("skills", []):
			if row is Dictionary:
				var id := StringName(str(row.get("id", "")))
				_defs[id] = row
				_order.append(id)


func trees() -> Array[String]:
	return _trees


func in_tree(tree: String) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _order:
		if str(_defs[id].get("tree", "")) == tree:
			out.append(id)
	return out


func has(id: StringName) -> bool:
	return id in known


func xp_for(at_level: int) -> int:
	return 20 + (at_level - 1) * 18


func add_xp(kind: StringName) -> int:
	var gain := int(XP.get(kind, 0))
	if gain <= 0:
		return 0
	xp += gain
	var got := 0
	while xp >= xp_for(level):
		xp -= xp_for(level)
		level += 1
		points += 1
		got += 1
		leveled.emit(level)
	changed.emit()
	return got


## The skills that come before this one.
func needs(id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for req in _defs.get(id, {}).get("requires", []):
		out.append(StringName(str(req)))
	return out


func can_learn(id: StringName) -> bool:
	if has(id) or points <= 0 or not _defs.has(id):
		return false
	return needs(id).all(has)


func learn(id: StringName) -> bool:
	if not can_learn(id):
		return false
	points -= 1
	known.append(id)
	changed.emit()
	return true


func gather_extra() -> int:
	return (1 if has(&"find_resources") else 0) + (1 if has(&"find_resources_2") else 0)


func meat_extra() -> int:
	return 2 if has(&"skin_meat") else 0


func hide_extra() -> int:
	return 2 if has(&"skin_hide") else 0


func map_radius(base: float) -> float:
	if has(&"reveal_land_2"):
		return 260.0
	if has(&"reveal_land"):
		return 180.0
	return base


func animal_damage(amount: float) -> float:
	if has(&"animal_wounds_2"):
		return amount * 1.6
	if has(&"animal_wounds"):
		return amount * 1.3
	return amount


func craft_extra(recipe) -> int:
	if recipe == null:
		return 0
	if has(&"craft_arrows") and recipe.id in [&"arrow", &"arrow_obsidian", &"arrow_fire", &"arrow_poison", &"arrow_heavy"]:
		return 4
	if has(&"double_spear") and recipe.id in [&"spear", &"copper_spear"]:
		return 1
	if has(&"double_club") and recipe.id == &"club":
		return 1
	return 0


func to_dict() -> Dictionary:
	var ids: Array[String] = []
	for id in known:
		ids.append(String(id))
	return {"level": level, "xp": xp, "points": points, "known": ids}


func from_dict(d: Dictionary) -> void:
	level = maxi(1, int(d.get("level", 1)))
	xp = maxi(0, int(d.get("xp", 0)))
	points = maxi(0, int(d.get("points", 0)))
	known.clear()
	for id in d.get("known", []):
		var key := StringName(str(id))
		if _defs.has(key):
			known.append(key)
	changed.emit()


static func of(node: Node) -> SkillBook:
	if node and node.get("skills") is SkillBook:
		return node.skills
	return null


static func note(node: Node, kind: StringName) -> void:
	if node and node.has_method("award_xp"):
		node.award_xp(kind)
