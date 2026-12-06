class_name Effigy
extends StaticBody3D
## A dead raider lashed to a cross of stakes and set up at the edge of the camp (The Forest's effigies). Raiders
## who come on one lose their nerve: a burning one turns a war party back before it closes in; a cold one only
## shakes them (Raids._effigy_dread). It never rots (the smoke and the hide wrapped round it), and it burns
## for half a day once lit with a torch; then it is a charred frame that can be lit again.
## PLACEHOLDER graybox: stakes, crossbar, the wrapped body, a ring of skulls-as-stones at the foot.

const BURN_DAYS := 0.5
const DREAD_RADIUS := 45.0

var structure_type: StringName = &"effigy"
var structure_id := ""
var burn_left := 0.0  # in-game seconds of fire left
var charred := false
var _fire: FireFX
var _body: Node3D


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	add_to_group("interactable")
	add_to_group("structure")
	add_to_group("effigy")
	add_to_group("time_sim")
	var stake := Graybox.tex("Log", Color(0.78, 0.7, 0.6), 1.6)
	Graybox.part_mat(self, Graybox.cylinder(0.06, 0.08, 3.0, 8), stake, Vector3(0, 1.45, 0))
	Graybox.part_mat(self, Graybox.cylinder(0.045, 0.05, 1.9, 8), stake, Vector3(0, 2.3, 0), Vector3(0, 0, 90))
	for a in [0.0, 2.1, 4.2]:  # three braces dug in round the foot
		var d := Vector3(cos(a), 0, sin(a))
		var b := Graybox.part_mat(self, Graybox.cylinder(0.035, 0.045, 1.3, 6), stake, d * 0.35 + Vector3.UP * 0.5)
		b.rotation = Vector3(0, -a, 0)
		b.rotate_object_local(Vector3.FORWARD, deg_to_rad(28.0))
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	var skin := Graybox.tex("Leather", Color(0.62, 0.48, 0.38), 1.4)
	Graybox.part_mat(_body, Graybox.cylinder(0.2, 0.17, 1.0, 10), skin, Vector3(0, 1.75, 0.1))
	Graybox.part_mat(_body, Graybox.sphere(0.14, 10), skin, Vector3(0, 2.42, 0.12))
	for x in [-0.5, 0.5]:
		Graybox.part_mat(_body, Graybox.cylinder(0.06, 0.05, 0.75, 6), skin, Vector3(x, 2.25, 0.1), Vector3(0, 0, 90))
	for i in 7:
		var a := TAU * i / 7.0
		Graybox.part_mat(self, Graybox.sphere(0.11, 6), Graybox.tex("Rock", Color(0.92, 0.88, 0.8), 1.0),
			Vector3(cos(a) * 0.75, 0.06, sin(a) * 0.75))
	Graybox.add_shape(self, Graybox.cyl_shape(0.3, 3.0), Vector3(0, 1.5, 0))
	_fire = FireFX.new()
	_fire.preset = &"building"
	_fire.size = 0.55
	_fire.position = Vector3(0, 1.8, 0.1)
	add_child(_fire)
	_apply()


func get_display_name() -> String:
	return Loc.t("STRUCT_EFFIGY")


func is_burning() -> bool:
	return burn_left > 0.0


func get_interactions(player: Node) -> Array:
	var opts: Array = []
	if not is_burning():
		var torch: bool = player.get("inventory") != null and player.inventory.hand != null and player.inventory.hand.id == &"torch"
		opts.append({"action": &"interact", "text": Loc.t("ACT_LIGHT_EFFIGY") if torch else Loc.t("NEED_TORCH_IN_HAND"),
			"hold": 1.0, "enabled": torch})
	if ForestWorld.is_player_structure(structure_id):
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_DISMANTLE"), "hold": 1.5, "enabled": true})
	return opts


func perform_interaction(player: Node, action: StringName) -> void:
	match action:
		&"interact":
			ignite()
			Sfx.play(&"fire_ignite", global_position + Vector3.UP * 1.8)
		&"alt_interact":
			if ForestWorld.is_player_structure(structure_id) and not is_queued_for_deletion():
				player.give_item(&"stick", 4)
				queue_free()


func ignite() -> void:
	var n := get_parent()
	while n and not n is ForestWorld:
		n = n.get_parent()
	var day: float = (n as ForestWorld).day_night.day_length_sec if n and (n as ForestWorld).day_night else 1440.0
	burn_left = BURN_DAYS * day
	charred = true
	_apply()


func simulate(seconds: float) -> void:
	if burn_left <= 0.0:
		return
	burn_left = maxf(burn_left - seconds, 0.0)
	_apply()


func _process(delta: float) -> void:
	if burn_left > 0.0:
		burn_left = maxf(burn_left - delta, 0.0)
		if burn_left <= 0.0:
			_apply()


func _apply() -> void:
	if _fire:
		_fire.target_intensity = 1.0 if is_burning() else 0.0
		_fire.char_amount = 1.0 if charred else 0.3
	if _body and charred:
		for mi: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = Graybox.tex("Leather", Color(0.16, 0.12, 0.1), 1.4)


func save_state() -> Dictionary:
	return {"burn": burn_left, "charred": charred}


func load_state(d: Dictionary) -> void:
	burn_left = float(d.get("burn", 0.0))
	charred = bool(d.get("charred", false))
	_apply()
