class_name CaveFind
extends StaticBody3D
## Something lying in a cave that can be taken once (an old torch, a few bones, a stash of the Aruun): it stays
## taken across saves. The look is built by CaveDressing and parented here.

var save_id := ""
var items: Dictionary = {}           # item id -> count
var name_key := ""
var journal_key := ""
var hold := 0.6
var taken := false


func setup(id: String, p_items: Dictionary, p_name_key: String, p_hold := 0.6, p_journal := "") -> void:
	save_id = id
	name = id
	items = p_items
	name_key = p_name_key
	hold = p_hold
	journal_key = p_journal
	collision_layer = 4  # soft: the interaction ray finds it, bodies walk over it
	collision_mask = 0
	add_to_group("interactable")
	add_to_group("persistent")


func get_save_id() -> String:
	return save_id


func is_modified() -> bool:
	return taken


func save_state() -> Dictionary:
	return {"taken": taken}


func load_state(d: Dictionary) -> void:
	taken = bool(d.get("taken", false))
	_refresh()


func get_display_name() -> String:
	return Loc.t(name_key)


func get_interactions(_player: Node) -> Array:
	if taken:
		return []
	return [{"action": &"interact", "text": Loc.t("ACT_TAKE_FIND"), "hold": hold, "enabled": true}]


func perform_interaction(player: Node, _action: StringName) -> void:
	if taken:
		return
	for id: StringName in items:
		player.give_item(id, int(items[id]))
	taken = true
	Sfx.play(&"rustle", global_position, -4.0)
	if journal_key != "" and player.world:
		player.world.add_journal(journal_key)
	_refresh()


func _refresh() -> void:
	visible = not taken
	for c in get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).disabled = taken
