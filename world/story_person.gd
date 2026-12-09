extends StaticBody3D
## A named person who only speaks. The campaign owns the lines and what they change.

signal spoke(step: int)
signal gave_food
signal spared
signal ended

var name_key := "NPC_ENAR"
var model_path := "res://assets/models/humans/SK_Human_SapiensM.gltf"
var lines: PackedStringArray = PackedStringArray()
var heard := 0
## She waits until the talk about the fires has happened.
var quiet := false
var takes_food := false
var fed := false
## After the lines, interact spares him and the other hand ends him.
var judgment := false


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	add_to_group("interactable")
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.65
	shape.shape = capsule
	shape.position.y = 0.85
	add_child(shape)
	var model := AssetLib.instance(model_path)
	add_child(model)
	HumanNPC._tune_skin(model)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var anim: AnimationPlayer = players[0]
	var clip := "sit" if anim.has_animation("sit") else "idle"
	if anim.has_animation(clip):
		anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		anim.play(clip)


func get_display_name() -> String:
	return Loc.t(name_key)


func get_interactions(player: Node) -> Array:
	var opts: Array = []
	if judgment and not lines.is_empty() and heard >= lines.size():
		opts.append({"action": &"interact", "text": Loc.t("ACT_SPARE"), "hold": 0.45, "enabled": true})
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_END"), "hold": 0.45, "enabled": true})
		return opts
	if not lines.is_empty():
		if quiet:
			opts.append({"action": &"interact", "text": Loc.t("ACT_QUIET"), "hold": 0.0, "enabled": false})
		else:
			opts.append({"action": &"interact", "text": Loc.t("ACT_SPEAK"), "hold": 0.35, "enabled": true})
	if takes_food and not fed:
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_GIVE_FOOD"), "hold": 0.4, "enabled": _has_food(player)})
	return opts


func perform_interaction(player: Node, action: StringName) -> void:
	if judgment and not lines.is_empty() and heard >= lines.size():
		if action == &"interact":
			spared.emit()
		elif action == &"alt_interact":
			ended.emit()
		return
	if action == &"alt_interact":
		if not takes_food or fed or not _has_food(player):
			return
		if not _take_food(player):
			return
		fed = true
		gave_food.emit()
		return
	if action != &"interact" or quiet or lines.is_empty():
		return
	var key := lines[mini(heard, lines.size() - 1)]
	var fresh := heard < lines.size()
	if fresh:
		heard += 1
	Events.notify.emit(Loc.t(key), &"good")
	if fresh:
		spoke.emit(heard)


func _has_food(player: Node) -> bool:
	return _food_id(player) != &""


func _take_food(player: Node) -> bool:
	var id := _food_id(player)
	if id == &"":
		return false
	var inv = player.get("inventory")
	return bool(inv.remove_item(id, 1))


func _food_id(player: Node) -> StringName:
	var inv = player.get("inventory")
	if inv == null:
		return &""
	for s in inv.slots:
		if s == null or s.get_data() == null:
			continue
		if s.get_data().category == &"food":
			return s.id
	return &""
