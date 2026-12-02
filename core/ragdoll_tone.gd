class_name RagdollTone
extends Node
## Muscle tone for a ragdoll (core/ragdoll.gd). Every physics step each physical bone is turned back toward the angle
## it had to its parent's bone when the body went limp, as strongly as its tone says: the spine and pelvis nearly
## rigid, the neck and head firm, the legs loose. A body knocked down while alive keeps its tone (it falls as one body,
## its legs flailing); a dead one loses it over a second or so, to a floor that still keeps the spine from folding.
##
## Why: under Jolt a PhysicalBone3D joint's softness / bias / relaxation are not used, and cone limits under ~40° fight
## the ground contact until the body is flung (Ragdoll.MIN_SPAN) — so a passive ragdoll's back bent 40° at every
## vertebra and a falling beast folded and wobbled like jelly. Games that look right (Euphoria, RDR2) drive the
## bodies toward a pose instead of leaving them passive; this is the simple, velocity-level version of that, as
## equal and opposite twists across each joint (_pull).

const GAIN := 10.0          # 1/s: how fast an error in a joint's angle is taken back out
const DEAD_FLOOR := 0.3     # × tone a dead body keeps (the spine still does not fold like cloth)
const DEAD_FADE := 1.2      # s for a dead body's muscles to let go
const INTO_LIE := 0.6       # s over which the held angles turn from the pose it fell in to the clip's lying pose

var ragdoll: Ragdoll
var alive := true
var _muscle := 1.0
var _t := 0.0
var _settled := false
const SETTLE_AFTER := 1.0   # s after going limp: it is on the ground by then
const LYING := 0.35         # × tone once it lies on the ground


func _physics_process(delta: float) -> void:
	var r := ragdoll
	if r == null or r.sim == null or not is_instance_valid(r.sim) or OS.get_environment("SHOT_NOTONE") != "":
		return
	if not alive:
		_muscle = maxf(_muscle - delta / DEAD_FADE, DEAD_FLOOR)
	_t += delta
	var into := smoothstep(0.0, INTO_LIE, _t)
	if _t > SETTLE_AFTER and not _settled:
		# down on the ground: friction and its own weight take the motion out of it (a firm back on round capsules
		# otherwise rocked side to side like a log for seconds)
		_settled = true
		_muscle *= LYING   # lying still, the muscles let go most of the way (a stiff body on the ground rocked)
		for b in r.bones:
			if is_instance_valid(b):
				b.linear_damp = maxf(b.linear_damp, 2.5)
				b.angular_damp = maxf(b.angular_damp, 8.0)
	for i in r.bones.size():
		var pi := r.tone_parent[i]
		var t := r.tone[i] * _muscle
		if pi < 0 or t <= 0.0:
			continue
		var c := r.bones[i]
		var p := r.bones[pi]
		if not is_instance_valid(c) or not is_instance_valid(p):
			continue
		var pb := p.global_transform.basis.orthonormalized()
		var cur := (pb.inverse() * c.global_transform.basis.orthonormalized()).get_rotation_quaternion()
		var goal: Quaternion = r.tone_target[i]
		if r.tone_lie.has(i):
			goal = goal.slerp(r.tone_lie[i], into)   # drawn into the lying pose as it goes down
		var err := goal * cur.inverse()   # (parent's frame) the turn from where it is to where it should be
		if err.w < 0.0:
			err = -err
		var angle := 2.0 * acos(clampf(err.w, -1.0, 1.0))
		var axis := Vector3(err.x, err.y, err.z)
		var want := Vector3.ZERO   # the turn of the child against its parent it should have (rad/s, world)
		if angle > 0.002 and axis.length_squared() > 1e-10:
			want = (pb * axis.normalized()) * angle * GAIN
		_pull(p, c, want, clampf(t, 0.0, 0.95))


## A muscle across the joint: equal and opposite twists on the two bodies (inertia-weighted), so the pair turns toward
## the angle it holds by `k` of the way per step while the joint itself carries the bodies along. Setting the child's
## spin outright (as before) gave it a turn about its own middle that its joint did not allow: the solver pulled the
## joint apart against it every step and the energy it put in grew until the body tore and the skin turned inside
## out (a falling bear lay in shreds; with the tone off it stayed whole).
func _pull(p: PhysicalBone3D, c: PhysicalBone3D, want: Vector3, k: float) -> void:
	var sp := PhysicsServer3D.body_get_direct_state(p.get_rid())
	var sc := PhysicsServer3D.body_get_direct_state(c.get_rid())
	if sp == null or sc == null:
		return
	var rel := sc.angular_velocity - sp.angular_velocity
	var dw := (want - rel) * k
	if dw.length_squared() < 1e-8:
		return
	# impulse L with (I_c⁻¹ + I_p⁻¹) L = dw
	var ic := sc.inverse_inertia_tensor
	var ip := sp.inverse_inertia_tensor
	var inv := Basis(ic.x + ip.x, ic.y + ip.y, ic.z + ip.z)
	if absf(inv.determinant()) < 1e-12:
		return
	var l := inv.inverse() * dw
	sc.apply_torque_impulse(l)
	sp.apply_torque_impulse(-l)

