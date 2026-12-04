class_name LeafBed
extends StaticBody3D
## Placed leaf bed: sleep (time skip) and respawn point. Two logs with a thatch pile between them.

var structure_type: StringName = &"bed"
var structure_id := ""


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	add_to_group("interactable")
	add_to_group("structure")
	for x in [-0.48, 0.48]:
		Graybox.part_mat(self, Graybox.cylinder(0.07, 0.06, 2.05, 10), Graybox.tex("Log", Color(0.9, 0.82, 0.7), 2.0),
			Vector3(x, 0.07, 0), Vector3(90, 0, 0))
	Graybox.part_mat(self, Graybox.box(Vector3(0.82, 0.16, 1.85)), Graybox.tex("Thatch", Color(0.78, 0.7, 0.42), 1.5),
		Vector3(0, 0.16, 0))
	Graybox.part_mat(self, Graybox.box(Vector3(0.68, 0.07, 1.55)), Graybox.tex("Thatch", Color(0.5, 0.58, 0.28), 1.8),
		Vector3(0, 0.26, 0))
	Graybox.add_shape(self, Graybox.box_shape(Vector3(1.0, 0.3, 2.1)), Vector3(0, 0.15, 0))


func get_display_name() -> String:
	return Loc.t("STRUCT_BED")


func get_interactions(player: Node) -> Array:
	var check: Dictionary = player.can_sleep()
	var opts := [
		{"action": &"interact", "text": Loc.t("ACT_SLEEP") if check.ok else check.reason, "hold": 0.0, "enabled": check.ok},
	]
	if ForestWorld.is_player_structure(structure_id):
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_DISMANTLE"), "hold": 1.0, "enabled": true})
	return opts


func perform_interaction(player: Node, action: StringName) -> void:
	match action:
		&"interact":
			player.sleep_at(self)
		&"alt_interact":
			if not ForestWorld.is_player_structure(structure_id) or is_queued_for_deletion():
				return
			player.give_item(&"leaf_bed_kit", 1)
			queue_free()


func save_state() -> Dictionary:
	return {}


func load_state(_d: Dictionary) -> void:
	pass
