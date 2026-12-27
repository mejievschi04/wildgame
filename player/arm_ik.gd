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
## The upper arm's share of the hand's roll.
const UPPER_ROLL := 0.4
## The furthest the wrist bends out of line with the forearm (radians).
const MAX_BEND := 0.87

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
## The hand's turn against the forearm in the pose the arm was sculpted in: the one the skin is not twisted in.
var _straight := Basis.IDENTITY
var _bound := false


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
	if not _bound:
		_read_straight(sk)
	# no wrist bends further than a man's: past that the elbow comes round behind the hand, the shoulder after it
	var open := hand.basis.orthonormalized() * _straight.inverse()
	var back := -open.y  # the bones run along their Y: from the wrist down a forearm in line with the hand
	var bend := back.angle_to(e - w)
	if bend > MAX_BEND:
		var axis := back.cross(e - w)
		if axis.length() > 1e-6:
			e = w + back.rotated(axis.normalized(), MAX_BEND) * _lf
			s = e + (s - e).normalized() * _lu
	var u0 := (_rest_l.origin - _rest_u.origin).normalized()
	var u1 := (e - s).normalized()
	var upper := Transform3D(Basis(Quaternion(u0, u1)) * _rest_u.basis, s)
	var f0 := (sk.get_bone_global_rest(_hand).origin - _rest_l.origin).normalized()
	var f1 := (w - e).normalized()
	var lower := Transform3D(Basis(Quaternion(f0, f1)) * _rest_l.basis, e)
	# The forearm turns with the hand, as its two bones do: kept at its own roll, all of the turn was wrung out of the
	# few centimetres of the wrist. The upper arm takes a part of it.
	var roll := _twist(open * lower.basis.orthonormalized().inverse(), f1)
	lower.basis = Basis(f1, roll) * lower.basis
	upper.basis = Basis(u1, roll * UPPER_ROLL) * upper.basis
	# local poses down the chain (the hand's global pose, and so the fist on the handle, is kept exactly)
	var up_parent := sk.get_bone_parent(_upper)
	var base := sk.get_bone_global_rest(up_parent) if up_parent >= 0 else Transform3D.IDENTITY
	_set_local(sk, _upper, base.affine_inverse() * upper)
	_set_local(sk, _lower, upper.affine_inverse() * lower)
	_set_local(sk, _hand, lower.affine_inverse() * hand)


## How far a turn goes round `axis` (radians, -PI..PI).
static func _twist(turn: Basis, axis: Vector3) -> float:
	var q := turn.orthonormalized().get_rotation_quaternion()
	return wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(axis), q.w), -PI, PI)


func _read_straight(sk: Skeleton3D) -> void:
	_bound = true
	for mi: MeshInstance3D in sk.get_parent().find_children("*", "MeshInstance3D", true, false):
		if mi.skin == null:
			continue
		var at := {}
		for i in mi.skin.get_bind_count():
			var bone := mi.skin.get_bind_bone(i)
			at[String(mi.skin.get_bind_name(i)) if bone < 0 else sk.get_bone_name(bone)] = mi.skin.get_bind_pose(i)
		if at.has("lowerarm_r") and at.has("hand_r"):
			var fore := (at["lowerarm_r"] as Transform3D).affine_inverse().basis.orthonormalized()
			_straight = fore.inverse() * (at["hand_r"] as Transform3D).affine_inverse().basis.orthonormalized()
			return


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
