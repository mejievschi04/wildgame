class_name PoseHold
extends SkeletonModifier3D
## Holds a captured pose over whatever the clips play, and fades it out (its `influence`, 1 → 0): an inertial blend
## from where a body actually is (a ragdoll lying where it fell) into an animation (getting up), so a fallen beast
## rises out of the pose it landed in instead of popping into the clip's first frame.

var _pos: Array[Vector3] = []
var _rot: Array[Quaternion] = []


## Takes the skeleton's current bone poses as the pose to hold.
func capture(skeleton: Skeleton3D) -> void:
	_pos.clear()
	_rot.clear()
	for i in skeleton.get_bone_count():
		_pos.append(skeleton.get_bone_pose_position(i))
		_rot.append(skeleton.get_bone_pose_rotation(i))


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or _pos.size() != sk.get_bone_count():
		return
	for i in _pos.size():
		sk.set_bone_pose_position(i, _pos[i])
		sk.set_bone_pose_rotation(i, _rot[i])
