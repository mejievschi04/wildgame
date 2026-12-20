extends Node3D
## Logs on the right shoulder in first person, as Sons of the Forest shows them: the log runs forward along the view
## from beside the ear, slightly up and out, its front end low in the right of the screen, the right hand over it with
## the fingers round its far side. A second log lies against the first's outer side. Lives in the camera's space,
## pivoting on the shoulder: it bobs with the steps and lags a turn a little, heavier than anything held in the hand.
## Static vars so AutoShot can tune them (SHOT_LOGPOSE, SHOT_LOGHAND).

## The shoulder the load turns on (camera space).
static var SHOULDER := Vector3(0.2, -0.32, 0.08)
## Centre of the first log (camera space) and its turn (degrees): front end up, toward the middle, roll.
static var LOG_AT := Vector3(0.38, -0.32, 0.0)
static var LOG_TURN := Vector3(5.0, 6.0, 0.0)
## Drawn this much of its real girth (the length is kept): a real log beside the eye fills half the screen.
static var LOG_SCALE := 0.7
## The second log in the first one's frame (x out to the right, y forward along it, z up).
static var SECOND := Vector3(0.27, -0.1, 0.02)
## The right hand in the log's frame: where its fist centre is, which way the "handle" (its thumb side) runs and
## where the forearm goes, the finger pose and the extra curl that lays the fingers on the bark.
static var HAND_AT := Vector3(-0.125, 0.48, 0.08)
static var HAND_HANDLE := Vector3(0.0, 1.0, 0.0)
static var HAND_FOREARM := Vector3(-0.5, -0.3, -0.87)
static var HAND_POSE: StringName = &"Open"
static var HAND_CURL := 10.0
## The hand is drawn at the size the held items' hands are (hand_root scale × view scale × hand scale).
const HAND_VIEW_SCALE := 0.75 * HandModels.VIEW_SCALE * HandModels.HAND_SCALE
const LIFT_TIME := 0.42
const SETTLE_TIME := 0.3

var count := 0
var _species: Array[StringName] = []
var _frame: Node3D
var _logs: Array[MeshInstance3D] = []
var _hand: Node3D
var _tw: Tween
var settle_pos := Vector3.ZERO
var settle_rot := Vector3.ZERO


func _init() -> void:
	name = "CarriedLogs"
	position = SHOULDER
	visible = false


func _build() -> void:
	_frame = Node3D.new()
	_frame.name = "Frame"
	add_child(_frame)
	for i in 2:
		var mi := MeshInstance3D.new()
		mi.name = "Log%d" % i
		mi.mesh = log_mesh()
		_frame.add_child(mi)
		_logs.append(mi)
	if ResourceLoader.exists(HandModels.HAND_PATH):
		_hand = AssetLib.instance(HandModels.HAND_PATH)
		_hand.name = "Hand"
		ArmIK.attach(_hand, 1.0)
		HumanNPC._tune_skin(_hand)
		_frame.add_child(_hand)
		FingerAdjust.attach(_hand, PackedFloat32Array([HAND_CURL * 0.4, HAND_CURL, HAND_CURL, HAND_CURL, HAND_CURL]))
	HandModels._no_shadows(self)
	HandModels._viewmodel_materials(self)
	pose()


## The log as every log in the game looks (bark of that tree, cut ends), axis +Y, centred.
static func log_mesh(species: StringName = &"") -> Mesh:
	return LogPiece.generic_mesh(species)


## The bark each log on the shoulder shows (the tree it was cut from), bottom one first.
func _apply_species() -> void:
	for i in _logs.size():
		var sp: StringName = _species[i] if i < _species.size() else &""
		if _logs[i].get_meta(&"species", &"-") != sp:
			_logs[i].set_meta(&"species", sp)
			_logs[i].mesh = log_mesh(sp)
			for s in _logs[i].get_surface_override_material_count():
				_logs[i].set_surface_override_material(s, null)
	HandModels._viewmodel_materials(_frame)


## Lays the logs and the hand out from the tuning vars (again after AutoShot changes them).
func pose() -> void:
	if _frame == null:
		return
	_frame.position = LOG_AT - SHOULDER
	_frame.basis = Basis.from_euler(LOG_TURN * (PI / 180.0)) * Basis(Vector3.RIGHT, -PI * 0.5)
	for i in _logs.size():
		var mi := _logs[i]
		# the second one turned round its axis so the two barks do not repeat
		mi.basis = Basis(Vector3.UP, 0.0 if i == 0 else 2.1).scaled(Vector3(LOG_SCALE, 1.0, LOG_SCALE))
		mi.position = Vector3.ZERO if i == 0 else SECOND
	if _hand:
		_hand.basis = ViewmodelProfile.frame(HAND_HANDLE, HAND_FOREARM).scaled(Vector3.ONE * HAND_VIEW_SCALE)
		_hand.position = HAND_AT
		HandModels.set_fingers(_hand, HAND_POSE, 0.0)
		var fa := _hand.find_children("FingerAdjust", "", true, false)
		if not fa.is_empty():
			(fa[0] as FingerAdjust).set_curls(PackedFloat32Array([HAND_CURL * 0.4, HAND_CURL, HAND_CURL, HAND_CURL, HAND_CURL]))


## Shows `n` logs. `animate`: the first is swung up onto the shoulder, a second lands on it with a jolt, one taken off
## leaves the shoulder lighter, the last goes down out of the view.
func set_count(n: int, species: Array[StringName], animate := true) -> void:
	if _frame == null and n > 0:
		_build()
	var before := count
	if n >= before or not animate:
		_species = species.duplicate()
		if _frame:
			_apply_species()
	if n == before and animate:
		return
	count = n
	if _tw and _tw.is_valid():
		_tw.kill()
	for i in _logs.size():
		_logs[i].visible = i < maxi(n, before if animate else n)
	if n > 0:
		visible = true
	if not animate or bool(Settings.get_value("accessibility", "reduce_motion")):
		settle_pos = Vector3.ZERO
		settle_rot = Vector3.ZERO
		visible = n > 0
		for i in _logs.size():
			_logs[i].visible = i < n
		return
	_tw = create_tween()
	if before == 0 and n > 0:
		settle_pos = Vector3(0.04, -0.42, 0.18)
		settle_rot = Vector3(-38.0, 6.0, 14.0)
		_tween_home(LIFT_TIME, Tween.TRANS_BACK)
	elif n == 0:
		_tw.tween_property(self, "settle_pos", Vector3(0.05, -0.45, 0.12), 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_tw.parallel().tween_property(self, "settle_rot", Vector3(-30.0, 4.0, 16.0), 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_tw.tween_callback(func() -> void:
			visible = false
			settle_pos = Vector3.ZERO
			settle_rot = Vector3.ZERO)
	elif n > before:
		settle_pos = Vector3(0.0, -0.045, 0.02)
		settle_rot = Vector3(-3.5, 0.0, 2.5)
		_tween_home(SETTLE_TIME, Tween.TRANS_SINE)
	else:
		_logs[before - 1].visible = false
		settle_pos = Vector3(0.0, 0.025, 0.0)
		settle_rot = Vector3(1.5, 0.0, -1.5)
		_tween_home(SETTLE_TIME, Tween.TRANS_SINE)


func _tween_home(seconds: float, trans: Tween.TransitionType) -> void:
	_tw.tween_property(self, "settle_pos", Vector3.ZERO, seconds).set_trans(trans).set_ease(Tween.EASE_OUT)
	_tw.parallel().tween_property(self, "settle_rot", Vector3.ZERO, seconds).set_trans(trans).set_ease(Tween.EASE_OUT)


## Per frame: `speed` the planar speed (m/s), `phase` the head bob's phase (Player._bob_t), `lag` the held item's
## look lag (ViewmodelMotion.lag), `calm` 0 under reduce-motion.
func step(speed: float, phase: float, lag: Vector2, calm: float, airborne: bool, sprinting: bool) -> void:
	if not visible:
		return
	var g := 0.0 if airborne else clampf(speed / 3.6, 0.0, 1.3) * calm
	if sprinting:
		g *= 1.35
	var side := sin(phase * 0.5)
	var drop := absf(cos(phase * 0.5))
	var heavy := 1.0 + 0.3 * float(count - 1)
	var bob_pos := Vector3(side * 0.007, -drop * 0.016 * heavy, 0.0) * g
	var bob_rot := Vector3(-drop * 0.9, side * 0.5, side * 1.6) * g
	var l := lag * calm * 0.55
	position = SHOULDER + settle_pos + bob_pos + Vector3(l.x * 0.05, -l.y * 0.05, 0.0)
	rotation_degrees = settle_rot + bob_rot + Vector3(-l.y * 9.0, -l.x * 12.0, l.x * 5.0)
