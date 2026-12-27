class_name BodyBundle
extends StaticBody3D
## A dead man the player carried and set down (or one left lying by the camp when the raid has gone): lies where
## it was dropped, rots (Corpses), can be taken up on the shoulder again and burned on a fire.
## He is still himself (DeadBody): the same face, clothes and wounds, lying as he fell.

var structure_type: StringName = &"body"
var structure_id := ""
## In-game seconds since death (Corpses rots it; rotting from Corpses.ROT_AFTER_DAYS).
var rot := 0.0
var faction: StringName = &""
var look := {}
var body: DeadBody
var _shape: CollisionShape3D
var looted := true  # what he carried was taken before he was carried here


func pre_setup(state: Dictionary) -> void:
	look = (state.get("look", {}) as Dictionary).duplicate(true)
	faction = StringName(str(state.get("faction", "")))


func _ready() -> void:
	collision_layer = 4
	collision_mask = 0
	add_to_group("interactable")
	add_to_group("structure")
	add_to_group("corpse")
	if look.is_empty():
		look = DeadBody.some_look(faction, _factions())
	var lying := look.has("pose")
	body = DeadBody.build(look)
	add_child(body)
	_shape = Graybox.add_shape(self, Graybox.box_shape(Vector3(0.9, 0.5, 1.5)), Vector3(0, 0.2, 0))
	if lying:
		body.position.y = float(look.get("lift", 0.0))
		_follow.call_deferred()
	else:
		body.position.y = 0.35
		_drop.call_deferred()


func _drop() -> void:
	body.fall()
	set_physics_process(true)  # a physics frame may have come before the fall and put it to sleep
	_follow()


func _physics_process(delta: float) -> void:
	if body.is_falling():
		body.tick(delta)
		_follow()
	else:
		set_physics_process(false)


## The part the player looks at and takes hold of is where the body lies.
func _follow() -> void:
	if _shape and is_inside_tree():
		_shape.global_position = body.middle() + Vector3.UP * 0.05


func _factions() -> Factions:
	var n := get_parent()
	while n != null and not n is ForestWorld:
		n = n.get_parent()
	return (n as ForestWorld).factions if n else null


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
	player.pick_up_body({"rot": rot, "faction": String(faction),
		"look": {"variant": look.variant, "faction": look.faction, "severed": look.get("severed", [])}})
	if player.get("carried_body") is Dictionary and not (player.carried_body as Dictionary).is_empty():
		queue_free()


func save_state() -> Dictionary:
	if body.is_falling():  # still going down: he falls again when loaded, instead of hanging where he was
		var limp := look.duplicate(true)
		limp.erase("pose")
		limp.erase("lift")
		return {"rot": rot, "faction": String(faction), "look": limp}
	look.merge(body.pose(), true)
	look["lift"] = body.position.y
	return {"rot": rot, "faction": String(faction), "look": look}


func load_state(d: Dictionary) -> void:
	rot = float(d.get("rot", 0.0))
	faction = StringName(str(d.get("faction", "")))
