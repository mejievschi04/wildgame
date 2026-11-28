extends StaticBody3D

const LAYER := 32
const MODEL := preload("res://assets/models/items/SM_Item_fish_raw.gltf")

var swim_phase := 0.0


func _init() -> void:
	collision_layer = LAYER
	collision_mask = 0
	Graybox.add_shape(self, Graybox.box_shape(Vector3(0.40, 0.16, 0.14)), Vector3(-0.03, 0.05, 0))
	add_child(MODEL.instantiate())


func catch_fish(player: Node) -> bool:
	if is_queued_for_deletion():
		return false
	queue_free()
	collision_layer = 0
	Sfx.play(&"step_water", global_position, -3.0)
	player.give_item(&"fish_raw", 1)
	return true
