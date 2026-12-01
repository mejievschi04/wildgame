class_name RagdollUnscale
extends SkeletonModifier3D
## Runs right after a ragdoll's PhysicalBoneSimulator3D on a scaled skeleton (the bought animal rigs sit under a
## ×0.0095 node). The simulator reads a bone back off its body as body × body_offset⁻¹ — but a physics body has no
## scale, so the offset (in the rig's centimetres) is taken as metres: every bone landed ~20 m from its body and
## ×105 in skeleton space (a limp lion's skin filled the screen). This puts each simulated bone where its body says,
## with the offset at the skeleton's scale.

var bodies: Array[PhysicalBone3D] = []  # parents before children
var ragdoll: Ragdoll
var ids: PackedInt32Array = []


## Where `b`'s bone is in `sk`'s space (the reading the simulator should have made).
static func bone_pose(sk: Skeleton3D, b: PhysicalBone3D) -> Transform3D:
	var s := sk.global_transform.basis.get_scale().x
	var off := Transform3D(b.body_offset.basis, b.body_offset.origin * s)
	var t := sk.global_transform.affine_inverse() * (b.global_transform * off.affine_inverse())
	return Transform3D(t.basis.orthonormalized(), t.origin)


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var want: Array[Transform3D] = []
	for b in bodies:
		if not is_instance_valid(b):
			return
		var i := ragdoll.bones.find(b) if ragdoll else -1
		want.append(ragdoll.pose_of(i) if i >= 0 and i < ragdoll.start_rot.size() else bone_pose(sk, b))
	for k in ids.size():
		sk.set_bone_global_pose(ids[k], want[k])
