class_name LionFighter
extends RefCounted
## The cave lion's own way of fighting (Animal.lion — made only for the lion; every other species keeps the shared
## code untouched). docs/LION_COMBAT.md describes it in full. In short:
## - paws first: left and right swipes chosen by the side the foe is on, chained left-right when its breath allows,
##   a double swipe, bites to the front and to either side, a strike out of a run;
## - a real leap (pounce): it gathers, the landing is predicted from where the foe is going, the path is checked, and
##   the body flies a ballistic arc at a takeoff speed its weight and run-up allow — no steering in the air, so a foe
##   that moves off the line is missed; it lands on what it hit (absorbing the blow) or skids and recovers;
## - up on its hind legs against a foe it can box with (another cat, a bear, a person): a swipe either side, a shove
##   with both paws or a grab, then down onto the forelegs — never for long;
## - holds and takedowns by weight, footing, stamina and angle: a deer or a wolf is wrestled down and pinned by the
##   throat; a beast twice its weight is ridden (the shared mount, which bucks); a mammoth or a rhino is never held;
## - between blows it never stands still: it circles crabwise with its front turned in, stalks in low, feints, hops
##   back, rushes; it springs aside from a charge or a heavy blow it sees coming;
## - hit reactions by the side and the force of the blow (head snap, stumble, heavy stagger, falling on its side and
##   getting up, rolled over by a rhino);
## - contact: paws, jaw and chest carry BoneAttachment3D hit spheres; a blow lands only while its window is open and
##   only if the leading sphere's swept path this frame touches the foe's body; aligning onto a blow (warping) is
##   limited per move in metres and degrees.

const S := Animal.State
enum Act { NONE, POUNCE, REAR, GRAPPLE, DODGE, HOP_BACK }
enum Leap { CROUCH, AIR, LAND, MISS }

## Lion moves, by clip: the part that leads the blow, when it lands (s), how far (m) and how much (deg) the body may
## be warped onto the foe during the windup, the kind of move (none: a plain blow run by AnimalCombat).
const MOVES := {
	"x/swipe_right": {"lead": "paw_r", "hit": 0.46, "warp": 0.45, "turn": 35.0, "kind": "swipe"},
	"x/swipe_left": {"lead": "paw_l", "hit": 0.46, "warp": 0.45, "turn": 35.0, "kind": "swipe"},
	"x/double_swipe": {"lead": "paw_l", "hit": 0.42, "second": 0.78, "lead2": "paw_r", "warp": 0.55, "turn": 40.0, "kind": "swipe"},
	"x/bite_front": {"lead": "jaw", "hit": 0.42, "warp": 0.35, "turn": 25.0, "kind": "bite"},
	"x/bite_left": {"lead": "jaw", "hit": 0.42, "warp": 0.35, "turn": 30.0, "kind": "bite"},
	"x/bite_right": {"lead": "jaw", "hit": 0.42, "warp": 0.35, "turn": 30.0, "kind": "bite"},
	"x/running_attack": {"lead": "jaw", "hit": 0.3, "warp": 0.9, "turn": 20.0, "kind": "run"},
	"attack": {"lead": "jaw", "hit": 0.4, "warp": 0.3, "turn": 30.0, "kind": "bite"},
	"x/pounce_start": {"lead": "paw_r", "kind": "pounce", "sample": "x/pounce_air", "hit": 0.3},
	"x/rear_up": {"lead": "paw_r", "kind": "rear", "sample": "x/rear_swipe_right", "hit": 0.38},
	"x/grapple_start": {"lead": "jaw", "kind": "grapple", "hit": 0.36},
}
## Hit spheres on the rig: key → [bone, radius m].
const CONTACTS := {"paw_l": ["hand.L", 0.11], "paw_r": ["hand.R", 0.11], "jaw": ["jaw", 0.1],
	"chest": ["Sabrecat_Ribcage_Spn4__030", 0.26]}
const WINDOW := 0.2           # s a blow inside one of its own sequences stays live
const LEAP_STAND := 8.6       # m/s takeoff from a stand (~6 m: a big cat's standing bound)
const LEAP_RUN := 0.45        # share of its run-up speed carried into the leap
const LEAP_MAX := 12.5        # m/s: no leap faster than that, however fast it ran in
const LEAP_ANGLE := 19.0      # degrees above level it takes off at
const LEAP_MIN := 2.6         # m: closer than this it strikes, it does not leap
const CLOSEST := 1.35         # m (reach distance): closer than this its blows have no room, it gives ground
const REAR_MAX := 2.3         # s on its hind legs at most, whatever it does up there

## Arena / debug: draw the hit spheres (green: live, red: landed) and the predicted leap.
static var show_contacts := false

var a: Animal
var act := Act.NONE
var t := 0.0                 # seconds into the current act
var leap := Leap.CROUCH
var height := 0.0            # metres its body is off the ground (the leap); Animal stands it there
var points := {}             # key → BoneAttachment3D
var _prev := {}              # key → its position last frame (the sphere is swept from there)
var _shape_mi := {}          # key → MeshInstance3D (debug)
var lead := "jaw"            # the part the blow under way leads with
var history: Array[String] = []   # its last moves (most recent last)
var reason := ""             # why it did what it is doing (arena overlay)
var stats := {"swipes": 0, "bites": 0, "pounces": 0, "pounce_hits": 0, "pounce_misses": 0, "rears": 0, "clinches": 0,
	"grapples": 0, "takedowns": 0, "holds_broken": 0, "dodges": 0, "hops": 0, "landed": 0, "hits_taken": 0, "falls": 0}
var body: LionBody

# the leap
var _vh := Vector3.ZERO      # horizontal velocity, fixed at takeoff
var _vy := 0.0
var _crouch := 0.5
var land_at := Vector3.INF   # where it means to come down (debug)
var _hit_foe := false
# a sequence (rear, grapple, dodge)
var _clip := ""
var _seq: Array = []         # [clip, length, hit t, lead, damage ×, effect] still to play
var _sub := {}               # the step under way
var _sub_t := 0.0
var _live := 0.0
var _landed_sub := false
var _warp_left := 0.0
var _turn_left := 0.0
var _side := 1.0             # circling: +1 round to its left (foe on its right), -1 the other way
var _tactic := "circle"
var _tactic_t := 0.0
var _dodge_dir := Vector3.ZERO
var react_clip := ""
var react_t := 0.0
var _yaw_last := 0.0
var _speed_last := 0.0
var _double_done := false
var _strike_clip := ""
var _partner: Animal = null  # the other lion in a clinch (both reared)


func _init(owner: Animal) -> void:
	a = owner
	_side = 1.0 if a.rng.randf() < 0.5 else -1.0


## Hit spheres on the paws, jaw and chest, the procedural body layer, and its moves measured on its own rig.
func setup(sk: Skeleton3D) -> void:
	for key: String in CONTACTS:
		var spec: Array = CONTACTS[key]
		if sk.find_bone(String(spec[0])) < 0:
			continue
		var att := BoneAttachment3D.new()
		att.name = "Contact_" + key
		att.bone_name = String(spec[0])
		sk.add_child(att)
		# the hit volume (an Area3D on no layer: it is the shape the swept test uses and what the arena draws)
		var area := Area3D.new()
		area.collision_layer = 0
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = false
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = float(spec[1])
		cs.shape = sph
		area.add_child(cs)
		att.add_child(area)
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = float(spec[1])
		sm.height = float(spec[1]) * 2.0
		mi.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1, 1, 0, 0.35)
		mat.no_depth_test = true
		mi.material_override = mat
		mi.visible = false
		mi.top_level = true   # (the bought rig is scaled ×0.0095 inside: the sphere is sized in metres)
		att.add_child(mi)
		points[key] = att
		_shape_mi[key] = mi
	body = LionBody.new()
	body.name = "LionBody"
	sk.add_child(body)
	if not body.setup(sk):
		body.queue_free()
		body = null
	_measure(sk)


## Where each move's leading part is when its blow lands, in the lion's own frame (AnimalAnatomy.STRIKES, which
## move choice and reach read): the paw for a swipe, the jaw for a bite — not whichever part is furthest forward.
func _measure(sk: Skeleton3D) -> void:
	var anim := a._anim
	if anim == null:
		return
	var tbl: Dictionary = AnimalAnatomy.STRIKES.get(a.species, {})
	var to_body := a.global_transform.affine_inverse() * sk.global_transform
	for clip: String in MOVES:
		var mv: Dictionary = MOVES[clip]
		var src := String(mv.get("sample", clip))
		if not anim.has_animation(src):
			continue
		var bone := String(CONTACTS[String(mv.lead)][0])
		var bi := sk.find_bone(bone)
		if bi < 0:
			continue
		anim.play(src, 0.0)
		anim.seek(float(mv.hit), true)
		var p := to_body * sk.get_bone_global_pose(bi).origin
		tbl[clip] = {"bone": bone, "at": p}
	AnimalAnatomy.STRIKES[a.species] = tbl
	anim.stop()
	a._cur_anim = ""


# ---------------------------------------------------------------- every frame

## Before the fight code: sphere paths, the second blow of a double swipe, reactions running out, the body layer.
func physics(delta: float) -> void:
	if act != Act.NONE and (a._tumble != Animal.Tumble.NONE or a._ragdoll != null or a.is_dead()):
		_end_act(false)   # thrown, bowled over or killed mid-move: the move is over
		react_t = 0.0
	react_t = maxf(react_t - delta, 0.0)
	if react_t <= 0.0:
		react_clip = ""
	_tactic_t -= delta
	# a double swipe's second blow: the live window opens again, led by the other paw
	if act == Act.NONE and a.state == S.ATTACK and _strike_clip != "" and MOVES.get(_strike_clip, {}).has("second") \
			and not _double_done and a.state_time >= float(MOVES[_strike_clip].second) and a.threat and is_instance_valid(a.threat):
		_double_done = true
		lead = String(MOVES[_strike_clip].lead2)
		a._live_t = Animal.STRIKE_WINDOW
		a._live_on = a.threat
		a._live_hit = []
	if act == Act.NONE and a.state != S.ATTACK:
		_strike_clip = ""
	if act == Act.NONE and not a.grip.held_by.is_empty():
		a._attack_cd = minf(a._attack_cd, 0.2)   # held: it turns on the one holding it at once
	_drive_body(delta)
	if OS.get_environment("SHOT_" + "TRACE") != "" and int(a._uptime) != int(a._uptime - delta):
		var foe := a.threat
		print("LIONSEC %s t=%d %s d=%.1f cd=%.2f eng=%.1f reach=%.1f tac=%s st=%d%% wait=%s face=%.1f regroup=%.1f anim=%s" % [a.animal_id.right(4), int(a._uptime),
			Animal.State.keys()[a.state], a.reach_dist(foe) if foe and is_instance_valid(foe) else -1.0, a._attack_cd, a._engage_d,
			a.combat.max_reach(), _tactic, int(a.stamina.fraction() * 100), a._waiting, a._faceoff_t, a._regroup_t, a._cur_anim])
	if reason != _told and OS.get_environment("SHOT_" + "TRACE") != "":
		_told = reason
		print("LION %s t=%.2f %s | %s" % [a.animal_id.right(4), a._uptime, Animal.State.keys()[a.state], reason])


var _told := ""


## After the bones have moved: remember where each hit sphere is (next frame's sweep starts there); debug drawing.
func after_pose() -> void:
	for key: String in points:
		var att: BoneAttachment3D = points[key]
		_prev[key] = att.global_position
		var mi: MeshInstance3D = _shape_mi[key]
		mi.visible = show_contacts
		if show_contacts:
			mi.global_position = att.global_position
			var live := key == lead and (a._live_t > 0.0 or _live > 0.0)
			(mi.material_override as StandardMaterial3D).albedo_color = Color(0.1, 1, 0.2, 0.55) if live \
				else (Color(1, 0.15, 0.1, 0.6) if _landed_sub and key == lead else Color(1, 1, 0, 0.25))


## The fight code asks: is the lion running this attack itself? (the leap, rearing, a hold, a dodge). It also starts
## each plain blow with its warp limits and lead.
func drives(delta: float) -> bool:
	if act in [Act.DODGE, Act.HOP_BACK]:
		return true
	if a.state != S.ATTACK:
		if act != Act.NONE:
			if OS.get_environment("SHOT_" + "TRACE") != "":
				print("LION act cut by state ", Animal.State.keys()[a.state], " act=", act, " leap=", leap, " t=", snappedf(t, 0.01))
			_end_act(false)
		return false
	if act == Act.NONE and a._windup < 0.0 and a.state_time < 0.05 and _strike_clip == "":
		var m := a.combat.pick_attack()
		var mv: Dictionary = MOVES.get(String(m.clip), {})
		_remember(String(m.clip))
		match String(mv.get("kind", "")):
			"pounce":
				a._attack = m
				_start_pounce()
				return true
			"rear":
				a._attack = m
				_start_rear()
				return true
			"grapple":
				a._attack = m
				_start_grapple()
				return true
		# a plain blow: AnimalCombat runs it, with the lion's own lead, warp and second blow
		a._queued = m
		_strike_clip = String(m.clip)
		_double_done = false
		lead = String(mv.get("lead", "jaw"))
		_warp_left = float(mv.get("warp", 0.4))
		_turn_left = deg_to_rad(float(mv.get("turn", 30.0)))
		reason = "%s (%s)" % [String(m.clip).trim_prefix("x/"), _why(m)]
		if String(mv.get("kind", "")) == "swipe":
			stats.swipes += 1
		else:
			stats.bites += 1
		a.voice(&"growl", 0.6)
		return false
	match act:
		Act.POUNCE:
			_pounce(delta)
			return true
		Act.REAR, Act.GRAPPLE:
			_sequence(delta)
			return true
	return false


# ---------------------------------------------------------------- choosing

## How much it wants move `m` now, given the shared weight `w` (AnimalCombat._situation): distance, the side the foe
## is on, both speeds, the foe's size and kind, its own footing and breath, what is in the way, what it just did.
func weigh(m: Dictionary, w: float) -> float:
	var clip := String(m.clip)
	var mv: Dictionary = MOVES.get(clip, {})
	var foe := a.threat
	if foe == null or not is_instance_valid(foe):
		return w
	var d := a.reach_dist(foe)
	var st := a.stamina.fraction()
	var ratio := _ratio(foe)
	var across := _across(foe)          # + its right, - its left
	var my_speed := a._speed
	var foe_v := AnimalLocomotion._fleeing_velocity(foe)
	match String(mv.get("kind", "")):
		"pounce":
			if d < LEAP_MIN or st < 0.3 or ratio > 5.5 or _charging(foe):
				return 0.0
			w *= 1.6 if not _facing_me(foe) else 0.8   # from its flank or behind: the leap pays
			if foe_v.length() > 4.0:
				w *= 1.4   # running prey: the leap closes what the legs cannot
		"rear":
			if not rear_ok(foe) or d > 2.4 or st < 0.4:
				return 0.0
			w *= 1.3 if foe is Animal and (foe as Animal).species in [&"lion", &"smilodon", &"bear"] else 1.0
		"grapple":
			if not grapple_ok(foe) or st < 0.3 or d > 2.2:
				return 0.0
			w *= 1.8 if not _facing_me(foe) else 1.0
			if foe is Animal and ((foe as Animal).stamina.winded() or (foe as Animal).health < (foe as Animal).max_health * 0.5):
				w *= 1.8   # spent or hurt: it can be wrestled down
		"run":
			if my_speed < 5.0:
				return 0.0
			w *= 3.0
		"swipe":
			if clip == "x/double_swipe":
				w *= 1.0 if st > 0.5 else 0.15
			elif absf(across) > 0.25:
				var my_side := 1.0 if clip == "x/swipe_right" else -1.0
				w *= 2.2 if signf(across) == my_side else 0.35
			if ratio > 2.5:
				w *= 1.3   # against a giant: rake and get out, the jaws stay clear of horns and tusks
			# left-right: the other paw follows a swipe at once while its breath lasts
			if history.size() > 0 and _recent_swipe() != "" and _recent_swipe() != clip and clip != "x/double_swipe" and st > 0.45:
				w *= 3.0
		"bite":
			if clip == "x/bite_front":
				w *= 1.6 if absf(across) < 0.25 else 0.4
			elif clip in ["x/bite_left", "x/bite_right"]:
				var bside := 1.0 if clip == "x/bite_right" else -1.0
				w *= 2.0 if signf(across) == bside and absf(across) > 0.2 else 0.3
			if ratio > 2.5:
				w *= 0.5
	# not the same move again and again without a reason
	var n := history.size()
	if n > 0 and history[n - 1] == clip:
		w *= 0.35
	elif n > 1 and history[n - 2] == clip:
		w *= 0.7
	if st < 0.3 and String(mv.get("kind", "")) in ["pounce", "rear", "grapple"]:
		w *= 0.2
	return w


## It is in the middle of its own move, or running down prey that flees: the shared "it ran, I won" must wait.
func hunting() -> bool:
	return act != Act.NONE or (a.threat is Animal and is_instance_valid(a.threat) and (a.threat as Animal).is_prey())


## A foe it can stand up and box with: another big cat, a bear, a person (not a deer, a wolf at its knees, a bull).
func rear_ok(foe: Node3D) -> bool:
	if foe is Animal:
		var fa := foe as Animal
		return fa.species in [&"lion", &"smilodon", &"bear"] and not fa.is_dead()
	return foe is HumanNPC or foe.is_in_group("player")


## A foe it can grapple: no heavier than ~1.6× itself (a deer, a wolf, another lion, a person) — a bison is ridden
## through the leap instead, a mammoth or a rhino never held.
func grapple_ok(foe: Node3D) -> bool:
	if foe is Animal:
		var fa := foe as Animal
		return not fa.is_dead() and _ratio(fa) <= 1.6 and fa._tumble == Animal.Tumble.NONE and fa.grip.on == null
	return foe is HumanNPC


## A big beast it may ride (the shared mount): twice its weight up to ~5×, and not too tall to climb (a bison, a
## giant deer — not a mammoth or a rhino).
func can_mount(victim: Node3D) -> bool:
	if not victim is Animal:
		return false
	var va := victim as Animal
	var r := _ratio(va)
	return r >= 2.0 and r <= 5.0 and float(va.def.get("height", 1.0)) <= float(a.def.get("height", 1.0)) * 2.5 \
		and va.species not in [&"rhino", &"mammoth"]


func _why(m: Dictionary) -> String:
	var foe := a.threat
	var bits: Array[String] = []
	if foe and is_instance_valid(foe):
		bits.append("%.1f m" % a.reach_dist(foe))
		var c := _across(foe)
		bits.append("foe %s" % ("left" if c < -0.25 else ("right" if c > 0.25 else "ahead")))
	bits.append("st %d%%" % int(a.stamina.fraction() * 100.0))
	return ", ".join(bits)


func _remember(clip: String) -> void:
	history.append(clip)
	if history.size() > 4:
		history.pop_front()


func _recent_swipe() -> String:
	var last := history[-1] if not history.is_empty() else ""
	return last if last in ["x/swipe_left", "x/swipe_right"] and a._uptime - _last_strike_at < 1.4 else ""


var _last_strike_at := -10.0


# ---------------------------------------------------------------- the leap

func _start_pounce() -> void:
	act = Act.POUNCE
	leap = Leap.CROUCH
	t = 0.0
	_hit_foe = false
	_landed_sub = false
	lead = "paw_r"
	# from a run it takes off out of its stride; from a stand it gathers itself first
	_crouch = 0.22 if a._speed > 5.0 else 0.5
	a._windup = 1.0   # (holds the brain off: the leap ends the attack itself)
	a._lunge = {}
	stats.pounces += 1
	reason = "pounce (%s)" % _why(a._attack)
	if _crouch > 0.3:
		_play("x/pounce_start", 0.15)
	a.voice(&"growl", 0.5)


func _pounce(delta: float) -> void:
	var foe := a.threat
	t += delta
	match leap:
		Leap.CROUCH:
			# gathered: it slows to nothing, the body tightens, the eyes stay on the foe — and it reads where the foe
			# is going (the landing is placed there, not where the foe stands now)
			_plan_leap(foe)
			if t >= _crouch:
				if not _take_off(foe):
					_end_act(true)
					reason = "pounce called off (path blocked / out of range)"
		Leap.AIR:
			# a ballistic arc: nothing steers it now
			_vy -= a._gravity * delta
			height += _vy * delta
			if not _hit_foe and foe and is_instance_valid(foe) and not _is_dead(foe):
				if _touch(foe, ["paw_l", "paw_r", "jaw"]):
					_land_on(foe)
			if height <= 0.0 and t > 0.05:
				height = 0.0
				_vy = 0.0
				leap = Leap.LAND if _hit_foe else Leap.MISS
				t = 0.0
				if _hit_foe:
					stats.pounce_hits += 1
					_play("x/pounce_land", 0.05)
					_vh *= 0.25
					_after_landing(foe)
				else:
					stats.pounce_misses += 1
					reason = "pounce missed: skids, recovers"
					_play("x/pounce_miss", 0.05)
					a.stamina.on_strike(0.6)   # the wasted bound costs it
					a.voice(&"growl", 0.5)
				Sfx.play_animal(a.species, &"step", a.global_position, -6.0)
		Leap.LAND:
			_vh = _vh.move_toward(Vector3.ZERO, 14.0 * delta)
			if t >= 0.6:
				_end_act(true)
		Leap.MISS:
			_vh = _vh.move_toward(Vector3.ZERO, 7.0 * delta)   # the skid: feet braking on the ground
			if t >= 1.0:
				_end_act(true)


## Where it will come down: where the foe will be when it gets there, its paws on the foe's near side.
func _plan_leap(foe: Node3D) -> void:
	if foe == null or not is_instance_valid(foe):
		land_at = Vector3.INF
		return
	var aim := AnimalAnatomy.target_point(foe, "neck")
	if aim == Vector3.INF:
		aim = a.near_spot(foe)
	var v := AnimalLocomotion._fleeing_velocity(foe)
	var paw := absf(float((AnimalAnatomy.STRIKES.get(a.species, {}).get("x/pounce_start", {}).get("at", Vector3(0, 0, -1.0)) as Vector3).z))
	var p := aim
	for i in 3:   # foe's run during the rest of the crouch and the flight
		var to := p - a.global_position
		to.y = 0.0
		var dist := maxf(to.length() - paw, 0.0)
		var v0 := _takeoff_speed(dist)
		var flight := 2.0 * v0 * sin(deg_to_rad(LEAP_ANGLE)) / a._gravity
		p = aim + v * (maxf(_crouch - t, 0.0) + flight)
	land_at = p
	var face := p - a.global_position
	face.y = 0.0
	if face.length() > 0.1:
		a.rotation.y = rotate_toward(a.rotation.y, atan2(-face.x, -face.z), 5.0 * get_delta())


func _takeoff_speed(dist: float) -> float:
	var need := sqrt(maxf(dist, 0.1) * a._gravity / sin(2.0 * deg_to_rad(LEAP_ANGLE)))
	return minf(need, minf(LEAP_STAND + LEAP_RUN * maxf(a._speed, 0.0), LEAP_MAX))


func _take_off(foe: Node3D) -> bool:
	if foe == null or not is_instance_valid(foe) or land_at == Vector3.INF:
		return false
	var to := land_at - a.global_position
	to.y = 0.0
	var paw := absf(float((AnimalAnatomy.STRIKES.get(a.species, {}).get("x/pounce_start", {}).get("at", Vector3(0, 0, -1.0)) as Vector3).z))
	var dist := maxf(to.length() - paw, 0.3)
	var dir := to.normalized() if to.length() > 0.05 else AnimalAnatomy.facing_of(a)
	if not a.combat._leap_clear(dir, dist + paw):
		return false
	var v0 := _takeoff_speed(dist)   # (capped: a leap too far for it falls short)
	var ang := deg_to_rad(LEAP_ANGLE)
	_vh = dir * v0 * cos(ang)
	_vy = v0 * sin(ang)
	height = 0.01
	a.rotation.y = atan2(-dir.x, -dir.z)
	leap = Leap.AIR
	t = 0.0
	var flight := 2.0 * _vy / a._gravity
	_play("x/pounce_air", 0.08)
	a._anim.speed_scale = clampf(0.6 / maxf(flight, 0.2), 0.6, 2.0)   # the flight clip spans the flight
	a.stamina.on_strike(1.5)
	a.voice(&"attack", 0.5)
	if foe is Animal:
		(foe as Animal).combat.see_strike(a, flight * 0.7, "x/pounce_start")
	return true


## The paws or the jaws reached the foe in the air: the blow lands with the lion's weight behind it, it stops on the
## body (momentum shared with the foe's mass), and the leap does what the shared code makes of it — a deer is borne
## to the ground, a bison ridden, another predator shoved.
func _land_on(foe: Node3D) -> void:
	_hit_foe = true
	_landed_sub = true
	var dmg := float(a.def.get("damage", 10.0)) * float(a._attack.get("damage", 1.0)) * a.combat._fatigue_damage()
	a._speed = _vh.length()   # (strike_momentum reads its speed)
	if foe.is_in_group("player") and foe.has_method("take_hit"):
		foe.take_hit(dmg, a.species, float(a._attack.get("bleed", 0.6)), a.global_position, a)
		a.tally.landed += 1
	elif a.combat.strike_body(foe, dmg):
		if _ratio(foe) > 0.8:
			a._attack = a._attack.duplicate()
			a._attack.erase("pin")   # an equal or heavier foe is hit and shoved, not borne flat at once
		a.combat.on_landed(foe)
		# prey is held by the neck, a big beast ridden; another predator is struck and shoved, not held (the
		# clinch and the grapple are how it wrestles a rival)
		var holds := (foe is Animal and (foe as Animal).is_prey()) or a.grip._can_mount(foe)
		if holds and a.grip.take(foe):   # on a big beast's back (mount), or jaws locked
			height = 0.0
			act = Act.NONE
			a._windup = -1.0
			reason = "pounce landed: riding it" if a.grip.mount_h > 0.0 else "pounce landed: jaws locked"
			return
	stats.landed += 1
	var mf := HitPhysics.species_mass((foe as Animal).species) if foe is Animal else HitPhysics.HUMAN_MASS
	var ml := HitPhysics.species_mass(a.species)
	_vh *= ml / (ml + mf) * 0.5
	reason = "pounce landed"


## Down after a leap that struck: a body it bore over is held by the throat (the takedown is done); otherwise it is
## on its feet facing the foe.
func _after_landing(foe: Node3D) -> void:
	if not (foe is Animal) or not is_instance_valid(foe):
		return
	var fa := foe as Animal
	if (fa._tumble != Animal.Tumble.NONE or fa._ragdoll != null) and not fa.is_dead() and a.grip.on == null:
		_pin(fa)


# ---------------------------------------------------------------- rearing, holds: sequences of clips

## [clip, hit t (-1 none), lead, damage ×, effect]
func _step(clip: String, hit: float, lead_key: String, dmg: float, effect: String) -> Dictionary:
	var dur := a._anim.get_animation(clip).length if a._anim and a._anim.has_animation(clip) else 0.6
	return {"clip": clip, "len": dur, "hit": hit, "lead": lead_key, "dmg": dmg, "effect": effect}


func _start_rear() -> void:
	act = Act.REAR
	t = 0.0
	a._windup = 1.0
	a._lunge = {}
	stats.rears += 1
	var foe := a.threat
	_seq = [_step("x/rear_up", -1.0, "paw_r", 0.0, "")]
	var across := _across(foe) if foe and is_instance_valid(foe) else 0.0
	var first := "x/rear_swipe_right" if across > 0.0 else "x/rear_swipe_left"
	if foe is Animal and (foe as Animal).lion and (foe as Animal).lion.can_clinch(a) and a.rng.randf() < 0.45:
		# two lions up together: the paired clinch — both reared, boxing, the stronger bears the other down
		_seq.append(_step(first, 0.38, "paw_r" if first.ends_with("right") else "paw_l", 0.8, ""))
		_seq.append(_step("x/rear_swipe_left" if first.ends_with("right") else "x/rear_swipe_right", 0.38,
			"paw_l" if first.ends_with("right") else "paw_r", 0.8, ""))
		_partner = foe as Animal
		_partner.lion.clinch_with(a)
		stats.clinches += 1
		reason = "rears: clinch with the other lion"
	else:
		var r := a.rng.randf()
		if foe and is_instance_valid(foe) and _ratio(foe) <= 1.3 and r < 0.35:
			_seq.append(_step("x/rear_shove", 0.3, "chest", 0.6, "shove"))
			reason = "rears: shove with both paws"
		else:
			_seq.append(_step(first, 0.38, "paw_r" if first.ends_with("right") else "paw_l", 1.0, ""))
			if a.stamina.fraction() > 0.55 and a.rng.randf() < 0.5:
				var other := "x/rear_swipe_left" if first.ends_with("right") else "x/rear_swipe_right"
				_seq.append(_step(other, 0.38, "paw_l" if first.ends_with("right") else "paw_r", 0.9, ""))
				reason = "rears: swipe, swipe"
			else:
				reason = "rears: swipe"
	_seq.append(_step("x/rear_land", -1.0, "paw_r", 0.0, "land"))
	a.voice(&"roar", 2.0)
	_next_step()


## Another lion rears at it: it rears too (if it can) and they box — the clinch.
func can_clinch(other: Animal) -> bool:
	return act == Act.NONE and a.state != S.DEAD and a._stagger_t <= 0.0 and a._tumble == Animal.Tumble.NONE \
		and a.grip.on == null and a.grip.held_by.is_empty() and a.stamina.fraction() > 0.3 and a.threat == other


func clinch_with(other: Animal) -> void:
	a.threat = other
	a._set_state(S.ATTACK)
	a._attack = {"clip": "x/rear_up", "windup": 0.55, "damage": 0.8, "hold": 0.9}
	act = Act.REAR
	t = 0.0
	a._windup = 1.0
	_partner = other
	stats.clinches += 1
	var first := "x/rear_swipe_left" if a.rng.randf() < 0.5 else "x/rear_swipe_right"
	_seq = [_step("x/rear_up", -1.0, "paw_r", 0.0, ""),
		_step(first, 0.38, "paw_l" if first.ends_with("left") else "paw_r", 0.8, ""),
		_step("x/rear_land", -1.0, "paw_r", 0.0, "land")]
	reason = "clinch: answers the other lion up on its hind legs"
	_next_step()


func _start_grapple() -> void:
	act = Act.GRAPPLE
	t = 0.0
	a._windup = 1.0
	a._lunge = {}
	stats.grapples += 1
	_seq = [_step("x/grapple_start", 0.36, "jaw", 0.6, "grab")]
	reason = "grapple (%s)" % _why(a._attack)
	a.voice(&"growl", 0.5)
	_next_step()


func _next_step() -> void:
	if _seq.is_empty():
		_end_act(true)
		return
	_sub = _seq.pop_front()
	_sub_t = 0.0
	_live = 0.0
	_landed_sub = false
	lead = String(_sub.lead)
	_play(String(_sub.clip), 0.12)
	_warp_left = 0.35 if act == Act.REAR else 0.8
	_turn_left = deg_to_rad(40.0)
	if _sub.hit >= 0.0:
		a.stamina.on_strike(float(_sub.dmg))
		if a.threat is Animal and is_instance_valid(a.threat):
			(a.threat as Animal).combat.see_strike(a, float(_sub.hit), "")


func _sequence(delta: float) -> void:
	t += delta
	_sub_t += delta
	var foe := a.threat
	if act == Act.REAR and t > REAR_MAX and String(_sub.get("effect", "")) != "land":
		_seq = [_step("x/rear_land", -1.0, "paw_r", 0.0, "land")]   # never long on its hind legs
		_next_step()
		return
	# the blow of this step: live from its hit time for WINDOW s, landing if the leading sphere touches the foe
	var hit := float(_sub.get("hit", -1.0))
	if hit >= 0.0 and _sub_t >= hit and _sub_t - delta < hit:
		_live = WINDOW
	if _live > 0.0:
		_live -= delta
		if not _landed_sub and foe and is_instance_valid(foe) and not _is_dead(foe) and _touch(foe, [lead]):
			_landed_sub = true
			_apply_step(foe)
		elif _live <= 0.0 and not _landed_sub and String(_sub.effect) == "grab":
			# the grab met nothing: it lets go of the attempt and recovers
			reason = "grapple missed"
			_seq = [_step("x/grapple_release", -1.0, "jaw", 0.0, "")]
	if String(_sub.effect) == "hold":
		_hold(delta, foe)
		return
	if _sub_t >= float(_sub.len):
		_next_step()


## The step's blow landed: damage, and what the step does (a shove, a grab that becomes a hold).
func _apply_step(foe: Node3D) -> void:
	var dmg := float(a.def.get("damage", 10.0)) * float(_sub.dmg) * a.combat._fatigue_damage()
	stats.landed += 1
	_last_strike_at = a._uptime
	if foe.is_in_group("player") and foe.has_method("take_hit"):
		foe.take_hit(dmg, a.species, 0.6, a.global_position, a)
		a.tally.landed += 1
		return
	var prev := a._attack
	a._attack = {"clip": String(_sub.clip), "damage": float(_sub.dmg)}
	var ok := a.combat.strike_body(foe, dmg)
	a._attack = prev
	if not ok:
		return
	match String(_sub.effect):
		"shove":
			# both forepaws into its chest with the lion's weight: a lighter foe goes over, a heavier one is pushed
			var dir := foe.global_position - a.global_position
			dir.y = 0.0
			dir = dir.normalized()
			if foe is Animal and _ratio(foe) <= 1.0 and foe.has_method("knock_down"):
				(foe as Animal).knock_down(0.9, a)
			elif foe.has_method("hit_impulse"):
				foe.call("hit_impulse", HitPhysics.species_mass(a.species) * 3.0, dir)
		"grab":
			_grab(foe)


## A grab that landed: jaws in the neck, forelegs over the shoulders — the hold (AnimalGrip carries it with the foe).
func _grab(foe: Node3D) -> void:
	var prev := a._attack
	a._attack = {"clip": "x/grapple_start", "windup": 0.36, "damage": 0.6, "target": "neck", "grip": [1.6, 2.6]}
	if not a.grip.take(foe):
		a._attack = prev
		_seq = [_step("x/grapple_release", -1.0, "jaw", 0.0, "")]
		return
	_seq = [{"clip": "x/grapple_hold", "len": 9.0, "hit": -1.0, "lead": "jaw", "dmg": 0.0, "effect": "hold"}]
	_hold_for = a.rng.randf_range(0.7, 1.2)
	reason = "holds: trying to take it down"


var _hold_for := 1.0


## Holding: after a moment of wrestling it tries the takedown — weight, the foe's footing, breath and wounds, and
## the angle decide; a failed one, or a foe that breaks free, ends in a release.
func _hold(_delta: float, foe: Node3D) -> void:
	if a.grip.on == null or foe == null or not is_instance_valid(foe) or _is_dead(foe):
		if a.grip.on == null:
			stats.holds_broken += 1
			reason = "the hold was broken"
		_seq = [_step("x/grapple_release", -1.0, "jaw", 0.0, "")]
		_next_step()
		return
	if _sub_t < _hold_for:
		return
	var p := takedown_chance(foe)
	if foe is Animal and a.rng.randf() < p:
		_seq = [_step("x/takedown", -1.0, "jaw", 0.0, "takedown")]
		_next_step()
		_takedown_at = 0.45
		reason = "takedown (%.0f%%)" % (p * 100.0)
		return
	# it fought free (or a person: they cannot be borne down this way)
	a.grip.release(false)
	stats.holds_broken += 1
	reason = "takedown failed (%.0f%%): lets go" % (p * 100.0)
	_seq = [_step("x/grapple_release", -1.0, "jaw", 0.0, "")]
	_next_step()


var _takedown_at := -1.0


## How likely the takedown is: its weight against the foe's, the foe's breath and wounds, whether the lion came from
## its side or back, its own breath.
func takedown_chance(foe: Node3D) -> float:
	if not foe is Animal:
		return 0.0
	var fa := foe as Animal
	var ratio := _ratio(fa)
	if ratio > 1.6:
		return 0.0   # not a mammoth or a rhino — not even a bison: those are ridden or left
	var p := 0.45 + 0.35 * (1.0 / ratio - 1.0)
	p += 0.25 * (1.0 - fa.stamina.fraction())
	p += 0.25 * (1.0 - fa.health / maxf(fa.max_health, 1.0))
	if not _facing_me(fa):
		p += 0.15
	if a.stamina.fraction() < 0.35:
		p -= 0.2
	if fa.species == &"lion":
		p -= 0.15   # another lion braces and fights back
	return clampf(p, 0.05, 0.92)


## The animal it bore down: jaws to the throat, held on the ground until it is still (AnimalGrip's ground hold).
func _pin(fa: Animal) -> void:
	var prev := a._attack
	a._attack = {"clip": "attack", "windup": 0.4, "damage": 1.0, "target": "neck", "grip": [3.0, 5.0]}
	if a.grip.take(fa):
		stats.takedowns += 1
		act = Act.NONE
		a._windup = -1.0
		reason = "pinned: jaws on the throat"
	else:
		a._attack = prev


## One frame of the takedown clip: at its moment the foe is wrenched off its feet toward the lion's side and pinned.
func takedown_tick() -> void:
	if act != Act.GRAPPLE or String(_sub.get("effect", "")) != "takedown" or _takedown_at < 0.0 or _sub_t < _takedown_at:
		return
	_takedown_at = -1.0
	var fa := a.grip.on as Animal
	if fa == null or not is_instance_valid(fa):
		return
	a.grip.release(false)
	fa.knock_down(1.8, a)
	_pin(fa)


func _end_act(recover: bool) -> void:
	var was := act
	act = Act.NONE
	height = 0.0
	_vh = Vector3.ZERO
	_vy = 0.0
	_live = 0.0
	_seq = []
	_sub = {}
	land_at = Vector3.INF
	if _partner and is_instance_valid(_partner) and _partner.lion and _partner.lion._partner == a:
		_partner.lion._partner = null
	_partner = null
	if a.is_dead():
		return
	if a.state == S.ATTACK and a.grip.on == null:
		a._windup = -1.0
		a._attack_cd = float(a.def.get("attack_cooldown", 1.8)) * (1.2 if was == Act.POUNCE else 0.8) * a.combat._fatigue_cooldown()
		a._engage_d = a.combat.pick_engage()
		if recover:
			var prey := a.threat is Animal and is_instance_valid(a.threat) and (a.threat as Animal).is_prey()
			a._set_state(S.HUNT_PREY if prey else (S.CHASE if a.threat else S.PATROL))
		_last_strike_at = a._uptime


# ---------------------------------------------------------------- getting out of the way

## A blow or a charge is coming (`by`, landing in `windup` s): a lion that has the breath and sees it would land
## springs aside — away from a charge's line, or back from a swing — instead of the shared little hop.
func see_strike(by: Animal, windup: float, clip: String) -> void:
	if act != Act.NONE or a.state == S.DEAD or a._stagger_t > 0.0 or a._tumble != Animal.Tumble.NONE \
			or a.grip.on != null or not a.grip.held_by.is_empty() or a.stamina.winded() or windup < 0.25:
		return
	if a.state == S.ATTACK and a._windup >= 0.0 and a._windup < windup:
		return   # its own blow lands first
	if clip != "" and AnimalAnatomy.contact_gap(by.combat.strike_landing(clip, AnimalAnatomy.facing_of(by), 0.0, a), a) > 0.5:
		return   # it would miss anyway
	var heavier := _ratio(by)
	var p := 0.25 + 0.3 * clampf((heavier - 0.8) / 3.0, 0.0, 1.0)
	if a.rng.randf() > p:
		return
	_dodge_in = maxf(windup - 0.22, 0.03)
	_dodge_from = by
	_dodge_back = heavier < 1.2 and a.rng.randf() < 0.4


var _dodge_in := -1.0
var _dodge_from: Node3D = null
var _dodge_back := false


func _dodge_tick(delta: float) -> void:
	if _dodge_in < 0.0:
		_charge_check()
		return
	_dodge_in -= delta
	if _dodge_in >= 0.0:
		return
	_dodge_in = -1.0
	if _dodge_from == null or not is_instance_valid(_dodge_from) or act != Act.NONE or a._stagger_t > 0.0:
		return
	_dodge(_dodge_from, _dodge_back)


## A bull, a rhino, a bear coming at it at speed: it gets off the line.
func _charge_check() -> void:
	var foe := a.threat as Animal
	if foe == null or not is_instance_valid(foe) or act != Act.NONE or a.state == S.ATTACK or a._stagger_t > 0.0 \
			or a.grip.on != null or a.stamina.winded() or a._uptime < _dodge_ready:
		return
	if _charging(foe):
		_dodge(foe, false)
		_dodge_ready = a._uptime + 2.0
		reason = "dodges the charge"


var _dodge_ready := 0.0


func _dodge(from: Node3D, back: bool) -> void:
	var away := a.global_position - from.global_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.05 else AnimalAnatomy.facing_of(a) * -1.0
	if back:
		act = Act.HOP_BACK
		_dodge_dir = away
		_play("x/jump_back", 0.06)
		stats.hops += 1
	else:
		act = Act.DODGE
		# to the side with more room off the line it comes on (the side it already leans to)
		var line := AnimalAnatomy.facing_of(from)
		var side := line.cross(Vector3.UP)
		if side.dot(away) < 0.0:
			side = -side
		_dodge_dir = (side * 0.85 + away * 0.25).normalized()
		var right := AnimalAnatomy.facing_of(a).cross(Vector3.UP)
		_play("x/dodge_right" if right.dot(_dodge_dir) > 0.0 else "x/dodge_left", 0.06)
		stats.dodges += 1
	t = 0.0
	a.tally.dodged += 1
	a.stamina.on_dodge()
	if a.state == S.ATTACK:
		a._windup = -1.0
		a._live_t = 0.0


# ---------------------------------------------------------------- moving

## The lion's own movement when it fights; false: the shared movement runs.
func move(delta: float) -> bool:
	match act:
		Act.POUNCE:
			var v := _vh
			if leap == Leap.CROUCH:
				a._speed = move_toward(a._speed, 0.0, 16.0 * delta)
				v = AnimalAnatomy.facing_of(a) * a._speed
			_drive_raw(v, delta)
			return true
		Act.DODGE, Act.HOP_BACK:
			t += delta
			var dur := 0.55 if act == Act.DODGE else 0.6
			var push := 0.0
			if t > 0.06 and t < 0.36:
				push = 5.2 if act == Act.DODGE else 4.4
			_face(a.threat, 6.0, delta)
			_drive_raw(_dodge_dir * push, delta)
			if t >= dur:
				act = Act.NONE
			return true
		Act.REAR, Act.GRAPPLE:
			if a.grip.on != null:
				return false   # the hold carries it (AnimalGrip.hold)
			_warp(delta)
			return true
	if a.state == S.ATTACK and _strike_clip != "" and a._backstep_t <= 0.0 and a.grip.on == null:
		if a._lunge.is_empty() or a.state_time < float(a._lunge.start) or a.state_time > float(a._lunge.end):
			if AnimalLocomotion._fleeing_velocity(a.threat).length() <= 2.5 if a.threat and is_instance_valid(a.threat) else true:
				_warp(delta)
				return true
		return false
	if a.state == S.CHASE and a.threat and is_instance_valid(a.threat) and a._faceoff_t <= 0.0 and a._backstep_t <= 0.0 \
			and a.grip.held_by.is_empty() and a._herd_members().size() <= 1:
		return _circle(delta)
	return false


## Winding up a blow: it turns and steps onto the foe so the blow lands where the foe is — but only so far
## (the move's warp in metres and degrees), never sliding through or snapping round.
func _warp(delta: float) -> void:
	var foe := a.threat
	if foe == null or not is_instance_valid(foe):
		_drive_raw(Vector3.ZERO, delta)
		return
	var to := a.near_spot(foe) - a.global_position
	to.y = 0.0
	var want := atan2(-to.x, -to.z)
	var turn := clampf(angle_difference(a.rotation.y, want), -_turn_left, _turn_left)
	var step := clampf(turn, -6.0 * delta, 6.0 * delta)
	a.rotation.y += step
	_turn_left = maxf(_turn_left - absf(step), 0.0)
	var v := Vector3.ZERO
	var gap := AnimalAnatomy.contact_gap(_lead_pos(), foe)
	if gap > 0.1 and _warp_left > 0.0:
		var sp := minf(gap / 0.15, 4.0)
		var d := minf(sp * delta, _warp_left)
		_warp_left -= d
		v = AnimalAnatomy.facing_of(a) * (d / maxf(delta, 1e-4))
	if not a._lunge.is_empty() and a.state_time >= float(a._lunge.start) and a.state_time <= float(a._lunge.end):
		v = AnimalAnatomy.facing_of(a) * float(a._lunge.speed)
		if gap <= 0.05:
			v = Vector3.ZERO
	_drive_raw(v, delta)


## Between blows: never standing in reach, never the same walk-in-stop-strike loop. It circles crabwise with its
## front turned in (strafe clips), stalks in low when its next blow is ready, rushes from further out, feints, and
## turns the other way round now and then.
func _circle(delta: float) -> bool:
	var foe := a.threat
	var d := a.reach_dist(foe)
	a._engage_d = maxf(a._engage_d, CLOSEST)   # its paws need room: it never means to strike from inside its foe
	var strike_at := minf(a.combat.max_reach(), a._engage_d)
	if d < CLOSEST - 0.4:
		# pressed chest to chest with nothing that fits: it gives ground, facing it, to have room to strike
		_tactic = "give"
		_face(foe, float(a.def.turn) * 1.6, delta)
		a._speed = move_toward(a._speed, -float(a.def.walk) * 1.6, 14.0 * delta)
		_drive_raw(AnimalAnatomy.facing_of(a) * a._speed, delta)
		return true
	if d > 12.0:
		return false   # far: the shared chase (a run) brings it in
	var ready := a._attack_cd <= 0.15 and a._regroup_t <= 0.0
	if _tactic_t <= 0.0:
		_tactic_t = a.rng.randf_range(0.6, 1.4)
		if ready:
			_tactic = "rush" if d > strike_at + 3.0 else "stalk"
		else:
			_tactic = "circle"
			if a.rng.randf() < 0.25:
				_side = -_side   # round the other way
			if d < strike_at + 0.6 and a.rng.randf() < 0.35 and a.stamina.fraction() > 0.35:
				_tactic = "feint"
	var to := foe.global_position - a.global_position
	to.y = 0.0
	var flat := to.normalized() if to.length() > 0.05 else AnimalAnatomy.facing_of(a)
	var walk := float(a.def.walk)
	var dir := flat
	var speed := 0.0
	var ring := strike_at + 1.6
	match _tactic:
		"circle":
			# round its foe, a little in or out to hold the ring; the body faces where it goes, the front turned in
			dir = (flat.cross(Vector3.UP) * -_side + flat * clampf((d - ring) * 0.5, -0.7, 0.7)).normalized()
			speed = walk * 1.5
		"stalk":
			dir = flat
			speed = walk * 1.25
			if d < strike_at * 0.85:
				speed = 0.0   # in reach: set, eyes on it
		"rush":
			dir = flat
			speed = float(a.def.run) * a.stamina.speed_factor()
		"feint":
			dir = flat
			speed = walk * 2.4 if fmod(_tactic_t, 1.0) > 0.5 else -walk * 1.8
	if a.wound_factor() < 1.0:
		speed *= a.wound_factor()
	# turn to where it goes (quick on its feet: a cat wheels fast), then move along its facing
	var face_dir := dir if speed >= 0.0 else flat
	a.rotation.y = rotate_toward(a.rotation.y, atan2(-face_dir.x, -face_dir.z), float(a.def.turn) * 1.6 * delta)
	var f := AnimalAnatomy.facing_of(a)
	var align := clampf(f.dot(dir), 0.3, 1.0) if speed > 0.0 else 1.0
	a._speed = move_toward(a._speed, speed * align, (10.0 if absf(speed) > absf(a._speed) else 14.0) * delta)
	_drive_raw(f * a._speed, delta)
	return true


func _face(n: Node3D, rate: float, delta: float) -> void:
	if n == null or not is_instance_valid(n):
		return
	var to := n.global_position - a.global_position
	to.y = 0.0
	if to.length() > 0.05:
		a.rotation.y = rotate_toward(a.rotation.y, atan2(-to.x, -to.z), rate * delta)


## Moves the body by `v` (m/s, flat) plus any shove, keeping it on the ground (the shared move's tail end).
func _drive_raw(v: Vector3, delta: float) -> void:
	v = _no_overlap(v)
	if absf(a._recoil_v) > 0.01:
		a.rotation.y += a._recoil_v * delta
		a._recoil_v *= exp(-10.0 * delta)
	a._push_v = HitPhysics.brake(a._push_v, HitPhysics.FEET_BRAKE, delta)
	a.velocity.x = v.x + a._push_v.x
	a.velocity.z = v.z + a._push_v.z
	if act != Act.POUNCE and act != Act.DODGE and act != Act.HOP_BACK:
		pass
	elif act == Act.POUNCE:
		a._speed = Vector2(v.x, v.z).length()
	a.move_and_slide()
	if a.world and a._model:
		HitPhysics.align_to_ground(a._model, a, HitPhysics.ground_normal(a.world, a.global_position.x, a.global_position.z), 0.45, delta)
	a._last_pos = a.global_position


## No pushing into the foe: the trunks collide, but the head and chest would pass into a body the capsules do not
## cover; any motion toward the foe is taken off while its jaw or chest is already in it.
func _no_overlap(v: Vector3) -> Vector3:
	var foe := a.threat
	if foe == null or not is_instance_valid(foe) or act == Act.POUNCE and leap == Leap.AIR or a.grip.on != null:
		return v
	var deepest := 0.0
	for k: String in ["jaw", "chest"]:
		if points.has(k):
			deepest = minf(deepest, AnimalAnatomy.contact_gap((points[k] as BoneAttachment3D).global_position, foe) - float(CONTACTS[k][1]))
	if deepest > -0.05:
		return v
	var to := foe.global_position - a.global_position
	to.y = 0.0
	if to.length() < 0.01:
		return v
	to = to.normalized()
	var into := v.dot(to)
	if into > 0.0:
		v -= to * into
	return v - to * clampf(-deepest, 0.0, 0.3) * 2.0   # and eases back out of it


# ---------------------------------------------------------------- contact

## Where its blow touches `n`: the leading hit sphere swept from last frame's position to this frame's (a fast paw
## does not pass through a body between frames), INF if it does not.
func touching(n: Node3D) -> Vector3:
	var keys: Array = [lead]
	for k: String in ["paw_l", "paw_r", "jaw"]:
		if not k in keys:
			keys.append(k)
	for k: String in keys:
		var p := _swept(k, n)
		if p != Vector3.INF:
			return p
	return Vector3.INF


func _touch(n: Node3D, keys: Array) -> bool:
	for k: String in keys:
		if _swept(String(k), n) != Vector3.INF:
			return true
	return false


func _swept(key: String, n: Node3D) -> Vector3:
	if not points.has(key):
		return Vector3.INF
	var cur: Vector3 = (points[key] as BoneAttachment3D).global_position
	var from: Vector3 = _prev.get(key, cur)
	var r := float(CONTACTS[key][1])
	for i in 4:
		var p := from.lerp(cur, float(i + 1) / 4.0)
		if AnimalAnatomy.contact_gap(p, n) <= Animal.STRIKE_TOL + r * 0.5:
			return p
	return Vector3.INF


func _lead_pos() -> Vector3:
	return (points[lead] as BoneAttachment3D).global_position if points.has(lead) else a.nose()


# ---------------------------------------------------------------- being hit

## A blow shook it by `shake` (m/s of shove ÷ its stability) along `dir`: the reaction by force and side. True: the
## lion reacted itself; false: the shared code goes on (bowled right over: the ragdoll).
func react(shake: float, dir: Vector3) -> bool:
	stats.hits_taken += 1
	if act == Act.POUNCE and leap == Leap.AIR:
		return true   # in the air: the arc carries it on (the head still snaps: BeastPosture)
	if shake >= Animal.KNOCK_OVER or a.grip.on != null or not a.grip.held_by.is_empty():
		return false
	var f := AnimalAnatomy.facing_of(a)
	var right := f.cross(Vector3.UP)
	var from_side := right.dot(dir)   # > 0: pushed to its right — struck on its left
	var front := f.dot(dir) < -0.45
	var clip := ""
	var stag := 0.0
	if shake < Animal.STUMBLE:
		# a light blow: the head and neck take it (BeastPosture), a short flinch clip only when it is not striking
		if a.state == S.ATTACK or act != Act.NONE:
			return true
		clip = "x/hit_front" if front else ("x/hit_left" if from_side > 0.0 else "x/hit_right")
		react_clip = clip
		react_t = 0.3
		_play(clip, 0.05)
		return true
	if act != Act.NONE:
		_end_act(false)
	if a._uptime < _steady_until and shake < 2.6:
		shake = minf(shake, HitPhysics.STAGGER_PUSH * 0.9)   # just caught itself: the next blow rocks it, no more (no stun-lock)
	if shake < HitPhysics.STAGGER_PUSH:
		clip = "x/hit_front" if front else ("x/hit_left" if from_side > 0.0 else "x/hit_right")
		stag = 0.4
	elif shake < 2.6:
		clip = "x/heavy_stagger"
		stag = 0.85
	else:
		# off its feet onto its side, then up
		clip = "x/fall_right" if from_side > 0.0 else "x/fall_left"
		stag = 0.8 + 0.5 + 1.1
		_fall_side = 1.0 if from_side > 0.0 else -1.0
		_fall_t = 0.0
		a._pinned_t = maxf(a._pinned_t, stag - 0.6)
		stats.falls += 1
		Sfx.play_animal(a.species, &"fall", a.global_position)
	a._stagger_t = maxf(a._stagger_t, stag)
	_steady_until = a._uptime + stag + 0.9
	a._windup = -1.0
	a._lunge = {}
	a._live_t = 0.0
	if a.state == S.ATTACK:
		a._attack_cd = maxf(a._attack_cd, stag)
	react_clip = clip
	react_t = stag
	_play(clip, 0.05)
	return true


var _fall_side := 0.0
var _steady_until := 0.0
var _fall_t := -1.0


## Getting up after a ragdoll fall: which side it lies on picks the clip (false: no clip, the shared way).
func get_up_clip() -> String:
	var sk := a._skeleton()
	if sk == null or a._anim == null:
		return ""
	var chest := sk.find_bone("Sabrecat_Ribcage_Spn4__030")
	if chest < 0:
		return ""
	var up := (sk.global_transform.basis * sk.get_bone_global_pose(chest).basis).y.normalized()
	var right := AnimalAnatomy.facing_of(a).cross(Vector3.UP)
	return "x/get_up_right" if up.dot(right) < 0.0 else "x/get_up"


# ---------------------------------------------------------------- animation

## Picks the lion's clip this frame; false: the shared animation runs.
func animate() -> bool:
	if a._anim == null:
		return false
	if _fall_t >= 0.0 and react_t > 0.0:
		# fell on its side: the fall, a moment lying, then up
		_fall_t += get_delta()
		if _fall_t > 1.3:
			_play("x/get_up_right" if _fall_side > 0.0 else "x/get_up", 0.08)
		return true
	_fall_t = -1.0
	if react_clip != "" and react_t > 0.0:
		_play(react_clip, 0.05)
		return true
	match act:
		Act.POUNCE:
			return true   # (each phase plays its own clip)
		Act.REAR, Act.GRAPPLE:
			if not _sub.is_empty():
				_play(String(_sub.clip), 0.12)
			takedown_tick()
			return true
		Act.DODGE, Act.HOP_BACK:
			return true
	if a.grip.on != null:
		if a.grip.ground:
			_play("x/ground_pin", 0.2)
		else:
			_play("x/grapple_hold", 0.2)
		return true
	if a.state == S.ATTACK:
		return false
	if a.state == S.CHASE and a.threat and is_instance_valid(a.threat) and a._faceoff_t <= 0.0:
		var walk := float(a.def.walk)
		var sp := absf(a._speed)
		if a._speed < -0.3:
			return false   # backing off: the shared backwards walk
		if sp > walk * 2.6:
			return false   # a run
		if sp < 0.3:
			_play("x/exhausted_idle" if a.stamina.winded() else "x/combat_idle", 0.25)
			return true
		match _tactic:
			"circle":
				_play("x/strafe_left" if _side > 0.0 else "x/strafe_right", 0.25)
			"stalk":
				_play("x/crouch_approach", 0.25)
			_:
				_play("x/combat_walk", 0.25)
		a._anim.speed_scale = clampf(sp / walk, 0.6, 2.2)
		return true
	if a.stamina.winded() and absf(a._speed) < 0.3 and a.state in [S.CHASE, S.HUNT_PREY, S.PATROL, S.IDLE]:
		_play("x/exhausted_idle", 0.3)
		return true
	return false


func _play(clip: String, blend: float) -> void:
	if a._anim == null or not a._anim.has_animation(clip) or a._cur_anim == clip:
		return
	a._cur_anim = clip
	a._anim.speed_scale = 1.0
	a._anim.play(clip, blend)


func get_delta() -> float:
	return a.get_physics_process_delta_time()


# ---------------------------------------------------------------- the body layer

func _drive_body(delta: float) -> void:
	_dodge_tick(delta)
	if body == null:
		return
	var yaw_rate := angle_difference(_yaw_last, a.rotation.y) / maxf(delta, 1e-4)
	_yaw_last = a.rotation.y
	var accel := (a._speed - _speed_last) / maxf(delta, 1e-4)
	_speed_last = a._speed
	var fighting := a.state in [S.CHASE, S.ATTACK, S.HUNT_PREY, S.STALK, S.THREAT] and a.threat != null
	body.yaw_rate = yaw_rate
	body.accel = accel
	body.agitation = 1.0 if fighting else 0.0
	body.air = 1.0 if height > 0.05 else 0.0
	body.reared = 1.0 if act == Act.REAR else 0.0
	body.breath = 1.0 - a.stamina.fraction()
	body.tension = 1.0 if (act == Act.POUNCE and leap == Leap.CROUCH) or (a.state == S.ATTACK and a._windup > 0.0) \
		or _tactic == "stalk" else 0.0


# ---------------------------------------------------------------- reading the foe

static func _mass(n: Node3D) -> float:
	return HitPhysics.species_mass((n as Animal).species) if n is Animal else HitPhysics.HUMAN_MASS


func _ratio(n: Node3D) -> float:
	return _mass(n) / HitPhysics.species_mass(a.species)


## Which side of it the foe is on: + its right, - its left (0 dead ahead).
func _across(n: Node3D) -> float:
	var to := a.near_spot(n) - a.global_position
	to.y = 0.0
	if to.length() < 0.05:
		return 0.0
	return AnimalAnatomy.facing_of(a).cross(Vector3.UP).dot(to.normalized())


func _facing_me(n: Node3D) -> bool:
	var from := a.global_position - n.global_position
	from.y = 0.0
	return from.length() < 0.05 or AnimalAnatomy.facing_of(n).dot(from.normalized()) > 0.4


## Is `n` coming at it hard: running at it, or winding up a heavy charge or leap at it?
func _charging(n: Node3D) -> bool:
	if not n is Animal:
		return false
	var fa := n as Animal
	if fa.threat != a or fa.is_dead():
		return false
	var to := a.global_position - fa.global_position
	to.y = 0.0
	var d := to.length()
	if d > 9.0 or d < 0.5:
		return false
	var v := AnimalLocomotion._fleeing_velocity(fa)
	var closing := v.dot(to / d)
	if closing > 6.0 and HitPhysics.species_mass(fa.species) > HitPhysics.species_mass(a.species) * 1.5:
		return true
	return fa.state == S.ATTACK and fa._windup > 0.15 and fa._attack.has("lunge") and float((fa._attack.lunge as Array)[2]) > 1.5 \
		and HitPhysics.species_mass(fa.species) > HitPhysics.species_mass(a.species) * 1.5


## Dead, for a beast, a person or the player (who has no is_dead()).
static func _is_dead(n: Node3D) -> bool:
	if n == null or not is_instance_valid(n):
		return true
	if n.has_method("is_dead"):
		return bool(n.call("is_dead"))
	return bool(n.get("dead")) if n.get("dead") != null else false
