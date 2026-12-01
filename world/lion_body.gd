class_name LionBody
extends SkeletonModifier3D
## The cave lion's body, layered procedurally over whatever clip plays (after BeastPosture): what the bought rig's
## clips do not do by themselves.
## - shoulder blades: each slides with its foreleg (the scapula turns with the humerus, ~0.4 of its swing), the arm
##   itself kept where the clip put it — the top of the shoulder rises and falls through the stride and the strikes;
## - the back: bends into a turn (the faster it wheels, the more) and flexes with a burst of speed or a sudden stop;
## - the tail: a damped spring that swings against a turn (balance), lifts in the air, lashes when the lion is roused;
## - the ears: turned back when it fights, a flick now and then when it is calm;
## - breathing: the chest rises and falls, faster and deeper as it tires;
## - tension: a fine shiver along the back while it gathers for a leap or a blow.
## LionFighter sets the inputs every frame.

var yaw_rate := 0.0    # rad/s it is turning
var accel := 0.0       # m/s² along its facing
var agitation := 0.0   # 0..1 roused (fighting)
var air := 0.0         # 0..1 in the air
var reared := 0.0      # 0..1 up on its hind legs
var breath := 0.0      # 0..1 how winded
var tension := 0.0     # 0..1 gathered to strike

const SCAP_K := 0.4
const SPINE := ["Sabrecat_Spine_Spn0__025", "Sabrecat_Spine_Spn1__026", "Sabrecat_Spine_Spn2__028",
	"Sabrecat_Spine_Spn3__029", "Sabrecat_Ribcage_Spn4__030"]
const SPINE_SHARE := [0.12, 0.18, 0.22, 0.24, 0.24]
const TAIL := ["tail", "Sabrecat_Tail1_Tal1__023", "Sabrecat_Tail2_Tal2__024"]
const TAIL_SHARE := [0.3, 0.35, 0.35]

var _sides: Array = []    # [clavicle, upperarm, forearm, rest dir of the arm (skeleton space)]
var _spine: Array[int] = []
var _tail: Array[int] = []
var _ears: Array[int] = []
var _fwd := Vector3.FORWARD
var _up := Vector3.UP
var _lat := Vector3.RIGHT
var _t := 0.0
var _bend := 0.0
var _flex := 0.0
var _tail_yaw := 0.0
var _tail_yaw_v := 0.0
var _tail_pitch := 0.0
var _tail_pitch_v := 0.0
var _ear := 0.0
var _flick := 0.0
var _flick_side := 0
var _next_flick := 3.0
var _shiver := 0.0
var _breath := 0.0


func setup(sk: Skeleton3D) -> bool:
	_up = BeastPosture.up_in(sk)
	var head := sk.find_bone("head")
	var tl := sk.find_bone("thigh.L")
	var tr := sk.find_bone("thigh.R")
	if head < 0 or tl < 0 or tr < 0:
		return false
	var f := sk.get_bone_global_rest(head).origin - (sk.get_bone_global_rest(tl).origin + sk.get_bone_global_rest(tr).origin) * 0.5
	f -= _up * f.dot(_up)
	_fwd = f.normalized()
	_lat = _fwd.cross(_up).normalized()   # its right
	for pair: Array in [["Sabrecat_LeftClavicle_LClv__060", "upperarm.L", "forearm.L"],
			["Sabrecat_RightClavicle_RClv__046", "upperarm.R", "forearm.R"]]:
		var c := sk.find_bone(String(pair[0]))
		var u := sk.find_bone(String(pair[1]))
		var fa := sk.find_bone(String(pair[2]))
		if c >= 0 and u >= 0 and fa >= 0:
			var rest_dir := (sk.get_bone_global_rest(fa).origin - sk.get_bone_global_rest(u).origin).normalized()
			_sides.append([c, u, fa, rest_dir])
	for n: String in SPINE:
		_spine.append(sk.find_bone(n))
	for n: String in TAIL:
		_tail.append(sk.find_bone(n))
	for n: String in ["ear.L", "ear.R"]:
		_ears.append(sk.find_bone(n))
	return true


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var dt := minf(delta, 1.0 / 30.0)
	_t += dt
	# ---- the back: into the turn, flexing with a burst or a stop, a shiver when gathered
	_bend = lerpf(_bend, clampf(yaw_rate * 0.11, -0.32, 0.32) * (1.0 - air), 1.0 - exp(-8.0 * dt))
	_flex = lerpf(_flex, clampf(-accel * 0.008, -0.09, 0.09), 1.0 - exp(-6.0 * dt))
	_shiver = move_toward(_shiver, tension, dt * 3.0)
	_breath = move_toward(_breath, breath, dt * 0.5)
	var rate := lerpf(0.45, 2.6, _breath)   # breaths a second
	var depth := lerpf(0.006, 0.03, _breath)
	var heave := sin(_t * TAU * rate) * depth
	for i in _spine.size():
		var b := _spine[i]
		if b < 0:
			continue
		var share := float(SPINE_SHARE[i])
		var q := Quaternion(_up, _bend * share)
		q = Quaternion(_lat, _flex * share + (heave if i >= 3 else 0.0)) * q
		if _shiver > 0.01:
			q = Quaternion(_lat, (sin(_t * 31.0 + i) * 0.004 + sin(_t * 19.0) * 0.003) * _shiver) * q
		BeastPosture._rotate_bone(sk, b, q)
	# ---- shoulder blades: slide with the foreleg's swing, the arm kept where the clip put it
	for s: Array in _sides:
		var c: int = s[0]
		var u: int = s[1]
		var fa: int = s[2]
		var arm := sk.get_bone_global_pose(fa).origin - sk.get_bone_global_pose(u).origin
		var rest: Vector3 = s[3]
		var a0 := rest - _lat * rest.dot(_lat)
		var a1 := arm - _lat * arm.dot(_lat)
		if a0.length() < 1e-4 or a1.length() < 1e-4:
			continue
		var swing := a0.normalized().signed_angle_to(a1.normalized(), _lat)   # + the leg swung forward
		var keep := sk.get_bone_global_pose(u).basis.orthonormalized().get_rotation_quaternion()
		BeastPosture._rotate_bone(sk, c, Quaternion(_lat, clampf(swing, -1.2, 1.2) * SCAP_K))
		var pb := sk.get_bone_global_pose(c).basis.orthonormalized().get_rotation_quaternion()
		sk.set_bone_pose_rotation(u, pb.inverse() * keep)
	# ---- the tail: against the turn, up in the air, down when reared, lashing when roused
	var lash := sin(_t * 3.1) * 0.35 + sin(_t * 7.3) * 0.12
	var want_yaw := clampf(-yaw_rate * 0.28, -0.8, 0.8) + lash * agitation
	var want_pitch := -0.45 * air + 0.25 * reared
	_tail_yaw_v += (60.0 * (want_yaw - _tail_yaw) - 9.0 * _tail_yaw_v) * dt
	_tail_yaw += _tail_yaw_v * dt
	_tail_pitch_v += (50.0 * (want_pitch - _tail_pitch) - 10.0 * _tail_pitch_v) * dt
	_tail_pitch += _tail_pitch_v * dt
	for i in _tail.size():
		var b := _tail[i]
		if b < 0:
			continue
		var share := float(TAIL_SHARE[i])
		BeastPosture._rotate_bone(sk, b, Quaternion(_lat, _tail_pitch * share) * Quaternion(_up, _tail_yaw * share * (1.0 + 0.4 * i)))
	# ---- ears: back when it fights; a flick when calm
	_ear = move_toward(_ear, agitation, dt * 3.0)
	_next_flick -= dt
	if _next_flick <= 0.0:
		_next_flick = randf_range(2.5, 7.0)
		_flick = 1.0
		_flick_side = randi() % 2
	_flick = move_toward(_flick, 0.0, dt * 6.0)
	for i in _ears.size():
		var b := _ears[i]
		if b < 0:
			continue
		var back := 0.35 * _ear + (0.5 * _flick * (1.0 - _ear) if i == _flick_side else 0.0)
		BeastPosture._rotate_bone(sk, b, Quaternion(_lat, back))
