extends SceneTree
## Authors extra attack clips for the bought animal rigs (lion, smilodon, bear, bison, rhino, megaloceros), which
## came with a single "attack" each. A clip is a few key poses over the idle's first frame; a pose turns body parts
## in the animal's own frame (pitch: the front of a part up / a leg forward; yaw: toward the animal's left; roll:
## about its length), so one description fits every rig whatever its bone axes. Writes an AnimationLibrary per model
## to res://assets/models/animals/AN_<model>_attacks.tres, which Animal loads as library "x" (clips "x/<name>").
##
##   godot --headless --path . -s tools/gen_animal_attacks.gd [-- --only=Lion_Textured]
##
## Parts (resolved per rig, missing ones are skipped): body (the whole animal round the hips), spine, chest, neck,
## head, jaw, fl/fr (fore leg: upper, lower, paw), hl/hr (hind leg: thigh, shin, foot). A pose may also "lift" the body
## (metres up) and "push" it (metres forward). Rigs whose legs are not chained (the rhino/bison rig hangs every bone
## off its root) only move body, neck and head.

const OUT := "res://assets/models/animals/AN_%s_attacks.tres"

## Candidate bone names per part, first found wins.
const PARTS := {
	"body": ["hips", "Hips_010", "RigPelvis_02", "Bone_Root_01"],
	"spine": ["spine", "Sabrecat_Spine_Spn1__026", "RigSpine1_011", "Bone_Spine001_050"],
	"chest": ["chest", "Sabrecat_Ribcage_Spn4__030", "RigChest_013", "Bone_Spine003_053"],
	"neck": ["neck"],
	"head": ["head"],
	"jaw": ["jaw"],
	"fl_upper": ["upperarm.L"], "fl_lower": ["forearm.L"], "fl_paw": ["hand.L", "hoof_f.L"],
	"fr_upper": ["upperarm.R"], "fr_lower": ["forearm.R"], "fr_paw": ["hand.R", "hoof_f.R"],
	"hl_thigh": ["thigh.L"], "hl_shin": ["shin.L"], "hl_foot": ["hoof_h.L"],
	"hr_thigh": ["thigh.R"], "hr_shin": ["shin.R"], "hr_foot": ["hoof_h.R"],
}
## On the flat rhino/bison rig the neck does not carry the head: these bones turn together round the neck.
const FLAT_NECK := ["neck", "Bone_Jiggle_Neck_035", "head"]

## Clips per model: name → {length, keys: [[time, pose], …]} (the idle pose is added at 0 and at the end).
const CATS := {
	# a forepaw raked across: weight back on the haunches, the right paw raised high, claws out, then swept down
	# and across the front, the head turned into it, jaws open
	"attack_swipe": {"length": 1.0, "keys": [
		[0.28, {"body": [8, 0, 0], "lift": 0.04, "chest": [6, -6, 0], "neck": [4, -8, 0], "head": [-6, -10, 0], "jaw": [-18, 0, 0],
			"fr_upper": [75, -10, -15], "fr_lower": [-55, 0, 0], "fr_paw": [-30, 0, 0], "fl_upper": [-8, 0, 0]}],
		[0.42, {"body": [3, 6, 0], "chest": [0, 10, 0], "neck": [-4, 10, 0], "head": [-10, 8, 0], "jaw": [-25, 0, 0],
			"fr_upper": [35, 35, 10], "fr_lower": [-10, 0, 0], "fr_paw": [10, 0, 0]}],
		[0.58, {"body": [-2, 8, 0], "chest": [-4, 12, 0], "neck": [-6, 8, 0], "head": [-8, 4, 0], "jaw": [-10, 0, 0],
			"fr_upper": [-5, 45, 15], "fr_lower": [5, 0, 0]}],
	]},
	# crouched low, the hind legs gathered, then the whole body flung forward and up, forelegs reaching, jaws wide;
	# it lands on what it hit (the lunge carries it in)
	"attack_pounce": {"length": 1.3, "keys": [
		[0.3, {"body": [-6, 0, 0], "lift": -0.12, "chest": [-6, 0, 0], "neck": [-8, 0, 0], "head": [6, 0, 0],
			"fl_upper": [-15, 0, 0], "fl_lower": [25, 0, 0], "fr_upper": [-15, 0, 0], "fr_lower": [25, 0, 0],
			"hl_thigh": [35, 0, 0], "hl_shin": [-40, 0, 0], "hr_thigh": [35, 0, 0], "hr_shin": [-40, 0, 0]}],
		[0.55, {"body": [16, 0, 0], "lift": 0.35, "chest": [6, 0, 0], "neck": [-6, 0, 0], "head": [-8, 0, 0], "jaw": [-30, 0, 0],
			"fl_upper": [70, 0, 0], "fl_lower": [-20, 0, 0], "fr_upper": [70, 0, 0], "fr_lower": [-20, 0, 0],
			"hl_thigh": [-45, 0, 0], "hl_shin": [20, 0, 0], "hr_thigh": [-45, 0, 0], "hr_shin": [20, 0, 0]}],
		[0.72, {"body": [4, 0, 0], "lift": 0.12, "neck": [-12, 0, 0], "head": [-14, 0, 0], "jaw": [-38, 0, 0],
			"fl_upper": [40, 0, 0], "fl_lower": [-35, 0, 0], "fl_paw": [-25, 0, 0],
			"fr_upper": [40, 0, 0], "fr_lower": [-35, 0, 0], "fr_paw": [-25, 0, 0],
			"hl_thigh": [-20, 0, 0], "hr_thigh": [-20, 0, 0]}],
		[0.95, {"body": [-4, 0, 0], "lift": -0.05, "neck": [-10, 0, 0], "head": [-6, 0, 0], "jaw": [-8, 0, 0],
			"fl_upper": [10, 0, 0], "fr_upper": [10, 0, 0], "hl_thigh": [15, 0, 0], "hl_shin": [-15, 0, 0],
			"hr_thigh": [15, 0, 0], "hr_shin": [-15, 0, 0]}],
	]},
}
const SABRE_STAB := {
	# the sabre-tooth's own kill: the head thrown back with the jaws gaping (~90°), then driven down hard so the
	# canines stab, the forequarters following through
	"attack_stab": {"length": 1.1, "keys": [
		[0.35, {"body": [10, 0, 0], "lift": 0.05, "chest": [6, 0, 0], "neck": [22, 0, 0], "head": [25, 0, 0], "jaw": [-55, 0, 0],
			"fl_upper": [12, 0, 0], "fr_upper": [12, 0, 0]}],
		[0.5, {"body": [-8, 0, 0], "lift": -0.04, "chest": [-6, 0, 0], "neck": [-18, 0, 0], "head": [-28, 0, 0], "jaw": [-48, 0, 0],
			"fl_upper": [-10, 0, 0], "fl_lower": [18, 0, 0], "fr_upper": [-10, 0, 0], "fr_lower": [18, 0, 0]}],
		[0.62, {"body": [-9, 0, 0], "lift": -0.05, "neck": [-20, 0, 0], "head": [-24, 0, 0], "jaw": [-12, 0, 0]}],
	]},
}
const BEAR := {
	# a short lunge with the head low and the jaws snapping shut on whatever is in front of it
	"attack_bite": {"length": 0.9, "keys": [
		[0.25, {"body": [-4, 0, 0], "lift": -0.04, "chest": [-4, 0, 0], "neck": [-6, 0, 0], "head": [12, 0, 0], "jaw": [-28, 0, 0],
			"fl_upper": [-10, 0, 0], "fr_upper": [-10, 0, 0], "hl_thigh": [15, 0, 0], "hr_thigh": [15, 0, 0]}],
		[0.42, {"body": [-2, 0, 0], "push": 0.25, "chest": [-6, 0, 0], "neck": [-18, 0, 0], "head": [-10, 0, 0], "jaw": [-34, 0, 0],
			"fl_upper": [20, 0, 0], "fr_upper": [-15, 0, 0]}],
		[0.52, {"body": [-2, 0, 0], "push": 0.22, "neck": [-16, 0, 0], "head": [-4, -8, 0], "jaw": [-2, 0, 0]}],
	]},
	# up on the hind legs, both forepaws raised, and the whole weight slammed down onto what is in front
	"attack_slam": {"length": 1.6, "keys": [
		[0.55, {"body": [34, 0, 0], "lift": 0.2, "chest": [6, 0, 0], "neck": [-12, 0, 0], "head": [-14, 0, 0], "jaw": [-25, 0, 0],
			"fl_upper": [55, 0, -10], "fl_lower": [-35, 0, 0], "fr_upper": [55, 0, 10], "fr_lower": [-35, 0, 0],
			"hl_thigh": [-30, 0, 0], "hl_shin": [10, 0, 0], "hr_thigh": [-30, 0, 0], "hr_shin": [10, 0, 0]}],
		[0.72, {"body": [40, 0, 0], "lift": 0.26, "chest": [8, 0, 0], "neck": [-10, 0, 0], "head": [-12, 0, 0], "jaw": [-35, 0, 0],
			"fl_upper": [68, 0, -10], "fl_lower": [-50, 0, 0], "fr_upper": [68, 0, 10], "fr_lower": [-50, 0, 0],
			"hl_thigh": [-36, 0, 0], "hl_shin": [12, 0, 0], "hr_thigh": [-36, 0, 0], "hr_shin": [12, 0, 0]}],
		[0.9, {"body": [-6, 0, 0], "lift": -0.06, "push": 0.3, "chest": [-6, 0, 0], "neck": [-14, 0, 0], "head": [-6, 0, 0], "jaw": [-30, 0, 0],
			"fl_upper": [30, 0, 0], "fl_lower": [-10, 0, 0], "fr_upper": [30, 0, 0], "fr_lower": [-10, 0, 0],
			"hl_thigh": [10, 0, 0], "hr_thigh": [10, 0, 0]}],
		[1.1, {"body": [-4, 0, 0], "lift": -0.04, "push": 0.25, "neck": [-10, 0, 0], "head": [-4, 0, 0], "jaw": [-8, 0, 0],
			"fl_upper": [15, 0, 0], "fr_upper": [15, 0, 0]}],
	]},
}
const HORNED := {
	# the head dropped, then hooked up and to the side: a horn (or the boss of the skull) tossed through the target
	"attack_hook": {"length": 1.1, "keys": [
		[0.32, {"body": [-6, -4, 0], "lift": -0.06, "neck": [-34, -10, 0], "head": [-14, -8, 4]}],
		[0.48, {"body": [6, 7, 3], "push": 0.25, "neck": [26, 24, 8], "head": [16, 12, 10]}],
		[0.65, {"body": [2, 4, 1], "push": 0.12, "neck": [6, 10, 2], "head": [4, 4, 2]}],
	]},
	# a short rush with the head held low and rammed home
	"attack_ram": {"length": 1.0, "keys": [
		[0.2, {"body": [-6, 0, 0], "lift": -0.06, "neck": [-26, 0, 0], "head": [-12, 0, 0]}],
		[0.42, {"body": [-8, 0, 0], "lift": -0.04, "push": 0.35, "neck": [-36, 0, 0], "head": [-16, 0, 0]}],
		[0.5, {"body": [-2, 0, 0], "push": 0.2, "neck": [-12, 0, 0], "head": [-4, 0, 0]}],
	]},
}
const ANTLERED := {
	# antlers lowered and swept up and across: the stag's thrust
	"attack_antler": {"length": 1.1, "keys": [
		[0.3, {"body": [-4, 0, 0], "lift": -0.05, "chest": [-4, 0, 0], "neck": [-30, 4, 0], "head": [-22, 4, 0],
			"fl_upper": [-8, 0, 0], "fr_upper": [-8, 0, 0], "hl_thigh": [10, 0, 0], "hr_thigh": [10, 0, 0]}],
		[0.48, {"body": [4, -4, 0], "push": 0.25, "neck": [6, -12, 0], "head": [10, -10, 6]}],
		[0.65, {"body": [2, -2, 0], "push": 0.12, "neck": [2, -6, 0], "head": [2, -4, 0]}],
	]},
	# up on the hind legs and both forehooves struck down
	"attack_hooves": {"length": 1.2, "keys": [
		[0.4, {"body": [28, 0, 0], "lift": 0.2, "neck": [4, 0, 0], "head": [2, 0, 0],
			"fl_upper": [60, 0, 0], "fl_lower": [-70, 0, 0], "fr_upper": [50, 0, 0], "fr_lower": [-75, 0, 0],
			"hl_thigh": [-22, 0, 0], "hr_thigh": [-22, 0, 0]}],
		[0.58, {"body": [-4, 0, 0], "lift": -0.04, "push": 0.2, "neck": [-12, 0, 0], "head": [-6, 0, 0],
			"fl_upper": [25, 0, 0], "fl_lower": [-5, 0, 0], "fr_upper": [25, 0, 0], "fr_lower": [-5, 0, 0]}],
		[0.75, {"body": [-2, 0, 0], "push": 0.12, "fl_upper": [8, 0, 0], "fr_upper": [8, 0, 0]}],
	]},
}

var _sk: Skeleton3D
var _fwd: Vector3
var _up: Vector3
var _unit := 1.0  # skeleton units per metre
var _flat := false


func _initialize() -> void:
	var only := ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	var sabre := CATS.duplicate()
	sabre.merge(SABRE_STAB)
	var jobs := {"Lion_Textured": CATS, "Smilodon": sabre, "Bear_Textured": BEAR, "Bison_Textured": HORNED,
		"Rhino_Textured": HORNED, "Megaloceros_Textured": ANTLERED}
	for model: String in jobs:
		if only != "" and model != only:
			continue
		_build(model, jobs[model])
	quit()


func _build(model: String, clips: Dictionary) -> void:
	var root: Node3D = (load("res://assets/models/animals/SK_%s.glb" % model) as PackedScene).instantiate()
	get_root().add_child(root)
	var ap: AnimationPlayer = root.find_children("*", "AnimationPlayer", true, false)[0]
	_sk = root.find_children("*", "Skeleton3D", true, false)[0]
	var idle := ap.get_animation("idle")
	var prefix := String(idle.track_get_path(0)).get_slice(":", 0)
	# the skeleton's turn and scale inside the model (chained local transforms: no tree needed)
	var rel := Basis.IDENTITY
	var n: Node = _sk
	while n != root and n is Node3D:
		rel = (n as Node3D).transform.basis * rel
		n = n.get_parent()
	_up = (rel.inverse() * Vector3.UP).normalized()
	_unit = 1.0 / rel.get_scale().x
	_flat = _sk.get_bone_parent(_sk.find_bone("forearm.L")) != _sk.find_bone("upperarm.L")
	# the idle's first frame: the pose every key is built on
	var base := {}  # bone index → [pos, rot, scale]
	for b in _sk.get_bone_count():
		base[b] = [_sk.get_bone_rest(b).origin, _sk.get_bone_rest(b).basis.get_rotation_quaternion(), _sk.get_bone_rest(b).basis.get_scale()]
	for i in idle.get_track_count():
		var bone := _sk.find_bone(String(idle.track_get_path(i).get_concatenated_subnames()))
		if bone < 0:
			continue
		match idle.track_get_type(i):
			Animation.TYPE_POSITION_3D:
				base[bone][0] = idle.position_track_interpolate(i, 0.0)
			Animation.TYPE_ROTATION_3D:
				base[bone][1] = idle.rotation_track_interpolate(i, 0.0)
			Animation.TYPE_SCALE_3D:
				base[bone][2] = idle.scale_track_interpolate(i, 0.0)
	_set_pose(base)
	var head := _sk.get_bone_global_pose(_sk.find_bone("head")).origin
	var hips := (_sk.get_bone_global_pose(_sk.find_bone("thigh.L")).origin + _sk.get_bone_global_pose(_sk.find_bone("thigh.R")).origin) * 0.5
	_fwd = head - hips
	_fwd = (_fwd - _up * _fwd.dot(_up)).normalized()
	var lib := AnimationLibrary.new()
	for clip_name: String in clips:
		var spec: Dictionary = clips[clip_name]
		var keys: Array = [[0.0, {}]]
		keys.append_array(spec.keys)
		keys.append([float(spec.length), {}])
		var anim := Animation.new()
		anim.length = float(spec.length)
		var rot_track := {}
		var pos_track := {}
		for b in _sk.get_bone_count():
			var path := NodePath("%s:%s" % [prefix, _sk.get_bone_name(b)])
			var rt := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(rt, path)
			anim.track_set_interpolation_type(rt, Animation.INTERPOLATION_CUBIC)
			rot_track[b] = rt
			var pt := anim.add_track(Animation.TYPE_POSITION_3D)
			anim.track_set_path(pt, path)
			anim.track_set_interpolation_type(pt, Animation.INTERPOLATION_CUBIC)
			pos_track[b] = pt
		for k: Array in keys:
			_set_pose(base)
			_apply(k[1])
			for b in _sk.get_bone_count():
				anim.rotation_track_insert_key(rot_track[b], float(k[0]), _sk.get_bone_pose_rotation(b))
				anim.position_track_insert_key(pos_track[b], float(k[0]), _sk.get_bone_pose_position(b))
		lib.add_animation(StringName(clip_name), anim)
	var err := ResourceSaver.save(lib, OUT % model)
	print(model, ": ", clips.keys(), " flat=", _flat, " up=", _up.snappedf(0.01), " unit=", snappedf(_unit, 0.01), " fwd=", _fwd.snappedf(0.01), " -> ", OUT % model, " err=", err)
	root.queue_free()


func _set_pose(base: Dictionary) -> void:
	for b: int in base:
		_sk.set_bone_pose_position(b, base[b][0])
		_sk.set_bone_pose_rotation(b, base[b][1])
		_sk.set_bone_pose_scale(b, base[b][2])
	_sk.force_update_all_bone_transforms()


func _bone(part: String) -> int:
	for n: String in PARTS.get(part, []):
		var i := _sk.find_bone(n)
		if i >= 0:
			return i
	return -1


## Turns the pose's parts, root first (a part moved later sits on its already-turned parents).
func _apply(pose: Dictionary) -> void:
	var body := _bone("body")
	if pose.has("lift") or pose.has("push"):
		var g := _sk.get_bone_global_pose(body)
		g.origin += (_up * float(pose.get("lift", 0.0)) + _fwd * float(pose.get("push", 0.0))) * _unit
		_set_global(body, g)
	var order := ["body", "spine", "chest", "neck", "head", "jaw", "fl_upper", "fl_lower", "fl_paw", "fr_upper", "fr_lower",
		"fr_paw", "hl_thigh", "hl_shin", "hl_foot", "hr_thigh", "hr_shin", "hr_foot"]
	for part: String in order:
		if not pose.has(part):
			continue
		var bi := _bone(part)
		if bi < 0:
			continue
		if _flat and (part.begins_with("f") or part.begins_with("h") and part != "head" or part in ["spine", "chest"]):
			continue  # unchained legs and spine cannot be posed by turning one bone
		var e: Array = pose[part]
		var lat := _fwd.cross(_up).normalized()
		var q := Quaternion(lat, deg_to_rad(float(e[0])))           # pitch: front up / leg forward
		q = Quaternion(_up, deg_to_rad(float(e[1]))) * q            # yaw: toward the left
		var along := _fwd
		q = Quaternion(along, deg_to_rad(float(e[2]))) * q          # roll
		var group: Array = [bi]
		if _flat and part == "neck":
			group = FLAT_NECK.map(func(n: String) -> int: return _sk.find_bone(n)).filter(func(i: int) -> bool: return i >= 0)
		_turn(group, _sk.get_bone_global_pose(bi).origin, q)


## Turns `bones` (skeleton space) by `q` round `pivot`; a bone whose ancestor is also in the list follows it.
func _turn(bones: Array, pivot: Vector3, q: Quaternion) -> void:
	var tops: Array[int] = []
	for b: int in bones:
		var p := _sk.get_bone_parent(b)
		var under := false
		while p >= 0:
			if p in bones:
				under = true
				break
			p = _sk.get_bone_parent(p)
		if not under:
			tops.append(b)
	var targets := {}
	for b in tops:
		var g := _sk.get_bone_global_pose(b)
		targets[b] = Transform3D(Basis(q) * g.basis, pivot + q * (g.origin - pivot))
	for b: int in targets:
		_set_global(b, targets[b])


func _set_global(b: int, g: Transform3D) -> void:
	var p := _sk.get_bone_parent(b)
	var pg := _sk.get_bone_global_pose(p) if p >= 0 else Transform3D.IDENTITY
	var local := pg.affine_inverse() * g
	_sk.set_bone_pose_position(b, local.origin)
	_sk.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())
	_sk.force_update_all_bone_transforms()
