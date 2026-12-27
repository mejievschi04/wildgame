class_name ChorePose
extends BowPose
## A person at work with his hands: no clip knaps flint or fells a log, so the body plays a plain clip (standing,
## crouched, kneeling) and this puts both hands and the tool where the work is, the way BowPose does for a bow.
## Everything is in the skeleton's space for a man of 1.8 m (+Z ahead of him, his right hand at -X); smaller people
## get it scaled down.

## kind: the clip under it, what the right and the left hand hold [item, how far along the fist it is held, size],
## the time one round takes, when in that round it sounds, and with what [sound, volume, pitch].
const KINDS := {
	&"chop": {"clip": "idle", "right": [&"stone_axe", 0.0, 1.15], "round": 2.1, "beat": 0.6, "sound": [&"axe_chop", -4.0, 1.0]},
	&"knap": {"clip": "sit", "right": [&"stone", 0.0, 0.8], "left": [&"flint", 0.0, 1.1], "round": 0.8, "beat": 0.5, "sound": [&"stone_knock", -5.0, 1.15]},
	&"scrape": {"clip": "life/work", "right": [&"flint", 0.0, 0.8], "round": 1.3, "beat": 0.3, "sound": [&"craft_hide", -6.0, 1.1]},
	&"cut": {"clip": "life/work", "right": [&"flint_knife", 0.0, 1.1], "round": 1.1, "beat": 0.4, "sound": [&"butcher", -8.0, 1.0]},
	&"pound": {"clip": "life/work", "right": [&"stone", 0.0, 1.0], "round": 1.15, "beat": 0.52, "sound": [&"stone_knock", -10.0, 0.8]},
	&"roast": {"clip": "sit", "right": [&"stick", 0.3, 0.95], "round": 6.0},
	&"sharpen": {"clip": "sit", "right": [&"flint", 0.0, 0.7], "left": [&"spear", -0.1, 0.8], "round": 1.0, "beat": 0.5, "sound": [&"craft_stone", -9.0, 1.1]},
	&"eat": {"clip": "sit", "right": [&"meat_cooked", 0.0, 0.8], "round": 4.4, "beat": 0.55, "sound": [&"eat", -14.0, 1.0]},
	&"warm": {"clip": "sit", "round": 7.0},
	&"drink": {"clip": "life/work", "round": 4.0, "beat": 0.55, "sound": [&"drink", -10.0, 1.0]},
	&"dig": {"clip": "idle", "right": [&"digging_stick", 0.0, 1.35], "round": 1.7, "beat": 0.55, "sound": [&"dig", -3.0, 1.0]},
	&"fish": {"clip": "idle", "right": [&"fishing_spear", 0.0, 1.0], "round": 7.0, "beat": 0.9, "sound": [&"step_water", -4.0, 1.2]},
	&"pick": {"clip": "sit", "round": 1.9, "beat": 0.4, "sound": [&"rustle", -12.0, 1.1]},
	&"haul": {"clip": "", "round": 1.0},
	&"watch": {"clip": "idle", "round": 9.0},
	&"search": {"clip": "life/work", "round": 1.6, "beat": 0.4, "sound": [&"rustle", -12.0, 0.9]},
}
const HEARD := 45.0
const FINGERS := 14.0  # m from the eye: nobody sees a fist close further off
const TALL := 1.5      # height of the shoulder of the man the numbers are for
const LINGER := 40.0   # s what he worked on lies there after he has left it

var kind: StringName = &""
var world: ForestWorld
var _on := false
var _t := 0.0
var _w := 0.0
var _k := 1.0
var _right: Node3D
var _left: Node3D
var _load: Node3D
var _ground: Node3D
var _tool_r: Array = []
var _tool_l: Array = []
var _near := false


static func on(p_body: Node3D, sk: Skeleton3D, p_world: ForestWorld) -> ChorePose:
	var c := ChorePose.new()
	c.name = "ChorePose"
	c.body = p_body
	c.world = p_world
	for n in ["spine_01", "spine_02", "spine_03", "head"]:
		c._bone[n] = sk.find_bone(n)
	for side in ["_l", "_r"]:
		for n in ["upperarm", "lowerarm", "hand", "index_01", "middle_01", "pinky_01"]:
			c._bone[n + side] = sk.find_bone(n + side)
	c._k = sk.get_bone_global_rest(c._bone.upperarm_r).origin.y / TALL
	sk.add_child(c)
	sk.move_child(c, 0)  # before the forearm twist, which follows the wrists it leaves
	c.active = false
	return c


static func clip(k: StringName) -> String:
	return KINDS[k].clip if KINDS.has(k) else ""


## Does he have something in the hands that would be the weapon's?
func busy() -> bool:
	return _on or _w > 0.05


func start(k: StringName) -> void:
	if k == kind and _on:
		return
	if not KINDS.has(k):
		stop()
		return
	_drop()
	kind = k
	_on = true
	_t = float(absi(hash([body.name, k])) % 100) * 0.01 * float(KINDS[k].round)
	_tool_r = KINDS[k].get("right", [])
	_tool_l = KINDS[k].get("left", [])
	_right = _hold(_tool_r)
	_left = _hold(_tool_l)
	if k == &"roast" and _right:
		var meat := AssetLib.instance(AssetLib.item_model_path(&"meat_raw"))
		meat.position = Vector3(0.0, 0.86, 0.0)
		meat.rotation.z = PI * 0.5
		meat.scale = Vector3.ONE * 0.9
		_right.add_child(meat)
	if k == &"haul":
		_load = _log(0.8, 0.5)
		_load.top_level = true
		body.add_child(_load)
	_lay_out()
	active = true


func stop() -> void:
	_on = false


func _hold(tool: Array) -> Node3D:
	if tool.is_empty():
		return null
	var n := AssetLib.instance(AssetLib.item_model_path(tool[0]))
	if n:
		n.top_level = true
		n.visible = false  # until the first pose has placed it
		body.add_child(n)
	return n


func _drop() -> void:
	for n: Node3D in [_right, _left, _load]:
		if is_instance_valid(n):
			n.queue_free()
	_right = null
	_left = null
	_load = null


static func _log(length: float, thick: float) -> Node3D:
	var holder := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = LogPiece.generic_mesh()
	var box := mi.mesh.get_aabb()
	var long := box.get_longest_axis()
	var s := Vector3.ONE * thick
	s[box.get_longest_axis_index()] = length
	mi.transform = Transform3D(Basis(Quaternion(long, Vector3.UP)) * Basis.from_scale(s), Vector3.ZERO)
	mi.position = -(mi.transform.basis * box.get_center())
	holder.add_child(mi)
	return holder


## What he works on, on the ground before him. It stays a while when he jumps up.
func _lay_out() -> void:
	if is_instance_valid(_ground):
		_ground.queue_free()
	_ground = null
	if world == null or not body.is_inside_tree() or kind not in [&"chop", &"scrape", &"pound", &"cut", &"dig", &"sharpen", &"knap"]:
		return
	_ground = Node3D.new()
	_ground.name = "ChoreGround"
	match kind:
		&"chop":
			var block := _log(0.16, 1.25)
			block.position = Vector3(0, 0.2, 1.0)
			_ground.add_child(block)
			var billet := _log(0.12, 0.75)
			billet.position = Vector3(0, 0.55, 1.0)
			_ground.add_child(billet)
			for i in 5:
				var split := _log(0.13, 0.6)
				split.position = Vector3(-0.75 - 0.18 * (i % 3), 0.07 + 0.12 * (i / 3), 0.75 + 0.05 * i)
				split.rotation = Vector3(PI * 0.5, 0.25 * i, 0)
				_ground.add_child(split)
		&"scrape":
			var hide: Node3D = AssetLib.instance("res://assets/models/props/SM_HideRug.gltf")
			hide.position = Vector3(0, 0.015, 0.85)
			_ground.add_child(hide)
		&"pound":
			var slab := AssetLib.instance(AssetLib.item_model_path(&"stone"))
			slab.scale = Vector3(2.4, 1.6, 2.2)
			slab.position = Vector3(0, 0, 0.55)
			_ground.add_child(slab)
		&"cut":
			for i in 3:
				var meat := AssetLib.instance(AssetLib.item_model_path(&"meat_raw"))
				meat.position = Vector3(0.45 + 0.1 * i, 0.03, 0.35 + 0.2 * i)
				meat.rotation.y = 1.3 * i
				_ground.add_child(meat)
		&"knap", &"sharpen":
			for i in 5:
				var chip := AssetLib.instance(AssetLib.item_model_path(&"flint"))
				chip.scale = Vector3.ONE * (0.25 + 0.06 * i)
				chip.position = Vector3(-0.25 + 0.12 * i, 0.0, 0.5 + 0.13 * (i % 3))
				chip.rotation = Vector3(0.4 * i, 1.1 * i, 0)
				_ground.add_child(chip)
		&"dig":
			for i in 4:
				var clod := AssetLib.instance(AssetLib.item_model_path(&"stone"))
				clod.scale = Vector3.ONE * (1.0 + 0.3 * i)
				clod.position = Vector3(0.35 + 0.13 * i, -0.02, 0.75 + 0.12 * (i % 2))
				_ground.add_child(clod)
	world.add_child(_ground)
	_ground.global_transform = Transform3D(body.global_transform.basis.orthonormalized(), body.global_position)
	for c: Node3D in _ground.get_children():
		var at := c.global_position
		c.global_position.y += world.ground_y(at) - body.global_position.y


func _exit_tree() -> void:
	if is_instance_valid(_ground):
		_ground.queue_free()


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or kind == &"" or int(_bone.get("hand_r", -1)) < 0:
		return
	_w = move_toward(_w, 1.0 if _on else 0.0, delta * (3.0 if _on else 6.0))
	if _w <= 0.0 and not _on:
		_drop()
		kind = &""
		active = false
		if is_instance_valid(_ground) and _ground.is_inside_tree():
			var old := _ground
			_ground = null
			old.get_tree().create_timer(LINGER).timeout.connect(func() -> void:
				if is_instance_valid(old):
					old.queue_free())
		return
	var before := _t
	_t += delta
	_sound(before)
	var cam := get_viewport().get_camera_3d()
	_near = cam != null and cam.global_position.distance_to(body.global_position) < FINGERS
	var w := smoothstep(0.0, 1.0, _w)
	var u := fposmod(_t / float(KINDS[kind].round), 1.0)
	match kind:
		&"chop": _chop(sk, u, w)
		&"knap": _knap(sk, u, w)
		&"scrape": _scrape(sk, u, w)
		&"cut": _cut(sk, u, w)
		&"pound": _pound(sk, u, w)
		&"roast": _roast(sk, u, w)
		&"sharpen": _sharpen(sk, u, w)
		&"eat": _eat(sk, u, w)
		&"warm": _warm(sk, u, w)
		&"drink": _drink(sk, u, w)
		&"dig": _dig(sk, u, w)
		&"fish": _fish(sk, u, w)
		&"pick": _pick(sk, u, w)
		&"haul": _haul(sk, w)
		&"watch": _watch(sk, u, w)


func _sound(before: float) -> void:
	var def: Dictionary = KINDS[kind]
	if not _on or not def.has("sound") or _w < 0.9:
		return
	var r := float(def.round)
	var at := float(def.beat)
	if floorf(before / r - at) == floorf(_t / r - at):
		return
	if kind == &"knap" and _resting():
		return
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(body.global_position) < HEARD:
		var s: Array = def.sound
		Sfx.play(s[0], body.global_position + body.global_transform.basis.z * 0.6 + Vector3.UP * 0.4, s[1], 0.1, s[2])


# ---------------------------------------------------------------- the work, one round at a time

func _chop(sk: Skeleton3D, u: float, w: float) -> void:
	var s := 0.0  # 0 over the shoulder, 1 in the wood
	if u < 0.5:
		s = 1.0 - smoothstep(0.0, 0.42, u)
	elif u < 0.6:
		s = pow((u - 0.5) / 0.1, 2.0)
	else:
		s = 1.0
	_bend(sk, lerpf(-0.12, 0.42, s) * w)
	var a := lerpf(-0.8, 1.72, s)
	var axis := Vector3(0.0, cos(a), sin(a))
	var grip := Vector3(-0.1, 1.42, 0.2).lerp(Vector3(-0.02, 0.76, 0.52), s)
	_right_hand(sk, grip + axis * lerpf(0.14, 0.02, s), axis, w)
	_left_hand(sk, grip - axis * 0.13, axis, w)
	_place(_right, _tool_r, "_r", sk, axis, Vector3(0.0, -axis.z, axis.y), grip)


func _resting() -> bool:
	return fposmod(_t, 7.0) > 5.0


func _knap(sk: Skeleton3D, u: float, w: float) -> void:
	_bend(sk, -0.2 * w)
	var core := Vector3(0.07, 0.62, 0.44)
	var hammer := Vector3(-0.05, 0.72, 0.44)
	if _resting():  # he turns the core to the light
		core += Vector3(-0.03, 0.2, -0.04)
		hammer = Vector3(-0.16, 0.6, 0.38)
	else:
		hammer.y += 0.2 * (absf(cos(u * PI)))
		hammer.x -= 0.1 * (absf(cos(u * PI)))
	_left_hand(sk, core, Vector3(-0.2, 0.9, 0.2), w)
	_right_hand(sk, hammer, Vector3(0.4, 0.9, 0.1), w)
	_place(_left, _tool_l, "_l", sk, Vector3(sin(floorf(_t / 7.0)), 0.8, 0.3))
	_place(_right, _tool_r, "_r", sk, Vector3(0.3, 0.9, 0.0))


func _scrape(sk: Skeleton3D, u: float, w: float) -> void:
	var s := 0.5 - 0.5 * cos(u * TAU)
	_bend(sk, lerpf(0.2, 0.42, s) * w)
	_right_hand(sk, Vector3(-0.08, 0.1 + 0.05 * absf(sin(u * PI)), lerpf(0.5, 0.78, s)), Vector3(0.6, 0.5, -0.4), w)
	_left_hand(sk, Vector3(0.2, 0.08, 0.6), Vector3(-0.7, 0.3, 0.3), w)
	_place(_right, _tool_r, "_r", sk, Vector3(0.0, 0.5, -0.8))


func _cut(sk: Skeleton3D, u: float, w: float) -> void:
	var s := sin(u * TAU)
	_bend(sk, (0.1 + 0.05 * s) * w)
	var axis := Vector3(0.25, -0.35, 0.9)
	_right_hand(sk, Vector3(-0.08, 0.36 - 0.03 * s, 0.52 + 0.09 * s), axis, w)
	_left_hand(sk, Vector3(0.14, 0.38 + 0.03 * sin(_t * 0.7), 0.56), Vector3(-0.8, 0.4, 0.2), w)
	_place(_right, _tool_r, "_r", sk, axis)


func _pound(sk: Skeleton3D, u: float, w: float) -> void:
	var s := absf(sin(u * PI))
	s = 1.0 - pow(s, 3.0)  # up slowly, down hard
	_bend(sk, lerpf(0.25, 0.02, s) * w)
	_right_hand(sk, Vector3(-0.03, lerpf(0.17, 0.5, s), 0.54), Vector3(0.8, 0.4, 0.2), w)
	_left_hand(sk, Vector3(0.2, 0.13, 0.52), Vector3(-0.6, 0.5, 0.3), w)
	_place(_right, _tool_r, "_r", sk, Vector3(0.0, 1.0, 0.0))


func _roast(sk: Skeleton3D, u: float, w: float) -> void:
	_bend(sk, -0.35 * w)
	var axis := Vector3(0.12, -0.12 + 0.06 * sin(u * TAU), 1.0).normalized()
	_right_hand(sk, Vector3(-0.14, 0.6, 0.42), axis, w)
	_place(_right, _tool_r, "_r", sk, axis, Vector3(sin(u * TAU * 0.5), cos(u * TAU * 0.5), 0.0))


func _sharpen(sk: Skeleton3D, u: float, w: float) -> void:
	_bend(sk, -0.2 * w)
	var axis := Vector3(-0.35, 0.3, 0.9).normalized()
	var held := Vector3(0.12, 0.58, 0.36)
	_left_hand(sk, held, axis, w)
	_right_hand(sk, held + axis * (0.3 + 0.1 * sin(u * TAU)) + Vector3(0, 0.05, 0), Vector3(0.5, 0.8, -0.3), w)
	_place(_left, _tool_l, "_l", sk, axis)
	_place(_right, _tool_r, "_r", sk, Vector3(0.2, 0.7, 0.3))


func _eat(sk: Skeleton3D, u: float, w: float) -> void:
	var s := smoothstep(0.35, 0.5, u) * (1.0 - smoothstep(0.62, 0.8, u))
	_bend(sk, -0.4 * w)
	var mouth := sk.get_bone_global_pose(_bone.head).origin / _k + Vector3(-0.03, 0.0, 0.17)
	_right_hand(sk, Vector3(-0.12, 0.72, 0.4).lerp(mouth, s), Vector3(0.6, 0.6, 0.3), w)
	_place(_right, _tool_r, "_r", sk, Vector3(0.0, 0.9, 0.3))


func _warm(sk: Skeleton3D, u: float, w: float) -> void:
	_bend(sk, -0.4 * w)
	var rub := smoothstep(0.6, 0.66, u) * (1.0 - smoothstep(0.92, 0.98, u))
	var slide := 0.05 * sin(_t * 9.0) * rub
	var apart := lerpf(0.17, 0.03, rub)
	_right_hand(sk, Vector3(-apart, 0.74, 0.5 + slide), Vector3(0.75, 0.6, 0).lerp(Vector3.UP, rub), w, false)
	_left_hand(sk, Vector3(apart, 0.74, 0.5 - slide), Vector3(-0.75, 0.6, 0).lerp(Vector3.UP, rub), w, false)


func _drink(sk: Skeleton3D, u: float, w: float) -> void:
	var s := smoothstep(0.3, 0.48, u) * (1.0 - smoothstep(0.68, 0.85, u))
	_bend(sk, lerpf(0.4, -0.25, s) * w)
	var mouth := sk.get_bone_global_pose(_bone.head).origin / _k + Vector3(0.0, -0.05, 0.15)
	var cup := Vector3(0.0, 0.04, 0.66).lerp(mouth, s)
	_right_hand(sk, cup - Vector3(0.05, 0, 0), Vector3(-0.8, 0.5, 0.0), w, false)
	_left_hand(sk, cup + Vector3(0.05, 0, 0), Vector3(0.8, 0.5, 0.0), w, false)


func _dig(sk: Skeleton3D, u: float, w: float) -> void:
	var s := smoothstep(0.42, 0.55, u) * (1.0 - smoothstep(0.75, 1.0, u))  # 1 in the ground
	var pry := smoothstep(0.55, 0.7, u) * (1.0 - smoothstep(0.75, 0.95, u))
	_bend(sk, lerpf(0.18, 0.5, s) * w)
	var axis := Vector3(0.05, -1.0, lerpf(0.3, 0.75, pry)).normalized()
	var top := Vector3(-0.06, lerpf(1.12, 0.78, s), lerpf(0.36, 0.44, s))
	_right_hand(sk, top, -axis, w)
	_left_hand(sk, top + axis * 0.26, -axis, w)
	_place(_right, _tool_r, "_r", sk, axis, Vector3.ZERO, top + axis * 0.1)


func _fish(sk: Skeleton3D, u: float, w: float) -> void:
	var s := smoothstep(0.86, 0.9, u) * (1.0 - smoothstep(0.93, 1.0, u))
	_bend(sk, lerpf(0.25, 0.55, s) * w)
	var axis := Vector3(0.05, -0.55, 0.85).normalized()
	_right_hand(sk, Vector3(-0.27, 1.5 + 0.015 * sin(_t * 1.3), 0.12).lerp(Vector3(-0.12, 1.02, 0.6), s), -axis, w)
	_left_hand(sk, Vector3(0.3, 1.12, 0.4), Vector3(-0.3, 0.9, 0.0), w, false)
	_place(_right, _tool_r, "_r", sk, axis)


func _pick(sk: Skeleton3D, u: float, w: float) -> void:
	_bend(sk, 0.05 * w)
	var s := 0.5 - 0.5 * cos(u * TAU)
	_right_hand(sk, Vector3(-0.12, 0.42, 0.62).lerp(Vector3(0.02, 0.5, 0.36), s), Vector3(0.7, 0.5, 0.0), w)
	_left_hand(sk, Vector3(0.05, 0.5, 0.36).lerp(Vector3(0.18, 0.36, 0.6), s), Vector3(-0.7, 0.5, 0.0), w)


## A log on the right shoulder; the arm over it goes with the body's step.
func _haul(sk: Skeleton3D, w: float) -> void:
	_bend(sk, 0.06 * w)
	var shoulder := sk.get_bone_global_pose(_bone.upperarm_r).origin / _k
	var at := shoulder + Vector3(-0.07, 0.13, 0.03)
	_right_hand(sk, at + Vector3(-0.06, 0.02, 0.3), Vector3(0.9, 0.3, 0.0), w)
	if is_instance_valid(_load):
		_load.visible = w > 0.4
		_load.global_transform = sk.global_transform * Transform3D(
			Basis(Quaternion(Vector3.UP, Vector3(0.08, 0.1, 1.0).normalized())), at * _k)


## Nothing in his hands but his own weapon: the head goes from side to side.
func _watch(sk: Skeleton3D, u: float, w: float) -> void:
	var h := sk.get_bone_global_pose(_bone.head)
	h.basis = Basis(Vector3.UP, 0.75 * sin(u * TAU) * w) * h.basis
	sk.set_bone_global_pose(_bone.head, h)


# ---------------------------------------------------------------- hands

func _bend(sk: Skeleton3D, by: float) -> void:
	for n in ["spine_01", "spine_02", "spine_03"]:
		var g := sk.get_bone_global_pose(_bone[n])
		g.basis = Basis(Vector3.RIGHT, by / 3.0) * g.basis
		sk.set_bone_global_pose(_bone[n], g)


func _right_hand(sk: Skeleton3D, fist: Vector3, thumb: Vector3, w: float, closed := true) -> void:
	_hand(sk, "_r", fist * _k, thumb.normalized(), Vector3(-0.8, -0.6, -0.15), w, closed)


func _left_hand(sk: Skeleton3D, fist: Vector3, thumb: Vector3, w: float, closed := true) -> void:
	_hand(sk, "_l", fist * _k, thumb.normalized(), Vector3(0.8, -0.6, -0.15), w, closed)


func _hand(sk: Skeleton3D, side: String, fist: Vector3, thumb: Vector3, pole: Vector3, w: float, closed: bool) -> void:
	var shoulder := sk.get_bone_global_pose(_bone["upperarm" + side]).origin
	var d := fist - shoulder
	d = d - thumb * d.dot(thumb)
	d = d.normalized() if d.length() > 0.01 else Vector3.BACK
	_reach(sk, side, fist - d * PALM * _k, pole, d, thumb, w)
	if closed and _near:
		_close(sk, side, thumb, w)


## The fingers round what the hand holds.
func _close(sk: Skeleton3D, side: String, thumb: Vector3, w: float) -> void:
	var by := (0.6 if side == "_r" else -0.6) * w
	for f in ["index", "middle", "ring", "pinky"]:
		for i in 3:
			var key := "%s_0%d%s" % [f, i + 1, side]
			if not _bone.has(key):
				_bone[key] = sk.find_bone(key)
			var b: int = _bone[key]
			if b < 0:
				continue
			var g := sk.get_bone_global_pose(b)
			g.basis = Basis(thumb, by) * g.basis
			sk.set_bone_global_pose(b, g)


## Puts a tool into the fist the arm ended up with: its long side along `axis`, its edge to `edge`.
func _place(tool: Node3D, spec: Array, side: String, sk: Skeleton3D, axis: Vector3, edge := Vector3.ZERO, at := Vector3.INF) -> void:
	if not is_instance_valid(tool):
		return
	tool.visible = _w > 0.35
	var hand := sk.get_bone_global_pose(_bone["hand" + side]).origin
	var along := (sk.get_bone_global_pose(_bone["middle_01" + side]).origin - hand).normalized()
	var y := axis.normalized()
	var x := -edge if edge != Vector3.ZERO else (Vector3.RIGHT if absf(y.x) < 0.8 else Vector3.BACK)
	x = (x - y * x.dot(y)).normalized()
	var size := float(spec[2])
	var origin := hand + along * PALM * _k if at == Vector3.INF else at * _k
	origin -= y * float(spec[1]) * size
	tool.global_transform = sk.global_transform * Transform3D(Basis(x, y, x.cross(y)).scaled(Vector3.ONE * size), origin)
