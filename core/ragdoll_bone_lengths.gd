extends SkeletonModifier3D
## Preserve anatomical local offsets while physics controls rotations and the root.
var local_positions: Array[Vector3] = []


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or sk.get_bone_count() != local_positions.size():
		return
	for i in sk.get_bone_count():
		if sk.get_bone_parent(i) >= 0:
			sk.set_bone_pose_position(i, local_positions[i])
