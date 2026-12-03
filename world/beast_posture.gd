class_name BeastPosture
extends SkeletonModifier3D
## Fight body language of a four-legged animal, layered over whatever clip plays (it runs after the AnimationPlayer):
## - menace: the head drops below the shoulders and the neck stretches out (a wolf or cat squaring up, a bison or
##   rhino about to charge), with a faint tremor of tension;
## - snarl: the jaw opens and closes on a slow growl;
## - flinch: a blow snaps the head and neck away from it on a damped spring (one rock and back).
## Every species shares the bone names "head", "jaw", "thigh.L"/"thigh.R" (tools/blender rigs and renamed bought
## rigs alike); the neck chain is whatever lies between the head and the body root.

const HEAD_DROP := 0.42   # rad of head-and-neck drop at full menace, spread along the chain
const JAW_OPEN := 0.32    # rad of snarl
const FLINCH := 0.55      # rad the chain swings at a full-strength blow
const STIFF := 160.0
const DAMP := 14.0

const PANT_RATE := 17.0  # rad/s: ~2.7 breaths a second
const PANT_NOD := 0.035  # rad the head nods with each breath
var menace := 0.0  # wanted 0..1 (set by Animal every frame)
var snarl := 0.0
var lift := 0.0   # wanted 0..1: head held up, alert (the opposite of menace)
var pant := 0.0   # wanted 0..1: winded — mouth open on quick breaths, the head nodding with them
var _pant := 0.0
var _lift := 0.0
const HEAD_LIFT := 0.22
var watch := Vector3.INF  # world point the head keeps turned to (its foe while it circles), INF = none
const WATCH_MAX := 1.3    # rad: neck and head together turn this far round toward what it watches
var _watch := 0.0         # current yaw (rad) of the chain toward `watch`
var _menace := 0.0
var _snarl := 0.0
var _chain: Array = []  # [bone, menace share, flinch share], head first
var _jaw := -1
var _fwd := Vector3.FORWARD  # the body's forward in skeleton space (hips → head)
var _up := Vector3.UP        # world up in skeleton space (some bought rigs are Z-up inside)
var _bend := Vector3.ZERO
var _vel := Vector3.ZERO
var _hold := 0.0
var _t := 0.0


## Finds the head, its neck and the body's forward axis; false when the rig has no head.
func setup(sk: Skeleton3D) -> bool:
	var head := sk.find_bone("head")
	if head < 0:
		return false
	var bones: Array[int] = []
	var b := head
	while b >= 0 and bones.size() < 4:
		var parent := sk.get_bone_parent(b)
		var n := sk.get_bone_name(b).to_lower()
		if parent < 0 or n.contains("root") or n.contains("pelv") or n == "hips":
			break
		bones.append(b)
		if n.begins_with("chest") or n.contains("ribcage") or n.contains("chest"):
			break
		b = parent
	var drop := [0.35, 0.35, 0.2, 0.1]
	var swing := [0.45, 0.3, 0.15, 0.1]
	for i in bones.size():
		_chain.append([bones[i], drop[i], swing[i]])
	_jaw = sk.find_bone("jaw")
	_up = up_in(sk)
	var head_at := sk.get_bone_global_rest(head).origin
	var tl := sk.find_bone("thigh.L")
	var tr := sk.find_bone("thigh.R")
	if tl >= 0 and tr >= 0:
		var hips := (sk.get_bone_global_rest(tl).origin + sk.get_bone_global_rest(tr).origin) * 0.5
		var f := head_at - hips
		f -= _up * f.dot(_up)
		if f.length() > 0.01:
			_fwd = f.normalized()
	return not _chain.is_empty()


## A blow travelling along `dir` (world) with `strength` 0..1.
func hit(dir: Vector3, strength: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var d := (sk.global_transform.basis.inverse() * dir)
	d -= _up * d.dot(_up)
	if d.length() < 0.001:
		return
	var axis := _up.cross(d.normalized())
	# a blow from the front throws the head up and back as well as aside
	axis += _up.cross(_fwd) * -0.6 * maxf(-d.normalized().dot(_fwd), 0.0)
	var kick := axis.normalized()
	_vel += kick * FLINCH * strength * 15.0
	if strength > 0.75:
		_bend += kick * 0.4
		_hold = maxf(_hold, 0.3)


func _process_modification_with_delta(delta: float) -> void:
	var dt := minf(delta, 1.0 / 30.0)
	_t += dt
	_menace = move_toward(_menace, menace, dt * 2.5)
	_snarl = move_toward(_snarl, snarl, dt * 3.0)
	_lift = move_toward(_lift, lift, dt * 2.0)
	_pant = move_toward(_pant, pant, dt * 1.5)
	if _hold > 0.0:
		_hold = maxf(_hold - dt, 0.0)
		_vel *= 0.5
	else:
		_vel += (-STIFF * _bend - DAMP * _vel) * dt
	_bend += _vel * dt
	var want_yaw := 0.0
	var sk0 := get_skeleton()
	if watch != Vector3.INF and sk0:
		var to := sk0.global_transform.affine_inverse() * watch
		to -= _up * to.dot(_up)
		if to.length() > 0.1:
			want_yaw = clampf(_fwd.signed_angle_to(to.normalized(), _up), -WATCH_MAX, WATCH_MAX)
	_watch = move_toward(_watch, want_yaw, dt * 3.0)
	var bending := _bend.length_squared() > 1e-6 or _vel.length_squared() > 1e-5
	if not bending:
		_bend = Vector3.ZERO
		_vel = Vector3.ZERO
	if _menace < 0.001 and _snarl < 0.001 and _lift < 0.001 and _pant < 0.001 and not bending and absf(_watch) < 0.001:
		return
	var sk := get_skeleton()
	if sk == null:
		return
	var pitch_axis := _up.cross(_fwd).normalized()  # +angle lowers whatever points forward
	var tremor := sin(_t * 29.0) * 0.012 + sin(_t * 17.0) * 0.008
	var flinch_angle := minf(_bend.length(), FLINCH * 1.3)
	var flinch_axis := _bend.normalized() if flinch_angle > 0.0 else Vector3.UP
	# head first in _chain; pose the neck (root end) first so the head turns on the posed neck
	for i in range(_chain.size() - 1, -1, -1):
		var link: Array = _chain[i]
		var bi: int = link[0]
		var rot := Quaternion.IDENTITY
		if absf(_watch) > 0.0:
			rot = Quaternion(_up, _watch * [0.4, 0.3, 0.2, 0.1][i])
		if _lift > 0.0:
			rot = Quaternion(pitch_axis, -HEAD_LIFT * _lift * float(link[1])) * rot
		if _menace > 0.0:
			rot = Quaternion(pitch_axis, (HEAD_DROP * _menace + tremor * _menace) * float(link[1])) * rot
		if flinch_angle > 0.0:
			rot = Quaternion(flinch_axis, flinch_angle * float(link[2])) * rot
		if _pant > 0.0:
			rot = Quaternion(pitch_axis, PANT_NOD * _pant * sin(_t * PANT_RATE) * float(link[1])) * rot
		_rotate_bone(sk, bi, rot)
	if _jaw >= 0 and (_snarl > 0.0 or _pant > 0.0):
		var open := JAW_OPEN * _snarl * (0.55 + 0.45 * sin(_t * 2.6)) + absf(tremor) * _snarl
		open = maxf(open, JAW_OPEN * 0.85 * _pant * (0.55 + 0.45 * sin(_t * PANT_RATE)))   # breathing hard
		_rotate_bone(sk, _jaw, Quaternion(pitch_axis, open))


## World up in the skeleton's own space (the skeleton's node may be turned: the rhino/bison rig is Z-up inside).
static func up_in(sk: Skeleton3D) -> Vector3:
	var model := sk.get_parent()
	while model and not model.get_parent() is CharacterBody3D and model.get_parent() != null and not model.get_parent() is Window:
		model = model.get_parent()
	# the skeleton's turn relative to the animal (not to the world, which tilts with the ground)
	var rel := (model as Node3D).global_transform.basis.inverse() * sk.global_transform.basis if model is Node3D else sk.global_transform.basis
	return (rel.inverse() * Vector3.UP).normalized()


## Turns a bone by `rot` (a rotation in skeleton space) about its own origin.
static func _rotate_bone(sk: Skeleton3D, bi: int, rot: Quaternion) -> void:
	var parent := sk.get_bone_parent(bi)
	var pb := sk.get_bone_global_pose(parent).basis.orthonormalized().get_rotation_quaternion() if parent >= 0 \
		else Quaternion.IDENTITY
	var local := pb.inverse() * rot * pb
	sk.set_bone_pose_rotation(bi, local * sk.get_bone_pose_rotation(bi))
