class_name Animal
extends CharacterBody3D
## Wildlife agent (GDD §6, Phase 3). Perception-driven state machine — no omniscience:
##   sight (range, FOV, line of sight, player visibility), hearing (player noise), smell (wind-dependent).
## Prey:      IDLE/WANDER/GRAZE → ALERT → FLEE (alarms herd) → RECOVER
## Predator:  PATROL → SUSPICIOUS → INVESTIGATE → CHASE → ATTACK (wind-up) → gives up / RETREAT when hurt
##            also HUNT_PREY (deer, if the species hunts), afraid of fire/torches. Territorial ones (bear)
##            engage a player who comes too close. No teleporting, no permanent aggro.
## Defensive: grazes like prey, but warns (THREAT: faces you, stamps) and then charges (CHASE → ATTACK) a player
##            who keeps coming within `charge_range`, or charges at once when hurt; calms down after `give_up` s.
## Herds: followers keep near a leader, graze with their heads down (seeing less) and look up now and then; the
##        herd walks to water to DRINK, beds down to REST at night, and flees together in one direction.
## Predators: packs hunt together; they STALK (slow, low) before the sprint, bite prey repeatedly, then FEED at the
##        kill and guard it; they also come to carcasses left lying around. Wolves circle the player and take turns.

signal died(animal: Animal)

enum State { IDLE, WANDER, GRAZE, ALERT, FLEE, RECOVER, PATROL, SUSPICIOUS, INVESTIGATE, CHASE, ATTACK, HUNT_PREY, DEAD,
	REST, DRINK, FEED, THREAT, STALK,
	FREEZE, FORAGE, AMBUSH, DRAG, RING }  # species habits (world/animal_behavior.gd)
const HERD_RADIUS := 12.0       # followers drift back toward the leader beyond this
const LOOKUP_EVERY := Vector2(4.0, 9.0)  # grazing animals raise their heads every few seconds…
const LOOKUP_TIME := 1.6        # …and scan around for this long
const FEED_TIME := Vector2(70.0, 130.0)
const THREAT_TIME := 2.2        # warning display before a charge
const THINK_INTERVAL := 0.1
const LAYER_CREATURE := 16
# Beast against beast (docs/COMBAT.md "Fights between beasts"): a fight is a run of exchanges, not one blow.
const BEAST_DAMAGE := 0.7       # their blows on each other count for this much…
const BEAST_HIT_CAP := 0.25     # …and none takes more than this share of the victim's health
const STRIKERS := 2             # at most this many of a pack go in on one foe at once; the rest circle, waiting
const STRIKE_TOL := 0.22        # m: a blow lands when its leading part comes this close to the body
const STRIKE_WINDOW := 0.26     # s from the measured instant of the blow that it is live (the swing carries on)
const DODGE_SPEED := 3.6        # m/s of the hop aside from a blow it saw coming (~0.7 m: enough to make it miss)

var species: StringName
var def: Dictionary = {}
var world: ForestWorld
var animal_id := ""
var health := 50.0
var max_health := 50.0
var state: State = State.IDLE
var state_time := 0.0
var awareness := 0.0  # of the player, 0..1
var threat: Node3D = null  # what prey flees from / predator targets
var last_known := Vector3.ZERO
var home := Vector3.ZERO
var herd: Array = []  # other members (prey alarm)
var butchered := false
var killed_by: StringName = &""
var hungry := false
var calm_until := 0.0  # predators won't re-engage the player before this (seconds of uptime)
## Needs, fear, temperament and memory (world/animal_mind.gd).
var mind := AnimalMind.new()
## Species habits (world/animal_behavior.gd).
var behavior := AnimalBehavior.new()
## A prey animal turned at bay: thinks like a defensive one until it breaks off.
var fighting := false
## Damage multiplier for the next blow (a smilodon's leap from cover).
var attack_bonus := 1.0

var _goal := Vector3.ZERO
var _speed := 0.0
var _think_t := 0.0
var _uptime := 0.0
var _attack_cd := 0.0
var _windup := -1.0
## The attack under way: clip, windup, damage multiplier, reach and frontal arc (see _pick_attack).
var _attack: Dictionary = {}
## The attack's forward travel: {start, end, speed, side} in seconds, m/s and degrees (empty: none).
var _lunge: Dictionary = {}
var _step_accum := 0.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
## Obstacle probes are a fan of raycasts. Reused for a short step so a walking herd does not recast them
## on every physics tick (that stacked up to eight times a frame and dropped the game to a few FPS).
var _avoid_t := 0.0
var _avoid_dir := Vector3.ZERO
var _off_heightmap := false
var _model: Node3D
var _anim: AnimationPlayer
var _cur_anim := ""
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var rng := RandomNumberGenerator.new()
var _bleed_t := 0.0
## Shove from a blow or a projectile (m/s, horizontal): braked on the feet, slid off by a carcass (HitPhysics).
var _push_v := Vector3.ZERO
## Staggered by a heavy shove: no steering and no attacking until it has its feet again.
var _stagger_t := 0.0
var _drip_accum := 0.0
var _lookup_t := 0.0     # >0 while a grazing animal has its head up, scanning
var _next_lookup := 0.0
var _flee_dir := Vector3.ZERO  # shared by the herd: everyone runs the same way
var _orbit := 1.0        # pack members circle the player clockwise or anticlockwise
var _feed_until := 0.0
var _carcass: Animal = null
var _bite_anim_t := 0.0
var _posture: BeastPosture  # head low, snarl and flinch layered over the clips
var _backstep_t := 0.0  # >0 while it springs back from a bite or a blow, still facing its target
var _run_t := 0.0  # seconds spent fleeing lately: what tires prey out (recovers slowly at rest)
var _backstep_in := -1.0  # seconds until the spring back starts (the bite's clip lands first)
var _gestured := false  # the alert gesture was made since the state began
var _gesture_at := -100.0
var _halt := false  # the lunge reached its target this frame: stop dead, no braking slide
var _engage_d := INF  # how close it comes before it strikes: the reach of the move it means to use next
var _voice_next: Dictionary = {}  # event -> uptime when this animal may make that sound again
var _call_t := 0.0
var _regroup_t := 0.0  # >0: badly bitten, it falls back to a wider ring before it goes in again
var _dodge_in := -1.0  # seconds until it springs aside from a blow it saw coming
var _dodge_from: Node3D = null
var _dodge_t := 0.0    # >0 while the spring aside carries it
var _dodge_ready := 0.0  # uptime from which it may dodge again
var _bone_idx := {}      # bone name → index (part_pos)
var _queued: Dictionary = {}  # the move it chose to strike with next (_ready_to_strike)
var _last_clip := ""
var _waiting := false  # its pack already has enough teeth on the foe: it circles and waits its turn
var _display_t := 0.0  # >0: the winner's display (roar, horn up) over a beaten rival
## Fight tallies, read by the Beast Arena: blows started, blows that landed, blows dodged.
var tally := {"strikes": 0, "landed": 0, "dodged": 0, "grips": 0}
## Its species' way of fighting (data/animals.json "fight", see "fight styles" below).
var fight: Dictionary = {}
var _faceoff_t := 0.0  # >0: squaring up to a rival before the rush
var _limp_t := 0.0     # >0: bitten in the legs, it limps
var _pinned_t := 0.0   # >0: borne to the ground by a pounce or a slam
var _air := 0.0        # metres off the ground (tossed by horns or a trunk)
var _air_v := 0.0
var _combo_left := 0   # blows still to chain straight after the one that landed


func setup(p_species: StringName, p_world: ForestWorld, pos: Vector3, seed: int, p_id: String = "") -> void:
	species = p_species
	def = ItemDB.get_animal(species)
	fight = def.get("fight", {})
	world = p_world
	animal_id = p_id if p_id != "" else "%s_%d" % [species, seed]
	rng.seed = seed
	max_health = float(def.get("health", 50))
	health = max_health
	home = pos
	position = pos
	_goal = pos
	hungry = rng.randf() < 0.5
	mind.init(def, rng)
	if hungry:
		mind.hunger = maxf(mind.hunger, 0.7)
	behavior.init(self)
	_next_lookup = rng.randf_range(LOOKUP_EVERY.x, LOOKUP_EVERY.y)
	_orbit = -1.0 if rng.randf() < 0.5 else 1.0


func is_predator() -> bool:
	return str(def.get("diet", "prey")) == "predator"


func is_defensive() -> bool:
	return str(def.get("diet", "prey")) == "defensive"


func is_prey() -> bool:
	return str(def.get("diet", "prey")) == "prey"


## Hostile right now (chasing or attacking) — used by the HUD danger cue.
func is_hostile() -> bool:
	return state in [State.CHASE, State.ATTACK] and (not is_prey() or fighting)


func is_dead() -> bool:
	return state == State.DEAD


## Far from the player the body drops out of the simulation. Coming back turns it on again.
func set_live(on: bool) -> void:
	set_physics_process(on)
	visible = on
	if is_dead():
		return
	if on:
		collision_layer = LAYER_CREATURE
		collision_mask = 1 | 32 | LAYER_CREATURE
	else:
		collision_layer = 0
		collision_mask = 0
		velocity = Vector3.ZERO


func _ready() -> void:
	collision_layer = LAYER_CREATURE
	collision_mask = 1 | 32 | LAYER_CREATURE  # 32: doorway slabs that stop creatures and let the player through; bodies block each other
	floor_snap_length = 0.6
	floor_max_angle = deg_to_rad(55.0)
	# only the ground carries it: standing against another beast that moved (a body set where its ragdoll lay) must
	# not hand it that body's speed (a bison took 390 m/s off a cat rising beside it)
	platform_floor_layers = 1
	platform_wall_layers = 0
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	add_to_group("animal")
	var r := float(def.get("radius", 0.35))
	var length := float(def.get("length", 1.3))
	var h := float(def.get("height", 1.2))
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = r
	cap.height = maxf(length, r * 2.0 + 0.1)
	cs.shape = cap
	cs.rotation_degrees = Vector3(90, 0, 0)
	cs.position = Vector3(0, h * 0.6, 0)
	add_child(cs)
	# The body capsule sits at belly height; this small sphere under it is what stands on the ground
	# (without it the animal sank until the capsule touched the terrain — legs buried).
	var feet := CollisionShape3D.new()
	var ball := SphereShape3D.new()
	ball.radius = clampf(r * 0.6, 0.12, 0.5)
	feet.shape = ball
	feet.position = Vector3(0, ball.radius, 0)
	add_child(feet)
	_model = AssetLib.instance(str(def.model))
	# "model_scale": the bought rig at true size (a cave bear stands half again as big as the brown bear it was made as)
	_model.scale *= float(def.get("model_scale", 1.0))
	add_child(_model)
	_fix_materials(_model)
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	_anim = players[0] if not players.is_empty() else null
	if _anim:
		# "alert" is a one-off gesture (a roar, a trunk raised to smell, a bull rearing its head): never looped,
		# see stance()
		for n in ["idle", "walk", "run", "graze"]:
			if _anim.has_animation(n):
				_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	# extra attack clips authored for the bought rigs (tools/gen_animal_attacks.gd): library "x"
	var lib_path := "res://assets/models/animals/AN_%s_attacks.tres" % str(def.model).get_file().get_basename().trim_prefix("SK_")
	if _anim and ResourceLoader.exists(lib_path):
		_anim.add_animation_library(&"x", load(lib_path))
	var skels := _model.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		var bp := BeastPosture.new()
		bp.name = "BeastPosture"
		skels[0].add_child(bp)
		if bp.setup(skels[0]):
			_posture = bp
		else:
			bp.queue_free()
	_set_state(State.PATROL if is_predator() else State.GRAZE)
	_last_pos = global_position
	if not STRIKES.has(species) and _anim and not skels.is_empty():
		BODY[species] = sample_body(self, _anim, skels[0], r)
		STRIKES[species] = sample_strikes(self, _anim, skels[0], def)
		_cur_anim = ""
	var g: Dictionary = BODY.get(species, {})
	if not g.is_empty():
		# the solid body where the rig's trunk is (chest to rump at the height of its back), not a box centred on the
		# node: a rhino's body sits behind its origin, and others bumped into the air in front of its head
		var za := float(g.front) + r * 0.7
		var zb := float(g.rear) - r * 0.7
		cap.height = maxf(zb - za, 0.0) + r * 2.0
		cs.position = Vector3(0, float(g.y), (za + zb) * 0.5)


# ---------------------------------------------------------------- where blows land
# Every attack clip is measured once per species, at the instant its blow lands (its windup): which part leads it
# (the part furthest forward then — teeth, a paw, the trunk, the horns) and where that part is in the animal's own
# frame. A move is chosen by where its blow would land against where the foe's body is, the animal closes to that
# distance, and at the instant of the blow the same part, as the clip has it then, must touch the foe's body: a blow
# that meets air does nothing.

## Parts a blow can lead with (whichever is furthest forward when it lands).
const STRIKE_PARTS := ["snout4", "snout", "jaw", "head", "hand.L", "hand.R", "hoof_f.L", "hoof_f.R"]
## species → {clip: {"bone": name, "at": Vector3 (animal frame at the blow: -Z ahead, +X right)}}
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
		var best := ""
		var best_at := Vector3.ZERO
		var best_fwd := -INF
		for b: String in STRIKE_PARTS:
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
	anim.stop()
	return out


static func _fix_materials(root: Node) -> void:
	# Body: baked PBR coat (albedo/normal/roughness) — used as imported. Fur cards: alpha-tested,
	# two-sided, and they don't cast shadows (dense cards would self-shadow to black).
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if m is BaseMaterial3D and String(m.resource_name).ends_with("_Fur"):
				var d := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
				d.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				d.alpha_scissor_threshold = 0.42
				d.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
				d.cull_mode = BaseMaterial3D.CULL_DISABLED
				d.roughness = 0.85
				mi.set_surface_override_material(s, d)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visibility_range_end = 70.0  # silhouette fuzz only matters up close
				mi.visibility_range_end_margin = 8.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


# ---------------------------------------------------------------- perception

## Stimulus (0..1) the player currently produces for this animal.
func perceive_player(p: Node3D) -> float:
	if p == null or (p.get("dead") == true) or p.get("spectating") == true:
		return 0.0
	var to_p := p.global_position - global_position
	var d := to_p.length()
	var s := 0.0
	var vis: float = p.visibility_factor() if p.has_method("visibility_factor") else 1.0
	var sight := float(def.sight) * vis * _sight_factor()
	if d < sight:
		var fwd := -global_transform.basis.z
		var flat := Vector3(to_p.x, 0, to_p.z).normalized()
		var angle := rad_to_deg(Vector3(fwd.x, 0, fwd.z).normalized().angle_to(flat))
		if angle <= float(def.fov) * 0.5 and _line_of_sight(p.global_position + Vector3.UP * 1.2):
			s = maxf(s, 1.0 - d / sight)
	var noise: float = p.noise_level() if p.has_method("noise_level") else 0.3
	var hear := float(def.hearing) * noise * (0.7 if state == State.REST else 1.0)
	if d < hear:
		s = maxf(s, 0.85 * (1.0 - d / hear))
	if smells(p.global_position):
		s = maxf(s, 0.6 * (1.0 - d / float(def.smell)))
	return s


## Grazing with the head down or bedded down at night, an animal sees much less (sneak up then); while it has its
## head up scanning, it sees a little better than usual.
func _sight_factor() -> float:
	if state == State.REST:
		return 0.45
	if state in [State.GRAZE, State.DRINK, State.FEED]:
		return 1.15 if _lookup_t > 0.0 else 0.55
	return 1.0


## Smell works only downwind: the wind must carry the scent from source to animal.
func smells(source: Vector3) -> bool:
	var d := source.distance_to(global_position)
	if d > float(def.smell):
		return false
	var wind := world.weather.wind_dir if world and world.weather else Vector2(0.8, 0.6)
	var to_me := Vector2(global_position.x - source.x, global_position.z - source.z).normalized()
	return to_me.dot(wind) > 0.5 or d < 4.0


func _line_of_sight(target_pos: Vector3) -> bool:
	# Height samples, not a ray through the 8 km heightmap. A ridge blocks sight; a tree does not.
	if world == null:
		return true
	var from := global_position + Vector3.UP * float(def.get("height", 1.0))
	for i in 4:
		var p := from.lerp(target_pos, float(i + 1) / 5.0)
		if world.height_at(p.x, p.z) > p.y + 0.4:
			return false
	return true


func _player() -> Node3D:
	return world.player as Node3D if world else null


# ---------------------------------------------------------------- damage & death

func take_damage(amount: float, source: Node3D = null, hit_pos: Vector3 = Vector3.INF,
		_weapon: ItemData = null, _heavy: bool = false) -> void:
	if is_dead():
		return
	var skels := _model.find_children("*", "Skeleton3D", true, false) if _model else []
	var bone := BodyRegions.bone_at(skels[0], hit_pos) if hit_pos != Vector3.INF and not skels.is_empty() else ""
	var region: StringName = BodyRegions.region_of_bone(bone) if bone != "" else &"torso"
	var mult := 2.2 if region == &"head" else (0.75 if region != &"torso" else 1.0)
	# beast on beast: worn down blow by blow (the cap holds even on the head), no one-bite kill through the skull
	var duel := source is Animal and not is_prey()
	health -= minf(amount * mult, max_health * BEAST_HIT_CAP) if duel else amount * mult
	if not duel and BodyRegions.is_skull(bone) and amount >= float(def.get("skull", 30.0)):
		health = 0.0  # through the skull: a deer drops to an arrow, a mammoth's skull turns it
	mind.hurt(global_position, source != null and source.is_in_group("player"), _uptime)
	var at := hit_pos if hit_pos != Vector3.INF else global_position + Vector3.UP * float(def.get("height", 1.0)) * 0.6
	Gore.burst(world, at, Vector3.UP, 14)
	_bleed_t = 120.0  # leaves a blood trail for a while (tracking)
	_flinch()
	if _posture and health > 0.0:
		var from := source.global_position if source else at - Vector3.FORWARD
		_posture.hit(at - from, clampf(amount * mult / maxf(max_health * 0.2, 1.0), 0.3, 1.0))
	if _grip_on != null and (amount * mult > max_health * 0.08 or not (source is Animal or source is HumanNPC) \
			or source == _grip_on):
		_release_grip()   # struck hard (or bitten back by what it holds): it lets go
	if health > 0.0 and circles() and held_by.is_empty() and _grip_on == null:
		_backstep_t = 0.3  # springs back out of reach (after the shove, see _physics_work)
		_windup = -1.0
		_lunge = {}
		if source is Animal and amount * mult > max_health * 0.15:
			_regroup_t = rng.randf_range(1.5, 3.0)  # a hard bite: it falls back and circles wide before going in again
	if health <= 0.0:
		die(&"player" if source and source.is_in_group("player") else &"other")
		return
	voice(&"hurt", 1.5)
	if source:
		threat = source
		last_known = source.global_position
	if is_predator():
		if health < max_health * _flee_line():
			calm_until = _uptime + 120.0
			_set_state(State.FLEE)
		elif source and (source.is_in_group("player") or source is HumanNPC or source is Animal):
			awareness = 1.0
			if source is Animal:
				threat = source
				_pack_call(source)   # the pack piles in
			if state not in [State.CHASE, State.ATTACK]:
				_set_state(State.CHASE)   # (a bite does not break a bear's swing: only a stagger does)
			_faceoff_t = 0.0
	elif is_defensive():
		if health < max_health * _flee_line():
			calm_until = _uptime + 120.0
			_set_state(State.FLEE)
		elif source and (source.is_in_group("player") or source is HumanNPC or source is Animal):
			awareness = 1.0
			calm_until = 0.0
			if state not in [State.CHASE, State.ATTACK]:
				_set_state(State.CHASE)
			_faceoff_t = 0.0
	else:
		_alarm_herd(source)
		_set_state(State.FLEE)
	_counter(source)


## A blow's momentum `j` (N·s) along `dir`: shoves the body by its mass, and a hard shove staggers a living one
## (a club knocks a wolf back; a mammoth hardly moves).
func hit_impulse(j: float, dir: Vector3) -> void:
	if _ragdoll:
		_ragdoll.strike(j, dir, global_position + Vector3.UP * float(def.get("height", 1.0)) * 0.5)   # limp: the body takes it
		return
	var dv := HitPhysics.push_velocity(j, dir, HitPhysics.species_mass(species))
	_push_v = (_push_v + dv).limit_length(HitPhysics.MAX_PUSH)
	if not is_dead() and dv.length() > HitPhysics.STAGGER_PUSH:
		_stagger_t = maxf(_stagger_t, clampf(dv.length() * 0.18, 0.2, 0.9))
		_bite_anim_t = 0.0
		if state == State.ATTACK and _windup >= 0.0:
			_windup = -1.0  # the bite or lunge is broken off before it lands
			_lunge = {}
			_attack_cd = maxf(_attack_cd, 0.8)


## It is fighting something other than the player: a person or another beast.
func _fighting_other(p: Node3D) -> bool:
	return threat != null and is_instance_valid(threat) and threat != p and (threat is HumanNPC or threat is Animal)


## In a fight with several, it turns on whoever is on it now: when the one it was after is down, running off
## or further than twice the nearest of those attacking it, that nearest one becomes its foe.
func _retarget() -> void:
	if state == State.ATTACK and _windup >= 0.0:
		return  # not in the middle of a strike
	var cur := threat.global_position.distance_to(global_position) if threat and is_instance_valid(threat) else INF
	if cur < 6.0 and not _foe_out():
		return
	var best: Node3D = null
	var best_d := 9.0
	for n: Node in get_tree().get_nodes_in_group("npc"):
		var h := n as HumanNPC
		if h and not h.is_dead() and h.foe == self:
			var dh := h.global_position.distance_to(global_position)
			if dh < best_d:
				best = h
				best_d = dh
	for n: Node in get_tree().get_nodes_in_group("animal"):
		var a := n as Animal
		if a and a != self and not a.is_dead() and a.threat == self and a.state in [State.CHASE, State.ATTACK]:
			var da := a.global_position.distance_to(global_position)
			if da < best_d:
				best = a
				best_d = da
	if best and (best_d * 2.0 < cur or _foe_out()):
		threat = best
		last_known = best.global_position


## The health it runs at. With its own kind still fighting the same foe beside it, it holds on to half that:
## a wolf in a pack hangs on, a lone wolf runs.
## Locked in a fight: its foe is close and fighting it back (it does not lose interest mid-fight).
func _locked() -> bool:
	if threat == null or not is_instance_valid(threat) or threat.global_position.distance_to(global_position) > 15.0:
		return false
	if threat is Animal:
		var a := threat as Animal
		return not a.is_dead() and a.threat == self and a.state in [State.CHASE, State.ATTACK, State.THREAT]
	if threat is HumanNPC:
		return not (threat as HumanNPC).is_dead() and (threat as HumanNPC).foe == self
	return false


func _flee_line() -> float:
	var line := float(def.get("flee_health", 0.4 if is_predator() else 0.25))
	if threat and is_instance_valid(threat):
		for m: Animal in _herd_members():
			if m != self and not m.is_dead() and m.threat == threat and m.state in [State.CHASE, State.ATTACK]:
				return line * 0.5
	return line


## Its foe is beaten: down, or running from it.
func _foe_out() -> bool:
	return _foe_down() or (threat is Animal and is_instance_valid(threat)
		and (threat as Animal).state in [State.FLEE, State.RECOVER])


## Whether it may go in now: no more than STRIKERS of its pack are going in on the foe at once (one in front to
## hold its eye, one at its flank), the rest circle and wait their turn.
func _may_strike() -> bool:
	if threat == null or not is_instance_valid(threat):
		return true
	var n := 0
	for m: Animal in _herd_members():
		if m == self or m.is_dead() or m.threat != threat:
			continue
		if m.state == State.ATTACK or (m.state == State.CHASE and not m._waiting and m._regroup_t <= 0.0
				and m._attack_cd <= 0.0 and m.global_position.distance_to(threat.global_position) < m._engage_d + 2.0):
			n += 1
	return n < STRIKERS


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


static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## How far point `p` is from touching `n` (<= 0: it touches): its trunk, its head and neck, or its legs (a low
## capsule under the trunk: a wolf at a mammoth's hocks).
static func contact_gap(p: Vector3, n: Node3D) -> float:
	var b := body_of(n)
	var r := float(b[2])
	var g := _seg_dist(p, b[0], b[1]) - r
	if n is Animal:
		var an := n as Animal
		var h := an.part_pos("head")
		if h != Vector3.INF:
			g = minf(g, _seg_dist(p, h, (b[0] as Vector3).lerp(h, 0.5)) - r * 0.55)
		var low_a: Vector3 = b[0]
		var low_b: Vector3 = b[1]
		low_a.y = an.global_position.y + float(BODY.get(an.species, {}).get("y", 1.0)) * 0.35
		low_b.y = low_a.y
		g = minf(g, _seg_dist(p, low_a, low_b) - r * 0.6)
	return g


## A bone's live position (world), INF when the rig has no such bone.
func part_pos(bone: String) -> Vector3:
	var sk := _skeleton()
	if sk == null or bone == "":
		return Vector3.INF
	var bi: int = _bone_idx.get(bone, -2)
	if bi == -2:
		bi = sk.find_bone(bone)
		_bone_idx[bone] = bi
	return sk.global_transform * sk.get_bone_global_pose(bi).origin if bi >= 0 else Vector3.INF


## Where the blow of `clip` lands if it struck now facing `f`, the move carrying it on up to `lunge` m to close the
## gap (the snout, paw or trunk, from the clip as measured).
func strike_landing(clip: String, f: Vector3, lunge: float, target: Node3D) -> Vector3:
	var e: Dictionary = STRIKES.get(species, {}).get(clip, {})
	var at: Vector3 = e.get("at", Vector3(0, float(def.get("height", 1.0)) * 0.6, -float(def.get("length", 1.2)) * 0.5))
	var right := f.cross(Vector3.UP)
	var p := global_position + right * at.x + Vector3.UP * at.y + f * (-at.z)
	if lunge > 0.0 and target:
		p += f * clampf(contact_gap(p, target) - 0.05, 0.0, lunge)
	return p


## The tip of its snout (where its teeth, horns or trunk are).
func nose() -> Vector3:
	var g: Dictionary = BODY.get(species, {})
	if g.has("nose"):
		return global_position + facing_of(self) * -float(g.nose) + Vector3.UP * float(g.nose_y)
	return global_position + facing_of(self) * float(def.get("length", 1.2)) * 0.5 \
		+ Vector3.UP * float(def.get("height", 1.0)) * 0.6


## The point on `n`'s trunk nearest to it (flat, at its own height).
func near_spot(n: Node3D) -> Vector3:
	var b := body_of(n)
	var a: Vector3 = b[0]
	var e: Vector3 = b[1]
	a.y = global_position.y
	e.y = global_position.y
	var ab := e - a
	var t := clampf((global_position - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return a + ab * t


static func _body_r(n: Node3D) -> float:
	return float((n as Animal).def.get("radius", 0.4)) if n is Animal else 0.3


## Gap (m) from its snout to `n`'s body.
func nose_gap(n: Node3D) -> float:
	if n == null or not is_instance_valid(n):
		return INF
	return maxf(contact_gap(nose(), n), 0.0)


## How far `n` is: from its centre to the nearest part of the other's trunk, in the centre-to-centre terms of a
## man-sized target (to a man it is the plain distance), whichever way it faces.
func reach_dist(n: Node3D) -> float:
	if n == null or not is_instance_valid(n):
		return INF
	var to := near_spot(n) - global_position
	return Vector2(to.x, to.z).length() + 0.3 - _body_r(n)


## Which way a body faces, flat (animals face -Z, people +Z).
static func facing_of(n: Node3D) -> Vector3:
	var f := n.global_transform.basis.z if n is HumanNPC else -n.global_transform.basis.z
	f.y = 0.0
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


## A blow is coming (`by` started `clip`, landing in `windup` s). A wolf or a cat that sees it would land on it may
## spring aside just before — a short hop, not a teleport, and not again straight after.
func see_strike(by: Animal, windup: float, clip: String = "") -> void:
	var agile := float(fight.get("dodge", 0.0))
	if agile <= 0.0 or is_dead() or _stagger_t > 0.0 or _dodge_in >= 0.0 or windup < 0.3 \
			or (state == State.ATTACK and _windup >= 0.0) or _uptime < _dodge_ready:
		return
	if clip != "" and contact_gap(by.strike_landing(clip, facing_of(by), 0.0, self), self) > 0.4:
		return   # it would miss anyway: no need
	var heavier := HitPhysics.species_mass(by.species) / HitPhysics.species_mass(species)
	if rng.randf() < agile * (0.08 + 0.17 * clampf((heavier - 0.8) / 4.0, 0.0, 1.0)):
		_dodge_in = maxf(windup - 0.2, 0.05)
		_dodge_from = by
		_dodge_ready = _uptime + 3.0


## The rival broke and ran and nobody else is on it: it lets it go with a display (roar, horn thrown up) and
## settles down.
func _won() -> void:
	threat = null
	_waiting = false
	calm_until = _uptime + 25.0
	_display_t = 2.5
	_gestured = false
	voice(&"roar" if species in [&"lion", &"bear", &"smilodon"] else (&"stamp" if is_defensive() else &"growl"), 2.0)
	_set_state(State.IDLE if is_predator() else State.ALERT)


func _foe_down() -> bool:
	if threat is HumanNPC:
		return (threat as HumanNPC).is_dead()
	if threat is Animal:
		return (threat as Animal).is_dead()
	return false


## The weight behind a strike (N·s): the animal's own mass coming in at a lunge's speed, so a bear's swat throws a
## wolf aside and a wolf's bite barely rocks a bear (HitPhysics turns it into a shove by the victim's mass).
func _strike_momentum() -> float:
	return HitPhysics.species_mass(species) * 1.6 * float(_attack.get("damage", 1.0))


## Another beast it will not suffer near it: a predator of another kind (wolves and a cat, a bear and wolves)
## within its own fighting distance, alive and not already fleeing. Herbivores face predators down instead
## (_think_defensive).
func _find_rival() -> Animal:
	var near := float(def.get("rival_range", 9.0))
	var best: Animal = null
	var best_d := near
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if a == self or a.is_dead() or a.species == species or not a.is_predator() or a.state == State.FLEE:
			continue
		var d := a.global_position.distance_to(global_position)
		if d < best_d and (d < 5.0 or _line_of_sight(a.global_position + Vector3.UP * 0.6)):
			best = a
			best_d = d
	return best


## Squares up to a rival: it and its pack go for it, and the rival turns to fight (unless it is outmatched and
## runs: a lone wolf before a bear).
func _challenge(rival: Animal) -> void:
	square_up(rival)
	_pack_call(rival)
	if rival.state in [State.CHASE, State.ATTACK] and rival.threat == self:
		return
	var mine := HitPhysics.species_mass(species) * maxf(_herd_members().size(), 1)
	var theirs := HitPhysics.species_mass(rival.species)
	if theirs * 3.0 < mine and rival.health < rival.max_health:
		rival.threat = self
		rival.last_known = global_position
		rival._set_state(State.FLEE)
	else:
		rival.square_up(self)
		rival._pack_call(self)


# ---------------------------------------------------------------- the grip
# A bite that takes hold (moves with "grip": [min s, max s]): the jaws stay locked on the spot they took, and the
# biter hangs on — dragged and swung round with the body under it, worrying it (the clip held at the bite, the head
# shaking) and tearing a little every half second. The two bodies stop shoving each other apart while it holds. It
# lets go when its time is up, when it is struck hard, thrown or knocked off its feet, or the body under it falls
# or dies. A held beast is slowed by the weight on it (a wolf on a bear's flank, a cat on a bison's neck) and does
# not spring away: it turns on whoever holds it.

const GRIP_TICK := 0.5    # s between tears
const GRIP_TEAR := 0.22   # each tear: this × the bite's damage
const GRIP_SHAKE := 0.05  # s either side of the bite the held clip swings through (worrying the hold)

var _live_t := 0.0             # >0: its blow is live (STRIKE_WINDOW)
var _live_on: Node3D = null
var _live_dmg := 0.0
var _live_hit: Array[Node3D] = []
var _grip_on: Node3D = null
var _grip_t := 0.0
var _grip_spot := Vector3.ZERO  # the bite, in the frame of the body it holds
var _grip_at := Vector3.ZERO    # where it stands, in that frame
var _grip_yaw := 0.0            # which way it faces, against that body
var _grip_tick := 0.0
var _grip_age := 0.0
## Beasts hanging on it now.
var held_by: Array[Animal] = []


## Takes hold of `victim` with the blow that just landed, if the move grips. false: no hold.
func _grip(victim: Node3D) -> bool:
	var g: Array = _attack.get("grip", [])
	if g.size() < 2 or _grip_on != null or not is_instance_valid(victim) or victim.call("is_dead"):
		return false
	if victim is Animal:
		var va := victim as Animal
		if va._grip_on == self or va._tumble != Tumble.NONE or va._ragdoll != null or va._air > 0.05:
			return false   # (jaws locked on each other: one holds, not both; a body in the air or down is mauled)
	elif not (victim is HumanNPC):
		return false
	_grip_on = victim
	_grip_t = rng.randf_range(float(g[0]), float(g[1]))
	var inv := victim.global_transform.affine_inverse()
	var jaws := strike_point()
	var sunk := -contact_gap(jaws, victim)   # the run-in may have carried the jaws inside the body: back out to its skin
	var stand := global_position - facing_of(self) * clampf(sunk, 0.0, 0.8)
	_grip_spot = inv * (jaws - facing_of(self) * clampf(sunk, 0.0, 0.8))
	_grip_at = inv * stand
	_grip_yaw = wrapf(rotation.y - victim.rotation.y, -PI, PI)
	_grip_tick = GRIP_TICK * 0.6
	_grip_age = 0.0
	add_collision_exception_with(victim)
	victim.add_collision_exception_with(self)
	if victim is Animal:
		var held := victim as Animal
		held.held_by.append(self)
		held._backstep_t = 0.0   # held: it cannot spring away
		held._backstep_in = -1.0
	_backstep_in = -1.0
	_backstep_t = 0.0
	_combo_left = 0
	_lunge = {}
	_speed = 0.0
	_push_v = Vector3.ZERO
	tally.grips += 1
	voice(&"growl", 1.0)
	return true


## Lets go (`spring`: a wolf or a cat springs back out of reach as it does).
func _release_grip(spring := true) -> void:
	var v := _grip_on
	_grip_on = null
	_grip_t = 0.0
	if is_instance_valid(v):
		_apart[v] = 0.0   # the bodies part when they are clear (_update_apart), not with a jolt now
		if v is Animal:
			(v as Animal).held_by.erase(self)
	if _anim:
		_anim.speed_scale = 1.0
	_cur_anim = ""
	if spring and not is_dead() and circles() and _stagger_t <= 0.0:
		_backstep_t = 0.35
		_engage_d = _pick_engage()


## Hanging on: kept on the bite as the body under it moves and turns, worrying it and tearing. false: not holding.
func _hold_grip(delta: float) -> bool:
	var v := _grip_on
	if v == null:
		return false
	var lost: bool = not is_instance_valid(v) or v.call("is_dead") or is_dead() or state != State.ATTACK \
		or _stagger_t > 0.0 or _tumble != Tumble.NONE
	if not lost and v is Animal:
		var va := v as Animal
		lost = va._tumble != Tumble.NONE or va._ragdoll != null or va._air > 0.05
	_grip_t -= delta
	if lost or _grip_t <= 0.0:
		_release_grip()
		return false
	var want := v.global_transform * _grip_at
	var to := want - global_position
	to.y = 0.0
	if to.length() > 2.5:   # torn loose
		_release_grip()
		return false
	rotation.y = lerp_angle(rotation.y, v.rotation.y + _grip_yaw, 1.0 - exp(-14.0 * delta))
	var vel := to / maxf(delta, 0.001)
	if _grip_age > 0.2 and vel.length() > 10.0:
		# the body under it wheeled or lunged harder than it can hang on: shaken off, carried on a little
		_release_grip()
		_push_v = vel.limit_length(4.0)
		return false
	vel = vel.limit_length(10.0)
	velocity.x = vel.x
	velocity.z = vel.z
	_speed = 0.0
	_push_v = Vector3.ZERO
	move_and_slide()
	_grip_age += delta
	_grip_tick -= delta
	if _grip_tick <= 0.0:
		_grip_tick = GRIP_TICK * rng.randf_range(0.8, 1.25)
		var spot := v.global_transform * _grip_spot
		var dmg := float(def.damage) * float(_attack.get("damage", 1.0)) * GRIP_TEAR
		if _posture:
			_posture.hit(Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-0.3, 0.3)), 0.45)   # a wrench of the head
		if v is Animal:
			var va2 := v as Animal
			if not va2.is_prey():
				dmg = minf(dmg * BEAST_DAMAGE, va2.max_health * BEAST_HIT_CAP * 0.5)
			va2.take_damage(dmg, self, spot)
		elif v is HumanNPC:
			(v as HumanNPC).take_damage(dmg, self, spot)
	return true


## Held in the bite: the clip stays on the instant its jaws met the body, swinging a little either side.
func _animate_grip() -> void:
	var clip := String(_attack.get("clip", "attack"))
	if not _anim.has_animation(clip):
		return
	if _cur_anim != clip:
		_play(clip, false)
	var at := float(_attack.get("windup", 0.4)) + GRIP_SHAKE * sin(_grip_age * 17.0) * minf(_grip_age * 4.0, 1.0)
	_anim.speed_scale = 0.0
	_anim.seek(clampf(at, 0.0, _anim.get_animation(clip).length), true)


## Bodies it stands inside of (getting up where it fell, letting go of a hold): they pass through each other until
## they are clear, instead of the physics prising them apart in one frame (a bison jumped 3.7 m off a cat rising
## under it). other → seconds it has been kept apart.
var _apart: Dictionary = {}


func _keep_apart(other: Node3D) -> void:
	if other == self or not is_instance_valid(other) or not other is CollisionObject3D:
		return
	add_collision_exception_with(other)
	(other as CollisionObject3D).add_collision_exception_with(self)
	_apart[other] = 0.0


## Starts keeping apart from every body its own overlaps (on getting up).
func _unpile() -> void:
	for group: StringName in [&"animal", &"npc"]:
		for n: Node in get_tree().get_nodes_in_group(group):
			if n != self and n is Node3D and not n.call("is_dead") and not _clear_of(n as Node3D):
				_keep_apart(n as Node3D)


func _clear_of(n: Node3D) -> bool:
	var other_len := float((n as Animal).def.get("length", 1.2)) if n is Animal else 0.5
	var other_r := _body_r(n)
	var to := n.global_position - global_position
	# (the capsules sit off the body's origin: half lengths and both radii is clear whichever way they lie)
	return Vector2(to.x, to.z).length() > (float(def.get("length", 1.2)) + other_len) * 0.5 \
		+ float(def.get("radius", 0.4)) + other_r + 0.1


func _update_apart(delta: float) -> void:
	for n: Node3D in _apart.keys():
		_apart[n] = float(_apart[n]) + delta
		if not is_instance_valid(n):
			_apart.erase(n)
		elif n == _grip_on:
			continue
		elif _clear_of(n):
			remove_collision_exception_with(n)
			(n as CollisionObject3D).remove_collision_exception_with(self)
			_apart.erase(n)


## Held in a bite: after a moment it wheels on the one holding it — a swat, a bite back, a hook of the horns. A blow
## from it that lands breaks the hold (take_damage).
func _answer_hold() -> void:
	if held_by.is_empty() or is_prey() or is_dead() or state == State.ATTACK or _grip_on != null \
			or _stagger_t > 0.0 or _tumble != Tumble.NONE:
		return
	var g: Animal = held_by[0]
	if not is_instance_valid(g) or g._grip_on != self or g._grip_age < 0.35 or _attack_cd > 0.3:
		return
	threat = g
	last_known = g.global_position
	_faceoff_t = 0.0
	_regroup_t = 0.0
	_backstep_t = 0.0
	_waiting = false
	_set_state(State.ATTACK)


## How much the beasts hanging on it hold it back (1: free).
func _held_drag() -> float:
	if held_by.is_empty():
		return 1.0
	var weight_on := 0.0
	for a in held_by.duplicate():
		if not is_instance_valid(a) or a._grip_on != self:
			held_by.erase(a)
			continue
		weight_on += HitPhysics.species_mass(a.species)
	return clampf(1.0 - 1.5 * weight_on / HitPhysics.species_mass(species), 0.25, 1.0)


# ---------------------------------------------------------------- fight styles
# Each species fights its own way (data/animals.json "fight" and per-move keys; docs/COMBAT.md):
#   fight.faceoff s   rivals square up first: a display, then pacing side by side, eyes locked, before the rush
#   fight.dodge x     springs aside from a blow it sees coming (wolves, cats)
#   fight.combo p     after a blow lands it may chain the next one straight away (cats, bear) — moves "combo": true
#   fight.counter p   a blow from beside or behind is answered at once with a swat or a hook (bear, the big grazers)
#   move.pin s        a pounce or slam bears a foe no heavier than ~1.3× itself to the ground for s seconds;
#                     moves "when": "down" (the killing bite, the maul) are what it uses on a foe that is down
#   move.toss m/s     horns or a trunk throw a foe much lighter than itself up and away
#   move.cripple s    a bite at the legs: the foe limps (slower) for s seconds
#   move.sweep        hits every foe within its reach and arc (a trunk, a bear's slam)
#   move.when         "down" | "flank" | "far": a move it prefers in that situation (and rarely uses otherwise)

## Turns to fight `foe`: a rival beast is faced off first (its species' "faceoff"), anything else gets the rush.
func square_up(foe: Node3D) -> void:
	threat = foe
	last_known = foe.global_position
	awareness = 1.0
	calm_until = 0.0
	_set_state(State.CHASE)
	_faceoff_t = float(fight.get("faceoff", 0.0)) * rng.randf_range(0.8, 1.3) if foe is Animal else 0.0


## How much it wants move `m` right now (its weight, bent by the situation).
func _move_weight(m: Dictionary) -> float:
	var w := float(m.get("weight", 1.0))
	match String(m.get("when", "")):
		"down":
			w *= 6.0 if _foe_is_down() else 0.15
		"flank":
			w *= 3.0 if _at_flank() else 0.5
		"far":
			var d := reach_dist(threat) if threat and is_instance_valid(threat) else 0.0
			w *= 3.0 if d > 3.0 else 0.4
	if _combo_left > 0:
		w *= 5.0 if m.get("combo", false) else 0.3
	return w


## Its foe is off its feet (pinned, tossed, staggered): time for the maul.
func _foe_is_down() -> bool:
	if threat is Animal and is_instance_valid(threat):
		return (threat as Animal)._pinned_t > 0.0 or (threat as Animal)._air > 0.05
	if threat is HumanNPC and is_instance_valid(threat):
		return (threat as HumanNPC)._stagger_t > 0.3
	return false


## It stands at its foe's side or behind it (out of the line of its head).
func _at_flank() -> bool:
	if threat == null or not is_instance_valid(threat):
		return false
	var from := global_position - threat.global_position
	from.y = 0.0
	return from.length() > 0.01 and facing_of(threat).dot(from.normalized()) < 0.25


## What a landed blow does beyond the damage: pin, toss, cripple, and whether it chains straight into the next.
func _on_landed(victim: Node3D) -> void:
	if not is_instance_valid(victim) or victim.call("is_dead"):
		_combo_left = 0
		return
	var mine := HitPhysics.species_mass(species)
	var theirs := HitPhysics.species_mass((victim as Animal).species) if victim is Animal else HitPhysics.HUMAN_MASS
	var pin := float(_attack.get("pin", 0.0))
	if pin > 0.0 and theirs < mine * 1.3 and victim.has_method("knock_down"):
		victim.call("knock_down", pin * clampf(mine / theirs, 0.6, 1.4), self)
		_attack_cd = minf(_attack_cd, 0.3)   # and straight onto it
		_backstep_in = -1.0
		_backstep_t = 0.0
		_engage_d = minf(_engage_d, 1.6)
	var toss := float(_attack.get("toss", 0.0))
	if toss > 0.0 and theirs < mine * 0.6 and victim.has_method("toss"):
		victim.call("toss", toss * clampf(1.0 - theirs / mine, 0.35, 1.0))
	var cripple := float(_attack.get("cripple", 0.0))
	if cripple > 0.0 and victim is Animal:
		(victim as Animal)._limp_t = maxf((victim as Animal)._limp_t, cripple)
	if _combo_left > 0:
		_combo_left -= 1
	elif rng.randf() < float(fight.get("combo", 0.0)):
		_combo_left = int(fight.get("combo_len", 1))
	if _combo_left > 0:
		_attack_cd = minf(_attack_cd, 0.12)   # the next blow follows at once, no stepping back
		_backstep_in = -1.0
		_backstep_t = 0.0


## A blow from `source` at its side or back: a bear or a bull may wheel round on it at once.
func _counter(source: Node3D) -> void:
	var p := float(fight.get("counter", 0.0))
	if p <= 0.0 or is_dead() or source == null or not is_instance_valid(source) or source.is_in_group("player") \
			or _stagger_t > 0.0 or state != State.CHASE or (state == State.ATTACK and _windup >= 0.0):
		return
	if source.global_position.distance_to(global_position) > _reach() + 0.5 or rng.randf() > p:
		return
	threat = source
	_faceoff_t = 0.0
	_attack_cd = 0.0
	_set_state(State.ATTACK)


## Borne to the ground by a pounce or a slam: off its feet for `seconds` — the body goes down under physics where
## the blow drove it, and gets up out of the pose it fell in.
func knock_down(seconds: float, by: Node3D = null) -> void:
	if is_dead():
		return
	stagger(seconds)
	_pinned_t = seconds
	_dodge_in = -1.0
	_regroup_t = 0.0
	if _posture and by:
		_posture.hit(global_position - by.global_position, 1.0)
	var away := Vector3.ZERO
	if by:
		away = global_position - by.global_position
		away.y = 0.0
		away = away.normalized() * 2.2 + Vector3.UP * 0.6   # borne over backwards, off its feet
	if not _ragdoll_fall(_push_v + away, maxf(seconds, 0.9), 2.5):
		_fall(0.45, maxf(seconds - 0.45, 0.4))   # (a rig without joints: it collapses on its clip)
	voice(&"hurt", 0.5)


## Thrown up by horns or a trunk: `vy` m/s upward, landing where the shove carried it — limp in the air, turning
## over, and coming down however it lands, not on its feet.
func toss(vy: float) -> void:
	if is_dead() or _air > 0.0 or _ragdoll:
		return
	_bite_anim_t = 0.0
	_windup = -1.0
	_lunge = {}
	var up := clampf(vy, 0.0, 7.0)
	var flight := 2.0 * up / _gravity
	if _ragdoll_fall(_push_v + Vector3.UP * up, flight + rng.randf_range(0.9, 1.5), up * 1.4):
		voice(&"hurt", 0.5)
		return
	# a rig without joints (bison, rhino): a scripted arc, a cartwheel and its death clip for the fall
	_air_v = up
	_air = 0.01
	_spin = TAU * maxf(roundf(flight * 1.1), 1.0) if _air_v > 3.5 else 0.0
	_spin_side = 1.0 if rng.randf() < 0.5 else -1.0
	_air_time = 0.0
	_air_total = maxf(flight, 0.05)
	_fall(flight + 0.25, rng.randf_range(0.8, 1.4))
	_tumble = Tumble.FLYING
	voice(&"hurt", 0.5)


# ---------------------------------------------------------------- falls
# Thrown or borne down it does not land on its feet. With a jointed rig the body goes limp (a ragdoll: physical
# bones on cone joints, core/ragdoll.gd Ragdoll.beast_spec) carrying the blow's momentum and spin; it lies where it
# came to rest (_pinned_t: the others go for the maul), then the body is stood where the ragdoll lies, turned along
# its spine, and a held copy of the lying pose (core/pose_hold.gd) fades into its getting-up clip — it rises out of
# the very pose it fell in. Rigs without joints (bison, rhino) fall on their death clip, cartwheeling in the air.

enum Tumble { NONE, FLYING, DOWN, RISING, LIMP }
var _tumble := Tumble.NONE
var _tumble_t := 0.0  # DOWN / LIMP: seconds still to lie; RISING: seconds still getting up
var _lie_for := 0.0
var _spin := 0.0
var _spin_side := 1.0
var _air_time := 0.0
var _air_total := 0.0
var _flinch_tw: Tween
var _ragdoll: Ragdoll = null
var _rag_spec: Array = []
var _hold: PoseHold = null
var _skel_cache: Skeleton3D = null
var _rag_t := 0.0  # seconds a dead body has been limp


func _skeleton() -> Skeleton3D:
	if _skel_cache == null and _model:
		var found := _model.find_children("*", "Skeleton3D", true, false)
		_skel_cache = found[0] if not found.is_empty() else null
	return _skel_cache


## Goes limp, carried by `v` (m/s) and turning over at `spin` rad/s about its long axis; lies at least `down` s.
## False for a rig that cannot be made a ragdoll.
func _ragdoll_fall(v: Vector3, down: float, spin: float) -> bool:
	var sk := _skeleton()
	if sk == null or world == null:
		return false
	if _rag_spec.is_empty():
		_rag_spec = Ragdoll.beast_spec(sk, HitPhysics.species_mass(species), float(def.get("radius", 0.4)))
		if _rag_spec.is_empty():
			_rag_spec = [null]   # remembered: this rig has no joints
	if _rag_spec[0] == null:
		return false
	_end_hold()
	if _flinch_tw and _flinch_tw.is_valid():
		_flinch_tw.kill()
	if _ragdoll == null:
		_ragdoll = Ragdoll.go_limp(sk, _rag_spec, PackedStringArray(), v)
		var axis := facing_of(self) * (1.0 if rng.randf() < 0.5 else -1.0)
		for b in _ragdoll.bones:
			b.angular_velocity = axis * spin
	else:
		for b in _ragdoll.bones:
			b.linear_velocity += v
	_tumble = Tumble.LIMP
	_tumble_t = down
	_stagger_t = maxf(_stagger_t, 0.1)
	_pinned_t = maxf(_pinned_t, down)
	_push_v = Vector3.ZERO
	_speed = 0.0
	collision_layer = 0   # the empty body stays behind: nothing should bump into it
	if _posture:
		_posture.active = false
	return true


## Ends the ragdoll and moves the body to where it lies (turned along its spine), the pose kept exactly in place.
func _settle_body() -> void:
	var sk := _skeleton()
	var pel := _ragdoll.pelvis_position()
	var fwd := _ragdoll_forward()
	var old_xf := sk.global_transform
	_ragdoll.freeze()   # the pose it came to rest in, kept on the skeleton
	_ragdoll = null
	var ground := world.height_at(pel.x, pel.z) if _off_heightmap else global_position.y
	global_position = Vector3(pel.x, ground, pel.z)
	rotation.y = atan2(-fwd.x, -fwd.z)
	if _model:
		_model.position = Vector3.ZERO
		_model.basis = Basis().scaled(_model.basis.get_scale())
	# the skeleton moved with the body: the root bones take the difference, so the lying pose stays where it lies
	var new_xf := sk.global_transform
	for i in sk.get_bone_count():
		if sk.get_bone_parent(i) == -1:
			var local := new_xf.affine_inverse() * old_xf * sk.get_bone_pose(i)
			sk.set_bone_pose_position(i, local.origin)
			sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())


## The dead body has come to rest: it stays as it lies (the clips no longer move it).
func _lay_corpse() -> void:
	_settle_body()
	_tumble = Tumble.NONE
	if _anim:
		_anim.stop(true)
		_anim.active = false
	var sk := _skeleton()
	_hold = PoseHold.new()
	_hold.name = "CorpsePose"
	sk.add_child(_hold)
	_hold.capture(sk)


## Stands up out of the ragdoll: the body is set where the ragdoll lies, turned along its spine, and the lying pose
## is held and faded into the getting-up clip.
func _get_up() -> void:
	var sk := _skeleton()
	_settle_body()
	_hold = PoseHold.new()
	_hold.name = "GetUpBlend"
	sk.add_child(_hold)
	_hold.capture(sk)
	_hold.influence = 1.0
	var length := _anim.get_animation("death").length if _anim and _anim.has_animation("death") else 1.0
	var rise := clampf(length / 1.6, 0.6, 1.4)
	create_tween().tween_property(_hold, "influence", 0.0, rise * 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if _anim and _anim.has_animation("death"):
		_anim.play("death", 0.0, -1.6, true)   # its fall, backwards: legs gathered under it, up
		_anim.speed_scale = 1.0
	_cur_anim = "death_up"
	_tumble = Tumble.RISING
	_tumble_t = rise
	collision_layer = LAYER_CREATURE
	_unpile()
	if _posture:
		_posture.active = true


## Which way the lying body points (pelvis toward the chest), flat.
func _ragdoll_forward() -> Vector3:
	var pel := _ragdoll.pelvis_position()
	var front := pel
	for b in _ragdoll.bones:
		if b.bone_name == "head" or b.bone_name == "neck":
			front = b.global_position
			break
	var f := front - pel
	f.y = 0.0
	return f.normalized() if f.length() > 0.05 else facing_of(self)


func _ragdoll_resting() -> bool:
	for b in _ragdoll.bones:
		if b.linear_velocity.length_squared() > 0.5:
			return false
	return true


func _end_hold() -> void:
	if _hold and is_instance_valid(_hold):
		_hold.queue_free()
	_hold = null


## Starts a clip-driven fall (rigs without joints): the clip reaches the lying pose in `drop` s, then it lies `lie` s.
func _fall(drop: float, lie: float) -> void:
	if is_dead() or _anim == null or not _anim.has_animation("death"):
		_stagger_t = maxf(_stagger_t, drop + lie)
		_pinned_t = maxf(_pinned_t, drop + lie)
		return
	if _flinch_tw and _flinch_tw.is_valid():
		_flinch_tw.kill()
	if _model:
		_model.position = Vector3.ZERO
	_tumble = Tumble.DOWN
	_tumble_t = drop + lie
	_lie_for = lie
	_stagger_t = maxf(_stagger_t, 0.1)
	_pinned_t = maxf(_pinned_t, drop + lie)
	var length := _anim.get_animation("death").length
	_cur_anim = "death"
	_anim.play("death", 0.08)
	_anim.speed_scale = clampf(length / maxf(drop, 0.2), 0.6, 4.0)
	if _posture:
		_posture.menace = 0.0
		_posture.snarl = 0.0
		_posture.lift = 0.0
		_posture.watch = Vector3.INF


## Runs the fall each frame while it is down (in place of the usual animation). False once it stands again.
func _update_tumble(delta: float) -> bool:
	if _tumble == Tumble.NONE:
		return false
	_stagger_t = maxf(_stagger_t, 0.05)   # no thinking, steering or striking until it is up
	match _tumble:
		Tumble.LIMP:
			_tumble_t -= delta
			_pinned_t = maxf(_pinned_t, 0.1)
			if _ragdoll == null:
				_tumble = Tumble.NONE
				return false
			if _tumble_t <= -4.0 or (_tumble_t <= 0.0 and _ragdoll_resting()):
				_get_up()
		Tumble.FLYING:
			_air_time += delta
			_tumble_t -= delta
			_roll(_spin * _spin_side * clampf(_air_time / _air_total, 0.0, 1.0))
			if _air <= 0.0 and _air_time > 0.05:
				_roll(0.0)
				_tumble = Tumble.DOWN
				_tumble_t = 0.2 + _lie_for   # the clip settles just after it hits the ground
				_pinned_t = maxf(_pinned_t, _tumble_t)
				Gore.burst(world, global_position + Vector3.UP * 0.3, Vector3.UP, 6)   # thrown down hard
		Tumble.DOWN:
			_tumble_t -= delta
			_pinned_t = maxf(_pinned_t, 0.1)
			if _tumble_t <= 0.0:
				var length := _anim.get_animation("death").length
				_anim.play("death", 0.05, -1.8, true)   # the fall in reverse: it scrambles up
				_anim.speed_scale = 1.0
				_cur_anim = "death_up"
				_tumble = Tumble.RISING
				_tumble_t = length / 1.8
		Tumble.RISING:
			_tumble_t -= delta
			if _tumble_t <= 0.0:
				_tumble = Tumble.NONE
				_stagger_t = 0.0
				_pinned_t = 0.0
				_end_hold()
				_cur_anim = ""   # back to its own clips, blended
				return false
	return true


## Rolls the body about its long axis through its middle (not its feet), keeping the model's scale.
func _roll(angle: float) -> void:
	if _model == null:
		return
	var s := _model.basis.get_scale()
	var r := Basis(Vector3(0, 0, 1), angle)
	var mid := Vector3.UP * float(def.get("height", 1.0)) * 0.5
	_model.basis = r.scaled(s)
	_model.position = mid - r * mid


## Its moves (the species' list, or its one plain attack), each complete with the defaults.
func _moves() -> Array[Dictionary]:
	var base := {"clip": "attack", "windup": float(def.attack_windup), "damage": 1.0,
		"range": float(def.attack_range), "arc": 0.4}
	var list: Array = def.get("attacks", [])
	if list.is_empty():
		list = [base]
	var out: Array[Dictionary] = []
	for m: Dictionary in list:
		if _anim == null or _anim.has_animation(String(m.clip)):
			out.append(base.merged(m, true))
	return out


## How close (reach_dist) it must be for move `m`'s blow to land: where its striking part is when the blow lands
## (measured from the clip), plus the lunge that carries it in.
func _move_reach(m: Dictionary) -> float:
	var e: Dictionary = STRIKES.get(species, {}).get(String(m.clip), {})
	var fwd := -float((e.at as Vector3).z) if e.has("at") else float(m.get("range", def.attack_range)) - 0.3
	var lunge := float((m.lunge as Array)[2]) if m.has("lunge") else 0.0
	return fwd + lunge + 0.3


## Situation, beyond where the blow lands: what the move is for (see _move_weight), whether it beats a blow
## already coming, the side the foe is on, the foe's size, and not the same move every time.
func _situation(m: Dictionary) -> float:
	var w := _move_weight(m)
	var foe := threat as Animal
	if foe and is_instance_valid(foe) and foe.state == State.ATTACK and foe._windup > 0.0 and foe.threat == self:
		# it is winding up at us: a quick blow gets in first, a slow one walks into it
		w *= 2.5 if float(m.windup) < foe._windup - 0.05 else 0.5
	var e: Dictionary = STRIKES.get(species, {}).get(String(m.clip), {})
	var side := float((e.at as Vector3).x) if e.has("at") else 0.0
	if threat and is_instance_valid(threat):
		var to := near_spot(threat) - global_position
		to.y = 0.0
		var f := facing_of(self)
		var across := f.cross(Vector3.UP).dot(to.normalized()) if to.length() > 0.05 else 0.0   # + right, - left
		if absf(across) > 0.45:
			# the foe is off to one side: a hook or a swipe that way, not a bite at the air in front
			w *= 2.5 if absf(side) > 0.15 and signf(side) == signf(across) else 0.6
		elif absf(side) > 0.25:
			w *= 0.6   # straight ahead: the bite or the ram, not a sideways swipe
	if foe and is_instance_valid(foe):
		var ratio := HitPhysics.species_mass(foe.species) / HitPhysics.species_mass(species)
		if ratio > 2.5 and m.has("lunge") and float((m.lunge as Array)[2]) > 1.5:
			w *= 0.4   # no leaping onto a mammoth's back: it goes for the legs and the flanks
	if String(m.clip) == _last_clip:
		w *= 0.5
	return w


## The move to strike with now, if one fits: each move's blow is placed where it would land (aimed at the foe's
## nearest part, the lunge closing what it can), and only those that would meet the body are taken, drawn by their
## situation. Empty when none would reach.
func _choose_move() -> Dictionary:
	if threat == null or not is_instance_valid(threat):
		return {}
	var aim := near_spot(threat) - global_position
	aim.y = 0.0
	aim = aim.normalized() if aim.length() > 0.05 else facing_of(self)
	var pool: Array[Dictionary] = []
	var scores: Array[float] = []
	var total := 0.0
	for m in _moves():
		var lunge := float((m.lunge as Array)[2]) if m.has("lunge") else 0.0
		var gap := contact_gap(strike_landing(String(m.clip), aim, lunge, threat), threat)
		var fit := 1.0
		if gap > STRIKE_TOL:
			fit = exp(-pow((gap - STRIKE_TOL) / 0.25, 2.0))
		elif gap < -0.8:
			fit = 0.4   # too close for it: the blow would end inside the body
		if fit < 0.5:
			continue
		var s := fit * _situation(m)
		pool.append(m)
		scores.append(s)
		total += s
	if pool.is_empty():
		return {}
	var pick := rng.randf() * total
	for i in pool.size():
		pick -= scores[i]
		if pick <= 0.0:
			return pool[i]
	return pool[-1]


## Plans its next move by the situation and returns the distance (reach_dist) to close to for it, so a wolf
## sometimes leaps from out of reach, sometimes slips in close to snap or go for the legs.
func _pick_engage() -> float:
	var pool := _moves()
	var total := 0.0
	for m in pool:
		total += _situation(m)
	var pick := rng.randf() * total
	for m in pool:
		pick -= _situation(m)
		if pick <= 0.0:
			return _move_reach(m) - 0.15
	return _move_reach(pool[-1]) - 0.15 if not pool.is_empty() else float(def.attack_range)


## In reach and a move fits: it picks it and goes in. If none fits yet it closes a little more.
func _ready_to_strike() -> bool:
	_queued = _choose_move()
	if _queued.is_empty():
		_engage_d = maxf(_engage_d - 0.25, 0.5)
		return false
	return true


## The live position of the part its current blow leads with (the clip's teeth, paw, trunk or horns).
func strike_point() -> Vector3:
	var e: Dictionary = STRIKES.get(species, {}).get(String(_attack.get("clip", "")), {})
	var p := part_pos(String(e.get("bone", "")))
	return p if p != Vector3.INF else nose()


## Wolves and cats fight by darting in and out; the heavy beasts (bear, bison, rhino, mammoth) stand their ground.
func circles() -> bool:
	return is_predator() and HitPhysics.species_mass(species) < 300.0


## Head low and snarling while it faces something it means to fight; head down before a charge.
func _drive_posture() -> void:
	if _posture == null:
		return
	var d := threat.global_position.distance_to(global_position) if threat and is_instance_valid(threat) else INF
	var squared := state == State.THREAT or (state == State.CHASE and d < 9.0) or state == State.ATTACK \
		or (state == State.STALK and d < 20.0)
	var head_high := species == &"mammoth"  # an elephant displays with the head up, not lowered like a bull
	_posture.menace = 1.0 if squared and not is_prey() and not head_high else 0.0
	_posture.lift = 1.0 if (squared and head_high) or state in [State.ALERT, State.SUSPICIOUS] or _lookup_t > 0.0 else 0.0
	_posture.snarl = 1.0 if squared and state != State.ATTACK and is_predator() else 0.0
	# the head stays on its foe while the body goes round it (or backs off)
	var watching := squared or state in [State.ALERT, State.SUSPICIOUS, State.INVESTIGATE]
	var seen := threat.global_position if threat and is_instance_valid(threat) else last_known
	_posture.watch = seen + Vector3.UP * 0.8 if watching and state != State.ATTACK and seen != Vector3.ZERO else Vector3.INF
	if _posture.snarl > 0.0 and state == State.CHASE and _speed < float(def.walk) * 2.0:
		voice(&"growl", 3.5)


## Knocked off balance (a parried bite or lunge): no attacking or steering for a moment.
func stagger(seconds: float) -> void:
	if is_dead():
		return
	_stagger_t = maxf(_stagger_t, seconds)
	_bite_anim_t = 0.0
	if state == State.ATTACK:
		_windup = -1.0
		_lunge = {}
		_attack_cd = maxf(_attack_cd, seconds)
	_flinch()


func _flinch() -> void:
	if _model and _tumble == Tumble.NONE:   # (a falling body is moved by its fall, not a flinch)
		if _flinch_tw and _flinch_tw.is_valid():
			_flinch_tw.kill()
		_flinch_tw = create_tween()
		var tw := _flinch_tw
		tw.tween_property(_model, "position", Vector3(0, -0.06, 0.05), 0.06)
		tw.tween_property(_model, "position", Vector3.ZERO, 0.12)


func die(cause: StringName) -> void:
	if is_dead():
		return
	killed_by = cause
	if _grip_on != null:
		_release_grip(false)
	state = State.DEAD
	health = 0.0
	velocity = Vector3.ZERO
	collision_layer = 4  # soft: walkable, still targetable for butchering
	add_to_group("interactable")
	add_to_group("carcass")
	if _posture:
		_posture.menace = 0.0
		_posture.snarl = 0.0
		_posture.lift = 0.0
		_posture.watch = Vector3.INF
		_posture.active = false
	if _ragdoll == null:
		_end_hold()
		_play("death", false)   # (killed while limp, the ragdoll carries on: see _physics_work)
	voice(&"death", 10.0)
	if world:
		Gore.decal(world, global_position, 0.9)
	died.emit(self)


# ---------------------------------------------------------------- interaction (carcass)

func get_display_name() -> String:
	var n := Loc.t("ANIMAL_%s" % String(species).to_upper())
	return Loc.t("CARCASS_OF", {"name": n}) if is_dead() else n


func get_interactions(player: Node) -> Array:
	if not is_dead() or butchered:
		return []
	var ok: bool = player.inventory.has_tag(&"tool_knife")
	return [{"action": &"interact", "text": Loc.t("ACT_BUTCHER") if ok else Loc.t("NEED_TOOL_KNIFE"),
		"hold": 4.0, "enabled": ok}]


func perform_interaction(player: Node, _action: StringName) -> void:
	if not is_dead() or butchered or not player.inventory.has_tag(&"tool_knife"):
		return
	var loot: Dictionary = def.get("loot", {})
	var share := 0.5 if ItemDB.animals.has(killed_by) else 1.0  # a predator already ate part of it
	for id: String in loot.keys():
		var n := maxi(1, int(round(int(loot[id]) * share)))
		player.give_item(StringName(id), n)
	butchered = true
	Sfx.play(&"rustle", global_position)
	if species == &"deer":
		world.add_journal("JOURNAL_HUNT")
	queue_free()


# ---------------------------------------------------------------- brain

func _set_state(s: State) -> void:
	if not (s in [State.ALERT, State.SUSPICIOUS, State.THREAT, State.INVESTIGATE] and state in [State.ALERT, State.SUSPICIOUS, State.THREAT, State.INVESTIGATE]):
		_gestured = false  # a new reason to take notice (not ALERT → SUSPICIOUS of the same thing)
	state = s
	state_time = 0.0
	match s:
		State.WANDER, State.PATROL:
			var lead := leader()
			if lead != self and lead and not is_predator():
				# followers wander to a spot near the leader (the herd moves as one)
				var a := rng.randf() * TAU
				_goal = lead.global_position + Vector3(cos(a), 0, sin(a)) * rng.randf_range(3.0, 8.0)
			else:
				var radius := 60.0 if is_predator() else 22.0
				for attempt in 5:   # not back to where it met danger
					var a := rng.randf() * TAU
					_goal = home + Vector3(cos(a), 0, sin(a)) * rng.randf_range(radius * 0.3, radius)
					if not mind.near_danger(_goal, _uptime):
						break
		State.DRINK:
			_goal = _water_near()
		State.FEED:
			_feed_until = _uptime + rng.randf_range(FEED_TIME.x, FEED_TIME.y)
		State.THREAT:
			if is_defensive():
				voice(&"stamp", 2.0)
			else:
				voice(&"roar" if species in [&"lion", &"bear", &"smilodon"] else &"growl", 2.0)
	behavior.on_state(self, s)


func _physics_process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_physics_work(delta)
	PerfMonitor.add_usec(&"animals", int(Time.get_ticks_usec() - t0))


func _physics_work(delta: float) -> void:
	_leave_heightmap()
	_uptime += delta
	if not _off_heightmap and not is_on_floor():
		velocity.y -= _gravity * delta
	if _air > 0.0:
		# thrown up by horns or a trunk: a ballistic arc over the ground (see _snap_ground), then it lands hard
		_air_v -= _gravity * delta
		_air += _air_v * delta
		if _air <= 0.0:
			_air = 0.0
			_air_v = 0.0
			if not is_dead():
				_stagger_t = maxf(_stagger_t, 0.35)
				_pinned_t = maxf(_pinned_t, 0.35)
	_pinned_t = maxf(_pinned_t - delta, 0.0)
	if is_dead():
		if _ragdoll:
			# killed while limp: the body falls on as it will and, once still, keeps the pose it lies in; the carcass
			# (butchering, feeding) is moved to where it came to rest
			_rag_t += delta
			if _rag_t > 1.4 and _rag_t - delta <= 1.4:
				_ragdoll.settle_down()
			if _rag_t > 7.0 or (_rag_t > 2.0 and _ragdoll_resting()):
				_lay_corpse()
			return
		if _tumble != Tumble.NONE:
			_tumble = Tumble.NONE   # killed while thrown or down: the death clip takes over
			_end_hold()
			if _model:
				_model.position = Vector3.ZERO
		# a carcass keeps the momentum of the killing blow, slides off steep ground and lies along the slope
		if world:
			var n := HitPhysics.ground_normal(world, global_position.x, global_position.z)
			_push_v = HitPhysics.corpse_slide(_push_v, n, delta) if is_on_floor() else _push_v
			HitPhysics.align_to_ground(_model, self, n, 1.0, delta)
		velocity.x = _push_v.x
		velocity.z = _push_v.z
		move_and_slide()
		_snap_ground()
		return
	if _stagger_t > 0.0:
		# knocked off its stride: carried by the shove, braking on its feet
		_stagger_t -= delta
		_push_v = HitPhysics.brake(_push_v, HitPhysics.FEET_BRAKE * (0.1 if _air > 0.0 else 0.6), delta)
		_speed = 0.0
		velocity.x = _push_v.x
		velocity.z = _push_v.z
		move_and_slide()
		if not _update_tumble(delta):
			_animate()
		_snap_ground()
		return
	state_time += delta
	_attack_cd = maxf(_attack_cd - delta, 0.0)
	_backstep_t = maxf(_backstep_t - delta, 0.0)
	_regroup_t = maxf(_regroup_t - delta, 0.0)
	_faceoff_t = maxf(_faceoff_t - delta, 0.0)
	_limp_t = maxf(_limp_t - delta, 0.0)
	_display_t = maxf(_display_t - delta, 0.0)
	_dodge_t = maxf(_dodge_t - delta, 0.0)
	if _dodge_in >= 0.0:
		_dodge_in -= delta
		if _dodge_in < 0.0 and is_instance_valid(_dodge_from):
			# springs aside and back, out of the blow's arc
			var away := global_position - _dodge_from.global_position
			away.y = 0.0
			away = away.normalized() if away.length() > 0.01 else global_transform.basis.z
			var side := away.cross(Vector3.UP) * (1.0 if rng.randf() < 0.5 else -1.0)
			_push_v = (_push_v + (side * 0.8 + away * 0.6).normalized() * DODGE_SPEED).limit_length(HitPhysics.MAX_PUSH)
			_dodge_t = 0.3
			tally.dodged += 1
		if _dodge_in < 0.0:
			_dodge_from = null
	_run_t = _run_t + delta if state == State.FLEE else maxf(_run_t - delta * 0.3, 0.0)
	if _backstep_in >= 0.0:
		_backstep_in -= delta
		if _backstep_in < 0.0 and held_by.is_empty():
			_backstep_t = 0.42
	_drive_posture()
	_lookup_t = maxf(_lookup_t - delta, 0.0)
	_bite_anim_t = maxf(_bite_anim_t - delta, 0.0)
	if state in [State.GRAZE, State.DRINK, State.FEED]:
		_next_lookup -= delta
		if _next_lookup <= 0.0:
			_lookup_t = LOOKUP_TIME
			_next_lookup = rng.randf_range(LOOKUP_EVERY.x, LOOKUP_EVERY.y)
	_think_t -= delta
	if _think_t <= 0.0:
		var t_think := Time.get_ticks_usec()
		_think(THINK_INTERVAL)
		_think_t = THINK_INTERVAL
		PerfMonitor.add_usec(&"a_think", int(Time.get_ticks_usec() - t_think))
	_answer_hold()
	if not _apart.is_empty():
		_update_apart(delta)
	_update_attack(delta)
	if not _hold_grip(delta):
		_move(delta)
	behavior.physics(self, delta)
	_animate()
	_leave_tracks(delta)
	_snap_ground()


func _think(dt: float) -> void:
	_ambient_voice(dt)
	var p := _player()
	var stim := perceive_player(p) if p else 0.0
	if stim > 0.0:
		awareness = minf(awareness + stim * dt * 3.0, 1.0)
		last_known = p.global_position
		if not is_predator():
			mind.scare(stim * dt * 0.35)   # being watched by a person unsettles prey and herds
	else:
		awareness = maxf(awareness - 0.12 * dt, 0.0)
	mind.update(dt, state, _speed > float(def.walk) * 1.6, not is_predator())
	if is_predator() and mind.hunger > 0.65:
		hungry = true
	if behavior.think(self, dt, p, stim):
		return
	if is_predator():
		_think_predator(dt, p, stim)
	elif is_defensive():
		_think_defensive(dt, p, stim)
	else:
		_think_prey(dt, p, stim)


func _think_prey(_dt: float, p: Node3D, stim: float) -> void:
	var d := p.global_position.distance_to(global_position) if p else INF
	match state:
		State.IDLE, State.GRAZE, State.WANDER, State.REST, State.DRINK:
			var person := _person_close(10.0)
			var hunter := _predator_near()
			if hunter:
				mind.scare(0.5)
				mind.remember_danger(hunter.global_position, _uptime)
				_alarm_herd(hunter)
				threat = hunter
				_set_state(State.FLEE)
			elif awareness > mind.alert_threshold(0.5 if state == State.REST else 0.35, _uptime):
				threat = p
				_set_state(State.ALERT)
				_herd_alert(p)
			elif person:
				threat = person
				_set_state(State.ALERT)
				_herd_alert(person)
			else:
				_herd_routine()
		State.ALERT:
			if threat is HumanNPC and is_instance_valid(threat) and threat.global_position.distance_to(global_position) < 8.0:
				_alarm_herd(threat)
				_set_state(State.FLEE)
			elif awareness > mind.alert_threshold(0.85, _uptime) or (d < 9.0 + 6.0 * mind.fear and stim > 0.25):
				mind.remember_danger(p.global_position, _uptime)
				_alarm_herd(p)
				_set_state(State.FLEE)
			elif awareness < 0.15 and state_time > 4.0:
				_set_state(State.GRAZE)
		State.FLEE:
			var hunter := _predator_near()
			if hunter and hunter != threat and (threat == null or not is_instance_valid(threat)
					or hunter.global_position.distance_to(global_position) < threat.global_position.distance_to(global_position)):
				threat = hunter  # run from whatever is closest on our heels
			var far := threat == null or threat.global_position.distance_to(global_position) > 34.0
			if (far and state_time > 4.0) or state_time > 11.0:
				_set_state(State.RECOVER)
		State.RECOVER:
			_flee_dir = Vector3.ZERO
			var hunter := _predator_near()
			if hunter:
				_alarm_herd(hunter)
				threat = hunter
				_set_state(State.FLEE)
			elif d < 11.0 and awareness > 0.5:
				_set_state(State.FLEE)  # still on its heels: bolt again. A watcher further off gets a look, then grazes
			elif state_time > 7.0:
				home = global_position
				_set_state(State.GRAZE)


## Makes a sound (Sfx.play_animal: a dropped-in recording if there is one, and a subtitle), at most once per
## `cooldown` seconds per kind of sound.
func voice(event: StringName, cooldown := 4.0) -> void:
	if _uptime < float(_voice_next.get(event, -1.0)) or not is_inside_tree():
		return
	_voice_next[event] = _uptime + cooldown
	Sfx.play_animal(species, event, global_position + Vector3.UP * float(def.get("height", 1.0)) * 0.8)


## Calls now and then: herds while grazing, a wolf pack howling at night (one starts, the others join in).
func _ambient_voice(dt: float) -> void:
	_call_t -= dt
	if _call_t > 0.0:
		return
	_call_t = rng.randf_range(50.0, 140.0)
	if species == &"wolf":
		if _is_night() and state in [State.PATROL, State.IDLE] and leader() == self:
			voice(&"howl", 30.0)
			for m: Animal in _herd_members():
				if m != self:
					m.get_tree().create_timer(rng.randf_range(0.8, 3.0)).timeout.connect(func() -> void:
						if is_instance_valid(m) and not m.is_dead():
							m.voice(&"howl", 30.0))
	elif state in [State.GRAZE, State.WANDER, State.IDLE] and not is_predator():
		voice(&"call", 30.0)
	elif state == State.FEED:
		voice(&"eat", 3.0)


## A predator that is hunting (or simply close) and that this animal notices: a stalking one only from close up,
## one in full sprint from much further; any predator walking right up to it.
func _predator_near() -> Animal:
	var best: Animal = null
	var best_d := INF
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if a == self or a.is_dead() or not a.is_predator():
			continue
		var d := a.global_position.distance_to(global_position)
		var notice := 9.0
		if a.state in [State.HUNT_PREY, State.CHASE, State.ATTACK]:
			notice = float(def.sight) * 0.8 * _sight_factor()
		elif a.state == State.STALK:
			notice = 15.0 * _sight_factor()
		if d < notice and d < best_d and (d < 10.0 or _line_of_sight(a.global_position + Vector3.UP * 0.6) or smells(a.global_position)):
			best = a
			best_d = d
	return best


# ---------------------------------------------------------------- herd life

func _herd_members() -> Array:
	return herd.filter(func(a: Variant) -> bool: return is_instance_valid(a) and not (a as Animal).is_dead())


## The herd's leader: the living member with the lowest id (stable, no negotiation needed).
func leader() -> Animal:
	var best: Animal = self
	for a: Animal in _herd_members():
		if a.animal_id < best.animal_id:
			best = a
	return best


func _is_night() -> bool:
	return world != null and world.day_night != null and world.day_night.is_night()


## Calm-time behaviour shared by prey and defensive herds: graze near the leader, look up now and then, go to
## water when thirsty (the leader decides, the herd follows), bed down at night and get up at dawn.
func _herd_routine() -> void:
	var lead := leader()
	var near_lead := lead == self or global_position.distance_to(lead.global_position) < HERD_RADIUS
	if _is_night():
		if state != State.REST and near_lead:
			_set_state(State.REST)
		elif not near_lead and state != State.WANDER:
			_set_state(State.WANDER)
		return
	if state == State.REST:
		_set_state(State.GRAZE)
		return
	if lead == self and state != State.DRINK and mind.thirst > 0.7:
		var w := _water_near()
		if w == Vector3.INF:
			mind.thirst = 0.3   # no water in reach: try again later
		else:
			_drink_at(w)
			for m: Animal in _herd_members():
				if m != self and m.state in [State.IDLE, State.GRAZE, State.WANDER]:
					m._drink_at(w + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6)))
			return
	match state:
		State.DRINK:
			if state_time > 60.0 or (_arrived(2.5) and mind.thirst < 0.05):
				_set_state(State.GRAZE)
		State.GRAZE:
			if not near_lead:
				_set_state(State.WANDER)
			elif state_time > rng.randf_range(6.0, 14.0):
				_set_state(State.WANDER)
		State.IDLE:
			if state_time > 5.0:
				_set_state(State.GRAZE)
		State.WANDER:
			if _arrived(1.5) or state_time > 25.0:
				_set_state(State.IDLE if rng.randf() < 0.4 else State.GRAZE)


func _drink_at(w: Vector3) -> void:
	_set_state(State.DRINK)
	_goal = w


func _arrived(r: float) -> bool:
	return Vector2(global_position.x - _goal.x, global_position.z - _goal.z).length() < r


## The nearest spot on dry ground right at the waterline within ~180 m, or Vector3.INF.
func _water_near() -> Vector3:
	if world == null:
		return Vector3.INF
	var p := global_position
	var r := 10.0
	while r <= 180.0:
		for k in 16:
			var a := TAU * k / 16.0 + r * 0.01
			var x := p.x + cos(a) * r
			var z := p.z + sin(a) * r
			var h := world.height_at(x, z)
			if h > ForestWorld.WATER_LEVEL + 0.05 and h < ForestWorld.WATER_LEVEL + 0.6:
				return world.ground_point(x, z)
		r += 10.0
	return Vector3.INF


## Herd mates look up at a threat one of them noticed (defensive herds turn to face it, prey get ready to run).
func _herd_alert(source: Node3D) -> void:
	for a: Animal in _herd_members():
		if a != self and a.state in [State.IDLE, State.GRAZE, State.WANDER, State.REST, State.DRINK] \
				and a.global_position.distance_to(global_position) < 35.0:
			a.threat = source
			a.last_known = source.global_position if source else a.last_known
			a.awareness = maxf(a.awareness, 0.5)
			a._set_state(State.ALERT)


## Keeps a little space from herd mates (running herds don't pile into one another).
func _separation() -> Vector3:
	var push := Vector3.ZERO
	for a: Animal in _herd_members():
		if a == self:
			continue
		var off := global_position - a.global_position
		off.y = 0.0
		var d := off.length()
		var r := float(def.get("radius", 0.4)) * 4.0 + 1.0
		if d > 0.01 and d < r:
			push += off / d * (1.0 - d / r)
	return push


func _think_predator(_dt: float, p: Node3D, stim: float) -> void:
	var d := p.global_position.distance_to(global_position) if p else INF
	var near_fire := _fire_near(p.global_position if p else global_position)
	var may_engage := _uptime >= calm_until
	if _fighting_other(p) and state in [State.CHASE, State.ATTACK, State.THREAT]:
		_retarget()
		# Fighting a person or another beast: distances and fire are measured at them, not at the player.
		d = threat.global_position.distance_to(global_position)
		near_fire = _fire_near(threat.global_position)
		if _foe_down():
			if threat is Animal and is_instance_valid(threat):
				_carcass = threat as Animal   # the loser is eaten
				_set_state(State.FEED)
			else:
				hungry = false
				calm_until = _uptime + 90.0
				_set_state(State.IDLE)
			return
		if _foe_out() and d > 6.0:
			_won()   # it ran and no one else is on it: let it go
			return
	if state == State.CHASE:
		if _faceoff_t > 0.0 and d < 2.6:
			_faceoff_t = 0.0   # the rival came on: no more sizing up
		_waiting = _herd_members().size() > 1 and not _may_strike()
	match state:
		State.PATROL, State.IDLE:
			var rival := _find_rival() if may_engage else null
			if rival:
				_challenge(rival)
				return
			var prey := _find_prey()
			var person := _find_person() if may_engage else null
			var carcass := _find_carcass() if hungry else null
			var lead := leader()
			if hungry and prey:
				_start_hunt(prey)
			elif carcass:
				_carcass = carcass
				_set_state(State.FEED)
			elif person:
				threat = person
				_set_state(State.CHASE)
			elif may_engage and awareness > 0.4:
				_set_state(State.SUSPICIOUS)
			elif lead != self and global_position.distance_to(lead.global_position) > 25.0 and state == State.IDLE:
				_goal = lead.global_position + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
				state = State.PATROL  # keep the goal: walk back to the pack
				state_time = 0.0
			elif state == State.PATROL and (global_position.distance_to(_goal) < 2.0 or state_time > 40.0):
				_set_state(State.IDLE)
			elif state == State.IDLE and state_time > rng.randf_range(4.0, 9.0) and (hungry or mind.fatigue < 0.75):
				_set_state(State.PATROL)   # a tired, fed predator lies up instead of roaming
		State.SUSPICIOUS:
			if awareness > 0.65:
				_set_state(State.INVESTIGATE)
			elif awareness < 0.2 and state_time > 5.0:
				_set_state(State.PATROL)
		State.INVESTIGATE:
			if stim > 0.35 and d < 22.0 and _wants_to_attack(p) and not near_fire:
				threat = p
				_pack_call(p)
				var only_territory := not hungry and not _is_night() and health >= max_health
				if only_territory and d > 6.0:
					_set_state(State.THREAT)   # a bear or a cat warns an intruder before it charges
				else:
					_set_state(State.STALK if d > 14.0 else State.CHASE)
			elif global_position.distance_to(last_known) < 2.5 or state_time > 18.0:
				_set_state(State.PATROL)
		State.STALK:
			if threat == null or not is_instance_valid(threat) or (threat is Animal and (threat as Animal).is_dead()):
				_set_state(State.PATROL)
				return
			var dt := threat.global_position.distance_to(global_position)
			var sprint := float(def.get("pounce", 14.0))
			if threat is Animal:
				if dt < sprint or (threat as Animal).state in [State.ALERT, State.FLEE]:
					_set_state(State.HUNT_PREY)
				elif dt > 70.0 or state_time > 45.0:
					_set_state(State.PATROL)
			else:
				if _fire_near(threat.global_position):
					calm_until = _uptime + 30.0
					_set_state(State.PATROL)
				elif dt < sprint * 0.85 or awareness > 0.95 and dt < sprint * 1.5:
					_set_state(State.CHASE)
				elif dt > 50.0 or state_time > 40.0:
					_set_state(State.PATROL)
		State.CHASE:
			if threat == null or not is_instance_valid(threat):
				_set_state(State.PATROL)
			elif (state_time > float(def.give_up) and not _locked()) or d > 45.0 or (threat == p and p and p.get("dead") == true):
				calm_until = _uptime + 60.0
				_set_state(State.PATROL)
			elif near_fire and d < float(def.fire_fear):
				calm_until = _uptime + 30.0
				_set_state(State.FLEE)
			elif reach_dist(threat) <= minf(_reach(), _engage_d) and _attack_cd <= 0.0 and not _waiting and _regroup_t <= 0.0 and _faceoff_t <= 0.0 and _ready_to_strike():
				_set_state(State.ATTACK)
		State.ATTACK:
			if _windup < 0.0 and state_time > float(_attack.get("hold", 0.9)) and _grip_on == null:
				if threat is Animal and is_instance_valid(threat) and (threat as Animal).is_prey():
					_set_state(State.HUNT_PREY)
				else:
					_set_state(State.CHASE if threat else State.PATROL)
		State.HUNT_PREY:
			if threat == null or not is_instance_valid(threat) or state_time > 35.0:
				_set_state(State.PATROL)
			elif threat is Animal and (threat as Animal).is_dead():
				_carcass = threat
				_set_state(State.FEED)
			elif reach_dist(threat) <= minf(_reach(), _engage_d) and _attack_cd <= 0.0:
				if _anim and _anim.has_animation("attack"):
					if _ready_to_strike():
						_set_state(State.ATTACK)   # a real move on the prey: the leap, the snap, the go at the legs
				else:
					_bite(threat as Animal)
			elif awareness > 0.7 and may_engage and d < 15.0 and _wants_to_attack(p):
				threat = p  # someone right next to the chase draws the attack
				_set_state(State.CHASE)
		State.FEED:
			if _carcass == null or not is_instance_valid(_carcass) or _carcass.butchered:
				hungry = false
				_set_state(State.PATROL)
			elif _uptime > _feed_until:
				hungry = false
				mind.eat()
				calm_until = _uptime + 60.0
				_set_state(State.PATROL)
			elif p and stim > 0.15 and d < 12.0:
				# someone comes for the kill: fire drives it off, otherwise it guards the carcass
				if near_fire:
					calm_until = _uptime + 30.0
					_set_state(State.FLEE)
				else:
					threat = p
					_set_state(State.CHASE if d < 5.0 else State.THREAT)
		State.THREAT:
			_think_threat(p, d, 5.5, 16.0, State.FEED if _carcass and is_instance_valid(_carcass) else State.PATROL)
		State.FLEE:
			if state_time > 14.0:
				_set_state(State.RECOVER)
		State.RECOVER:
			if state_time > 10.0:
				home = global_position
				_set_state(State.PATROL)


## Warning display (a growl, a stamp, the head low): charge if the intruder comes closer or stays, calm down
## and go back to `back_to` if it backs off.
func _think_threat(p: Node3D, d: float, close: float, leave: float, back_to: State) -> void:
	if p == null or p.get("dead") == true:
		_set_state(back_to)
	elif _fire_near(p.global_position) and d < float(def.get("fire_fear", 6.0)):
		calm_until = _uptime + 30.0
		_set_state(State.FLEE)
	elif d < close and state_time > 0.5:
		threat = p
		calm_until = 0.0
		_set_state(State.CHASE)
	elif d > leave and state_time > 1.0:
		_set_state(back_to)
	elif state_time > THREAT_TIME and d < close * 1.6:
		threat = p
		_set_state(State.CHASE)
	elif state_time > THREAT_TIME * 2.5:
		_set_state(back_to)


func _start_hunt(prey: Animal) -> void:
	threat = prey
	_set_state(State.STALK)
	_pack_call(prey)


## Pack mates nearby join the hunt (or the fight).
func _pack_call(target: Node3D) -> void:
	for m: Animal in _herd_members():
		if m == self or m.global_position.distance_to(global_position) > 80.0:
			continue
		if m.state in [State.PATROL, State.IDLE, State.SUSPICIOUS, State.INVESTIGATE]:
			m.threat = target
			m.hungry = m.hungry or target is Animal
			m.last_known = target.global_position
			m._set_state(State.STALK)


## A bite on prey: real damage (it bleeds and runs), not an instant kill. A kill is the predator's.
func _bite(prey: Animal) -> void:
	_attack_cd = float(def.attack_cooldown) * 0.8
	_bite_anim_t = 0.45
	voice(&"attack", 0.8)
	var at := prey.global_position + Vector3.UP * float(prey.def.get("height", 1.0)) * 0.6
	prey.take_damage(float(def.damage) * 1.5 * attack_bonus, self, at)
	attack_bonus = 1.0
	if prey.is_dead() and prey.killed_by != &"player":
		prey.killed_by = species


## A carcass worth eating within smelling distance (not another predator, not yet butchered).
func _find_carcass() -> Animal:
	var best: Animal = null
	var best_d := float(def.get("smell", 60.0))
	for a: Node in get_tree().get_nodes_in_group("carcass"):
		var c := a as Animal
		if c == null or c == self or c.butchered or not c.is_dead() or not c.is_prey() and not c.is_defensive():
			continue
		var d := c.global_position.distance_to(global_position)
		if d < best_d and (smells(c.global_position) or d < 25.0):
			best = c
			best_d = d
	return best


## Predators commit to the player only with a reason: hungry, night, a weak player, provoked, or (territorial
## species) the player came too close.
func _wants_to_attack(p: Node3D) -> bool:
	if p == null or p.get("spectating") == true:
		return false
	var night: bool = world.day_night.is_night() if world else false
	var weak: bool = p.get("stats") != null and p.stats.health < 60.0
	var intruder := p.global_position.distance_to(global_position) < float(def.get("territory", 0.0))
	return hungry or night or weak or intruder or health < max_health or mind.wants_revenge(_uptime)


func _think_defensive(_dt: float, p: Node3D, stim: float) -> void:
	var d := p.global_position.distance_to(global_position) if p else INF
	var foe := p
	if _fighting_other(p) and state in [State.CHASE, State.ATTACK, State.THREAT]:
		_retarget()
		foe = threat
		d = threat.global_position.distance_to(global_position)
		if _foe_down():
			_set_state(State.RECOVER)
			return
		if _foe_out() and d > 6.0:
			_won()
			return
	if state == State.CHASE:
		if _faceoff_t > 0.0 and d < 2.6:
			_faceoff_t = 0.0   # the rival came on: no more sizing up
		_waiting = _herd_members().size() > 1 and not _may_strike()
	var charge := float(def.get("charge_range", 8.0))
	var may_engage := _uptime >= calm_until
	match state:
		State.IDLE, State.GRAZE, State.WANDER, State.REST, State.DRINK:
			var beast := _predator_near() if may_engage and health > max_health * 0.5 else null
			if beast and beast.global_position.distance_to(global_position) < charge * 1.3:
				# a big herbivore does not run from a wolf or a cat: it turns on it
				threat = beast
				_set_state(State.THREAT)
				_herd_alert(beast)
			elif awareness > mind.alert_threshold(0.5 if state == State.REST else 0.35, _uptime):
				threat = p
				_set_state(State.ALERT)
				_herd_alert(p)
			else:
				_herd_routine()
		State.ALERT:
			var fire := _fire_near(p.global_position if p else global_position)
			if mind.fear > 0.85 and health < max_health * 0.5:
				threat = p
				_alarm_herd(p)   # badly hurt and frightened: the herd runs instead of standing its ground
				_set_state(State.FLEE)
			elif may_engage and mind.wants_revenge(_uptime) and d < charge * 2.0 and stim > 0.1 and not fire:
				threat = p
				_set_state(State.CHASE)   # it remembers who hurt it: no warning this time
			elif may_engage and d < charge * 1.6 and stim > 0.1 and not fire:
				threat = p
				_set_state(State.THREAT)
			elif awareness < 0.15 and state_time > 5.0:
				_set_state(State.GRAZE)
		State.THREAT:
			_think_threat(foe, d, charge, charge * 2.2, State.ALERT)
		State.CHASE:
			if threat == null or not is_instance_valid(threat) or (threat == p and p and p.get("dead") == true):
				_set_state(State.GRAZE)
			elif (state_time > float(def.get("give_up", 10.0)) and not _locked()) or d > charge * 3.0:
				calm_until = _uptime + 45.0
				_set_state(State.RECOVER)
			elif _fire_near(threat.global_position if threat and is_instance_valid(threat) else global_position) and d < float(def.get("fire_fear", 6.0)):
				calm_until = _uptime + 30.0
				_set_state(State.FLEE)
			elif reach_dist(threat) <= minf(_reach(), _engage_d) and _attack_cd <= 0.0 and not _waiting and _faceoff_t <= 0.0 and _ready_to_strike():
				_set_state(State.ATTACK)
		State.ATTACK:
			if _windup < 0.0 and state_time > float(_attack.get("hold", 1.2)):
				_set_state(State.CHASE if threat else State.GRAZE)
		State.FLEE:
			if state_time > 10.0:
				_set_state(State.RECOVER)
		State.RECOVER:
			if state_time > 12.0:
				home = global_position
				_set_state(State.GRAZE)


func _fire_near(pos: Vector3) -> bool:
	if world == null:
		return false
	if world.get_warmth_at(pos) > 5.0:
		return true
	var p := _player()
	return p != null and p.get("inventory") != null and p.inventory.hand != null and p.inventory.hand.id == &"torch" \
		and p.global_position.distance_to(pos) < 1.0


func _find_prey() -> Animal:
	if not bool(def.get("hunts", true)):
		return null
	var best: Animal = null
	var best_d := float(def.sight)
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if a == self or not a.is_prey() or a.is_dead() or a.max_health > float(def.get("max_prey_health", 1e9)):
			continue
		var d := a.global_position.distance_to(global_position)
		if d >= float(def.sight) or not (_line_of_sight(a.global_position + Vector3.UP) or smells(a.global_position)):
			continue
		var score := behavior.prey_score(self, a, d)
		if score < best_d:
			best = a
			best_d = score
	return best


## A tribesperson walking up close (prey animals don't let hunters stroll in).
func _person_close(radius: float) -> HumanNPC:
	for n: HumanNPC in get_tree().get_nodes_in_group("npc"):
		if not n.is_dead() and n.global_position.distance_to(global_position) < radius:
			return n
	return null


## A person worth attacking: wolves and cats on a hungry day or at night go for someone alone and away from
## the fire. Bears (territorial, not hunters) only answer people who come too close.
func _find_person() -> HumanNPC:
	var night: bool = world.day_night.is_night() if world else false
	var hunts := bool(def.get("hunts", true))
	var best: HumanNPC = null
	var best_d := float(def.sight) * (0.6 if night else 0.45)
	for n: HumanNPC in get_tree().get_nodes_in_group("npc"):
		if n.is_dead():
			continue
		var d := n.global_position.distance_to(global_position)
		var intruder := d < float(def.get("territory", 0.0))
		if d >= best_d or not (intruder or (hunts and (hungry or night))) or _fire_near(n.global_position):
			continue
		var company := 0
		for m: HumanNPC in get_tree().get_nodes_in_group("npc"):
			if m != n and not m.is_dead() and m.armed and m.global_position.distance_to(n.global_position) < 8.0:
				company += 1
		if company >= 2 and max_health < 200.0 and not intruder:
			continue  # a wolf won't take on an armed group
		if _line_of_sight(n.global_position + Vector3.UP):
			best = n
			best_d = d
	return best


## The whole herd bolts the same way: away from the threat, as seen from the herd's centre.
func _alarm_herd(source: Node3D) -> void:
	var members := _herd_members()
	if not members.has(self):
		members.append(self)
	var centre := Vector3.ZERO
	for a: Animal in members:
		centre += a.global_position
	centre /= float(members.size())
	var from := source.global_position if source else global_position - global_transform.basis.z
	var away := centre - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else Vector3(1, 0, 0)
	away = away.rotated(Vector3.UP, rng.randf_range(-0.35, 0.35))
	voice(&"alarm", 6.0)
	var panic := source is Animal and (source as Animal).is_predator()
	for a: Animal in members:
		a._flee_dir = away
		if a == self or a.state == State.FLEE:
			continue
		var near_herd := a.global_position.distance_to(global_position) < (35.0 if panic else 28.0)
		if not near_herd:
			continue
		a.threat = source
		if panic or (source and a.global_position.distance_to(source.global_position) < 12.0):
			a.awareness = 1.0
			a._set_state(State.FLEE)
		elif a.state in [State.IDLE, State.GRAZE, State.WANDER, State.REST, State.DRINK]:
			a.awareness = maxf(a.awareness, 0.55)
			a._set_state(State.ALERT)  # the rest of the herd looks up; only the ones beside the hunter bolt


# ---------------------------------------------------------------- attack

func _update_attack(delta: float) -> void:
	if state != State.ATTACK:
		_windup = -1.0
		return
	if _windup < 0.0 and state_time < 0.05:
		_attack = _pick_attack()
		_windup = float(_attack.windup)
		_lunge = {}
		if _attack.has("lunge") and threat and is_instance_valid(threat):
			# [start s, end s, max metres, side degrees]: it travels so that the part it strikes with (where the clip
			# will have it when the blow lands) arrives on the body's surface — never past it, never into it
			var spec: Array = _attack.lunge
			var aim := near_spot(threat) - global_position
			aim.y = 0.0
			aim = aim.normalized() if aim.length() > 0.05 else facing_of(self)
			var side := float(spec[3]) if spec.size() > 3 else 0.0
			if threat is Animal and side == 0.0 and facing_of(threat).dot(-aim) > 0.6:
				# head on: it goes past the face for the neck and shoulder (two cats meeting skull to skull read as one)
				side = rng.randf_range(18.0, 28.0) * (1.0 if rng.randf() < 0.5 else -1.0)
				aim = aim.rotated(Vector3.UP, deg_to_rad(side))
			var gap := contact_gap(strike_landing(String(_attack.clip), aim, 0.0, null), threat) - 0.05
			var dist := clampf(gap, 0.0, float(spec[2]))
			if dist > 0.05:
				_lunge = {"start": float(spec[0]), "end": float(spec[1]), "side": side,
					"speed": dist / maxf(float(spec[1]) - float(spec[0]), 0.05)}
		_cur_anim = ""  # the same move twice in a row starts over
		_play(String(_attack.clip), false)
		voice(&"attack", 0.8)
		tally.strikes += 1
		if threat is Animal and is_instance_valid(threat):
			(threat as Animal).see_strike(self, _windup, String(_attack.clip))
	if _windup >= 0.0:
		_windup -= delta
		if _windup < 0.0:
			_attack_cd = float(def.attack_cooldown) * float(_attack.get("cooldown", 1.0))
			if circles():
				# bite and pull back out of reach once the clip has landed (wolves and cats never stand in the swing)
				var clip_len := _anim.get_animation(String(_attack.clip)).length if _anim and _anim.has_animation(String(_attack.clip)) else 0.6
				_backstep_in = clampf((clip_len - float(_attack.windup)) * 0.45, 0.08, 0.35)
				_engage_d = _pick_engage()
				if rng.randf() < 0.5:
					_orbit = -_orbit  # and come round the other way next time
			var reach := float(_attack.range) + 0.5
			var arc := float(_attack.arc)
			var damage := float(def.damage) * float(_attack.damage) * attack_bonus
			attack_bonus = 1.0
			var p := _player()
			if p and threat == p and p.global_position.distance_to(global_position) <= reach:
				var dir := (p.global_position - global_position).normalized()
				if (-global_transform.basis.z).dot(dir) > arc and p.has_method("take_hit"):
					tally.landed += 1
					p.take_hit(damage, species, float(_attack.get("bleed", def.get("bleed_chance", 0.0))), global_position, self)
			elif (threat is HumanNPC or threat is Animal) and is_instance_valid(threat):
				# the blow is live for a moment: it lands if the teeth, a paw or the horns pass through the body while
				# the clip carries them on (a bear's swat comes down onto a wolf after the paw's highest point)
				_live_t = STRIKE_WINDOW
				_live_on = threat
				_live_dmg = damage
				_live_hit = []
				if circles():
					_backstep_in = maxf(_backstep_in, STRIKE_WINDOW + 0.02)
	if _live_t > 0.0:
		_live_blow(delta)


## A blow in its live moment (see STRIKE_WINDOW): each frame, does it touch the foe (and, for a sweep, anyone beside)?
func _live_blow(delta: float) -> void:
	_live_t -= delta
	var last := _live_t <= 0.0
	var main := _live_on
	if state != State.ATTACK or _stagger_t > 0.0 or main == null or not is_instance_valid(main):
		_live_t = 0.0
		_combo_left = 0
		return
	if not main in _live_hit and _strike_body(main, _live_dmg, 0.0, 0.0, last):
		_live_hit.append(main)
		_on_landed(main)
		_grip(main)
		if not _attack.get("sweep", false):
			_live_t = 0.0
			return
	if _attack.get("sweep", false):
		# a trunk or a slam takes everyone it passes through, not just the one it aimed at
		for n: Node3D in _foes_around(float(_attack.range) + 2.0):
			if not n in _live_hit and _strike_body(n, _live_dmg * 0.7, 0.0, 0.0, false):
				_live_hit.append(n)
	if last:
		_live_t = 0.0
		if _live_hit.is_empty():
			_combo_left = 0


## Lands this blow on `n` (a person or a beast) if the part it leads with — the teeth, the paw, the trunk, the horns,
## where the clip has them at this instant — touches `n`'s body. A blow that meets air does nothing. (`_reach`,
## `_arc`: unused, kept for callers.)
func _strike_body(n: Node3D, damage: float, _reach: float = 0.0, _arc: float = 0.0, report := true) -> bool:
	if not is_instance_valid(n) or n.call("is_dead"):
		return false
	var at := _touching(n)
	if at == Vector3.INF:
		at = strike_point()
		if report and OS.get_environment("SHOT_" + "TRACE") != "":
			var to_n := n.global_position - global_position
			print("MISS %s %s gap=%.2f cc=%.2f ang=%.0f bone=%s at_local=%s" % [species, _attack.get("clip", ""), contact_gap(at, n),
				Vector2(to_n.x, to_n.z).length(), rad_to_deg(facing_of(self).signed_angle_to(Vector3(to_n.x, 0, to_n.z), Vector3.UP)),
				STRIKES.get(species, {}).get(String(_attack.get("clip", "")), {}).get("bone", "?"), global_transform.affine_inverse() * at])
		return false
	var to := n.global_position - global_position
	to.y = 0.0
	to = to.normalized() if to.length() > 0.01 else facing_of(self)
	tally.landed += 1
	if n is HumanNPC:
		(n as HumanNPC).take_damage(damage, self, at)
		if is_instance_valid(n) and not _attack.has("grip"):
			(n as HumanNPC).hit_impulse(_strike_momentum(), to)
		return true
	var other := n as Animal
	if not other.is_prey():
		# beast on beast: an exchange of blows, never one swat ending it
		damage = minf(damage * BEAST_DAMAGE, other.max_health * BEAST_HIT_CAP)
	other.take_damage(damage, self, at)
	if is_instance_valid(other):
		if not _attack.has("grip"):   # a bite that takes hold drags the body, it does not shove it away
			other.hit_impulse(_strike_momentum(), to)
		if other.is_dead() and other.killed_by != &"player":
			other.killed_by = species
	return true


## Where its blow touches `n` (the part the move leads with first, else any other striking part: the other paw,
## the jaw, a hoof), INF if nothing does.
func _touching(n: Node3D) -> Vector3:
	var lead := strike_point()
	if contact_gap(lead, n) <= STRIKE_TOL:
		return lead
	for b: String in STRIKE_PARTS:
		var p := part_pos(b)
		if p != Vector3.INF and contact_gap(p, n) <= STRIKE_TOL:
			return p
	return Vector3.INF


## Those fighting it within `r` m: beasts set on it, people whose foe it is.
func _foes_around(r: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n: Node in get_tree().get_nodes_in_group("animal"):
		var a := n as Animal
		if a and a != self and not a.is_dead() and a.threat == self and a.global_position.distance_to(global_position) < r:
			out.append(a)
	for n: Node in get_tree().get_nodes_in_group("npc"):
		var h := n as HumanNPC
		if h and not h.is_dead() and h.foe == self and h.global_position.distance_to(global_position) < r:
			out.append(h)
	return out


## How close it has to be to start an attack: the longest reach among its moves, as measured from the clips (a wolf
## can leap from further than it can bite).
func _reach() -> float:
	var r := 0.0
	for m in _moves():
		r = maxf(r, _move_reach(m))
	return r if r > 0.0 else float(def.attack_range)


## The move it strikes with: the one it chose because it fits where the foe is now (_ready_to_strike), else the
## best fit there is. Moves in data/animals.json "attacks": {clip, windup (seconds to the blow), damage (× damage),
## arc, weight, cooldown (× attack_cooldown), bleed, lunge [start, end, max m, side deg] (carries it in, up to the
## body), hold (seconds before it may break off), when/combo/pin/toss/cripple/sweep (fight styles)}. Where each one
## reaches is measured from its clip (STRIKES), not written by hand.
func _pick_attack() -> Dictionary:
	var m := _queued
	_queued = {}
	if m.is_empty():
		m = _choose_move()
	if m.is_empty():
		var all := _moves()
		m = all[rng.randi() % all.size()] if not all.is_empty() else {"clip": "attack", "windup": float(def.attack_windup),
			"damage": 1.0, "range": float(def.attack_range), "arc": 0.4}
	_last_clip = String(m.clip)
	return m


# ---------------------------------------------------------------- locomotion

func _desired() -> Dictionary:
	var dir := Vector3.ZERO
	var speed := 0.0
	var walk := float(def.walk)
	var run := float(def.run)
	match state:
		State.WANDER, State.PATROL:
			dir = _goal - global_position
			speed = walk
		State.FLEE:
			var from := threat.global_position if threat and is_instance_valid(threat) else last_known
			var away := global_position - from
			away.y = 0.0
			away = away.normalized() if away.length() > 0.01 else -global_transform.basis.z
			dir = away if _flee_dir == Vector3.ZERO else _flee_dir * 0.6 + away * 0.4
			dir += _separation() * 0.8
			# prey can't sprint for long: after a few seconds it slows down (wolves, built for endurance, close
			# in); a wounded animal tires even faster
			# (counted over the whole chase: every fresh alarm restarted FLEE, so a hunted deer never tired)
			var tire := smoothstep(5.0, 14.0, _run_t * (1.6 if health < max_health * 0.6 else 1.0))
			speed = run * (lerpf(1.0, 0.68, tire) if is_prey() else 1.0) * mind.stamina()
		State.RECOVER:
			dir = -global_transform.basis.z
			speed = walk * 0.8
		State.INVESTIGATE:
			dir = last_known - global_position
			speed = walk * 1.3
		State.DRINK:
			if not _arrived(2.0):
				dir = _goal - global_position
				speed = walk
		State.REST:
			var lead := leader()
			if lead != self and global_position.distance_to(lead.global_position) > HERD_RADIUS * 0.8:
				dir = lead.global_position - global_position
				speed = walk
		State.FEED:
			if _carcass and is_instance_valid(_carcass):
				dir = _carcass.global_position - global_position
				var dc := dir.length()
				speed = 0.0 if dc < float(def.get("length", 1.2)) * 0.6 + 1.0 else (walk * 2.0 if dc > 20.0 else walk)
		State.STALK:
			if threat and is_instance_valid(threat):
				dir = threat.global_position - global_position
				# pack mates spread out to come at it from the sides
				var lead := leader()
				if lead != self:
					dir = dir.rotated(Vector3.UP, 0.5 * _orbit)
				speed = walk * 0.8
		State.THREAT:
			if threat and is_instance_valid(threat):
				dir = threat.global_position - global_position
				# bluff: a short step forward every second or so
				speed = walk * 0.9 if fmod(state_time, 1.3) < 0.35 else 0.0
		State.CHASE:
			if threat and is_instance_valid(threat):
				# at the nearest part of its body (a mammoth's flank, not through it to its centre), and how far that
				# is in move-range terms (to a man the plain distance)
				var near := near_spot(threat)
				dir = near - global_position
				var d := Vector2(dir.x, dir.z).length() + 0.3 - _body_r(threat)
				var strike_at := minf(_reach(), _engage_d)   # (where its blows reach, as its clips have them)
				speed = run * mind.stamina() if d > strike_at else 0.0
				if circles() and d < strike_at + 3.0:
					speed *= clampf((d - strike_at) / 3.0, 0.35, 1.0)  # gathers itself for the strike, no overrun
				# between bites a wolf or a cat does not stand in reach: it circles its target just outside it (a
				# pack further out, so they do not all bite at once), and closes again when it is ready to strike
				var pack := _herd_members().size() > 1
				var hold := _attack_cd > 0.25 or _waiting or _regroup_t > 0.0
				if pack and not hold and leader() != self and d > strike_at + 0.8 and d < 12.0:
					# the leader comes at it head on and holds its eye; the others go round to its flank and rear
					var foe_fwd := facing_of(threat)
					var from_foe := Vector3(-dir.x, 0.0, -dir.z).normalized()
					if foe_fwd.dot(from_foe) > 0.2:
						var spot := threat.global_position \
							+ (-foe_fwd * 0.5 + foe_fwd.cross(Vector3.UP) * _orbit).normalized() * strike_at
						dir = spot - global_position
				if (pack or circles()) and hold and d < 9.0:
					var ring := 5.5 if pack else float(def.attack_range) + 1.7
					if _regroup_t > 0.0:
						ring = 8.0   # bitten hard: falls back wide, licks its wounds, comes again
					var flat := Vector3(dir.x, 0.0, dir.z).normalized()
					dir = flat.cross(Vector3.UP) * _orbit + flat * clampf((d - ring) * 0.6, -0.9, 0.9)
					speed = walk * (2.4 if pack else 1.5)
				elif not pack and not circles() and _attack_cd > 0.35 and d < float(def.attack_range) + 1.5:
					# a bear or a bull does not back off between blows: it sways and paces side to side in front
					# of you, head low, and comes again
					var flat2 := Vector3(dir.x, 0.0, dir.z).normalized()
					var side := 1.0 if fmod(state_time + float(animal_id.hash() % 7), 2.6) < 1.3 else -1.0
					dir = flat2.cross(Vector3.UP) * side + flat2 * 0.15
					speed = walk * 0.55
				if _faceoff_t > 0.0:
					# squaring up: closes to ~6 m, stops for its display, then paces across the rival's front, eyes
					# locked on it (BeastPosture), sizing it up before the rush
					var flat3 := Vector3(dir.x, 0.0, dir.z).normalized()
					var ring3 := 4.0 + float(def.get("length", 1.2)) + 1.0
					if d > ring3 + 3.0:
						dir = flat3
						speed = walk * 1.6
					elif state_time < 1.1:
						dir = flat3
						speed = 0.0
					else:
						dir = flat3.cross(Vector3.UP) * _orbit + flat3 * clampf((d - ring3) * 0.4, -0.5, 0.5)
						speed = walk * 0.75
		State.HUNT_PREY:
			if threat and is_instance_valid(threat):
				dir = threat.global_position - global_position
				var dp := dir.length()
				speed = run if dp > minf(_reach() * 0.8, _engage_d) else walk
				if dp < 12.0 and dp > 3.0:
					speed = run * 1.1   # the final rush: a hunter closes faster than it can keep up for long
		State.ALERT, State.SUSPICIOUS, State.ATTACK:
			var look := last_known if state != State.ATTACK or threat == null or not is_instance_valid(threat) else near_spot(threat)   # (at the nearest part of it)
			dir = look - global_position
			speed = 0.0
			if _backstep_t > 0.0:
				speed = -float(def.walk) * 1.8  # backs off still facing it
			if state == State.ATTACK and not _lunge.is_empty() \
					and state_time >= float(_lunge.start) and state_time <= float(_lunge.end):
				dir = dir.rotated(Vector3.UP, deg_to_rad(float(_lunge.side)))
				speed = float(_lunge.speed)   # the lunge or leap carries it in (it lands where it jumped)
				if threat and is_instance_valid(threat) and contact_gap(strike_point(), threat) <= 0.05:
					speed = 0.0   # landed on it: no further, whatever the run-in left of the planned distance
					_halt = true
	if _backstep_t > 0.0 and state in [State.CHASE, State.ATTACK] and threat and is_instance_valid(threat):
		dir = threat.global_position - global_position
		speed = -float(def.walk) * 1.8
	if _limp_t > 0.0 and speed > 0.0:
		speed *= 0.6   # bitten in the legs
	if not held_by.is_empty():
		speed *= _held_drag()   # dragging the ones hanging on it (pulling back against a hold, too)
	dir.y = 0.0
	return behavior.desired(self, {"dir": dir.normalized() if dir.length() > 0.01 else Vector3.ZERO, "speed": speed})


func _move(delta: float) -> void:
	var want := _desired()
	var dir: Vector3 = want.dir
	var speed: float = want.speed
	if dir != Vector3.ZERO and speed > 0.0:
		_avoid_t -= delta
		if _avoid_t <= 0.0:
			_avoid_dir = _avoid(dir)
			_avoid_t = 0.12
		dir = _avoid_dir if _avoid_dir != Vector3.ZERO else dir
	else:
		_avoid_t = 0.0
	if dir != Vector3.ZERO:
		var target_yaw := atan2(-dir.x, -dir.z)
		rotation.y = rotate_toward(rotation.y, target_yaw, float(def.turn) * delta)
	var facing := -global_transform.basis.z
	# Animals move where they face (no sliding sideways); slow down while turning hard.
	var align := clampf(facing.dot(dir), 0.2, 1.0) if dir != Vector3.ZERO else 1.0
	if _halt:
		_halt = false
		_speed = 0.0
	elif speed < 0.0:
		_speed = speed   # springing back, facing the target
	elif state == State.ATTACK and speed > 0.0:
		_speed = speed * align   # a lunge starts at full speed
	else:
		# braking for a strike it plants its feet (a run carried into the bite slid it into its target)
		var brake := 24.0 if state == State.ATTACK else 10.0
		_speed = move_toward(_speed, speed * align, (8.0 if speed > _speed else brake) * delta)
	_push_v = HitPhysics.brake(_push_v, HitPhysics.FEET_BRAKE, delta)
	velocity.x = facing.x * _speed + _push_v.x
	velocity.z = facing.z * _speed + _push_v.z
	var t_slide := Time.get_ticks_usec()
	move_and_slide()
	PerfMonitor.add_usec(&"a_slide", int(Time.get_ticks_usec() - t_slide))
	if world and _model:
		HitPhysics.align_to_ground(_model, self, HitPhysics.ground_normal(world, global_position.x, global_position.z), 0.45, delta)
	if _speed > 0.5:
		if global_position.distance_to(_last_pos) < _speed * delta * 0.2:
			_stuck_t += delta
			if _stuck_t > 1.2:
				rotation.y += PI * 0.5 * (1.0 if rng.randf() < 0.5 else -1.0)
				_stuck_t = 0.0
				if state in [State.WANDER, State.PATROL]:
					_set_state(state)
		else:
			_stuck_t = 0.0
	_last_pos = global_position


## Steers around obstacles, water and the map edge using a few probes.
func _avoid(dir: Vector3) -> Vector3:
	var options := [0.0, 0.6, -0.6, 1.2, -1.2, 2.0, -2.0]
	for a: float in options:
		var cand := dir.rotated(Vector3.UP, a)
		if _clear(cand):
			return cand
	return dir.rotated(Vector3.UP, PI)


func _clear(dir: Vector3) -> bool:
	var ahead := global_position + dir * 3.0
	if world == null:
		return true
	if absf(ahead.x) > ForestWorld.PLAYABLE - 2.0 or absf(ahead.z) > ForestWorld.PLAYABLE - 2.0:
		return false
	var h := world.height_at(ahead.x, ahead.z)
	if h < ForestWorld.WATER_LEVEL + 0.25:
		return false
	return h <= world.height_at(global_position.x, global_position.z) + 1.4


## The terrain is one heightmap over the whole bake. Walking on it from physics is what drops the
## frame to a handful of FPS once the herd moves, so animals stand on height_at instead.
func _leave_heightmap() -> void:
	if _off_heightmap or world == null:
		return
	var body := world.get_node_or_null("TerrainBody") as CollisionObject3D
	if body == null:
		return
	add_collision_exception_with(body)
	_off_heightmap = true


func _snap_ground() -> void:
	if not _off_heightmap or world == null:
		return
	global_position.y = world.height_at(global_position.x, global_position.z) + _air
	velocity.y = 0.0


# ---------------------------------------------------------------- presentation

func _animate() -> void:
	if _anim == null:
		return
	if _grip_on != null:
		_animate_grip()
		return
	if _bite_anim_t > 0.0:
		_play("attack", false)
		return
	if behavior.animate(self):
		return
	if _dodge_t > 0.0:
		_play("run")
		_anim.speed_scale = 1.3
		return
	if _display_t > 0.0 and _speed < 0.3:
		stance(true)   # the winner's display over a beaten rival
		return
	if _speed < -0.3:
		_play("walk")
		_anim.speed_scale = -clampf(-_speed / float(def.walk), 0.6, 2.0)  # the steps run backwards
		return
	match state:
		State.ATTACK:
			return
		State.CHASE:
			if _speed < 0.3:
				stance(_faceoff_t > 0.0)   # squared up to it (a face-off opens with its display: the roar, the horn up)
				return
		State.GRAZE:
			if _lookup_t > 0.0:
				stance(false)   # head up, still, looking round: not the whole gesture every few seconds
			else:
				_play("graze")
			return
		State.DRINK, State.FEED:
			if _speed < 0.3:
				if _lookup_t > 0.0:
					stance(false)
				else:
					_play("graze")
				return
		State.ALERT, State.SUSPICIOUS, State.THREAT:
			if _speed < 0.3:
				stance(true)
				return
		State.REST:
			if _speed < 0.3:
				_play("idle")
				_anim.speed_scale = 0.35  # slow, sleepy breathing
				return
	if _speed > float(def.walk) * 1.6:
		_play("run")
		_anim.speed_scale = clampf(_speed / float(def.run), 0.6, 1.4)
	elif _speed > 0.3:
		_play("walk")
		_anim.speed_scale = clampf(_speed / float(def.walk), 0.5, 1.8)
	else:
		_play("idle")
		_anim.speed_scale = float(def.get("idle_rate", 1.0))  # the bison rig's idle swings its head round: slowed


## Standing alert: the species' alert gesture once when it first takes notice (`gesture`; a THREAT display may
## repeat it every 8 s), then still, near-frozen on its idle, the head kept on what it watches (BeastPosture).
## Looping the gesture made a mammoth wave its trunk and a bison rear its head over and over.
func stance(gesture: bool) -> void:
	if gesture and _anim.has_animation("alert"):
		var again := state == State.THREAT and _uptime - _gesture_at > 8.0
		if not _gestured or again:
			if _cur_anim != "alert" or again:
				_cur_anim = ""
				_play("alert")
				_gesture_at = _uptime
				_gestured = true
			return
		if _cur_anim == "alert" and _anim.is_playing() \
				and _anim.current_animation_position < _anim.current_animation_length - 0.08:
			return  # let the gesture finish
	_play("idle")
	_anim.speed_scale = 0.12   # all but frozen: only the slow drift of breathing


func _play(name: String, blend: bool = true) -> void:
	if _anim == null or _cur_anim == name or not _anim.has_animation(name):
		return
	_cur_anim = name
	_anim.speed_scale = 1.0
	_anim.play(name, 0.25 if blend else 0.1)


func _blood_trail(delta: float) -> void:
	if _bleed_t <= 0.0 or world == null:
		return
	_bleed_t -= delta
	_drip_accum += _speed * delta
	if _drip_accum > 2.2:
		_drip_accum = 0.0
		Gore.decal(world, global_position, 0.22)


func _leave_tracks(delta: float) -> void:
	_blood_trail(delta)
	if _speed < 0.3 or world == null or world.tracks == null:
		return
	_step_accum += _speed * delta
	if _step_accum >= 1.1:
		_step_accum = 0.0
		world.tracks.add(species, str(def.get("track", "hoof")), global_position, rotation.y)


# ---------------------------------------------------------------- persistence (carcasses only)

func save_state() -> Dictionary:
	var p := global_position
	return {"species": String(species), "id": animal_id, "pos": [p.x, p.y, p.z], "yaw": rotation.y,
		"killed_by": String(killed_by)}
