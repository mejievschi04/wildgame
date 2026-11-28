class_name FingerAdjust
extends SkeletonModifier3D
## Extra curl of each finger of the first-person hand, on top of its pose (Grip / Open / Fist): degrees, + closes
## the finger, - opens it. Set from the item's ViewmodelProfile (finger_curl) and live from the Viewmodel Editor.
##
## Each joint turns about its own curl axis, read once from the hand's "Fist" clip (the rotation from the rest pose
## to the fist is a pure curl about that axis), so it follows the model, whatever its bone frames are.

const FINGERS := ["thumb", "index", "middle", "ring", "pinky"]
## Share of a finger's curl taken by its knuckle, middle and tip joint.
const JOINT_SHARE := [0.8, 1.0, 0.7]

## Curl per finger in FINGERS order, degrees.
var curls := PackedFloat32Array([0, 0, 0, 0, 0])
var _bones: Array = []   # [bone index, finger index, joint index, axis]


static func attach(hand_root: Node, values: PackedFloat32Array) -> FingerAdjust:
	var sk := hand_root.find_children("*", "Skeleton3D", true, false)
	if sk.is_empty():
		return null
	var fa: FingerAdjust = (sk[0] as Node).get_node_or_null("FingerAdjust")
	if fa == null:
		fa = FingerAdjust.new()
		fa.name = "FingerAdjust"
		fa._setup(sk[0], hand_root)
		(sk[0] as Node).add_child(fa)
	fa.set_curls(values)
	return fa


func set_curls(values: PackedFloat32Array) -> void:
	curls = values.duplicate()
	curls.resize(5)
	var any := false
	for c in curls:
		any = any or absf(c) > 0.01
	active = any


func _setup(sk: Skeleton3D, hand_root: Node) -> void:
	var aps := hand_root.find_children("*", "AnimationPlayer", true, false)
	var fist: Animation = null
	var open: Animation = null
	if not aps.is_empty():
		var ap := aps[0] as AnimationPlayer
		fist = ap.get_animation(&"Fist") if ap.has_animation(&"Fist") else null
		open = ap.get_animation(&"Open") if ap.has_animation(&"Open") else null
	for f in FINGERS.size():
		for j in 3:
			var bone := "%s_0%d_r" % [FINGERS[f], j + 1]
			var i := sk.find_bone(bone)
			if i < 0:
				continue
			var rest := sk.get_bone_rest(i).basis.get_rotation_quaternion()
			var axis := _axis(fist, bone, rest, 1.0)
			if axis == Vector3.ZERO:
				axis = _axis(open, bone, rest, -1.0)
			if axis == Vector3.ZERO:
				axis = Vector3.RIGHT
			_bones.append([i, f, j, axis])


## Curl axis of a bone from a clip: the axis of the clip's rotation away from the rest pose (`sign` -1 for a clip
## that opens the hand). Zero when the clip barely moves the bone.
static func _axis(anim: Animation, bone: String, rest: Quaternion, sign: float) -> Vector3:
	if anim == null:
		return Vector3.ZERO
	for t in anim.get_track_count():
		if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D and String(anim.track_get_path(t)).ends_with(":" + bone) \
				and anim.track_get_key_count(t) > 0:
			var rel: Quaternion = rest.inverse() * (anim.track_get_key_value(t, 0) as Quaternion)
			if rad_to_deg(rel.get_angle()) < 5.0:
				return Vector3.ZERO
			return rel.get_axis().normalized() * sign
	return Vector3.ZERO


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	for b: Array in _bones:
		var c: float = curls[b[1]]
		if absf(c) < 0.01:
			continue
		var i: int = b[0]
		var q := sk.get_bone_pose_rotation(i)
		sk.set_bone_pose_rotation(i, q * Quaternion(b[3], deg_to_rad(c * JOINT_SHARE[b[2]])))
