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
const LionClips := preload("res://tools/lion_clips.gd")
const WolfClips := preload("res://tools/wolf_clips.gd")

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
	# the cat rig's finer parts (used by the cave lion's own clips, LION below): the pelvis, each segment of the
	# back, the second neck bone, the shoulder blades, the tail, the ears
	"pelvis": ["Sabrecat__pelv__011"],
	"spine0": ["Sabrecat_Spine_Spn0__025"], "spine2": ["Sabrecat_Spine_Spn2__028"], "spine3": ["Sabrecat_Spine_Spn3__029"],
	"neck2": ["neck2"],
	"fl_scap": ["Sabrecat_LeftClavicle_LClv__060"], "fr_scap": ["Sabrecat_RightClavicle_RClv__046"],
	"tail0": ["tail"], "tail1": ["Sabrecat_Tail1_Tal1__023"], "tail2": ["Sabrecat_Tail2_Tal2__024"],
	"ear_l": ["ear.L"], "ear_r": ["ear.R"],
}
## Parts that are several bones each turned about its own root (the toes: claws spread and out).
const GROUPS := {
	"fl_toes": ["Sabrecat_LeftFinger0_LF00__072", "Sabrecat_LeftFinger1_LF10__066", "Sabrecat_LeftFinger2_LF20__068",
		"Sabrecat_LeftFinger3_RF30__070"],
	"fr_toes": ["Sabrecat_RightFinger0_RF00__058", "Sabrecat_RightFinger1_RF10__056", "Sabrecat_RightFinger2_RF20__053",
		"Sabrecat_RightFinger3_RF30__051"],
}
## Turned root first: a part turned later sits on its already-turned parents.
const ORDER := ["body", "pelvis", "spine0", "spine", "spine2", "spine3", "chest", "neck", "neck2", "head", "jaw",
	"ear_l", "ear_r", "fl_scap", "fl_upper", "fl_lower", "fl_paw", "fl_toes", "fr_scap", "fr_upper", "fr_lower", "fr_paw",
	"fr_toes", "hl_thigh", "hl_shin", "hl_foot", "hr_thigh", "hr_shin", "hr_foot", "tail0", "tail1", "tail2"]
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
var _wolf_rig := false


func _initialize() -> void:
	var only := ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	var sabre := CATS.duplicate()
	sabre.merge(SABRE_STAB)
	var lion := CATS.duplicate()
	lion.merge(LionClips.all())
	var jobs := {"Wolf_Textured": WolfClips.all(), "Lion_Textured": lion, "Smilodon": sabre, "Bear_Textured": BEAR, "Bison_Textured": HORNED,
		"Rhino_Textured": HORNED, "Megaloceros_Textured": ANTLERED}
	for model: String in jobs:
		if only != "" and model != only:
			continue
		_build(model, jobs[model])
	quit()


func _build(model: String, clips: Dictionary) -> void:
	_wolf_rig = model == "Wolf_Textured"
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
		var length := float(spec.length)
		# keyed clips start and end on the idle's first frame unless the clip names its own first / last pose (a
		# pounce's crouch ends held, the flight starts from it); derived clips run over another clip's frames
		var keys: Array = [[0.0, spec.get("start", {})]]
		keys.append_array(spec.get("keys", []))
		keys.append([length, spec.get("end", spec.get("start", {}) if spec.get("loop", false) else {})])
		var anim := Animation.new()
		anim.length = length
		if spec.get("loop", false):
			anim.loop_mode = Animation.LOOP_LINEAR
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
		var src: Animation = ap.get_animation(String(spec.from)) if spec.has("from") and ap.has_animation(String(spec.from)) else null
		if spec.has("from") and src == null:
			push_warning("%s: no clip %s to derive %s from" % [model, spec.from, clip_name])
			continue
		var times: Array = []
		if src:
			# every frame of the source (at `rate`), with the keyed poses blended on top
			var nf := maxi(int(ceil(length * 30.0)), 2)
			for i in nf + 1:
				times.append(length * float(i) / float(nf))
		else:
			for k: Array in keys:
				times.append(float(k[0]))
		for t: float in times:
			if src:
				var st := fmod(t * float(spec.get("rate", 1.0)), src.length) if not is_equal_approx(t * float(spec.get("rate", 1.0)), src.length) else src.length
				if spec.get("loop", false) and is_equal_approx(t, length):
					st = 0.0
				_set_pose(_sample(src, st, base))
			else:
				_set_pose(base)
			_apply(_pose_at(keys, t) if src else _key_at(keys, t))
			for b in _sk.get_bone_count():
				anim.rotation_track_insert_key(rot_track[b], t, _sk.get_bone_pose_rotation(b))
				anim.position_track_insert_key(pos_track[b], t, _sk.get_bone_pose_position(b))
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
	if _wolf_rig and part in ["tail1", "tail2"]:
		var wolf_tail := _sk.find_bone("tail2" if part == "tail1" else "tail3")
		if wolf_tail >= 0:
			return wolf_tail
	for n: String in PARTS.get(part, []):
		var i := _sk.find_bone(n)
		if i >= 0:
			return i
	return -1


## Turns the pose's parts, root first (a part moved later sits on its already-turned parents).
func _apply(pose: Dictionary) -> void:
	var body := _bone("body")
	var lat := _fwd.cross(_up).normalized()   # the animal's right
	if pose.has("lift") or pose.has("push") or pose.has("shift"):
		var g := _sk.get_bone_global_pose(body)
		g.origin += (_up * float(pose.get("lift", 0.0)) + _fwd * float(pose.get("push", 0.0))
			+ lat * float(pose.get("shift", 0.0))) * _unit
		_set_global(body, g)
	if pose.has("rear"):
		# up on the hind legs: the whole body turned front-up about the pelvis (the hips stay where they are)
		var pel := _bone("pelvis")
		if pel >= 0:
			_turn([body], _sk.get_bone_global_pose(pel).origin, Quaternion(lat, deg_to_rad(float(pose.rear))))
	for part: String in ORDER:
		if not pose.has(part):
			continue
		var e: Array = pose[part]
		var q := Quaternion(lat, deg_to_rad(float(e[0])))           # pitch: front up / leg forward
		q = Quaternion(_up, deg_to_rad(float(e[1]))) * q            # yaw: toward the left
		q = Quaternion(_fwd, deg_to_rad(float(e[2]))) * q           # roll: the top toward the right
		if GROUPS.has(part):
			for n: String in GROUPS[part]:
				var gi := _sk.find_bone(n)
				if gi >= 0:
					_turn([gi], _sk.get_bone_global_pose(gi).origin, q)
			continue
		var bi := _bone(part)
		if bi < 0:
			continue
		if _flat and (part.begins_with("f") or part.begins_with("h") and part != "head" or part in ["spine", "chest"]):
			continue  # unchained legs and spine cannot be posed by turning one bone
		var group: Array = [bi]
		if _flat and part == "neck":
			group = FLAT_NECK.map(func(n: String) -> int: return _sk.find_bone(n)).filter(func(i: int) -> bool: return i >= 0)
		_turn(group, _sk.get_bone_global_pose(bi).origin, q)


## The pose a keyed clip has at `t` when `t` is one of its keys.
func _key_at(keys: Array, t: float) -> Dictionary:
	for k: Array in keys:
		if is_equal_approx(float(k[0]), t):
			return k[1]
	return {}


## The keyed pose between keys at `t` (smoothed), for clips laid over another clip's frames.
func _pose_at(keys: Array, t: float) -> Dictionary:
	for i in keys.size() - 1:
		var t0 := float(keys[i][0])
		var t1 := float(keys[i + 1][0])
		if t >= t0 and t <= t1:
			var w := smoothstep(0.0, 1.0, (t - t0) / maxf(t1 - t0, 1e-4))
			return _blend(keys[i][1], keys[i + 1][1], w)
	return keys[-1][1] if not keys.is_empty() else {}


static func _blend(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var out := {}
	for k: String in a.keys() + b.keys():
		if out.has(k):
			continue
		var va: Variant = a.get(k, [0, 0, 0] if (a.get(k, b.get(k)) is Array) else 0.0)
		var vb: Variant = b.get(k, [0, 0, 0] if (b.get(k, a.get(k)) is Array) else 0.0)
		if va is Array:
			out[k] = [lerpf(float(va[0]), float(vb[0]), w), lerpf(float(va[1]), float(vb[1]), w), lerpf(float(va[2]), float(vb[2]), w)]
		else:
			out[k] = lerpf(float(va), float(vb), w)
	return out


## `src`'s pose at `t` over `base` (bone index → [pos, rot, scale]).
func _sample(src: Animation, t: float, base: Dictionary) -> Dictionary:
	var out := {}
	for b: int in base:
		out[b] = (base[b] as Array).duplicate()
	for i in src.get_track_count():
		var bone := _sk.find_bone(String(src.track_get_path(i).get_concatenated_subnames()))
		if bone < 0:
			continue
		match src.track_get_type(i):
			Animation.TYPE_POSITION_3D:
				out[bone][0] = src.position_track_interpolate(i, t)
			Animation.TYPE_ROTATION_3D:
				out[bone][1] = src.rotation_track_interpolate(i, t)
			Animation.TYPE_SCALE_3D:
				out[bone][2] = src.scale_track_interpolate(i, t)
	return out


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
