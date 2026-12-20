extends RefCounted
## Short diagonal steps around a bite pivot, on the flat duel floor.
const HALF_STEP := 0.16
const PAD_HEIGHT := 0.045

var rig: Skeleton3D
var paws: Array[Dictionary] = []


func _init(sk: Skeleton3D) -> void:
	rig = sk
	for side in [".L", ".R"]:
		for front: bool in [true, false]:
			var toe := rig.find_bone(("hoof_f_toe" if front else "hoof_h_toe") + side)
			if toe < 0:
				continue
			var ankle := rig.get_bone_parent(toe)
			var knee := rig.get_bone_parent(ankle)
			var hip := rig.get_bone_parent(knee)
			var rest := rig.get_bone_global_rest(toe).origin
			rest.y = PAD_HEIGHT
			var start := rig.to_global(rig.get_bone_global_pose(toe).origin)
			paws.append({"toe": toe, "ankle": ankle, "knee": knee, "hip": hip,
				"rest": rest, "plant": start, "from": start, "previous": rig.to_global(rest),
				"offset": 0.0 if front == (side == ".L") else HALF_STEP})


func step(elapsed: float, delta: float) -> void:
	for paw in paws:
		var center := rig.to_global(paw.rest)
		var phase := fposmod(elapsed + paw.offset, HALF_STEP * 2.0)
		var target: Vector3 = paw.plant
		if phase < HALF_STEP:
			var u := smoothstep(0, HALF_STEP, phase)
			var lead := (center - (paw.previous as Vector3)) * (0.06 / maxf(delta, 0.001))
			target = (paw.from as Vector3).lerp(center + lead.limit_length(0.11), u)
			paw.plant = target
			target.y += 0.075 * sin(u * PI)
		else:
			target.y = center.y
			paw.from = target
		paw.previous = center
		_solve(paw, rig.to_local(target))


# Aim the two long bones at the wrist, keeping the natural bend plane and
# paw orientation. Clamp unreachable targets instead of stretching bones.
func _solve(paw: Dictionary, target: Vector3) -> void:
	var hip := rig.get_bone_global_pose(paw.hip).origin
	var upper := rig.get_bone_global_rest(paw.hip)
	var lower := rig.get_bone_global_rest(paw.knee)
	var foot := rig.get_bone_global_rest(paw.ankle)
	var a := lower.origin - upper.origin
	var b := foot.origin - lower.origin
	var wrist := target - (rig.get_bone_global_rest(paw.toe).origin - foot.origin)
	var axis := (wrist - hip).normalized()
	var length := clampf(wrist.distance_to(hip), absf(a.length() - b.length()) + 0.001, a.length() + b.length() - 0.001)
	var along := (a.length_squared() - b.length_squared() + length * length) / (2.0 * length)
	var bend := a.slide((a + b).normalized()).slide(axis).normalized()
	var knee := axis * along + bend * sqrt(maxf(0, a.length_squared() - along * along))
	_rotate(paw.hip, Basis(Quaternion(a.normalized(), knee.normalized())) * upper.basis)
	_rotate(paw.knee, Basis(Quaternion(b.normalized(), (axis * length - knee).normalized())) * lower.basis)
	_rotate(paw.ankle, foot.basis)
	rig.set_bone_pose_rotation(paw.toe, rig.get_bone_rest(paw.toe).basis.get_rotation_quaternion())


func _rotate(index: int, basis: Basis) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(index)).basis
	rig.set_bone_pose_rotation(index, (parent.inverse() * basis).orthonormalized().get_rotation_quaternion())
