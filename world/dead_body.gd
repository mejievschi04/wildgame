class_name DeadBody
extends Node3D
## The same dead man wherever he goes: lying where he fell, over the player's shoulder, set down again, lashed to an
## effigy. Built from his `look` (who he was, what was cut off, how he lies), which is plain data and is saved.
##   look = {variant, faction, severed: [regions], pose: [per bone x, y, z, w], root: [x, y, z of Root and pelvis]}

const RIDING := ["Root", "pelvis"]  # bones whose position belongs to the pose too

var skel: Skeleton3D
var _ragdoll: Ragdoll
var _limp_t := 0.0


## What has to be remembered of a fallen person to show him again.
static func look_of(n: HumanNPC) -> Dictionary:
	return {"variant": n.variant, "faction": String(n.faction),
		"severed": n.severed.map(func(r: StringName) -> String: return String(r))}


## A look for a body that was saved before bodies had one: some man of his people.
static func some_look(faction: StringName, factions: Factions) -> Dictionary:
	var kinds: Array = factions.def_of(faction).get("variants", []) if factions and faction != &"" else []
	return {"variant": str(kinds[0]) if not kinds.is_empty() else "GREY1", "faction": String(faction), "severed": []}


static func read_pose(sk: Skeleton3D) -> Dictionary:
	var turns: Array = []
	for i in sk.get_bone_count():
		var q := sk.get_bone_pose_rotation(i)
		for v: float in [q.x, q.y, q.z, q.w]:
			turns.append(snappedf(v, 0.001))
	var at: Array = []
	for b: String in RIDING:
		var p := sk.get_bone_pose_position(sk.find_bone(b)) if sk.find_bone(b) >= 0 else Vector3.ZERO
		for v: float in [p.x, p.y, p.z]:
			at.append(snappedf(v, 0.001))
	return {"pose": turns, "root": at}


static func build(look: Dictionary) -> DeadBody:
	var d := DeadBody.new()
	d.name = "Body"
	var variant := str(look.get("variant", "GREY1"))
	var style: Array = HumanNPC.BODY_STYLES.get(variant, [])
	var kind: String = variant if style.is_empty() else style[0]
	var model := AssetLib.instance("res://assets/models/humans/SK_Human_%s.gltf" % kind)
	d.add_child(model)
	HumanNPC._tune_skin(model)
	HumanNPC.style_outfit(model, variant, StringName(str(look.get("faction", ""))))
	for gi: GeometryInstance3D in model.find_children("*", "GeometryInstance3D", true, false):
		gi.extra_cull_margin = 2.0
	d.skel = model.find_children("*", "Skeleton3D", true, false)[0]
	var ap := model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	if (look.get("pose", []) as Array).size() == d.skel.get_bone_count() * 4:
		d._apply_pose(look)
	else:
		for i in d.skel.get_bone_count():
			d.skel.reset_bone_pose(i)
		d._lie_as_in_clip(ap)
	ap.active = false
	var cut: Array = look.get("severed", [])
	if not cut.is_empty():
		var gone := SeveredBones.new()
		d.skel.add_child(gone)
		for r: String in cut:
			var bone: String = BodyRegions.SEVER_BONE.get(StringName(r), "")
			var bi := d.skel.find_bone(bone)
			if bi >= 0:
				gone.hidden.append(bone)
				Gore.stump(d.skel, d.skel.get_bone_name(d.skel.get_bone_parent(bi)), d.skel.get_bone_rest(bi).origin,
					0.07 if r == "head" else 0.06, false)
	return d


func _apply_pose(look: Dictionary) -> void:
	var t: Array = look.pose
	for i in skel.get_bone_count():
		skel.set_bone_pose_rotation(i, Quaternion(t[i * 4], t[i * 4 + 1], t[i * 4 + 2], t[i * 4 + 3]).normalized())
	var at: Array = look.get("root", [])
	for k in RIDING.size():
		var bi := skel.find_bone(RIDING[k])
		if bi >= 0 and at.size() >= (k + 1) * 3:
			skel.set_bone_pose_position(bi, Vector3(at[k * 3], at[k * 3 + 1], at[k * 3 + 2]))


## The last frame of the death clip, read straight from its tracks.
func _lie_as_in_clip(ap: AnimationPlayer) -> void:
	if not ap.has_animation(&"death"):
		return
	var a := ap.get_animation(&"death")
	for t in a.get_track_count():
		var bi := skel.find_bone(a.track_get_path(t).get_concatenated_subnames())
		if bi < 0 or a.track_get_key_count(t) == 0:
			continue
		match a.track_get_type(t):
			Animation.TYPE_ROTATION_3D:
				skel.set_bone_pose_rotation(bi, a.rotation_track_interpolate(t, a.length))
			Animation.TYPE_POSITION_3D:
				skel.set_bone_pose_position(bi, a.position_track_interpolate(t, a.length))


## Where the middle of the body is now (world).
func middle() -> Vector3:
	return _ragdoll.pelvis_position() if _ragdoll else skel.global_transform * skel.get_bone_global_pose(skel.find_bone("pelvis")).origin


## Let go: he drops limp onto whatever is under him.
func fall() -> void:
	var skip := PackedStringArray()
	for c in skel.get_children():
		if c is SeveredBones:
			skip = (c as SeveredBones).hidden
	_ragdoll = Ragdoll.go_limp(skel, Ragdoll.HUMAN, skip)
	_limp_t = 0.0


func is_falling() -> bool:
	return _ragdoll != null and _ragdoll.sim != null


func tick(delta: float) -> void:
	if not is_falling():
		return
	_limp_t += delta
	if _limp_t > 1.0 and _limp_t - delta <= 1.0:
		_ragdoll.settle_down()
	if _limp_t > 6.0 or (_limp_t > 1.6 and _ragdoll.settled()):
		_ragdoll.freeze()


func pose() -> Dictionary:
	if is_falling():
		_ragdoll.freeze()
	return read_pose(skel)


## Doubled over a shoulder: the belly on it, head and arms hanging down one side, the legs down the other.
## The model's own frame stays upright; whoever carries it turns the whole node (see Player._show_carry).
func hang() -> void:
	_rest()
	for b: String in ["spine_01", "spine_02", "spine_03"]:
		_turn(b, Basis(Vector3.RIGHT, 0.45))
	_turn("neck_01", Basis(Vector3.RIGHT, 0.35))
	_point("upperarm_l", "lowerarm_l", Vector3(0.12, 0.1, 1.0))
	_point("lowerarm_l", "hand_l", Vector3(0.0, 0.25, 1.0))
	_point("upperarm_r", "lowerarm_r", Vector3(-0.2, 0.0, 1.0))
	_point("lowerarm_r", "hand_r", Vector3(-0.05, 0.2, 1.0))
	_point("thigh_l", "calf_l", Vector3(0.08, -0.75, 0.66))
	_point("calf_l", "foot_l", Vector3(0.0, -0.42, 0.9))
	_point("thigh_r", "calf_r", Vector3(-0.1, -0.66, 0.75))
	_point("calf_r", "foot_r", Vector3(-0.03, -0.3, 0.95))


## Lashed upright to a crossbar: the arms out along it, the head on the chest, the feet hanging.
func crucify() -> void:
	_rest()
	_turn("neck_01", Basis(Vector3.RIGHT, 0.6))
	_turn("head", Basis(Vector3.RIGHT, 0.4))
	for s: Array in [["_l", 1.0], ["_r", -1.0]]:
		_point("upperarm" + s[0], "lowerarm" + s[0], Vector3(s[1], 0.12, 0.0))
		_point("lowerarm" + s[0], "hand" + s[0], Vector3(s[1], 0.05, 0.0))
		_point("thigh" + s[0], "calf" + s[0], Vector3(0.0, -1.0, 0.12))
		_point("calf" + s[0], "foot" + s[0], Vector3(0.0, -1.0, -0.15))


func _rest() -> void:
	for i in skel.get_bone_count():
		skel.reset_bone_pose(i)


func _turn(bone: String, by: Basis) -> void:
	var i := skel.find_bone(bone)
	if i < 0:
		return
	var g := skel.get_bone_global_pose(i)
	g.basis = by * g.basis
	skel.set_bone_global_pose(i, g)


func _point(bone: String, child: String, dir: Vector3) -> void:
	var i := skel.find_bone(bone)
	var c := skel.find_bone(child)
	if i < 0 or c < 0:
		return
	var now := skel.get_bone_global_pose(c).origin - skel.get_bone_global_pose(i).origin
	_turn(bone, Basis(Quaternion(now.normalized(), dir.normalized())))
