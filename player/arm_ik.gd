class_name ArmIK
extends SkeletonModifier3D
## Bends the first-person arm at the elbow, as first-person arm rigs do (two-bone IK): the hand stays where the
## hold puts it (on the handle, the skeleton's hand bone untouched) and the shoulder stays fixed in the view, low and
## behind the eye on its own side; the elbow falls between them, pointing down and out (POLE). Blows, the guard and
## the aim move the hand; the forearm and upper arm follow instead of a straight forearm pivoting.
##
## The hand model (tools/blender/gen_fp_hand.py) carries the upper arm, forearm and hand bones: upperarm_r (root),
## lowerarm_r, hand_r. A hand without an upper arm (built with --short-arm) leaves this modifier inactive.

## The shoulder in the camera's space (metres; x mirrored for the left arm): right of and below the eye, a little
## behind it, so the upper arm and the shoulder stay out of view.
static var SHOULDER := Vector3(0.22, -0.6, 0.0)
## Where the elbow points (camera space, x mirrored for the left arm): down and out, a little back.
static var POLE := Vector3(0.6, -1.0, 0.3)
## The arm never quite straightens (a locked elbow reads as stiff).
const MAX_REACH := 0.985

## Off: the arm keeps its rest pose (straight behind the hand); the ViewmodelTestLab's --lab-ik=0.
static var enabled := true

## +1 the right arm, -1 the left (the mirrored hand: the shoulder and the elbow go to the left).
var side := 1.0
var _upper := -1
var _lower := -1
var _hand := -1
var _lu := 0.0
var _lf := 0.0
var _rest_u: Transform3D
var _rest_l: Transform3D


## Adds the IK to a built hand (an instance of HandModels.HAND_PATH). Returns null for a hand with no upper arm.
static func attach(hand_root: Node, arm_side := 1.0) -> ArmIK:
	var sk := hand_root.find_children("*", "Skeleton3D", true, false)
	if sk.is_empty():
		return null
	var skel := sk[0] as Skeleton3D
	var ik: ArmIK = skel.get_node_or_null("ArmIK")
	if ik == null:
		ik = ArmIK.new()
		ik.name = "ArmIK"
		if not ik._setup(skel):
			return null
		skel.add_child(ik)
		# before FingerAdjust and any other modifier: they work on the hand's own bones, which this leaves as they are
		skel.move_child(ik, 0)
	ik.side = arm_side
	return ik


func _setup(sk: Skeleton3D) -> bool:
	_upper = sk.find_bone("upperarm_r")
	_lower = sk.find_bone("lowerarm_r")
	_hand = sk.find_bone("hand_r")
	if _upper < 0 or _lower < 0 or _hand < 0:
		return false
	_rest_u = sk.get_bone_global_rest(_upper)
	_rest_l = sk.get_bone_global_rest(_lower)
	var rest_h := sk.get_bone_global_rest(_hand)
	_lu = _rest_u.origin.distance_to(_rest_l.origin)
	_lf = _rest_l.origin.distance_to(rest_h.origin)
	return _lu > 0.001 and _lf > 0.001


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _upper < 0 or not enabled:
		return
	var cam := sk.get_viewport().get_camera_3d() if sk.get_viewport() else null
	if cam == null:
		return
	var to_sk := sk.global_transform.affine_inverse()
	var view := cam.global_transform
	var s := to_sk * (view * Vector3(SHOULDER.x * side, SHOULDER.y, SHOULDER.z))
	var pole := (to_sk.basis * (view.basis * Vector3(POLE.x * side, POLE.y, POLE.z)))
	# the hand where the hold puts it: its rest (the clips only move the fingers; the arm bones' current poses hold
	# last frame's IK, as the clips key their rotations but not their positions)
	var hand := sk.get_bone_global_rest(_hand)
	var w := hand.origin
	var e := elbow(s, w, pole, _lu, _lf)
	# the shoulder slides toward the hand when it is out of reach (out of view, so nothing shows)
	var reach := (_lu + _lf) * MAX_REACH
	if s.distance_to(w) > reach:
		s = w + (s - w).normalized() * reach
	var u0 := (_rest_l.origin - _rest_u.origin).normalized()
	var u1 := (e - s).normalized()
	var upper := Transform3D(Basis(Quaternion(u0, u1)) * _rest_u.basis, s)
	var f0 := (sk.get_bone_global_rest(_hand).origin - _rest_l.origin).normalized()
	var f1 := (w - e).normalized()
	var lower := Transform3D(Basis(Quaternion(f0, f1)) * _rest_l.basis, e)
	# local poses down the chain (the hand's global pose, and so the fist on the handle, is kept exactly)
	var up_parent := sk.get_bone_parent(_upper)
	var base := sk.get_bone_global_rest(up_parent) if up_parent >= 0 else Transform3D.IDENTITY
	_set_local(sk, _upper, base.affine_inverse() * upper)
	_set_local(sk, _lower, upper.affine_inverse() * lower)
	_set_local(sk, _hand, lower.affine_inverse() * hand)


static func _set_local(sk: Skeleton3D, bone: int, t: Transform3D) -> void:
	sk.set_bone_pose_position(bone, t.origin)
	sk.set_bone_pose_rotation(bone, t.basis.get_rotation_quaternion())
	sk.set_bone_pose_scale(bone, t.basis.get_scale())


## The elbow of a two-bone arm from shoulder `s` to wrist `w` (upper arm `lu`, forearm `lf` long), bent toward
## `pole`; the shoulder is brought within reach first.
static func elbow(s: Vector3, w: Vector3, pole: Vector3, lu: float, lf: float) -> Vector3:
	var reach := (lu + lf) * MAX_REACH
	var d := s.distance_to(w)
	if d > reach:
		s = w + (s - w).normalized() * reach
		d = reach
	d = maxf(d, absf(lu - lf) + 0.001)
	var dir := (w - s).normalized()
	var ca := clampf((lu * lu + d * d - lf * lf) / (2.0 * lu * d), -1.0, 1.0)
	var bend := pole - dir * pole.dot(dir)
	if bend.length() < 1e-5:
		bend = dir.cross(Vector3.RIGHT)
	bend = bend.normalized()
	return s + dir * (lu * ca) + bend * (lu * sqrt(maxf(1.0 - ca * ca, 0.0)))
