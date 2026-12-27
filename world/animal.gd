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
const STRIKE_TOL := 0.3         # m: a blow lands when its leading part comes this close to the body (fur and hide)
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
var skinned := false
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
var _wolf_reaction_t := 0.0
var _wolf_reaction := ""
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
var _open_t := 0.0     # >0 after a lunge that missed the player: it stands, and the overhead can land
var _display_t := 0.0  # >0: the winner's display (roar, horn up) over a beaten rival
## Fight tallies, read by the Beast Arena: blows started, blows that landed, blows dodged.
var tally := {"strikes": 0, "landed": 0, "dodged": 0, "grips": 0}
## Its species' way of fighting (data/animals.json "fight", see "fight styles" below).
var fight: Dictionary = {}
var _faceoff_t := 0.0  # >0: squaring up to a rival before the rush
var _limp_t := 0.0     # >0: bitten in the legs, it limps
## Hunting wounds (blows and missiles from people): every wound bleeds, a spear left in the body keeps it open
## and drags at the stride, so a speared deer slows, stumbles and goes down at the end of its blood trail.
var _bleed_rate := 0.0  # health lost per second
var _bled_by: Node3D    # who opened the wounds (credited with a kill by bleeding)
var stuck := 0          # spears and arrows lodged in the body (ThrownSpear._stick)
var spears_in := 0      # of them, spears
const PREY_SPEARS_TO_KILL := 2   # one spear in a deer slows it right down, the second brings it down
const BLEED_PER_DAMAGE := 0.012  # a 30-point wound bleeds ~0.36/s
const BLEED_CLOT := 150.0        # seconds for an open wound (nothing in it) to fall to a third
const WOUND_STAGGER := 0.22      # a blow taking this share of its health knocks it off its stride
var _pinned_t := 0.0   # >0: borne to the ground by a pounce or a slam
var _air := 0.0        # metres off the ground (tossed by horns or a trunk)
var _air_v := 0.0
var _combo_left := 0   # blows still to chain straight after the one that landed
var _anim_acc := 0.0   # time owed to the skeleton while it is off screen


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
	stamina.setup(def)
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
	Gore.own_layer(_model)
	_fix_materials(_model)
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	_anim = players[0] if not players.is_empty() else null
	if species == &"wolf" and _anim:
		# Keep the imported library intact for other instances and authoring tools.
		var original := _anim.get_animation_library(&"")
		var motion := preload("res://assets/models/animals/AN_Wolf_motion.res") as AnimationLibrary
		var library := AnimationLibrary.new()
		for clip in original.get_animation_list():
			if not motion.has_animation(clip):
				library.add_animation(clip, original.get_animation(clip))
		for clip in motion.get_animation_list():
			library.add_animation(clip, motion.get_animation(clip))
		_anim.remove_animation_library(&"")
		_anim.add_animation_library(&"", library)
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
		if world:
			SnowInteractor3D.attach(self,skels[0],world.snow,species,_anim)
		var bp := BeastPosture.new()
		bp.name = "BeastPosture"
		skels[0].add_child(bp)
		if bp.setup(skels[0]):
			_posture = bp
		else:
			bp.queue_free()
	_set_state(State.PATROL if is_predator() else State.GRAZE)
	_last_pos = global_position
	if not AnimalAnatomy.STRIKES.has(species) and _anim and not skels.is_empty():
		AnimalAnatomy.BODY[species] = AnimalAnatomy.sample_body(self, _anim, skels[0], r)
		AnimalAnatomy.STRIKES[species] = AnimalAnatomy.sample_strikes(self, _anim, skels[0], def)
		_cur_anim = ""
	if species == &"lion" and _anim and not skels.is_empty():
		lion = LionFighter.new(self)
		lion.setup(skels[0])
	var g: Dictionary = AnimalAnatomy.BODY.get(species, {})
	if not g.is_empty():
		# the solid body where the rig's trunk is (chest to rump at the height of its back), not a box centred on the
		# node: a rhino's body sits behind its origin, and others bumped into the air in front of its head
		var za := float(g.front) + r * 0.7
		var zb := float(g.rear) - r * 0.7
		cap.height = maxf(zb - za, 0.0) + r * 2.0
		cs.position = Vector3(0, float(g.y), (za + zb) * 0.5)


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


# ---------------------------------------------------------------- anatomy (world/animal_anatomy.gd)

static func contact_gap(p: Vector3, n: Node3D) -> float:
	return AnimalAnatomy.contact_gap(p, n)


static func body_of(n: Node3D) -> Array:
	return AnimalAnatomy.body_of(n)


static func facing_of(n: Node3D) -> Vector3:
	return AnimalAnatomy.facing_of(n)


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
	return _wind_carries(source, global_position) or d < 4.0


## This animal is upwind of `target`: its own scent is blowing onto them.
func gives_scent_to(target: Node3D) -> bool:
	if target is Animal:
		return (target as Animal).smells(global_position)
	return _wind_carries(global_position, target.global_position) and target.global_position.distance_to(global_position) < 40.0


func _wind_carries(from: Vector3, to: Vector3) -> bool:
	var wind := world.weather.wind_dir if world and world.weather else Vector2(0.8, 0.6)
	if wind.length() < 0.01:
		return false
	var to_them := Vector2(to.x - from.x, to.z - from.z)
	if to_them.length() < 0.01:
		return true
	return to_them.normalized().dot(wind.normalized()) > 0.5


func _line_of_sight(target_pos: Vector3) -> bool:
	# Height samples, not a ray through the 8 km heightmap. A ridge blocks sight; a tree does not.
	if world == null:
		return true
	var from := global_position + Vector3.UP * float(def.get("height", 1.0))
	if world.cave_system:
		var cave_los := world.cave_system.line_of_sight(from, target_pos)
		if cave_los >= 0:
			return cave_los == 1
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
	if source and source.is_in_group("player"):
		var book := SkillBook.of(source)
		if book:
			amount = book.animal_damage(amount)
	var region: StringName = BodyRegions.region_of_bone(bone) if bone != "" else &"torso"
	var mult := 2.2 if region == &"head" else (0.75 if region != &"torso" else 1.0)
	# beast on beast: worn down blow by blow (the cap holds even on the head), no one-bite kill through the skull
	var duel := source is Animal and not is_prey()
	health -= minf(amount * mult, max_health * BEAST_HIT_CAP) if duel else amount * mult
	if species == &"wolf" and has_meta("wolf_test_configured") and health > 0.0 and source:
		var incoming := source.global_position - global_position
		incoming.y = 0.0
		var side := facing_of(self).cross(Vector3.UP).dot(incoming.normalized())
		_wolf_reaction = "x/react_stumble" if amount * mult > max_health * 0.16 else ("x/react_front" if absf(side) < 0.35 else ("x/react_left" if side < 0.0 else "x/react_right"))
		_wolf_reaction_t = 0.75 if _wolf_reaction == "x/react_stumble" else 0.5
		_live_t = 0.0
		_windup = -1.0
		if state == State.ATTACK:
			_set_state(State.CHASE)
		_cur_anim = ""
	if not duel and BodyRegions.is_skull(bone) and amount >= float(def.get("skull", 30.0)):
		health = 0.0  # through the skull: a deer drops to an arrow, a mammoth's skull turns it
	elif is_prey() and spears_in == 0 and _weapon != null and _weapon.has_tag(&"spear"):
		health = maxf(health, max_health * 0.25)  # the first spear in the body slows it; the second brings it down
	mind.hurt(global_position, source != null and source.is_in_group("player"), _uptime)
	if not duel and health > 0.0 and source and (source.is_in_group("player") or source is HumanNPC):
		_bleed_rate += amount * mult * BLEED_PER_DAMAGE
		_bled_by = source
		if region in [&"leg_l", &"leg_r", &"arm_l", &"arm_r"]:
			_limp_t = maxf(_limp_t, 45.0)  # a spear in the leg: it can't use it properly for a long while
		if amount * mult >= max_health * WOUND_STAGGER and grip.on == null:
			# the blow lands: it buckles and is carried a step by it before it can run on
			var shove := (global_position - source.global_position)
			shove.y = 0.0
			_push_v = (_push_v + shove.normalized() * 2.5).limit_length(HitPhysics.MAX_PUSH)
			_stagger_t = maxf(_stagger_t, 0.55)
	var at := hit_pos if hit_pos != Vector3.INF else global_position + Vector3.UP * float(def.get("height", 1.0)) * 0.6
	var away := Vector3.UP
	if source:
		away = at - source.global_position
	away.y = maxf(away.y, 0.4)
	Gore.burst(world, at, away, 22 if amount >= 12.0 else 16)
	_bleed_t = 120.0  # leaves a blood trail for a while (tracking)
	_flinch()
	if _posture and health > 0.0:
		var from := source.global_position if source else at - Vector3.FORWARD
		_posture.hit(at - from, clampf(amount * mult / maxf(max_health * 0.2, 1.0), 0.3, 1.0))
	if health > 0.0 and source and grip.on == null:
		# the body twists away from the side the blow came from (the head swings off it), then squares up again
		var side := AnimalAnatomy.facing_of(self).cross(Vector3.UP).dot((source.global_position - global_position).normalized())
		var strength := clampf(amount * mult / maxf(max_health * 0.15, 1.0), 0.25, 1.0)
		_recoil_v += signf(side) * deg_to_rad(RECOIL_DEG) * strength * (1.0 if absf(side) > 0.2 else 0.0)
	if grip.on != null and (amount * mult > max_health * 0.08 or not (source is Animal or source is HumanNPC) \
			or source == grip.on):
		grip.release()   # struck hard (or bitten back by what it holds): it lets go
	if health > 0.0 and circles() and grip.held_by.is_empty() and grip.on == null:
		if _heavy:
			# a heavy blow folds it; the spring back waits until the body has been on the weapon
			_backstep_t = 0.0
			_backstep_in = maxf(_backstep_in, 0.34)
		else:
			_backstep_t = 0.3  # springs back out of reach (after the shove, see _physics_work)
		_windup = -1.0
		if species == &"wolf":
			_live_t = 0.0 # an interrupted bite cannot still deal damage during the retreat
		_lunge = {}
		if source is Animal and amount * mult > max_health * 0.15:
			_regroup_t = rng.randf_range(1.5, 3.0)  # a hard bite: it falls back and circles wide before going in again
	if health <= 0.0:
		if source and source.is_in_group("player"):
			SkillBook.note(source, &"kill_danger" if str(def.get("diet", "prey")) != "prey" else &"kill")
		die(&"player" if source and source.is_in_group("player") else &"other")
		return
	voice(&"hurt", 1.5)
	if source:
		threat = source
		last_known = source.global_position
	if is_predator():
		if health < max_health * brain.flee_line():
			calm_until = _uptime + 120.0
			_set_state(State.FLEE)
		elif source and (source.is_in_group("player") or source is HumanNPC or source is Animal):
			awareness = 1.0
			if source is Animal:
				threat = source
				brain.pack_call(source)   # the pack piles in
			if state not in [State.CHASE, State.ATTACK]:
				_set_state(State.CHASE)   # (a bite does not break a bear's swing: only a stagger does)
			_faceoff_t = 0.0
	elif is_defensive():
		if health < max_health * brain.flee_line():
			calm_until = _uptime + 120.0
			_alarm_herd(source, true)
			_set_state(State.FLEE)
		elif source and (source.is_in_group("player") or source is HumanNPC or source is Animal):
			awareness = 1.0
			calm_until = 0.0
			_alarm_herd(source, true)  # the struck one turns on you; the rest of the herd stampedes off
			if state not in [State.CHASE, State.ATTACK]:
				_set_state(State.CHASE)
			_faceoff_t = 0.0
	else:
		_alarm_herd(source, true)
		_set_state(State.FLEE)
	combat.counter(source)


## A blow's momentum `j` (N·s) along `dir`: shoves the body by its mass, and a hard shove staggers a living one
## (a club knocks a wolf back; a mammoth hardly moves).
func hit_impulse(j: float, dir: Vector3) -> void:
	if _ragdoll:
		_ragdoll.strike(j, dir, global_position + Vector3.UP * float(def.get("height", 1.0)) * 0.5)   # limp: the body takes it
		return
	var dv := HitPhysics.push_velocity(j, dir, HitPhysics.species_mass(species))
	_push_v = (_push_v + dv).limit_length(HitPhysics.MAX_PUSH)
	# how hard it is shaken, for its build: a mammoth stands where a deer goes over (profile "stability")
	var shake := dv.length() / maxf(float(def.get("stability", 1.0)), 0.3)
	if lion and not is_dead() and lion.react(shake, dir):
		return   # the lion's own reaction by force and side (bowled right over: the shared ragdoll below)
	if not is_dead() and shake >= KNOCK_OVER and _tumble == Tumble.NONE and grip.on == null:
		knock_down(clampf(0.5 + shake * 0.08, 0.6, 1.3), null)   # bowled over: off its feet, up again
		return
	if not is_dead() and shake > STUMBLE and shake <= HitPhysics.STAGGER_PUSH:
		_stagger_t = maxf(_stagger_t, clampf(shake * 0.2, 0.1, 0.22))   # a stumble: a step to catch itself, no more
		return
	if not is_dead() and shake > HitPhysics.STAGGER_PUSH:
		_stagger_t = maxf(_stagger_t, clampf(dv.length() * 0.18, 0.2, 0.9))
		_bite_anim_t = 0.0
		if state == State.ATTACK and _windup >= 0.0:
			_windup = -1.0  # the bite or lunge is broken off before it lands
			_lunge = {}
			_attack_cd = maxf(_attack_cd, 0.8)


## Its wounds on its running: every wound costs it pace (down to 45 % near death), and each spear or arrow still in
## the body drags at it (a deer with two spears in it runs at about half speed).
func wound_factor() -> float:
	var hp := lerpf(0.45, 1.0, clampf(health / maxf(max_health, 1.0), 0.0, 1.0))
	return hp * pow(0.55, mini(spears_in, 3)) * pow(0.85, mini(stuck - spears_in, 4))


## A spear or an arrow has lodged in it (ThrownSpear._stick). Prey takes two spears: the second one kills.
func lodge(spear: bool, by: Node3D) -> void:
	if is_dead():
		return
	stuck += 1
	if not spear:
		return
	spears_in += 1
	if is_prey() and spears_in >= PREY_SPEARS_TO_KILL:
		health = 0.0
		var by_player := is_instance_valid(by) and by.is_in_group("player")
		if by_player:
			SkillBook.note(by, &"kill")
		die(&"player" if by_player else &"other")


## Open wounds drain it; with nothing left in them they slowly close. Bleeding out counts as the hunter's kill.
func _bleed(delta: float) -> void:
	if _bleed_rate <= 0.0:
		return
	health -= _bleed_rate * delta
	_bleed_t = maxf(_bleed_t, 30.0)  # the trail goes on while it bleeds
	if stuck == 0:
		_bleed_rate *= exp(-delta / BLEED_CLOT)
		if _bleed_rate < 0.02:
			_bleed_rate = 0.0
	if health <= 0.0:
		health = 0.0
		var by_player := is_instance_valid(_bled_by) and _bled_by.is_in_group("player")
		if by_player:
			SkillBook.note(_bled_by, &"kill_danger" if str(def.get("diet", "prey")) != "prey" else &"kill")
		die(&"player" if by_player else &"other")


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


## The tip of its snout (where its teeth, horns or trunk are).
func nose() -> Vector3:
	var g: Dictionary = AnimalAnatomy.BODY.get(species, {})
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
	return Vector2(to.x, to.z).length() + 0.3 - AnimalAnatomy.body_radius(n)


# ---------------------------------------------------------------- the grip (world/animal_grip.gd)

var _recoil_v := 0.0           # rad/s: twisting away from a blow (decays, AnimalLocomotion.move)
const STUMBLE := 0.5           # m/s of shove (÷ stability): from here a blow makes it stumble…
const KNOCK_OVER := 4.0        # …and from here it bowls it over (staggers lie between)
const RECOIL_DEG := 110.0      # → about 11° of twist from a full-strength blow
var _live_t := 0.0             # >0: its blow is live (STRIKE_WINDOW)
var _live_on: Node3D = null
var _live_dmg := 0.0
var _live_hit: Array[Node3D] = []
## Its jaws locked on a body, and the beasts hanging on it (AnimalGrip).
var grip := AnimalGrip.new(self)
## How it fights: moves, the blow, what a landed blow does (AnimalCombat).
var combat := AnimalCombat.new(self)
## How it moves: where it wants to go, the move, steering, its feet on the ground (AnimalLocomotion).
var locomotion := AnimalLocomotion.new(self)
## How it goes down and gets up: ragdoll, lying, rising, thrown (AnimalFalls).
var falls := AnimalFalls.new(self)
## What it has left in it: running, blows, dodges and holds spend it (AnimalStamina).
var stamina := AnimalStamina.new(self)
## What it decides: its state from its needs, fear, the player, people and other beasts (AnimalBrain).
var brain := AnimalBrain.new(self)
## The cave lion's own fighting (world/lion_fighter.gd); null for every other species.
var lion: LionFighter = null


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
	if not falls.ragdoll_fall(_push_v + away, maxf(seconds, 0.9), 2.5):
		falls.fall(0.45, maxf(seconds - 0.45, 0.4))   # (a rig without joints: it collapses on its clip)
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
	if falls.ragdoll_fall(_push_v + Vector3.UP * up, flight + rng.randf_range(0.9, 1.5), up * 1.4):
		voice(&"hurt", 0.5)
		return
	# a rig without joints (bison, rhino): a scripted arc, a cartwheel and its death clip for the fall
	_air_v = up
	_air = 0.01
	_spin = TAU * maxf(roundf(flight * 1.1), 1.0) if _air_v > 3.5 else 0.0
	_spin_side = 1.0 if rng.randf() < 0.5 else -1.0
	_air_time = 0.0
	_air_total = maxf(flight, 0.05)
	falls.fall(flight + 0.25, rng.randf_range(0.8, 1.4))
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
	# winded, or getting its breath back standing: it pants
	_posture.pant = 1.0 if stamina.winded() or (stamina.fraction() < 0.55 and absf(_speed) < float(def.walk) * 1.2) else 0.0
	_posture.gait = clampf(absf(_speed) / maxf(float(def.run), 0.1), 0.0, 1.0)
	# at rest a wolf breathes every ~2 s, a mammoth every ~6 s
	_posture.breath_period = 2.2 * pow(HitPhysics.species_mass(species) / 40.0, 0.2)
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
	var momentum := Vector3.ZERO
	if species == &"wolf":
		# _push_v is applied separately. Carry the stride through the fall.
		momentum = -global_basis.z * _speed
		if _ragdoll:
			var tone := _ragdoll.sim.get_node("Tone") as RagdollTone
			tone.alive = false
		if _anim:
			_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
			_anim_acc = 0.0
	killed_by = cause
	if grip.on != null:
		grip.release(false)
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
		# The death clip used to play over a locked standing pose, so the body tipped over at hip height and hung there.
		# A jointed rig goes limp and falls; a rig without joints still plays its clip.
		var carry := Vector3(_push_v.x, _air_v, _push_v.z) + momentum
		_air = 0.0
		_air_v = 0.0
		if _model:
			_model.position = Vector3.ZERO
			_model.basis = Basis.from_scale(_model.basis.get_scale())
		falls._unlock_fall_pose()
		if falls.ragdoll_fall(carry, 0.9, 0.5):
			collision_layer = 4
		elif not _rag_spec.is_empty() and _rag_spec[0] == null:
			falls.tip_over()
		else:
			falls._lock_fall_pose()
			_play("death", false)
	voice(&"death", 10.0)
	if world:
		Gore.decal(world, global_position, clampf(float(def.get("length", 1.4)) * 0.65, 0.3, 1.6))
	died.emit(self)


# ---------------------------------------------------------------- interaction (carcass)

func get_display_name() -> String:
	var n := Loc.t("ANIMAL_%s" % String(species).to_upper())
	return Loc.t("CARCASS_OF", {"name": n}) if is_dead() else n


func get_interactions(player: Node) -> Array:
	if not is_dead() or butchered:
		return []
	var ok: bool = player.inventory.has_tag(&"tool_knife")
	# One kneel with the knife: hide, meat, bones and sinew all at once, and the carcass is gone.
	return [{"action": &"interact", "text": Loc.t("ACT_BUTCHER") if ok else Loc.t("NEED_TOOL_KNIFE"),
		"hold": 2.0, "enabled": ok}]


func perform_interaction(player: Node, _action: StringName) -> void:
	if not is_dead() or butchered or not player.inventory.has_tag(&"tool_knife"):
		return
	var loot: Dictionary = def.get("loot", {})
	var share := 0.5 if ItemDB.animals.has(killed_by) else 1.0  # a predator already ate part of it
	if not skinned:
		var hides := maxi(1, int(round(int(loot.get("hide", 1)) * share)))
		var book := SkillBook.of(player)
		if book:
			hides += book.hide_extra()
		player.give_item(&"hide", hides)
		SkillBook.note(player, &"skin")
		skinned = true
		_bare_hide()
		if species == &"deer" and world:
			world.add_journal("JOURNAL_HUNT")
		if world:
			world.mark_day("skin")
	for id: String in loot.keys():
		if id == "hide":
			continue
		var n := maxi(1, int(round(int(loot[id]) * share)))
		var book := SkillBook.of(player)
		if book and id == "meat_raw":
			n += book.meat_extra()
		player.give_item(StringName(id), n)
	# Tendons are recovered during butchering, alongside the animal's bones.
	if int(loot.get("bone", 0)) > 0:
		player.give_item(&"sinew", maxi(1, int(round(int(loot["bone"]) * share * 0.5))))
	butchered = true
	SkillBook.note(player, &"butcher")
	Sfx.play(&"rustle", global_position)
	queue_free()  # all taken: nothing is left lying there


## The pelt is gone: the body reads as meat and muscle, and it stays where it fell.
func _bare_hide() -> void:
	if _model == null:
		return
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var src := mi.get_active_material(s)
			if not src is BaseMaterial3D:
				continue
			var m := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
			m.albedo_color = Color(0.62, 0.34, 0.28)
			mi.set_surface_override_material(s, m)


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
				var denned := has_meta("cave_den") and world and world.cave_system
				if denned:
					radius = 6.0  # a bear at home in its den keeps to it
				for attempt in 8:   # not back to where it met danger
					var a := rng.randf() * TAU
					_goal = home + Vector3(cos(a), 0, sin(a)) * rng.randf_range(radius * 0.3, radius)
					if denned:
						_goal.y = home.y
						if world.cave_system.cave_at(_goal + Vector3.UP * 0.5) == null:
							_goal = home
							continue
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
	if PerfMonitor.is_off(&"animals"):
		if visible:
			set_live(false)
		return
	var t0 := Time.get_ticks_usec()
	_physics_work(delta)
	PerfMonitor.add_usec(&"animals", int(Time.get_ticks_usec() - t0))


func _physics_work(delta: float) -> void:
	locomotion.leave_heightmap()
	_uptime += delta
	_wolf_reaction_t = maxf(_wolf_reaction_t - delta, 0.0)
	stamina.tick(delta)
	if lion:
		lion.physics(delta)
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
	if not is_dead():
		_bleed(delta)
	if is_dead():
		if _ragdoll:
			# killed while limp: the body falls on as it will and, once still, keeps the pose it lies in; the carcass
			# (butchering, feeding) is moved to where it came to rest
			_rag_t += delta
			if _rag_t > 1.4 and _rag_t - delta <= 1.4:
				_ragdoll.settle_down()
			if _rag_t > 7.0 or (_rag_t > 2.0 and falls.ragdoll_resting()):
				falls.lay_corpse()
			return
		if _tumble != Tumble.NONE:
			_tumble = Tumble.NONE   # killed while thrown or down: the death clip takes over
			falls.end_hold()
			if _model:
				_model.position = Vector3.ZERO
		# a carcass keeps the momentum of the killing blow, slides off steep ground and lies along the slope
		if world:
			var n := locomotion.sampled_normal()
			# always on the ground (snap_ground holds it there, so is_on_floor() never reports it): it slides to a stop
			# or down a steep slope, never on and on with the last shove
			_push_v = HitPhysics.corpse_slide(_push_v, n, delta)
			if _hold == null and not falls.tipped:  # a limp body already lies as the ground is
				HitPhysics.align_to_ground(_model, self, n, 1.0, delta)
		velocity.x = _push_v.x
		velocity.z = _push_v.z
		move_and_slide()
		locomotion.snap_ground()
		return
	if _stagger_t > 0.0:
		# knocked off its stride: carried by the shove, braking on its feet
		_stagger_t -= delta
		_push_v = HitPhysics.brake(_push_v, HitPhysics.FEET_BRAKE * (0.1 if _air > 0.0 else 0.6), delta)
		_speed = 0.0
		velocity.x = _push_v.x
		velocity.z = _push_v.z
		move_and_slide()
		if not falls.update_tumble(delta):
			_animate()
		_pace_anim(delta)
		locomotion.snap_ground()
		if lion:
			lion.after_pose()
		return
	state_time += delta
	_attack_cd = maxf(_attack_cd - delta, 0.0)
	_open_t = maxf(_open_t - delta, 0.0)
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
			stamina.on_dodge()
		if _dodge_in < 0.0:
			_dodge_from = null
	_run_t = _run_t + delta if state == State.FLEE else maxf(_run_t - delta * 0.3, 0.0)
	if _backstep_in >= 0.0:
		_backstep_in -= delta
		if _backstep_in < 0.0 and grip.held_by.is_empty():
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
		brain.think(THINK_INTERVAL)
		_think_t = THINK_INTERVAL
		PerfMonitor.add_usec(&"a_think", int(Time.get_ticks_usec() - t_think))
	grip.answer()
	if not grip.apart.is_empty():
		grip.update_apart(delta)
	combat.update(delta)
	if has_meta("wolf_test_pair"):
		return # the two bodies move together until the bite releases
	if not grip.hold(delta):
		locomotion.move(delta)
	behavior.physics(self, delta)
	_animate()
	_pace_anim(delta)
	_leave_tracks(delta)
	locomotion.snap_ground()
	if lion:
		lion.after_pose()


## Makes a sound (Sfx.play_animal: a dropped-in recording if there is one, and a subtitle), at most once per
## `cooldown` seconds per kind of sound.
func voice(event: StringName, cooldown := 4.0) -> void:
	if _uptime < float(_voice_next.get(event, -1.0)) or not is_inside_tree() \
			or behavior.has("quiet") and event not in [&"hurt", &"death"]:   # a hare only ever screams
		return
	_voice_next[event] = _uptime + cooldown
	Sfx.play_animal(species, event, global_position + Vector3.UP * float(def.get("height", 1.0)) * 0.8)
	_carry(event)


## How far a voice carries, × the listener's hearing (data "hearing", m).
const VOICE_REACH := {&"roar": 2.0, &"hurt": 1.4, &"attack": 1.0, &"stamp": 1.0, &"growl": 0.8, &"eat": 0.45}


## Every animal within earshot hears it (AnimalBrain.hear): a roar from 80 m, the crunch of a kill from 15.
func _carry(event: StringName) -> void:
	var loud := float(VOICE_REACH.get(event, 0.0))
	if loud <= 0.0:
		return
	for n: Node in get_tree().get_nodes_in_group("animal"):
		var o := n as Animal
		if o == null or o == self or o.is_dead():
			continue
		var reach := float(o.def.get("hearing", 30.0)) * loud
		if o.global_position.distance_squared_to(global_position) < reach * reach:
			o.brain.hear(event, global_position, self)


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


## A prey it cannot see, only smell. Not where the animal is — a point upwind, where the scent is coming from.
func _scent_lead() -> Vector3:
	var reach := float(def.get("smell", 40.0))
	var sight := float(def.sight)
	var found := false
	for n: Node in get_tree().get_nodes_in_group("animal"):
		var prey := n as Animal
		if prey == null or prey == self or prey.is_dead() or not prey.is_prey():
			continue
		if prey.max_health > float(def.get("max_prey_health", 1e9)):
			continue
		var d := prey.global_position.distance_to(global_position)
		if d > reach or d < 8.0 or not smells(prey.global_position):
			continue
		if d < sight and _line_of_sight(prey.global_position + Vector3.UP):
			continue
		found = true
		break
	if not found or world == null or world.weather == null:
		return Vector3.INF
	var wind := world.weather.wind_dir
	if wind.length() < 0.01:
		return Vector3.INF
	wind = wind.normalized()
	return global_position - Vector3(wind.x, 0.0, wind.y) * 20.0


## A hunter this animal has not seen, close enough that the wind brings its scent. Null when one is already
## near enough to bolt from (that is `_predator_near`).
func _scented_predator() -> Animal:
	var best: Animal = null
	var best_d := float(def.get("smell", 40.0))
	for n: Node in get_tree().get_nodes_in_group("animal"):
		var hunter := n as Animal
		if hunter == null or hunter == self or hunter.is_dead() or not hunter.is_predator():
			continue
		var d := hunter.global_position.distance_to(global_position)
		if d < 12.0 or d >= best_d or not smells(hunter.global_position):
			continue
		best = hunter
		best_d = d
	return best


## Where a smell seems to come from: toward the source, but only as far as the nose can place it.
func _scent_point(src: Node3D) -> Vector3:
	var to := src.global_position - global_position
	to.y = 0.0
	if to.length() < 0.1:
		return src.global_position
	return global_position + to.normalized() * minf(to.length(), 14.0)


## The whole herd bolts the same way: away from the threat, as seen from the herd's centre.
## `wounded`: one of them was struck (blood, a scream): every mate in earshot runs, not only the ones beside
## the hunter. A mere sighting still only makes the far ones look up.
func _alarm_herd(source: Node3D, wounded := false) -> void:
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
		if panic or wounded or (source and a.global_position.distance_to(source.global_position) < 12.0):
			a.awareness = 1.0
			a._set_state(State.FLEE)
		elif a.state in [State.IDLE, State.GRAZE, State.WANDER, State.REST, State.DRINK]:
			a.awareness = maxf(a.awareness, 0.55)
			a._set_state(State.ALERT)  # the rest of the herd looks up; only the ones beside the hunter bolt


# ---------------------------------------------------------------- attack


# ---------------------------------------------------------------- locomotion


# ---------------------------------------------------------------- presentation

## A body you can see, or one in a fight, keeps a full skeleton. The rest of the herd advances in short steps.
func _watched() -> bool:
	if state in [State.CHASE, State.ATTACK, State.FLEE] or _bite_anim_t > 0.0 or _stagger_t > 0.0:
		return true
	if grip.on != null or not grip.held_by.is_empty():
		return true
	if not is_inside_tree():
		return true
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return true
	if global_position.distance_squared_to(cam.global_position) <= 256.0:  # 16 m: a turn would show them at once
		return true
	return cam.is_position_in_frustum(global_position + Vector3.UP * 1.2)


func _pace_anim(delta: float) -> void:
	if _anim == null or is_dead():
		return
	if _watched():
		if _anim.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE:
			if _anim_acc > 0.0:
				_anim.advance(_anim_acc)
				_anim_acc = 0.0
			_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
		return
	if _anim.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL:
		_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_anim_acc += delta
	if _anim_acc >= 0.08:
		_anim.advance(_anim_acc)
		_anim_acc = 0.0


func _animate() -> void:
	if _anim == null:
		return
	if species == &"wolf" and _wolf_reaction_t > 0.0 and _anim.has_animation(_wolf_reaction):
		_play(_wolf_reaction)
		return
	if lion and lion.animate():
		return
	if grip.on != null:
		grip.animate()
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
	if species == &"wolf" and _speed > 0.3:
		# Hysteresis keeps a wolf pacing near a threshold from restarting a stride.
		if _speed > (4.8 if _cur_anim == "run" else 5.4):
			_play("run")
			_anim.speed_scale = _speed / float(def.run)
		elif _speed > (2.15 if _cur_anim == "trot" else 2.45):
			_play("trot")
			_anim.speed_scale = _speed / 3.6
		else:
			_play("walk")
			_anim.speed_scale = _speed / float(def.walk)
	elif _speed > float(def.walk) * 1.6:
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
	var fade := 0.25 if blend else 0.1
	if species == &"wolf":
		fade = 0.12 if blend else 0.06
	_anim.play(name, fade)


func _blood_trail(delta: float) -> void:
	if _bleed_t <= 0.0 or world == null:
		return
	_bleed_t -= delta
	# A still wound drips in place. A run flicks the drops farther apart and stretches them.
	var moving := _speed
	_drip_accum += delta * (0.4 + moving * 0.22)
	if _drip_accum < 1.0:
		return
	_drip_accum = 0.0
	var fresh := clampf(_bleed_t / 120.0, 0.2, 1.0)
	var run := clampf(moving / 7.0, 0.0, 1.0)
	var size := lerpf(0.07, 0.18, fresh) * lerpf(1.15, 0.75, run)
	size *= 0.55 if max_health < 30.0 else 1.0
	var along := Vector3.ZERO
	if run > 0.3:
		along = -global_transform.basis.z * lerpf(1.2, 2.3, run)
	Gore.decal(world, global_position, size, along)


func _leave_tracks(delta: float) -> void:
	_blood_trail(delta)
	if _speed < 0.3 or world == null or world.tracks == null:
		return
	_step_accum += _speed * delta
	if _step_accum >= 1.1:
		_step_accum = 0.0
		var soft_snow := world.snow != null and world.snow.depth_at(global_position) >= 0.012 and FootprintProfile.for_species(species) != null
		if not soft_snow:
			world.tracks.add(species, str(def.get("track", "hoof")), global_position, rotation.y)
		var running := _speed > float(def.walk) * 1.6
		if running and world.submersion_depth(global_position + Vector3.UP * 0.05) > 0.02:
			DustFx.puff(world, global_position, 0.4 + HitPhysics.species_mass(species) / 3000.0)   # (a splash)
		elif running and not soft_snow and HitPhysics.species_mass(species) >= 500.0:
			# the big beasts' stride: the ground takes it
			DustFx.puff(world, global_position, 0.3 + HitPhysics.species_mass(species) / 4000.0)
			Sfx.play_animal(species, &"step", global_position, -2.0)


# ---------------------------------------------------------------- persistence (carcasses only)

func save_state() -> Dictionary:
	var p := global_position
	return {"species": String(species), "id": animal_id, "pos": [p.x, p.y, p.z], "yaw": rotation.y,
		"killed_by": String(killed_by), "skinned": skinned}
