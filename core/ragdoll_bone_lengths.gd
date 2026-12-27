extends SkeletonModifier3D
## Keeps a skeleton from stretching while something else drives it.
##
## A ragdoll's bodies pull child bones away from their parents, and the bison and rhino death clips slide the
## spine, the belly and the fur bones by metres. Either one turns the hide into jelly. Local offsets stay as they
## were when the body was whole; bones marked in `pin_rotation` (jiggle, fur, vfx) keep their rotation too.
var local_positions: Array[Vector3] = []
var pin_rotation: PackedByteArray = PackedByteArray()
var local_rotations: Array[Quaternion] = []
var loose := {}  # Ragdoll.loose: these go where their bodies go


func _ready() -> void:
	# After the AnimationPlayer (priority 0). A modifier alone runs before the clip writes, so a fall clip's
	# sliding spine put the hide back the way it found it.
	process_priority = 100


func _process(_delta: float) -> void:
	_hold()


func _process_modification() -> void:
	_hold()


func _hold() -> void:
	var sk := get_skeleton()
	if sk == null or sk.get_bone_count() != local_positions.size():
		return
	var pin := pin_rotation.size() == sk.get_bone_count() and local_rotations.size() == sk.get_bone_count()
	for i in sk.get_bone_count():
		if sk.get_bone_parent(i) >= 0 and not loose.has(i):
			sk.set_bone_pose_position(i, local_positions[i])
		if pin and pin_rotation[i] != 0:
			sk.set_bone_pose_rotation(i, local_rotations[i])
