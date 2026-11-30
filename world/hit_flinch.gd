class_name HitFlinch
extends SkeletonModifier3D
## A blow moves the body it lands on: the spine, neck and head bend away along the blow and spring back (a damped
## spring, slightly underdamped, so the body rocks once and recovers). It runs after the clip and the look-at and
## adds to whatever pose they made, so a fighter flinches mid-step, mid-guard or mid-thrust alike.

## [bone, share of the bend] per body region struck: a blow to the head snaps the neck, one to the gut folds the
## lower spine, one to an arm twists the chest round.
const CHAINS := {
	&"head": [["spine_03", 0.15], ["neck_01", 0.35], ["head", 0.5]],
	&"torso": [["spine_01", 0.3], ["spine_02", 0.3], ["spine_03", 0.25], ["neck_01", 0.1], ["head", 0.15]],
	&"arm": [["spine_02", 0.25], ["spine_03", 0.4], ["neck_01", 0.1], ["head", 0.1]],
	&"leg": [["pelvis", 0.2], ["spine_01", 0.25], ["spine_02", 0.2], ["head", 0.15]],
}
const MAX_BEND := 0.7    # rad of bend a full-strength blow gives the whole chain
const STIFF := 140.0     # spring stiffness (1/s²)
const DAMP := 13.0       # damping (1/s): ζ ≈ 0.55, one rock and back

var _bend := Vector3.ZERO  # rotation vector (axis × angle) in skeleton space
var _vel := Vector3.ZERO
var _chain: Array = CHAINS[&"torso"]


## A blow travelling along `dir` (world) with `strength` 0..1 to `region` (BodyRegions name).
func hit(dir: Vector3, strength: float, region: StringName) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var d := sk.global_transform.basis.inverse() * dir
	d.y *= 0.3  # mostly a push across, not down into the ground
	if d.length() < 0.001:
		return
	var key := String(region)
	_chain = CHAINS.get(&"arm" if key.begins_with("arm") else (&"leg" if key.begins_with("leg") else region), CHAINS[&"torso"])
	# bend away from the blow: rotate about the axis across the push (up × push), kicked as an angular velocity
	var axis := Vector3.UP.cross(d.normalized())
	if axis.length() < 0.01:
		return
	_vel += axis.normalized() * MAX_BEND * strength * 16.0
	active = true


func _process_modification_with_delta(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)
	_vel += (-STIFF * _bend - DAMP * _vel) * dt
	_bend += _vel * dt
	if _bend.length_squared() < 1e-6 and _vel.length_squared() < 1e-5:
		_bend = Vector3.ZERO
		_vel = Vector3.ZERO
		return
	var sk := get_skeleton()
	if sk == null:
		return
	if _bend.length_squared() < 1e-10:
		return
	var angle := minf(_bend.length(), MAX_BEND * 1.2)
	var axis := _bend.normalized()
	for link: Array in _chain:
		var bi := sk.find_bone(link[0])
		if bi < 0:
			continue
		var parent := sk.get_bone_parent(bi)
		var pb := sk.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
		var local_axis := (pb.inverse() * axis).normalized()
		if not local_axis.is_normalized():
			continue  # a severed bone (scaled to nothing) has no axis to bend about
		var q := Quaternion(local_axis, angle * float(link[1]))
		sk.set_bone_pose_rotation(bi, q * sk.get_bone_pose_rotation(bi))
