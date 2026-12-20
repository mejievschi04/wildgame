class_name BodyBundle
extends StaticBody3D
## A dead man the player carried and set down (or one left lying by the camp when the raid has gone): lies where
## it was dropped, rots (Corpses), can be taken up on the shoulder again and burned on a fire.
## PLACEHOLDER graybox: a body wrapped in its hides, not a posed corpse.

var structure_type: StringName = &"body"
var structure_id := ""
## In-game seconds since death (Corpses rots it; rotting from Corpses.ROT_AFTER_DAYS).
var rot := 0.0
var faction: StringName = &""
var looted := true  # what he carried was taken before he was carried here


func _ready() -> void:
	collision_layer = 4
	collision_mask = 0
	add_to_group("interactable")
	add_to_group("structure")
	add_to_group("corpse")
	var skin := Graybox.tex("Leather", Color(0.62, 0.48, 0.38), 1.4)
	Graybox.part_mat(self, Graybox.cylinder(0.2, 0.18, 1.15, 10), skin, Vector3(0, 0.2, 0.05), Vector3(90, 0, 0))
	Graybox.part_mat(self, Graybox.sphere(0.13, 10), Graybox.tex("Leather", Color(0.55, 0.42, 0.34), 1.0),
		Vector3(0, 0.17, -0.78))
	for x in [-0.12, 0.12]:
		Graybox.part_mat(self, Graybox.cylinder(0.075, 0.06, 0.85, 8), skin, Vector3(x, 0.09, 0.85), Vector3(90, 0, 0))
	Graybox.add_shape(self, Graybox.box_shape(Vector3(0.6, 0.4, 2.0)), Vector3(0, 0.2, 0.1))


func get_display_name() -> String:
	return Loc.t("NODE_BODY")


func get_interactions(player: Node) -> Array:
	if player.get("carried_body") is Dictionary and not (player.carried_body as Dictionary).is_empty():
		return []
	var logs: bool = player.has_method("is_carrying_logs") and player.is_carrying_logs()
	return [{"action": &"alt_interact", "text": Loc.t("ACT_HANDS_FULL") if logs else Loc.t("ACT_CARRY_BODY"),
		"hold": 0.8, "enabled": not logs}]


func perform_interaction(player: Node, action: StringName) -> void:
	if action != &"alt_interact" or is_queued_for_deletion() or not player.has_method("pick_up_body"):
		return
	if player.has_method("is_carrying_logs") and player.is_carrying_logs():
		return
	player.pick_up_body({"rot": rot, "faction": String(faction)})
	if player.get("carried_body") is Dictionary and not (player.carried_body as Dictionary).is_empty():
		queue_free()


func save_state() -> Dictionary:
	return {"rot": rot, "faction": String(faction)}


func load_state(d: Dictionary) -> void:
	rot = float(d.get("rot", 0.0))
	faction = StringName(str(d.get("faction", "")))
