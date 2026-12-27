class_name PlayerBody
extends Node3D
## The player's own body, seen in first person: look down and you see your chest, arms, legs and feet move as you
## walk, run, crouch, jump and swim. The same man has a model for each thing he can wear (WORN); it changes with
## Inventory.worn.
##
## Two copies play the same clip:
##  · the visible one, its head shrunk away (the camera sits where the eyes are) and, while something is in hand,
##    the arm that the held item's own hand replaces; it is kept under the camera each frame, so leaning clips
##    (sprinting, crouching) never put the camera inside the chest; and as you look down it leans back from the
##    feet, so the chest gives way and you see your belly, legs and feet (as you would bending your neck);
##  · a full body that only casts the shadow, standing where the player stands.

const MODEL := "res://assets/models/humans/SK_Human_Hero.gltf"   # what he starts with: tunic, rope belt, wrist wraps
const WORN := {
	&"hide_armor": "res://assets/models/humans/SK_Human_HeroHide.gltf",
	&"bone_armor": "res://assets/models/humans/SK_Human_HeroBone.gltf",
	&"fur_cloak": "res://assets/models/humans/SK_Human_HeroFur.gltf",
}
## The arms seen from his own eyes with it on (others: the bare arms with the wrist wraps).
const WORN_ARMS := {
	&"hide_armor": "res://assets/models/humans/SM_FP_Arm_HeroHide.gltf",
	&"bone_armor": "res://assets/models/humans/SM_FP_Arm_HeroBone.gltf",
}
const BACK := 0.12           # the visible body sits this far behind the eyes (its head joint)
const BELOW_EYE := 0.07      # head joint (base of the skull) under the camera
const BLEND := 0.2
const LAND_TIME := 0.35

var player: Player
var visible_model: Node3D
var shadow_model: Node3D
var clip := ""
var model := ""                 # the path of the model he is drawn with now
var _loading := ""
var _arms := [false, false]
var _anims: Array[AnimationPlayer] = []
var _skel: Skeleton3D
var _trims: Array[BodyTrim] = []
var _head := -1
var _scale := 1.0
var _air := 0.0
var _land := 0.0
var _backwards := false
var _rate := -1.0
var _offset := Vector3.ZERO
const LEAN_FROM := 0.35      # head pitch (rad, down) where the lean begins
const LEAN := 0.26           # lean per radian of pitch beyond that


## After the clip each frame: keep the Root in place (the capsule moves the body) and shrink hidden parts.
class BodyTrim extends SkeletonModifier3D:
	var root_bone := -1
	var hidden: PackedInt32Array = []

	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk == null:
			return
		if root_bone >= 0:
			var rest := sk.get_bone_rest(root_bone).origin
			sk.set_bone_pose_position(root_bone, Vector3(rest.x, sk.get_bone_pose_position(root_bone).y, rest.z))
		for b in hidden:
			sk.set_bone_pose_scale(b, Vector3.ONE * 0.001)


func setup(p: Player) -> void:
	player = p
	name = "Body"
	_build(_wanted())


## The model for what is worn now.
func _wanted() -> String:
	var worn := player.inventory.worn if player.inventory else null
	return WORN.get(worn.id, MODEL) if worn else MODEL


## Changing clothes: the other model loads in the background and takes over once it is ready.
func _dress() -> void:
	var want := _wanted()
	if want == model:
		_loading = ""
		return
	if _loading != want:
		_loading = want
		for path: String in [want, _arms_of(want)]:
			ResourceLoader.load_threaded_request(path)
	var ready: Array[Resource] = []  # held until the build below has taken them
	for path: String in [want, _arms_of(want)]:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
	for path: String in [want, _arms_of(want)]:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED:
			ready.append(ResourceLoader.load_threaded_get(path))
	_loading = ""
	_build(want)


## The first-person arms that go with a body.
static func _arms_of(path: String) -> String:
	return WORN_ARMS.get(WORN.find_key(path), HandModels.HAND_PATH)


func _build(path: String) -> void:
	model = path
	HandModels.wear(player.camera, _arms_of(path))
	for old: Node3D in [visible_model, shadow_model]:
		if old:
			remove_child(old)
			old.queue_free()
	_anims.clear()
	_trims.clear()
	visible_model = _make(false)
	shadow_model = _make(true)
	_skel = visible_model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_head = _skel.find_bone("head")
	# match the head joint to the eye height (the man is 1.82 m; the player's eyes are at Player.EYE_STAND)
	var head_y := (_skel.transform * _skel.get_bone_global_rest(_head)).origin.y
	_scale = (Player.EYE_STAND - BELOW_EYE) / maxf(head_y, 0.5)
	for m in [visible_model, shadow_model]:
		m.scale = Vector3.ONE * _scale
	set_hidden_arms(_arms[0], _arms[1])
	# the new copies start from nothing: the clip and the view from outside are set again
	clip = ""
	_rate = -1.0
	_strike_t = 0.0
	_outside = false
	if player.world and player.world.snow:
		SnowInteractor3D.attach(player, shadow_model.find_children("*", "Skeleton3D", true, false)[0], player.world.snow,
				&"human", _anims[1], _skel)


func _make(shadow_only: bool) -> Node3D:
	var m := AssetLib.instance(model)
	m.rotation.y = PI  # the model faces +Z, the player looks down -Z
	add_child(m)
	HumanNPC._tune_skin(m)
	for gi: GeometryInstance3D in m.find_children("*", "GeometryInstance3D", true, false):
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow_only \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gi.extra_cull_margin = 2.0  # skinned: animation moves it outside the rest bounds
	var ap := m.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for n: StringName in ap.get_animation_list():
		var s := String(n)
		if s in ["idle", "walk", "run", "combat_strafe_l", "combat_strafe_r"] or \
				(s.begins_with("player_") and not s.contains("jump_start") and not s.contains("jump_land")):
			ap.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	_anims.append(ap)
	var sk := m.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var trim := BodyTrim.new()
	trim.name = "BodyTrim"
	trim.root_bone = sk.find_bone("Root")
	sk.add_child(trim)
	if not shadow_only:
		_trims.append(trim)
	return m


## Shrinks the head always, and an arm when the held item draws its own hand (the bow: both arms).
func set_hidden_arms(right: bool, left: bool) -> void:
	_arms = [right, left]
	for trim in _trims:
		var sk := trim.get_skeleton()
		var bones := PackedInt32Array([sk.find_bone("head"), sk.find_bone("neck_01")])
		if right:
			bones.append(sk.find_bone("upperarm_r"))
		if left:
			bones.append(sk.find_bone("upperarm_l"))
		trim.hidden = bones


## The whole body goes into the blow (the legs under you, the shadow beside you): the clip the people of the camps
## strike with, timed so its contact falls `contact` seconds from now. On the run the legs keep running.
const CONTACT := {&"combat_thrust": [0.1, 0.42, 1.05], &"combat_feint": [0.05, 0.3, 0.65]}  # from, contact, until
var _strike_t := 0.0


func strike(item: StringName, contact: float) -> void:
	if player == null or Vector2(player.velocity.x, player.velocity.z).length() > 2.0 or player._crouching \
			or player.swimming or not player.is_on_floor():
		return
	var name: StringName = &"combat_feint" if item in [&"", &"spear", &"copper_spear", &"fishing_spear", &"torch"] else &"combat_thrust"
	var c: Array = CONTACT[name]
	var rate := (float(c[1]) - float(c[0])) / maxf(contact, 0.05)
	for ap in _anims:
		if not ap.has_animation(name):
			return
		ap.play(name, 0.08)
		ap.seek(c[0])
		ap.speed_scale = rate
	clip = String(name)
	_rate = rate
	_strike_t = contact + (float(c[2]) - float(c[1])) / 1.2
	get_tree().create_timer(contact).timeout.connect(func() -> void:
		if clip == String(name):
			for ap in _anims:
				ap.speed_scale = 1.2)


func _physics_process(delta: float) -> void:
	if player == null:
		return
	_dress()
	visible = not (player.dead or player.is_sleeping)
	var v := player.velocity
	var local := player.global_transform.basis.inverse() * Vector3(v.x, 0.0, v.z)
	var speed := local.length()
	var forward := -local.z
	var side := local.x
	var on_floor := player.is_on_floor()
	if on_floor:
		if _air > 0.45:
			_land = LAND_TIME
		_air = 0.0
	else:
		_air += delta
	_land = maxf(_land - delta, 0.0)
	_strike_t = maxf(_strike_t - delta, 0.0)
	if _strike_t > 0.0 and on_floor and speed < 2.6 and not player._crouching:
		return
	if player.swimming or player.water_depth > 0.45:
		_play("player_swim" if speed > 0.4 else "player_swim_idle", clampf(speed / 1.6, 0.5, 1.4))
	elif not on_floor and _air > 0.18:
		_play("player_jump_start" if v.y > 1.0 and _air < 0.5 else "player_jump_loop")
	elif _land > 0.0:
		_play("player_jump_land", 1.4)
	elif player._crouching:
		if speed > 0.3:
			_play("player_crouch_walk", clampf(speed / 1.4, 0.5, 1.6), forward < -0.2)
		else:
			_play("player_crouch_idle")
	elif speed < 0.3:
		_play("idle")
	elif forward < -0.3:
		_play("walk", clampf(speed / HumanNPC.WALK, 0.5, 1.8), true)
	elif absf(side) > absf(forward) * 1.2:
		_play("combat_strafe_l" if side < 0.0 else "combat_strafe_r", clampf(speed / 2.0, 0.6, 1.8))
	elif speed > Player.WALK_SPEED * 1.25:
		_play("player_sprint", clampf(speed / Player.SPRINT_SPEED, 0.7, 1.3))
	else:
		_play("run", clampf(speed / HumanNPC.RUN, 0.55, 1.2))


## Seen by any camera but the player's own eyes, the man is whole: the full body (otherwise only a shadow) is drawn in
## place of the trimmed one and the hands of the view.
var _outside := false


func _see_from_outside(outside: bool) -> void:
	if outside == _outside:
		return
	_outside = outside
	visible_model.visible = not outside
	if player.view_root:
		player.view_root.visible = not outside
	for gi: GeometryInstance3D in shadow_model.find_children("*", "GeometryInstance3D", true, false):
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if outside \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


func _process(_delta: float) -> void:
	if player == null or _head < 0:
		return
	var eye := get_viewport().get_camera_3d()
	_see_from_outside(eye != null and eye != player.camera)
	# keep the visible body's head joint just under and behind the camera, whatever the clip does with it
	var upright := Basis(Vector3.UP, PI).scaled(Vector3.ONE * _scale)
	var head_local := upright * (_skel.transform * _skel.get_bone_global_pose(_head)).origin
	var want := Vector3(0.0, player.head.position.y - BELOW_EYE, BACK)
	var off := want - head_local
	# the feet stay on the ground: a clip that leans or stoops brings the head down, it must not lift the man
	off.y = clampf(off.y, -0.6, 0.0)
	_offset = _offset.lerp(off, 0.5)
	# looking down, the body leans back from the feet (player +Z is behind)
	var lean := clampf(-player.head.rotation.x - LEAN_FROM, 0.0, 1.2) * LEAN
	visible_model.transform = Transform3D(Basis(Vector3.RIGHT, lean) * upright, _offset)


func _play(name: String, rate := 1.0, backwards := false) -> void:
	var same := clip == name and _backwards == backwards and absf(rate - _rate) < 0.04
	if same:
		return
	for ap in _anims:
		if not ap.has_animation(name):
			continue
		ap.speed_scale = rate
		if clip != name or _backwards != backwards:
			ap.play(name, BLEND, 1.0, backwards)
	clip = name
	_backwards = backwards
	_rate = rate
