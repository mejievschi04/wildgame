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
const KILL_BEND := 1.15  # rad the chain is already folded to when a blow kills, before the ragdoll takes it

var _bend := Vector3.ZERO  # rotation vector (axis × angle) in skeleton space
var _vel := Vector3.ZERO
var _hold := 0.0  # a heavy blow keeps the fold for a beat, so the body stays on the weapon
var _chain: Array = CHAINS[&"torso"]


## A blow travelling along `dir` (world) with `strength` 0..1 to `region` (BodyRegions name).
## `hold` keeps that fold instead of springing straight back up.
func hit(dir: Vector3, strength: float, region: StringName, hold: float = 0.0) -> void:
	var axis := _axis(dir, region)
	if axis == Vector3.ZERO:
		return
	_vel += axis * MAX_BEND * strength * 16.0
	if hold > 0.0:
		_bend = axis * MAX_BEND * minf(strength, 1.0) * 0.85
		_hold = maxf(_hold, hold)
		_write(get_skeleton(), minf(_bend.length(), MAX_BEND), axis)
	active = true


## Writes the fold into the pose immediately, so a killing blow's ragdoll starts already bent on the weapon.
func plant(dir: Vector3, strength: float, region: StringName) -> void:
	var axis := _axis(dir, region)
	if axis == Vector3.ZERO:
		return
	var angle := KILL_BEND * minf(strength, 1.0)
	_bend = axis * angle
	_vel = Vector3.ZERO
	_write(get_skeleton(), angle, axis)
	active = false


func _axis(dir: Vector3, region: StringName) -> Vector3:
	var sk := get_skeleton()
	if sk == null:
		return Vector3.ZERO
	var d := sk.global_transform.basis.inverse() * dir
	d.y *= 0.3  # mostly a push across, not down into the ground
	if d.length() < 0.001:
		return Vector3.ZERO
	var key := String(region)
	_chain = CHAINS.get(&"arm" if key.begins_with("arm") else (&"leg" if key.begins_with("leg") else region), CHAINS[&"torso"])
	# bend away from the blow: rotate about the axis across the push (up × push)
	var axis := Vector3.UP.cross(d.normalized())
	if axis.length() < 0.01:
		return Vector3.ZERO
	return axis.normalized()


func _process_modification_with_delta(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)
	if _hold > 0.0:
		_hold = maxf(_hold - dt, 0.0)
		_vel *= 0.5  # the fold stays; it does not whip back through straight
	else:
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
	_write(sk, minf(_bend.length(), MAX_BEND * 1.2), _bend.normalized())


func _write(sk: Skeleton3D, angle: float, axis: Vector3) -> void:
	if sk == null or angle < 1e-5:
		return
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
