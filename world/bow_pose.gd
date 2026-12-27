class_name BowPose
extends SkeletonModifier3D
## An archer's arms: no clip draws a bow, so this turns the shoulders side-on to the target, holds the bow out in the
## left hand and brings the right hand back with the string (two-bone IK over whatever the clip plays). It also places
## the bow and the nocked arrow, so they always sit in the hands of the finished pose.

const TURN := 0.85        # rad the shoulders turn away, left side to the target
const PALM := 0.075       # m from the wrist to the middle of the fist
const STRING := 0.195     # the string at rest behind the grip (HandModels.NOCK)
const PULL := 0.45        # and how much further it comes back (Player.BOW_PULL)
const REST := Vector3(0.032, 0.03, 0.0)  # the arrow lies beside the stave, just above the hand

var aim := Vector3.FORWARD  # world direction of the shot
var weight := 0.0           # 0 = the bow carried in the left hand, 1 = up and aimed
var draw := 0.0             # 0..1, how far the string is back
var laid := false           # its owner sleeps: the bow lies on the ground beside him
var body: Node3D
var bow: Node3D
var arrow: Node3D
var _limbs := {}            # MeshInstance3D -> index of its "Drawn" shape
var _bone := {}


func setup(sk: Skeleton3D, p_bow: Node3D, p_arrow: Node3D) -> void:
	bow = p_bow
	arrow = p_arrow
	for mi: MeshInstance3D in bow.find_children("*", "MeshInstance3D", true, false):
		var i := mi.find_blend_shape_by_name(&"Drawn")
		if i >= 0:
			_limbs[mi] = i
	for n in ["spine_01", "spine_02", "spine_03", "head"]:
		_bone[n] = sk.find_bone(n)
	for side in ["_l", "_r"]:
		for n in ["upperarm", "lowerarm", "hand", "index_01", "middle_01", "pinky_01"]:
			_bone[n + side] = sk.find_bone(n + side)


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or not is_instance_valid(bow) or int(_bone.get("hand_l", -1)) < 0:
		return
	var w := smoothstep(0.0, 1.0, weight)
	var d := (sk.global_transform.basis.inverse() * aim).normalized()
	if d == Vector3.ZERO:
		d = Vector3.BACK
	var up := (Vector3.UP - d * d.y).normalized()
	if w > 0.001:
		var head: Basis = sk.get_bone_global_pose(_bone.head).basis
		for n in ["spine_01", "spine_02", "spine_03"]:
			var g := sk.get_bone_global_pose(_bone[n])
			g.basis = Basis(Vector3.UP, -TURN * w / 3.0) * g.basis
			sk.set_bone_global_pose(_bone[n], g)
		var h := sk.get_bone_global_pose(_bone.head)
		h.basis = head  # the face stays on the target
		sk.set_bone_global_pose(_bone.head, h)
		var shoulder := sk.get_bone_global_pose(_bone.upperarm_l).origin
		var fist := shoulder + d * (_arm_length(sk, "_l") * 0.93 + PALM)
		var nock := fist - d * (STRING + PULL * draw)
		_reach(sk, "_l", fist - d * PALM, Vector3(0.7, -1.0, 0.0), d, up, w)
		_reach(sk, "_r", nock - d * PALM, Vector3(-1.0, 0.15, -0.6), d, up, w)
	if laid and is_instance_valid(body):
		var f := body.global_transform.basis.z
		bow.global_transform = Transform3D(Basis.looking_at(-body.global_transform.basis.x, f),
			body.global_position + body.global_transform.basis.x * 0.6 + Vector3.UP * 0.06)
		return
	# the bow, in the fist the arm ended up with
	var hand := sk.get_bone_global_pose(_bone.hand_l)
	var along := (sk.get_bone_global_pose(_bone.middle_01_l).origin - hand.origin).normalized()
	var held := Basis.looking_at(d, up)
	var carried := Basis.looking_at(Vector3(0.0, -0.75, 0.66), Vector3(0.0, 0.66, 0.75))
	var b := carried.slerp(held, w)
	bow.global_transform = Transform3D((sk.global_transform.basis.orthonormalized() * b).orthonormalized(),
		sk.global_transform * (hand.origin + along * PALM))
	for mi: MeshInstance3D in _limbs:
		mi.set_blend_shape_value(_limbs[mi], draw)
	if is_instance_valid(arrow) and arrow.visible:
		var bt := bow.global_transform
		var fwd := -bt.basis.z
		arrow.global_transform = Transform3D(Basis(bt.basis.x, fwd, bt.basis.x.cross(fwd)),
			bt * (REST + Vector3(0.0, 0.0, STRING + PULL * draw)))


func _arm_length(sk: Skeleton3D, side: String) -> float:
	var s := sk.get_bone_global_pose(_bone["upperarm" + side]).origin
	var e := sk.get_bone_global_pose(_bone["lowerarm" + side]).origin
	return s.distance_to(e) + e.distance_to(sk.get_bone_global_pose(_bone["hand" + side]).origin)


## Bends one arm so its wrist comes to `wrist`, the elbow towards `pole`, the knuckles along `d` and the thumb up.
func _reach(sk: Skeleton3D, side: String, wrist: Vector3, pole: Vector3, d: Vector3, up: Vector3, w: float) -> void:
	var upper: int = _bone["upperarm" + side]
	var lower: int = _bone["lowerarm" + side]
	var hand: int = _bone["hand" + side]
	var s := sk.get_bone_global_pose(upper).origin
	var e := sk.get_bone_global_pose(lower).origin
	var h := sk.get_bone_global_pose(hand).origin
	var lu := s.distance_to(e)
	var lf := e.distance_to(h)
	var goal := h.lerp(wrist, w)
	goal = s + (goal - s).limit_length((lu + lf) * 0.98)
	var bend := ((e - s).normalized().lerp(pole.normalized(), w)).normalized()
	var elbow := ArmIK.elbow(s, goal, bend, lu, lf)
	_turn(sk, upper, e - s, elbow - s)
	e = sk.get_bone_global_pose(lower).origin
	_turn(sk, lower, sk.get_bone_global_pose(hand).origin - e, goal - e)
	var g := sk.get_bone_global_pose(hand)
	var fingers := (sk.get_bone_global_pose(_bone["middle_01" + side]).origin - g.origin).normalized()
	var across := sk.get_bone_global_pose(_bone["index_01" + side]).origin - sk.get_bone_global_pose(_bone["pinky_01" + side]).origin
	across = (across - fingers * across.dot(fingers)).normalized()
	var from := Basis(fingers, across, fingers.cross(across))
	var to := Basis(d, up, d.cross(up))
	var turn := Quaternion.IDENTITY.slerp((to * from.inverse()).get_rotation_quaternion(), w)
	g.basis = Basis(turn) * g.basis
	sk.set_bone_global_pose(hand, g)


func _turn(sk: Skeleton3D, bone: int, from: Vector3, to: Vector3) -> void:
	if from.length() < 0.001 or to.length() < 0.001:
		return
	var g := sk.get_bone_global_pose(bone)
	g.basis = Basis(Quaternion(from.normalized(), to.normalized())) * g.basis
	sk.set_bone_global_pose(bone, g)
