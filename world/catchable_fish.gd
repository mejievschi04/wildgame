extends StaticBody3D

const LAYER := 32
const MODELS := [
	preload("res://assets/models/fish/rainbow-trout.glb"),
	preload("res://assets/models/fish/northern-pike.glb"),
	preload("res://assets/models/fish/largemouth-bass.glb"),
]

var swim_phase := 0.0


func _init(species := 0) -> void:
	collision_layer = LAYER
	collision_mask = 0
	var model: Node3D = MODELS[species].instantiate()
	var bounds := AABB()
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var xf := part.transform
		var parent := part.get_parent()
		while parent != model:
			xf = parent.transform * xf
			parent = parent.get_parent()
		var box := xf * part.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	model.rotation.y = PI * 0.5  # The school swims along local +X, the imported fish faces +Z.
	model.position = -(model.basis * bounds.get_center())
	add_child(model)
	var hit_size := Vector3(bounds.size.z, bounds.size.y, bounds.size.x)
	Graybox.add_shape(self, Graybox.box_shape(hit_size.max(Vector3(0.0, 0.22, 0.14))), Vector3.ZERO)


func _ready() -> void:
	var animator := find_child("AnimationPlayer", true, false) as AnimationPlayer
	animator.get_animation("Swim").loop_mode = Animation.LOOP_LINEAR
	animator.play("Swim")
	animator.seek(fmod(swim_phase, animator.current_animation_length), true)


func catch_fish(player: Node) -> bool:
	if is_queued_for_deletion():
		return false
	queue_free()
	collision_layer = 0
	Sfx.play(&"step_water", global_position, -3.0)
	player.give_item(&"fish_raw", 1)
	var valley: Object = player.get("world")
	if valley != null and valley.has_method("mark_day"):
		valley.mark_day("fish")
	return true
