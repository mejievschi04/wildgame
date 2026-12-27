class_name AnimalAnatomy
extends RefCounted
## A beast's body as the fighting code sees it, measured off its own rig once per species: where its trunk runs
## (BODY), and for every attack clip which part leads the blow and where that part is at the instant it lands
## (STRIKES). contact_gap() says how far a point is from touching a body (beast or person). All static: Animal and
## the arena tools read it; Animal keeps thin wrappers for contact_gap / body_of / facing_of.

# Every attack clip is measured once per species, at the instant its blow lands (its windup): which part leads it
# (the part furthest forward then — teeth, a paw, the trunk, the horns) and where that part is in the animal's own
# frame. A move is chosen by where its blow would land against where the foe's body is, the animal closes to that
# distance, and at the instant of the blow the same part, as the clip has it then, must touch the foe's body: a blow
# that meets air does nothing.

## Parts a blow can lead with (whichever is furthest forward when it lands).
const STRIKE_PARTS := ["snout4", "snout", "jaw", "head", "hand.L", "hand.R", "hoof_f.L", "hoof_f.R"]
## Moves that lead with something else than the part furthest forward: a stomp lands with the forefeet, though the
## trunk hangs out ahead of them.
const LEADS := {&"mammoth": {"attack_stomp": ["hoof_f.L", "hoof_f.R"]}}
## Moves that strike with a whole limb, not only its tip: anyone along the trunk is hit by it.
const TRUNK := ["snout", "snout2", "snout3", "snout4"]
const LIMB_THICK := 0.15   # m, from the line of its bones to its skin
const LIMBS := {&"mammoth": {"attack_trunk": TRUNK, "attack_thrust": TRUNK}}
## species → {clip: {"bone": name, "at": Vector3 (animal frame at the blow: -Z ahead, +X right),
## "along": [Vector3, ...] the rest of the limb it strikes with (LIMBS)}}
static var STRIKES := {}
## species → its trunk in its own frame, standing: {"front": z of the chest/neck base, "rear": z of the rump,
## "y": height of the back's line, "nose": z of the snout tip, "nose_y"}
static var BODY := {}
const BODY_REAR := ["hips", "RigPelvis_02", "Sabrecat__pelv__011", "Bone_Pelvis_043"]
const BODY_FRONT := ["neck", "chest", "RigChest_013", "Sabrecat_Ribcage_Spn4__030", "Bone_Spine003_053"]


## Measures where the trunk is on `owner`'s rig, standing (the idle clip's first frame).
static func sample_body(owner: Node3D, anim: AnimationPlayer, sk: Skeleton3D, radius: float) -> Dictionary:
	if anim.has_animation("idle"):
		anim.play("idle", 0.0)
		anim.seek(0.0, true)
	var to_body := owner.global_transform.affine_inverse() * sk.global_transform
	var at := func(names: Array) -> Vector3:
		for n: String in names:
			var bi := sk.find_bone(n)
			if bi >= 0:
				return to_body * sk.get_bone_global_pose(bi).origin
		return Vector3.INF
	var rear: Vector3 = at.call(BODY_REAR)
	var front: Vector3 = at.call(BODY_FRONT)
	var tip: Vector3 = at.call(["snout4", "snout", "jaw", "head"])
	if rear == Vector3.INF or front == Vector3.INF:
		return {}
	return {"front": front.z, "rear": rear.z + radius * 0.5, "y": (front.y + rear.y) * 0.5,
		"nose": tip.z if tip != Vector3.INF else front.z, "nose_y": tip.y if tip != Vector3.INF else front.y}


## Measures the species' attack clips on `owner`'s rig (see above).
static func sample_strikes(owner: Node3D, anim: AnimationPlayer, sk: Skeleton3D, d: Dictionary) -> Dictionary:
	var out := {}
	var moves: Array = d.get("attacks", []).duplicate()
	moves.append({"clip": "attack", "windup": d.get("attack_windup", 0.5)})
	var to_body := owner.global_transform.affine_inverse() * sk.global_transform
	for m: Dictionary in moves:
		var clip := String(m.clip)
		if out.has(clip) or not anim.has_animation(clip):
			continue
		anim.play(clip, 0.0)
		anim.seek(float(m.get("windup", 0.5)), true)
		if owner is Animal and (owner as Animal).species == &"wolf":
			var mouth := (owner as Animal).combat.wolf_jaw_point()
			if mouth != Vector3.INF:
				out[clip] = {"bone": "jaw", "at": owner.global_transform.affine_inverse() * mouth}
			continue
		var best := ""
		var best_at := Vector3.ZERO
		var best_fwd := -INF
		var kind: StringName = (owner as Animal).species if owner is Animal else &""
		for b: String in LEADS.get(kind, {}).get(clip, STRIKE_PARTS):
			var bi := sk.find_bone(b)
			if bi < 0:
				continue
			var p := to_body * sk.get_bone_global_pose(bi).origin
			if -p.z > best_fwd + 0.05:   # (a near tie keeps the earlier: the snout before the jaw before a paw)
				best_fwd = -p.z
				best = b
				best_at = p
		if best != "":
			out[clip] = {"bone": best, "at": best_at}
			var along: Array[Vector3] = []
			for b: String in LIMBS.get(kind, {}).get(clip, []):
				var bi := sk.find_bone(b)
				if bi >= 0:
					along.append(to_body * sk.get_bone_global_pose(bi).origin)
			if not along.is_empty():
				out[clip]["along"] = along
	anim.stop()
	return out


## A body's trunk for contact: [end a, end b, radius] — a beast's from its chest to its rump at the height of its
## back, as its own rig has them (measured once per species, BODY; a rhino's head is not in front of its centre), a
## person or the player upright. The head and the legs are checked apart (contact_gap).
static func body_of(n: Node3D) -> Array:
	if n is Animal:
		var a := n as Animal
		var r := float(a.def.get("radius", 0.4))
		var f := facing_of(a)
		var g: Dictionary = BODY.get(a.species, {})
		if g.is_empty():
			var half := maxf(float(a.def.get("length", 1.2)) * 0.5 - r, 0.0)
			var c := a.global_position + Vector3.UP * float(a.def.get("height", 1.0)) * 0.6
			return [c + f * half, c - f * half, r]
		var base := a.global_position + Vector3.UP * float(g.y)
		# local z → world: -Z is ahead
		var za := float(g.front) + r * 0.7
		var zb := float(g.rear) - r * 0.7
		if za > zb:
			za = (za + zb) * 0.5
			zb = za
		return [base - f * za, base - f * zb, r]
	return [n.global_position + Vector3.UP * 0.4, n.global_position + Vector3.UP * 1.5, 0.3]


static func seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## How far point `p` is from touching `n` (<= 0: it touches): its trunk, its head and neck, or its legs (a low
## capsule under the trunk: a wolf at a mammoth's hocks).
static func contact_gap(p: Vector3, n: Node3D) -> float:
	var b := body_of(n)
	var r := float(b[2])
	var g := seg_dist(p, b[0], b[1]) - r
	if n is Animal:
		var an := n as Animal
		var h := an.part_pos("head")
		if h != Vector3.INF:
			g = minf(g, seg_dist(p, h, (b[0] as Vector3).lerp(h, 0.5)) - r * 0.55)
		if an.species == &"wolf":
			var nose := an.get_node_or_null("WolfNoseGuard") as CollisionShape3D
			if nose and not nose.disabled:
				var bridge := an.part_pos("snout")
				if bridge != Vector3.INF:
					g = minf(g, seg_dist(p, bridge, nose.global_position) - (nose.shape as SphereShape3D).radius)
		var low_a: Vector3 = b[0]
		var low_b: Vector3 = b[1]
		low_a.y = an.global_position.y + float(BODY.get(an.species, {}).get("y", 1.0)) * 0.35
		low_b.y = low_a.y
		g = minf(g, seg_dist(p, low_a, low_b) - r * 0.6)
	return g


static func body_radius(n: Node3D) -> float:
	return float((n as Animal).def.get("radius", 0.4)) if n is Animal else 0.3


## Which way a body faces, flat (animals face -Z, people +Z).
static func facing_of(n: Node3D) -> Vector3:
	var f := n.global_transform.basis.z if n is HumanNPC else -n.global_transform.basis.z
	f.y = 0.0
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


## A body's part a move goes for (attack "target"): "neck" (the throat and nape — the killing bite of cats, and of
## wolves on a downed animal), "haunch" (the hindquarters a running wolf bites into), "legs" (hamstrings); INF for
## "any" (the move takes what it touches first).
static func target_point(n: Node3D, target: String) -> Vector3:
	if target == "" or target == "any" or n == null or not is_instance_valid(n):
		return Vector3.INF
	if not n is Animal:   # a person: throat, hips, knees
		match target:
			"neck": return n.global_position + Vector3.UP * 1.45
			"haunch": return n.global_position + Vector3.UP * 0.95
			_: return n.global_position + Vector3.UP * 0.45
	var an := n as Animal
	var b := body_of(an)
	match target:
		"neck":
			for bone: String in ["neck", "neck2", "Bone_Neck_046"]:
				var p := an.part_pos(bone)
				if p != Vector3.INF:
					return p
			return b[0]
		"haunch":
			return (b[1] as Vector3).lerp(b[0], 0.15)
		_:
			var low: Vector3 = (b[1] as Vector3).lerp(b[0], 0.1)
			low.y = an.global_position.y + float(an.def.get("height", 1.0)) * 0.3
			return low


## Height of the top of its back above its feet (where a cat that leaps on it rides).
static func back_height(an: Animal) -> float:
	var g: Dictionary = BODY.get(an.species, {})
	var r := float(an.def.get("radius", 0.4))
	return (float(g.y) + r * 0.8) if g.has("y") else float(an.def.get("height", 1.0)) * 0.9
