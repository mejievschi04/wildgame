class_name Ragdoll
extends RefCounted
## A body that goes limp: physical bones (capsules on cone-twist joints) built on a living skeleton at the moment of
## death, so it falls the way the killing blow threw it instead of playing the same canned clip every time.
## The bones collide with the world only (layer RAGDOLL_LAYER, not walkable, not hit by the player's ray); the
## corpse's own capsule is moved along with the pelvis so butchering and dismembering still find it.

const RAGDOLL_LAYER := 64  # layer 7: limp bodies (nothing else is on it)
## Narrowest cone a joint gets: tighter cones (a stiff spine, 15–25°) fight the ground contact under Jolt until the
## body is flung into the air (seen at 25°: pelvis 70 m up in 2 s). 40° and wider settle.
const MIN_SPAN := 40.0

## [bone, child bone it reaches to (its length), radius m, mass kg, swing°, twist°]. Bones left out (fingers, feet,
## clavicles) ride along on their parents.
const HUMAN := [
	["pelvis", "spine_01", 0.13, 14.0, 0.0, 0.0],
	["spine_01", "spine_02", 0.12, 8.0, 18.0, 10.0],
	["spine_02", "spine_03", 0.13, 8.0, 18.0, 10.0],
	["spine_03", "neck_01", 0.14, 9.0, 15.0, 10.0],
	["neck_01", "head", 0.05, 1.5, 25.0, 25.0],
	["head", "", 0.1, 4.5, 30.0, 35.0],
	["upperarm_l", "lowerarm_l", 0.05, 2.2, 70.0, 40.0],
	["lowerarm_l", "hand_l", 0.04, 1.5, 65.0, 20.0],
	["hand_l", "middle_01_l", 0.04, 0.5, 40.0, 20.0],
	["upperarm_r", "lowerarm_r", 0.05, 2.2, 70.0, 40.0],
	["lowerarm_r", "hand_r", 0.04, 1.5, 65.0, 20.0],
	["hand_r", "middle_01_r", 0.04, 0.5, 40.0, 20.0],
	["thigh_l", "calf_l", 0.08, 7.0, 50.0, 15.0],
	["calf_l", "foot_l", 0.055, 3.5, 70.0, 5.0],
	["foot_l", "ball_l", 0.045, 1.0, 25.0, 5.0],
	["thigh_r", "calf_r", 0.08, 7.0, 50.0, 15.0],
	["calf_r", "foot_r", 0.055, 3.5, 70.0, 5.0],
	["foot_r", "ball_r", 0.045, 1.0, 25.0, 5.0],
]

## The bought animal rigs name their spines three ways; legs, neck and head are shared (thigh.L, forearm.R, neck…).
const BEAST_PELVIS := ["hips", "RigPelvis_02", "Sabrecat__pelv__011"]
const BEAST_SPINES := [
	["spine", "spine2", "chest"],
	["RigSpine1_011", "RigSpine2_012", "RigChest_013"],
	["Sabrecat_Spine_Spn1__026", "Sabrecat_Spine_Spn3__029", "Sabrecat_Ribcage_Spn4__030"],
]


## A ragdoll for a four-legged beast of `mass` kg and body `radius` m, from the bones its rig has: pelvis, spine,
## neck, head and the four legs (two segments each). Empty for a rig without a usable bone chain (the bison and rhino
## rigs hang every bone straight off the root: no joints to hold a body together).
static func beast_spec(skeleton: Skeleton3D, mass: float, radius: float) -> Array:
	var has := func(n: String) -> bool: return skeleton.find_bone(n) >= 0
	var pelvis := ""
	for n: String in BEAST_PELVIS:
		if has.call(n):
			pelvis = n
	var spine: Array = []
	for chain: Array in BEAST_SPINES:
		if chain.all(func(n: String) -> bool: return has.call(n)):
			spine = chain
	if pelvis == "" or spine.is_empty() or not has.call("head") or not has.call("neck"):
		return []
	var neck: Array = ["neck"]
	for n: String in ["neck2", "neck3"]:
		if has.call(n):
			neck.append(n)
	var out: Array = []
	# [bone, child it reaches to, radius m, mass kg, swing°, twist°]
	out.append([pelvis, spine[0], radius * 0.8, mass * 0.2, 0.0, 0.0])
	for i in spine.size():
		out.append([spine[i], spine[i + 1] if i + 1 < spine.size() else "neck", radius * 0.85, mass * 0.12, 20.0, 12.0])
	for i in neck.size():
		out.append([neck[i], neck[i + 1] if i + 1 < neck.size() else "head", radius * 0.45, mass * 0.03, 30.0, 20.0])
	out.append(["head", "", radius * 0.5, mass * 0.06, 35.0, 30.0])
	for side: String in [".L", ".R"]:
		var paw := "hoof_f" + side if has.call("hoof_f" + side) else "hand" + side
		for leg: Array in [["upperarm", "forearm", paw], ["thigh", "shin", "hoof_h" + side]]:
			var upper: String = leg[0] + side
			var lower: String = leg[1] + side
			if has.call(upper) and has.call(lower):
				out.append([upper, lower, radius * 0.32, mass * 0.045, 55.0, 15.0])
				out.append([lower, leg[2] if has.call(leg[2]) else "", radius * 0.2, mass * 0.025, 70.0, 10.0])
	return out

var skel: Skeleton3D
var sim: PhysicalBoneSimulator3D
var bones: Array[PhysicalBone3D] = []
var _root_bone := -1  # the body's root bone (hips / pelvis)
var unscale: RagdollUnscale = null
var fixed_positions: Array[Vector3] = []
var length_modifier: SkeletonModifier3D = null
## Bones with a body and no other such bone above them (the pelvis, and in some bought rigs the spine beside it): they
## go where their bodies go, whatever the lengths say, or the carcass hangs at the height it stood at.
var loose := {}
## Muscle tone (RagdollTone): per bone, the index of its parent's body (-1: none), how firmly it holds, and the angle
## to the parent it holds to.
var tone_parent: PackedInt32Array = []
var tone: PackedFloat32Array = []
var tone_target: Array[Quaternion] = []
## Per bone, the angle to its parent in the clip's lying pose (no entry: hold the pose it fell in).
var tone_lie: Dictionary = {}
## Per body: its bone's global pose (skeleton space) when the body went limp, the body's own rotation then, and the
## arm from the bone's origin to the body's centre then — a bone is put back as that pose turned by the body's turn
## since, so a mirrored bone of a bought rig stays mirrored (forcing a plain rotation turned the skin inside out).
var start_pose: Array[Transform3D] = []
var start_rot: Array[Basis] = []
var start_arm: Array[Vector3] = []


## Builds the ragdoll on `skeleton` from `spec` (HUMAN), skipping bones in `skip` (severed ones stay hidden), and
## starts it: every bone leaves with the velocity it had (`carry`, m/s, the body's own movement).
static func go_limp(skeleton: Skeleton3D, spec: Array, skip: PackedStringArray = PackedStringArray(),
		carry := Vector3.ZERO, alive := false, anim: AnimationPlayer = null, lie_clip := "", preserve_lengths := false) -> Ragdoll:
	var r := Ragdoll.new()
	r.skel = skeleton
	if preserve_lengths:
		for i in skeleton.get_bone_count():
			r.fixed_positions.append(skeleton.get_bone_pose_position(i))
	r.sim = PhysicalBoneSimulator3D.new()
	r.sim.name = "Ragdoll"
	skeleton.add_child(r.sim)
	# run before SeveredBones and the look-at, so a cut head stays gone and the dead stop looking at you
	for c in skeleton.get_children():
		if c is SeveredBones:
			skeleton.move_child(r.sim, c.get_index())
			break
	var scale := skeleton.global_transform.basis.get_scale().x
	for s: Array in spec:
		var bi := skeleton.find_bone(s[0])
		if bi < 0 or String(s[0]) in skip or _under_skipped(skeleton, bi, skip):
			continue
		var tip: Vector3
		if s[1] is Vector3:  # a point in skeleton space (the end of a head, a paw)
			tip = skeleton.get_bone_global_rest(bi).affine_inverse() * (s[1] as Vector3)
		else:
			var ci := skeleton.find_bone(s[1]) if s[1] != "" else -1
			if ci >= 0:  # the bone reaches to that one (a child, or further down its chain)
				tip = skeleton.get_bone_global_rest(bi).affine_inverse() * skeleton.get_bone_global_rest(ci).origin
			else:  # the head: a ball a head long above the neck
				tip = Vector3(0, 0.2 / maxf(scale, 0.01), 0)
		r.bones.append(_make_bone(r.sim, String(s[0]), tip, float(s[2]) / maxf(scale, 0.01), s[3], s[4], s[5],
			s == spec[0], scale))
	# its own limbs never push each other apart (overlapping capsules would throw the body into the air)
	for i in r.bones.size():
		for k in range(i + 1, r.bones.size()):
			r.bones[i].add_collision_exception_with(r.bones[k])
	r._root_bone = skeleton.find_bone(String(spec[0][0]))
	if absf(scale - 1.0) > 0.05:  # a scaled rig: take the simulator's scale back out of the bones (RagdollUnscale)
		var fix := RagdollUnscale.new()
		fix.name = "RagdollUnscale"
		var order := r.bones.duplicate()
		order.sort_custom(func(x: PhysicalBone3D, y: PhysicalBone3D) -> bool:
			return skeleton.find_bone(x.bone_name) < skeleton.find_bone(y.bone_name))  # parents before children
		for pb: PhysicalBone3D in order:
			fix.bodies.append(pb)
			fix.ids.append(skeleton.find_bone(pb.bone_name))
		fix.ragdoll = r
		skeleton.add_child(fix)
		skeleton.move_child(fix, r.sim.get_index() + 1)
		r.unscale = fix
	for b in r.bones:
		var up := skeleton.get_bone_parent(skeleton.find_bone(b.bone_name))
		while up >= 0 and not r.bones.any(func(o: PhysicalBone3D) -> bool: return skeleton.find_bone(o.bone_name) == up):
			up = skeleton.get_bone_parent(up)
		if up < 0:
			r.loose[skeleton.find_bone(b.bone_name)] = true
	if preserve_lengths:
		var lengths := preload("res://core/ragdoll_bone_lengths.gd").new()
		lengths.name = "RagdollBoneLengths"
		lengths.local_positions = r.fixed_positions.duplicate()
		lengths.loose = r.loose
		skeleton.add_child(lengths)
		var after := r.unscale.get_index() if r.unscale else r.sim.get_index()
		skeleton.move_child(lengths, after + 1)
		r.length_modifier = lengths
	_capture_tone(r, skeleton, anim, lie_clip)
	var tone := RagdollTone.new()
	tone.name = "Tone"
	tone.ragdoll = r
	tone.alive = alive
	r.sim.add_child(tone)
	for b in r.bones:
		r.start_pose.append(skeleton.get_bone_global_pose(skeleton.find_bone(b.bone_name)))
	r.sim.physical_bones_start_simulation()
	var to_skel := skeleton.global_transform.affine_inverse()
	for i in r.bones.size():
		var b := r.bones[i]
		r.start_rot.append((to_skel.basis * b.global_transform.basis).orthonormalized())
		r.start_arm.append(to_skel * b.global_transform.origin - r.start_pose[i].origin)
	for b in r.bones:
		b.linear_velocity = carry
	return r


## Body `i`'s bone, where the body has it now (skeleton space): its pose at the start turned as the body has turned.
func pose_of(i: int) -> Transform3D:
	var b := bones[i]
	var to_skel := skel.global_transform.affine_inverse()
	var turn := (to_skel.basis * b.global_transform.basis).orthonormalized() * start_rot[i].inverse()
	return Transform3D(turn * start_pose[i].basis, to_skel * b.global_transform.origin - turn * start_arm[i])


## Each bone's muscle tone (by what it is: spine stiff, legs loose) and the angle it holds to its parent's bone,
## from the pose the body has as it goes limp (RagdollTone).
static func _capture_tone(r: Ragdoll, sk: Skeleton3D, anim: AnimationPlayer = null, lie_clip := "") -> void:
	var lie := _clip_end_pose(sk, anim, lie_clip)   # bone → global pose at the end of its own death clip
	var index := {}
	for i in r.bones.size():
		index[sk.find_bone(r.bones[i].bone_name)] = i
	for i in r.bones.size():
		var b := r.bones[i]
		var bi := sk.find_bone(b.bone_name)
		var p := sk.get_bone_parent(bi)
		while p >= 0 and not index.has(p):
			p = sk.get_bone_parent(p)
		var pi: int = index.get(p, -1)
		r.tone_parent.append(pi)
		r.tone.append(tone_of(b.bone_name))
		if pi < 0:
			r.tone_target.append(Quaternion.IDENTITY)
			continue
		var pb := (sk.get_bone_global_pose(p).basis * r.bones[pi].body_offset.basis).orthonormalized()
		var cb := (sk.get_bone_global_pose(bi).basis * b.body_offset.basis).orthonormalized()
		r.tone_target.append((pb.inverse() * cb).get_rotation_quaternion())
		if lie.has(p) and lie.has(bi):
			# the pose the animator gave it lying down: the tone draws the body into it as it falls
			var lpb := ((lie[p] as Transform3D).basis * r.bones[pi].body_offset.basis).orthonormalized()
			var lcb := ((lie[bi] as Transform3D).basis * b.body_offset.basis).orthonormalized()
			r.tone_lie[i] = (lpb.inverse() * lcb).get_rotation_quaternion()


## Every bone's global pose at the end of `clip` (the death clip: a body lying as an animator laid it down), read
## without disturbing the pose the skeleton has now (the ragdoll starts from that). Empty without the clip.
static func _clip_end_pose(sk: Skeleton3D, anim: AnimationPlayer, clip: String) -> Dictionary:
	if anim == null or clip == "" or not anim.has_animation(clip):
		return {}
	var saved: Array = []
	for i in sk.get_bone_count():
		saved.append([sk.get_bone_pose_position(i), sk.get_bone_pose_rotation(i), sk.get_bone_pose_scale(i)])
	var was := anim.current_animation
	var at := anim.current_animation_position if was != "" else 0.0
	var speed := anim.speed_scale
	anim.speed_scale = 1.0
	anim.play(clip, 0.0)
	anim.seek(anim.get_animation(clip).length, true)
	var out := {}
	for i in sk.get_bone_count():
		out[i] = sk.get_bone_global_pose(i)
	if was != "":
		anim.play(was, 0.0)
		anim.seek(at, true)
	anim.speed_scale = speed
	for i in sk.get_bone_count():
		sk.set_bone_pose_position(i, saved[i][0])
		sk.set_bone_pose_rotation(i, saved[i][1])
		sk.set_bone_pose_scale(i, saved[i][2])
	return out


## How firmly a bone holds its angle (0..1): the back and pelvis nearly rigid, neck and head firm, the legs loose.
static func tone_of(bone: String) -> float:
	var n := bone.to_lower()
	if "spine" in n or "chest" in n or "ribcage" in n or "pelv" in n or "hips" in n:
		return 0.9
	if "neck" in n:
		return 0.65
	if "head" in n:
		return 0.5
	if "thigh" in n or "upperarm" in n or "clavicle" in n:
		return 0.4
	if "shin" in n or "forearm" in n or "calf" in n or "lowerarm" in n:
		return 0.28
	return 0.2   # hands, feet


static func _under_skipped(skeleton: Skeleton3D, bi: int, skip: PackedStringArray) -> bool:
	var p := skeleton.get_bone_parent(bi)
	while p >= 0:
		if skeleton.get_bone_name(p) in skip:
			return true
		p = skeleton.get_bone_parent(p)
	return false


## One physical bone: a capsule from the bone's head to its child's (the editor's "Create Physical Skeleton" layout:
## the body sits halfway along the bone, the joint at the bone's own origin).
static func _make_bone(sim: PhysicalBoneSimulator3D, bone: String, tip: Vector3, radius: float, mass: float,
		swing: float, twist: float, root: bool, shape_scale := 1.0) -> PhysicalBone3D:
	var pb := PhysicalBone3D.new()
	pb.name = "PB_" + bone
	pb.bone_name = bone
	if tip.length() < radius * 0.2:
		tip = Vector3(0, radius * 2.0, 0)  # a bone sitting on its child (the lion's pelvis on its first spine bone)
	var half := maxf(tip.length() * 0.5, radius * 1.05)
	var up := Vector3.RIGHT if absf(tip.normalized().dot(Vector3.UP)) > 0.99 else Vector3.UP
	var body := Transform3D.IDENTITY
	body.basis = Basis.looking_at(tip, up)
	body.origin = body.basis * Vector3(0, 0, -half)
	pb.body_offset = body
	# the joint at the bone's origin, its X axis (the cone's twist axis) along the bone
	pb.joint_offset = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0, half))
	pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE if root else PhysicalBone3D.JOINT_TYPE_CONE
	pb.mass = mass
	pb.friction = 0.9
	pb.bounce = 0.0
	pb.linear_damp = 0.4
	pb.angular_damp = 3.0
	pb.collision_layer = RAGDOLL_LAYER
	pb.collision_mask = 1
	sim.add_child(pb)
	if not root:
		pb.set("joint_constraints/swing_span", maxf(swing, MIN_SPAN))
		pb.set("joint_constraints/twist_span", maxf(twist, MIN_SPAN))
		pb.set("joint_constraints/bias", 0.3)
		pb.set("joint_constraints/softness", 0.8)
		pb.set("joint_constraints/relaxation", 1.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	# Jolt does not scale a body's shapes by the body's own scale (the bought rigs sit under a ×0.0095 node: shapes
	# in their centimetres were 100× too big and flung the body hundreds of metres): shapes are given in metres
	cap.radius = radius * shape_scale
	cap.height = maxf(half * 2.0, radius * 2.1) * shape_scale
	cs.shape = cap
	cs.rotation = Vector3(PI * 0.5, 0, 0)  # the capsule's axis along the body's Z, toward the child
	pb.add_child(cs)
	return pb


## Stops the physics and keeps the pose it came to rest in: the bodies are freed, the skeleton holds the last pose
## (so a corpse costs nothing afterwards and can still be dragged or carried with its node). The pose is read off
## the physical bodies themselves: the skeleton's own pose is the clip's (a dead bear stood back up in its last
## attack when that was kept).
func freeze() -> void:
	if sim == null or not is_instance_valid(sim):
		return
	var held := {}  # bone → skeleton-space transform where its body lies now
	for b in bones:
		var bi := skel.find_bone(b.bone_name)
		if bi >= 0:
			held[bi] = pose_of(bones.find(b)) if unscale else RagdollUnscale.bone_pose(skel, b)
	sim.physical_bones_stop_simulation()
	sim.queue_free()
	sim = null
	if unscale and is_instance_valid(unscale):
		unscale.queue_free()
	unscale = null
	if length_modifier and is_instance_valid(length_modifier):
		length_modifier.queue_free()
	length_modifier = null
	bones.clear()
	# parents first: a bone with a body takes the body's place, the others ride on their parent with their own pose
	var now := {}
	for i in skel.get_bone_count():
		_place(i, held, now)


func _place(i: int, held: Dictionary, now: Dictionary) -> Transform3D:
	if now.has(i):
		return now[i]
	var p := skel.get_bone_parent(i)
	var parent := _place(p, held, now) if p >= 0 else Transform3D.IDENTITY
	if held.has(i):
		var local := parent.affine_inverse() * (held[i] as Transform3D)
		skel.set_bone_pose_position(i, fixed_positions[i] if p >= 0 and not loose.has(i) and fixed_positions.size() == skel.get_bone_count() else local.origin)
		skel.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())
	now[i] = parent * skel.get_bone_pose(i)
	return now[i]


## The fall is over: the body stops rolling and sliding (capsules on a slope otherwise roll on for metres).
func settle_down() -> void:
	for b in bones:
		b.linear_damp = 5.0
		b.angular_damp = 10.0


## The physical bone nearest to a world point.
func nearest(at: Vector3) -> PhysicalBone3D:
	var best: PhysicalBone3D = null
	var best_d := INF
	for b in bones:
		var d := b.global_position.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = b
	return best


## A blow's momentum `j` (N·s) along `dir` at `at`: the struck bone snaps away (at most STRIKE_SNAP m/s), the rest
## of the blow moves the whole body by its mass, so a blow to the head throws it back and the body follows.
const STRIKE_SNAP := 3.5
const STRIKE_GAIN := 0.6  # the dead weigh more than the shove a living body gets (it is braced on its feet)


func strike(j: float, dir: Vector3, at: Vector3) -> void:
	var d := Vector3(dir.x, maxf(dir.y, 0.0) * 0.5, dir.z).normalized()
	var total := 0.0
	for b in bones:
		total += b.mass
	var hit := nearest(at)
	var snap := 0.0
	if hit:
		snap = minf(j * 0.25, hit.mass * STRIKE_SNAP)
		hit.apply_central_impulse(d * snap)
	var dv := minf((j - snap) * STRIKE_GAIN / maxf(total, 1.0), 2.5)  # m/s for every bone
	for b in bones:
		b.apply_central_impulse(d * dv * b.mass)


## Where the pelvis lies now (world), for the corpse's own capsule.
func pelvis_position() -> Vector3:
	if not bones.is_empty():
		return bones[0].global_position
	return skel.global_transform * skel.get_bone_global_pose(_root_bone).origin if _root_bone >= 0 else skel.global_position


## True once every bone has come to rest.
func settled() -> bool:
	for b in bones:
		if b.linear_velocity.length_squared() > 0.01 or b.angular_velocity.length_squared() > 0.04:
			return false
	return true
