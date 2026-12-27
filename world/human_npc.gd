class_name HumanNPC
extends CharacterBody3D
## Tribe member (GDD §7). Perception-based (sight with line of sight + FOV, hearing, seeing gestures),
## behaviour from faction temper × relation, a day in camp, and the animals around them:
##   day:    IDLE / SIT by the fire / PATROL / GATHER → WORK → DELIVER / SOCIAL / TEND a wounded kinsman /
##           HUNT (two armed members, once a day) / SLEEP by the fire at night (one keeps watch)
##   player: SUSPICIOUS → INVESTIGATE → WARN (territory) → COMBAT (armed) / FLEE (unarmed or hurt) → RECOVER
##           friendly: GREET (open-palm gesture). No shared language: offerings (E) and barter (R).
##   raids:  a night war party (Raids) moves as one: RAID approach → stalk behind trunks / mock charges → COMBAT;
##           a badly hurt raider runs, recovers and comes back to the stalk; at the end they withdraw.
##   beasts: armed people fight predators that come close (together, from slots around it, spears thrown
##           first), everyone else runs to the fire; big cats and bears are only faced by three or more.
## Fighting: one attacks at a time (TribeGroup tokens), the others hold a spear-length back, circle and feint;
## the one behind you steps in if you turn your back.
## spears are thrown from 6–15 m; a hit during the wind-up interrupts the attack; the group falls back when
## half of its fighters are badly hurt. Movement: paths through camp (NpcNav), the head turns before the
## body, turning on the spot steps the feet.

signal died(npc: HumanNPC)

enum State { IDLE, SIT, PATROL, GATHER, SUSPICIOUS, INVESTIGATE, WARN, COMBAT, FLEE, RECOVER, GREET, DEAD,
	SLEEP, WORK, DELIVER, SOCIAL, HUNT, TEND, RAID }
const WALK := 1.6
const RUN := 4.6
const SIDE_STEP := 1.0
## Turning: fast pivot standing, wide arcs at speed; the turn eases in and out instead of a constant spin.
const STATIONARY_TURN := 6.5  # rad/s
const TURN_ACCEL := 18.0       # rad/s²
const ACCEL := 3.6  # m/s² — a walk builds up over a step or two instead of snapping to speed
const DECEL := 5.5
const PICK_NEXT := 1.2   # m: the next waypoint is taken this far before reaching the current one
const SLOW_DOWN := 1.8   # m: walkers ease off over the last stretch to a goal
const PERSONAL := 1.0    # m: people keep this much room from one another and from the player
const STRIDE_CLIPS := ["walk", "run"]
const SIGHT := 34.0
const FOV := 210.0
const HEARING := 24.0
const ATTACK_MIN_RANGE := 1.25
const ATTACK_RANGE := 1.9
## Against a man: he stands off out of reach, and the thrust goes in on a lunging step.
const LUNGE_RANGE := 2.7
const LUNGE_SPEED := 3.4
const LUNGE_STOP := 1.6    # m: the step ends with the point in the foe, not with the body
const MEASURE := 2.9       # m: the distance kept between exchanges
const MEASURE_SPENT := 3.9 # m: and when out of breath
const COMBAT_ROOM := 1.6   # m: fighters keep room to use a spear beside one another
const WIND_THRUST := 0.24  # breath one thrust costs; it comes back at WIND_BACK a second
const WIND_BACK := 0.1
## What an armed man fights with. A band is a mix: each member takes the next of these by his place in the group.
const WEAPONS := [&"spear", &"club", &"bow"]
## The club goes in close and lands on the overhead swing the same clip carries (combat/thrust is a sword blow).
const CLUB_RANGE := 2.2
const CLUB_STOP := 1.05
const CLUB_MIN := 0.8      # closer than this he has no room to swing
const CLUB_HEAD := 0.72    # m from the grip to the head (SM_Item_club at CLUB_SCALE)
const CLUB_SCALE := 1.15
const CLUB_DAMAGE := 24.0
const CLUB_BREAKS := 18.0  # stamina a blocked club takes on top of the block itself
## The archer: his distance, and the beats of a shot.
const BOW_NEAR := 5.0
const BOW_KEEP := 13.0
const BOW_FAR := 22.0
const SHOT_RAISE := 0.35
const SHOT_DRAWN := 1.0
const SHOT_LOOSE := 1.2
const SHOT_END := 1.75
const SHOT_PAUSE := 1.5
const ARROW_SPEED := 32.0
const BOLT_TIME := 2.2     # s: he runs from a man on top of him this long, then has to turn and stand
const ATTACK_WINDUP := 0.56  # contact frame in bake_human_combat.py
const ATTACK_COMMIT := 0.36
const ATTACK_COOLDOWN := 1.8
const THROW_MIN := 6.0
const THROW_MAX := 15.0
const THROW_RELEASE := 0.68  # THROW_FRAME 17 / 25 fps
## Bodies with their own motion-captured clips (tools/blender/rig_sapiens_ual.py): [thrust hit, commit, throw release].
const CLIP_TIMES := [0.43, 0.28, 0.28]
const HIP := 1.03  # hip height of SK_Human_SapiensM: its walk and run cover WALK and RUN
## Clips of the "combat" / "life" libraries that loop, when a body carries them as combat_* / life_*.
const LOOPED := ["guard", "strafe_l", "strafe_r", "sleep", "work", "step"]
const THROW_SPEED := 16.0
const THROW_SCATTER := 0.03  # m off the mark for each metre of range
const ARROW_QUIVER := 8
const SPEAR_TIP := 1.31  # model origin is the grip, with the tip along +Y
const SPEAR_BUTT := 0.6  # the shaft's butt end behind the grip (SM_Item_spear spans -0.6 … 1.31 on Y)
const DAMAGE := 18.0
## A blow to the skull at least this hard kills (an arrow at half draw, a club, a spear; not a fist or a weak knife).
const SKULL := 14.0
const WARN_TIME := 6.0
const BEAST_SCAN := 0.5
const HUNT_OUT := Vector2(50.0, 85.0)  # how far from camp the hunting ground lies
const HUNT_TIME := 260.0
## The builds: [model SK_Human_<..> (tools/blender/rig_tripo_people.py), scale, tint over the whole body, sheet other
## than the model's own (T_Human_<model>_<..>.jpg, tools/blender/paint_people.py)].
const BODY_STYLES := {
	"M1": ["SapiensM", Vector3(1.02, 0.96, 1.0), Color.WHITE, ""],
	"M2": ["SapiensM", Vector3(1.08, 0.94, 1.05), Color(0.94, 0.92, 0.9), ""],
	"M3": ["SapiensM", Vector3(0.96, 0.98, 0.96), Color(1.0, 0.97, 0.92), "white"],
	"F1": ["SapiensF", Vector3.ONE, Color.WHITE, "second"],
	"F2": ["SapiensF", Vector3.ONE, Color.WHITE, ""],
	"NM1": ["NeanderthalM", Vector3.ONE, Color.WHITE, ""],
	"NM2": ["NeanderthalM", Vector3(1.05, 0.98, 1.05), Color(0.96, 0.93, 0.9), "second"],
	"NM3": ["NeanderthalM", Vector3(0.97, 1.02, 0.98), Color.WHITE, ""],
	"NF1": ["NeanderthalF", Vector3(0.98, 1.01, 0.98), Color.WHITE, "second"],
	"NF2": ["NeanderthalF", Vector3.ONE, Color.WHITE, ""],
	"GREY1": ["Grey", Vector3.ONE, Color.WHITE, ""],
	"GREY2": ["Grey", Vector3(1.05, 0.98, 1.05), Color(0.94, 0.92, 0.9), "second"],
	"GREY3": ["Grey", Vector3(0.96, 1.03, 0.97), Color(0.84, 0.85, 0.88), ""],
	"CHIEF": ["Chief", Vector3.ONE, Color.WHITE, ""],
	"URA": ["Ura", Vector3.ONE, Color.WHITE, ""],
	"NUA": ["Nua", Vector3.ONE, Color.WHITE, ""],
	"BORG": ["Borg", Vector3.ONE, Color.WHITE, ""],
	"SEYA": ["Seya", Vector3.ONE, Color.WHITE, ""],
	"TIKH": ["Tikh", Vector3.ONE, Color.WHITE, ""],
	"HOLM": ["Holm", Vector3.ONE, Color.WHITE, ""],
	"IRSA": ["Irsa", Vector3.ONE, Color.WHITE, ""],
}
## A tribe's own cast over its people's clothes.
const FACTION_LOOK := {
	&"kharum": Color(1.0, 0.97, 0.93),
	&"varkai": Color(0.93, 0.93, 0.95),
	&"north": Color(1.0, 1.0, 1.0),
	&"tua": Color(1.0, 0.98, 0.95),  # the player's own
}
## Day activities by temper: [state, weight].
const DAY_PLAN := {
	&"peaceful": [[State.GATHER, 5], [State.WORK, 2], [State.SOCIAL, 2], [State.SIT, 2]],
	&"wary": [[State.WORK, 3], [State.PATROL, 2], [State.SOCIAL, 2], [State.SIT, 3], [State.GATHER, 1]],
	&"territorial": [[State.PATROL, 4], [State.WORK, 2], [State.SOCIAL, 2], [State.SIT, 2]],
}
## What they do with their hands (ChorePose) where they sit by the fire, by the fire at work, and at the store.
const SIT_JOBS := [&"warm", &"eat", &"sharpen", &"roast", &"knap"]
const FIRE_JOBS := [&"roast", &"pound", &"knap"]
const STORE_JOBS := [&"scrape", &"cut", &"chop", &"pound"]
## Eyes on the work: someone busy notices the player this much less.
const BUSY := 0.6
const GATHER_ITEMS := [&"berries", &"stick", &"fiber", &"mushroom"]

var npc_id := ""
var faction: StringName
var variant := "M1"
var factions: Factions
var world: ForestWorld
var group: TribeGroup
var health := 100.0
var max_health := 100.0
var tower_archer := false
var weapon: StringName = &""  # one of WEAPONS; "" = given out by place in the band when he enters the world
var _bow_pose: BowPose
var _shot_at: Node3D  # whom a tower archer is shooting at (foe stays whoever attacked him)
var _bolt_t := -3.0  # >0: the archer runs to open the distance; it counts on down to -3, when he may again
var armed := false
var spears := 0  # a spearman's: the one in hand and those to throw. The last one is never thrown.
var arrows := 0  # a tower archer's quiver; nothing refills it
var territory_radius := -1.0  # use the faction default unless the guard has a local assignment
var warn_time := WARN_TIME
var state: State = State.IDLE
var state_time := 0.0
var awareness := 0.0
var last_known := Vector3.ZERO
var home := Vector3.ZERO
var post := Vector3.ZERO
var greeted_until := 0.0
var foe: Node3D = null  # what this person is fighting (the player or an animal)
var being_tended := false
var carrying: StringName = &""
## Set by whoever sent him (Bands, Story): the places he works at in turn [{at, face, chore, time, carry}]. It takes the
## place of the day in camp.
var errand: Array = []
var pack := {}  # item -> count: what else is found on him
var chore: StringName = &""  # what he does where he sits or works now
var _face_at := Vector3.INF  # and what he looks at while he does it
var _stop := 0
var _stop_t := 0.0
var _chores: ChorePose
## Night war party member (Raids): orders come from the party, not from the camp day.
var raider := false
var looted := false  # a body is searched once
var rot := 0.0  # in-game seconds dead (Corpses)
## Siege: a raider who keeps running into the player's wall in the fight hacks at it until it falls.
const SIEGE_EVERY := 2.0
const SIEGE_DAMAGE := 9.0
const SIEGE_FORGET := 3.0
var _siege_wall: BuildingPiece = null
var _siege_seen := 0.0  # seconds since he last ran into it
var _siege_t := 0.0
var raid_mode := &""  # approach, stalk, feint, attack, withdraw
var _raid_goal := Vector3.ZERO
var _torch_light: OmniLight3D
## Hit-location health per body region; a cutting weapon severs a region that reaches 0.
var region_hp := {&"head": 45.0, &"torso": 999.0, &"arm_l": 35.0, &"arm_r": 35.0, &"leg_l": 45.0, &"leg_r": 45.0}
var severed: Array[StringName] = []
var bleeding := 0.0  # health lost per second
var _bleed_drip := 0.0
var _skel: Skeleton3D
var _severed_mod: SeveredBones
var _stagger_t := 0.0
var _fall_tw: Tween  # the drop a club leaves him in; killed before the next one so they don't stack
var _death_dir := Vector3.ZERO  # the killing blow, applied to the pose after the clip stops
var _death_region: StringName = &"torso"
var _ragdoll: Ragdoll  # the limp body after death
var _limp_t := 0.0
var _flinch: HitFlinch
var _last_hit_at := Vector3.INF  # where the last blow landed (world): the ragdoll is struck there
var _dodge_t := 0.0  # >0 while it skips back and aside out of a blow it saw coming
var _dodge_dir := Vector3.ZERO
var _wary := 0.0  # rises with every blow taken: a hurt fighter raises the guard sooner
## Shove from a blow or a projectile (m/s, horizontal), braked on the feet (HitPhysics); a corpse slides it off.
var _push_v := Vector3.ZERO
var _stride := Vector3.ZERO  # its own walking/running velocity, kept apart from shoves (_push_v)
var _guard_t := 0.0
var _react_t := 0.0
var _react_clip := ""
var _limp := 1.0
var _strafe_dir := 1.0

var _goal := Vector3.ZERO
var _travel := Vector3.ZERO
var _speed := 0.0
var _turning := false
var _yaw_v := 0.0
var _lean := Vector2.ZERO   # pitch (forward), roll (into the turn) of the model
var _prev_speed := 0.0
var _crowd: Array[Node3D] = []
var _detour := Vector3.ZERO
var _detour_t := 0.0
var _path := PackedVector3Array()
var _path_i := 0
var _path_goal := Vector3.INF
var _path_t := 0.0
var _face_meshes: Array[MeshInstance3D] = []   # meshes carrying the expr_* blend shapes (new hominin models)
var _hurt_face_t := 0.0
var _uptime := 0.0
var _think_t := 0.0
var _scan_t := 0.0
var _attack_cd := 0.0
var _attack_time := -1.0
var _hit_t := ATTACK_WINDUP       # the thrust's contact, the point of no return and the throw's release, per body
var _commit_t := ATTACK_COMMIT
var _release_t := THROW_RELEASE
var _attack_kind := &"thrust"
var _lunge := 0.0       # m/s of the step the thrust goes in on
var _wind := 1.0        # breath: attacks spend it; a spent fighter hangs back and hits less often
var _spent := false
var _nerve := 0.4       # runs once his health falls below this share
var _exchange_at := 0.0 # _uptime of the last blow given, taken or tried
var _attack_target := Vector3.ZERO
var _avoid_until := 0.0
var _flee_from: Node3D = null
var _duration := 10.0
var _partner: HumanNPC = null
var _patient: HumanNPC = null
var _hunting := false
var _hunt_phase := &""
var _hunt_goal := Vector3.ZERO
var _hunt_t := 0.0
var _prey: Animal = null
var _thrown: Array = []  # ThrownSpear nodes still lying where they fell
var _model: Node3D
var _leg := 1.0  # leg length against the body the clips were recorded for
var _body_model: String
const HEARD_STEPS := 24.0  # m: how far off a walking man is heard
var _walked := 0.0
var _voice_pitch := randf_range(0.9, 1.08)  # his own voice, the same every time he cries out
var _anim: AnimationPlayer
var _cur_anim := ""
var _spear: Node3D
var _spear_hand := -1
var _spear_axis := Vector3.ZERO
var _carry_node: Node3D
var _carry_hand := -2  # -2 unknown, -1 no bone
var _anim_acc := 0.0
var _vis_acc := 0.0
var _look: Marker3D
var _look_mods: Array[LookAtModifier3D] = []
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var rng := RandomNumberGenerator.new()


func setup(p_id: String, p_faction: StringName, p_variant: String, p_factions: Factions, p_world: ForestWorld,
		p_home: Vector3, p_post: Vector3, seed: int) -> void:
	npc_id = p_id
	faction = p_faction
	variant = p_variant
	factions = p_factions
	world = p_world
	home = p_home
	post = p_post
	position = p_post
	rng.seed = seed
	_strafe_dir = -1.0 if seed % 2 == 0 else 1.0
	armed = bool(factions.def_of(faction).get("armed", false))
	spears = 2 if armed else 0
	_nerve = lerpf(0.18, 0.42, float(absi(seed) % 100) / 100.0)  # some break early, some hardly at all


func temper() -> StringName:
	return StringName(str(factions.def_of(faction).get("temper", "wary")))


func is_dead() -> bool:
	return state == State.DEAD


## Outside the player's bubble the body stops thinking and leaves the physics world.
func set_live(on: bool) -> void:
	set_physics_process(on)
	set_process(on)
	visible = on
	if is_dead():
		return
	if on:
		collision_layer = Animal.LAYER_CREATURE
		collision_mask = 1 | 32
	else:
		collision_layer = 0
		collision_mask = 0
		velocity = Vector3.ZERO
		_stride = Vector3.ZERO


## Free for a camp job (not fighting, fleeing, hunting or asleep).
func is_idle_for_work() -> bool:
	return not is_dead() and errand.is_empty() and state in [State.IDLE, State.SIT, State.PATROL, State.SOCIAL, State.WORK, State.GATHER]


func _ready() -> void:
	collision_layer = Animal.LAYER_CREATURE
	collision_mask = 1 | 32  # 32: doorway slabs that stop soldiers and let the player through
	floor_snap_length = 0.5
	platform_floor_layers = 1   # only the ground carries a body (not a beast or a man it stands against)
	platform_wall_layers = 0
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	add_to_group("npc")
	add_to_group("interactable")
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cs.shape = cap
	add_child(cs)
	var style: Array = BODY_STYLES.get(variant, [])
	_body_model = variant if style.is_empty() else style[0]
	_model = AssetLib.instance("res://assets/models/humans/SK_Human_%s.gltf" % _body_model)
	# The exported mesh already faces +Z, the same direction as the NPC body.
	add_child(_model)
	Gore.own_layer(_model)
	_tune_skin(_model)
	style_outfit(_model, variant, faction)
	var tall := 1.75
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		tall = mi.mesh.get_aabb().end.y * _model.scale.y
		if mi.mesh and mi.mesh.get_blend_shape_count() > 0:
			_face_meshes.append(mi)
	cap.height = clampf(tall * 0.95, 1.5, 1.9)  # a head to hit on the tall and on the short; 1.9 still passes the caves
	cs.position.y = cap.height * 0.5
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	_anim = players[0] if not players.is_empty() else null
	if _anim:
		for n in ["idle", "walk", "run", "alert", "sit"]:
			if _anim.has_animation(n):
				_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		_center_mocap()
		if _anim.has_animation(&"combat_thrust"):
			_libraries_from_clips()
			_hit_t = CLIP_TIMES[0]
			_commit_t = CLIP_TIMES[1]
			_release_t = CLIP_TIMES[2]
		else:
			for kind in ["combat", "life"]:
				var lib_path := "res://assets/models/humans/AN_%s_%s.tres" % [_body_model, kind]
				if ResourceLoader.exists(lib_path):
					_anim.add_animation_library(StringName(kind), load(lib_path))
	var skels := _model.find_children("*", "Skeleton3D", true, false)
	_skel = skels[0] if not skels.is_empty() else null
	if world:
		SnowInteractor3D.attach(self,_skel,world.snow,&"human",_anim)
	if _skel:
		_leg = _skel.get_bone_global_rest(_skel.find_bone("thigh_l")).origin.y * _model.scale.y / HIP
		_add_look_at()
		_add_forearm_twist()
		_severed_mod = SeveredBones.new()
		_skel.add_child(_severed_mod)
		_add_spring_bones()
		_flinch = HitFlinch.new()
		_skel.add_child(_flinch)  # last: it bends whatever the clip and the look-at made
	if armed:
		_take_arms()
	if _skel and _skel.find_bone("middle_01_r") >= 0:
		_chores = ChorePose.on(self, _skel, world)
	process_priority = 1  # place the spear after AnimationPlayer has posed the hand
	_set_state(State.SIT if not tower_archer and rng.randf() < 0.5 else State.IDLE)


## A body that carries its own clips (combat_thrust, life_sleep, …) gets its "combat" and "life" libraries from them.
func _libraries_from_clips() -> void:
	var libs := {}
	for clip_name: StringName in _anim.get_animation_list():
		var s := String(clip_name)
		for kind: String in ["combat", "life"]:
			if not s.begins_with(kind + "_"):
				continue
			var short := s.trim_prefix(kind + "_")
			var clip := _anim.get_animation(clip_name)
			if short in LOOPED:
				clip.loop_mode = Animation.LOOP_LINEAR
			if not libs.has(kind):
				libs[kind] = AnimationLibrary.new()
			(libs[kind] as AnimationLibrary).add_animation(StringName(short), clip)
	for kind: String in libs:
		_anim.add_animation_library(StringName(kind), libs[kind])


## The forearm twist joint takes part of the hand's twist, so the wrist doesn't pinch when the hand turns.
func _add_forearm_twist() -> void:
	if _skel.find_bone("lowerarm_twist_01_l") < 0:
		return
	var tw := BoneTwistDisperser3D.new()
	tw.name = "ForearmTwist"
	_skel.add_child(tw)
	tw.setting_count = 2
	for i in 2:
		var side := "_l" if i == 0 else "_r"
		tw.set_root_bone_name(i, "lowerarm" + side)
		tw.set_end_bone_name(i, "hand" + side)


## Tinted materials shared by every NPC dressed alike ([source material, tint] -> material): a camp of twenty is a
## handful of materials, not a hundred.
static var _dressed: Dictionary = {}


static func style_outfit(model: Node3D, body: String, tribe: StringName) -> void:
	var style: Array = BODY_STYLES.get(body, [])
	if style.is_empty():
		return
	model.scale = style[1]
	_dye(model, style, tribe)


static func _dye(model: Node3D, style: Array, tribe: StringName) -> void:
	var tint: Color = style[2] * FACTION_LOOK.get(tribe, Color.WHITE)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			# from the mesh's own material, so dressing a body twice changes nothing
			var source := mesh.mesh.surface_get_material(i) as BaseMaterial3D
			if source == null or not String(source.resource_name).ends_with("_Body"):
				continue
			var key := [source, tint.to_html(), style[3]]
			if not _dressed.has(key):
				var material := source.duplicate() as BaseMaterial3D
				material.albedo_color *= tint
				if style[3] != "":
					material.albedo_texture = load("res://assets/models/humans/textures/T_Human_%s_%s.jpg" % [style[0], style[3]])
				_dressed[key] = material
			mesh.set_surface_override_material(i, _dressed[key])


func _center_mocap() -> void:
	# Existing Sapiens assets were exported with the recording's starting position baked in.
	for name in [&"walk", &"run"]:
		if not _anim.has_animation(name):
			continue
		var clip := _anim.get_animation(name)
		var track := clip.find_track(NodePath("Human_rig/Skeleton3D:Root"), Animation.TYPE_POSITION_3D)
		if track < 0 or clip.track_get_key_count(track) == 0:
			continue
		var start: Vector3 = clip.track_get_key_value(track, 0)
		if Vector2(start.x, start.z).length() < 0.5:
			continue
		var offset := Vector3(start.x, 0.0, start.z)
		for i in clip.track_get_key_count(track):
			var key: Vector3 = clip.track_get_key_value(track, i)
			clip.track_set_key_value(track, i, key - offset)


static var _skin_materials: Dictionary = {}


static func _tune_skin(root: Node) -> void:
	Animal._fix_materials(root)  # hair / beard / fur trims are alpha-tested strand cards
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if _skin_materials.has(m):
				mi.set_surface_override_material(s, _skin_materials[m])
				continue
			if m is BaseMaterial3D and String(m.resource_name).ends_with("_Skin"):
				var d := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
				d.subsurf_scatter_enabled = true
				d.subsurf_scatter_strength = 0.35
				d.metallic_specular = 0.28
				_skin_materials[m] = d
				mi.set_surface_override_material(s, d)
			elif m is BaseMaterial3D and String(m.resource_name).ends_with("_Eye"):
				var d := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
				d.albedo_color *= Color("d0c2b3")
				d.roughness = 0.38
				d.metallic_specular = 0.25
				_skin_materials[m] = d
				mi.set_surface_override_material(s, d)


## Head and neck turn toward what the person attends to before the body follows (LookAtModifier3D).
func _add_look_at() -> void:
	_look = Marker3D.new()
	_look.name = "LookTarget"
	_look.top_level = true
	add_child(_look)
	_look.global_position = global_position + global_transform.basis.z * 4.0 + Vector3.UP * 1.6
	var model_fwd := Vector3(0, 0, 1)  # the rig faces +Z in model space
	# [bone, influence, duration, yaw range, pitch range] — together about ±80° of head turn, like a real neck
	for spec: Array in [["neck_01", 0.45, 0.6, 90.0, 50.0], ["head", 0.8, 0.35, 110.0, 60.0]]:
		var bone := _skel.find_bone(spec[0])
		if bone < 0:
			continue
		var rest := _skel.get_bone_global_rest(bone).basis
		var mod := LookAtModifier3D.new()
		mod.name = "Look_%s" % spec[0]
		mod.bone_name = spec[0]
		mod.forward_axis = _closest_axis(rest, model_fwd) as SkeletonModifier3D.BoneAxis
		mod.primary_rotation_axis = (_closest_axis(rest, Vector3.UP) / 2) as Vector3.Axis
		mod.use_angle_limitation = true
		mod.symmetry_limitation = true
		mod.primary_limit_angle = deg_to_rad(spec[3])
		mod.primary_damp_threshold = 0.7
		mod.use_secondary_rotation = true
		mod.secondary_limit_angle = deg_to_rad(spec[4])
		mod.secondary_damp_threshold = 0.6
		mod.duration = spec[2]
		mod.transition_type = Tween.TRANS_SINE
		mod.ease_type = Tween.EASE_IN_OUT
		mod.influence = spec[1]
		_skel.add_child(mod)
		mod.target_node = mod.get_path_to(_look)
		_look_mods.append(mod)


## The bone-local axis (as a SkeletonModifier3D.BoneAxis: +X, −X, +Y, −Y, +Z, −Z) closest to `dir`.
static func _closest_axis(basis: Basis, dir: Vector3) -> int:
	var best := 0
	var best_dot := -INF
	for i in 3:
		var axis := Vector3.ZERO
		axis[i] = 1.0
		var d := (basis * axis).normalized().dot(dir)
		if d > best_dot:
			best_dot = d
			best = i * 2
		if -d > best_dot:
			best_dot = -d
			best = i * 2 + 1
	return best


## Secondary motion: strip skirt and long hair swing on their bone chains (hominin models only).
func _add_spring_bones() -> void:
	var chains: Array = []  # [root, end, stiffness, drag, gravity, radius]
	for k in 8:
		if _skel.find_bone("skirt_%d_1" % k) >= 0:
			chains.append(["skirt_%d_1" % k, "skirt_%d_2" % k, 2.4, 0.5, 0.4, 0.025])
	for k in 3:
		if _skel.find_bone("hair_%d_1" % k) >= 0:
			chains.append(["hair_%d_1" % k, "hair_%d_2" % k, 1.0, 0.55, 0.9, 0.03])
	if chains.is_empty():
		return
	var sim := SpringBoneSimulator3D.new()
	sim.name = "SpringBones"
	_skel.add_child(sim)
	sim.setting_count = chains.size()
	for i in chains.size():
		var c: Array = chains[i]
		var root := _skel.find_bone(c[0])
		var end := _skel.find_bone(c[1])
		sim.set_root_bone_name(i, c[0])
		sim.set_end_bone_name(i, c[1])
		sim.set_extend_end_bone(i, true)
		sim.set_end_bone_length(i, _skel.get_bone_rest(end).origin.length() if end >= 0 else 0.15)
		sim.set_stiffness(i, c[2])
		sim.set_drag(i, c[3])
		sim.set_gravity(i, c[4])
		sim.set_radius(i, c[5])
		sim.set_enable_all_child_collisions(i, true)
		if root < 0:
			push_warning("spring chain without bones: %s" % c[0])
	# the sculpted body with its own clips has heavy thighs (~0.13 m): the skirt is kept off them
	var thighs := 0.125 if _anim and _anim.has_animation(&"combat_thrust") else 0.085
	for b: Array in [["thigh_l", thighs, 0.45], ["thigh_r", thighs, 0.45], ["spine_03", 0.13, 0.32]]:
		if _skel.find_bone(b[0]) < 0:
			continue
		var cap := SpringBoneCollisionCapsule3D.new()
		cap.bone_name = b[0]
		cap.radius = b[1]
		cap.height = b[2]
		cap.position_offset = Vector3(0, b[2] * 0.45, 0)  # capsule axis runs along the bone
		sim.add_child(cap)


func _take_arms() -> void:
	if tower_archer:
		weapon = &"bow"
	elif weapon == &"":
		var place := group.members.find(self) if group else -1
		weapon = WEAPONS[(place if place >= 0 else absi(npc_id.hash())) % WEAPONS.size()]
	if weapon != &"spear":
		spears = 0
	if weapon != &"bow":
		_attach_spear()
	elif _skel:
		if arrows <= 0:
			arrows = ARROW_QUIVER
		var bow := AssetLib.instance(AssetLib.item_model_path(&"bow"))
		bow.name = "BowHold"
		add_child(bow)
		var nocked := AssetLib.instance(AssetLib.item_model_path(&"arrow"))
		nocked.name = "Nocked"
		nocked.visible = false
		add_child(nocked)
		_bow_pose = BowPose.new()
		_bow_pose.name = "BowPose"
		_bow_pose.body = self
		_bow_pose.setup(_skel, bow, nocked)
		_skel.add_child(_bow_pose)
		_skel.move_child(_bow_pose, 0)  # before the forearm twist, which follows the wrists it leaves


## Something to strike or shoot with in his hands right now.
func _weapon_ready() -> bool:
	if weapon == &"bow":
		return arrows > 0 and _bow_pose != null
	return is_instance_valid(_spear) and _spear.visible


## The spear or club in the right hand.
func _attach_spear() -> void:
	if _skel == null:
		return
	_spear_hand = _skel.find_bone("hand_r")
	if _spear_hand < 0:
		return
	_spear = AssetLib.instance(AssetLib.item_model_path(weapon))
	_spear.name = "SpearHold"
	add_child(_spear)


## The spear in hand as a segment in the world [butt, tip], or [] without one. Projectiles that strike the shaft
## glance off it (ThrownSpear); the guard itself is no shield against them.
func spear_segment() -> Array:
	if weapon != &"spear" or not is_instance_valid(_spear) or not _spear.visible or is_dead() or _spear_axis == Vector3.ZERO:
		return []
	var grip := _spear.global_position
	return [grip - _spear_axis * SPEAR_BUTT, grip + _spear_axis * SPEAR_TIP]


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"npc_vis", int(Time.get_ticks_usec() - t0))


## Close, on screen, or in a fight: the face and the spear update every frame. The rest catch up in short steps.
func _watched() -> bool:
	if state == State.COMBAT or _attack_time >= 0.0 or _stagger_t > 0.0:
		return true
	if not is_inside_tree():
		return true
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return true
	if global_position.distance_squared_to(cam.global_position) <= 256.0:
		return true
	return cam.is_position_in_frustum(global_position + Vector3.UP * 1.4)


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


func _process_work(delta: float) -> void:
	if not _watched():
		_vis_acc += delta
		if _vis_acc < 0.08:
			return
		delta = _vis_acc
		_vis_acc = 0.0
	else:
		_vis_acc = 0.0
	if is_instance_valid(_spear):
		_pose_spear(delta)
	if is_instance_valid(_carry_node) and _skel:
		if _carry_hand < -1:
			_carry_hand = _skel.find_bone("hand_l")
		if _carry_hand >= 0:
			var xf := _skel.global_transform * _skel.get_bone_global_pose(_carry_hand)
			_carry_node.global_position = xf.origin + xf.basis.y.normalized() * 0.09
	_update_look(delta)


## His own weapon lies beside him while his hands are busy or he sleeps.
func _laid_down() -> bool:
	return (state == State.SLEEP and _speed < 0.2) or (_chores != null and _chores.busy() and _chores.kind != &"watch")


func _pose_club() -> void:
	if _laid_down():
		var f := global_transform.basis.z
		var s := global_transform.basis.x
		_spear_axis = f
		_spear.global_transform = Transform3D(Basis(s, f, s.cross(f)).scaled(Vector3.ONE * CLUB_SCALE),
			global_position - s * 0.5 - f * 0.1 + Vector3.UP * 0.08)
		return
	# it follows the fist: out on the thumb's side, as the clip's sword does
	var to_world := _skel.global_transform
	var hand := _skel.get_bone_global_pose(_spear_hand).origin
	var fingers := (_skel.get_bone_global_pose(_skel.find_bone("middle_01_r")).origin - hand).normalized()
	var axis := _skel.get_bone_global_pose(_skel.find_bone("index_01_r")).origin \
		- _skel.get_bone_global_pose(_skel.find_bone("pinky_01_r")).origin
	axis = (to_world.basis * axis).normalized()
	var across := axis.cross((to_world.basis * fingers).normalized()).normalized()
	_spear_axis = axis
	_spear.global_transform = Transform3D(Basis(across, axis, across.cross(axis)).scaled(Vector3.ONE * CLUB_SCALE),
		to_world * (hand + fingers * 0.075))


func _pose_spear(delta: float, immediate := false) -> void:
	if weapon == &"club":
		_pose_club()
		return
	var hand := _skel.global_transform * _skel.get_bone_global_pose(_spear_hand)
	var forward := global_transform.basis.z
	var side := global_transform.basis.x
	var axis := (Vector3.UP * 0.92 + forward * 0.35 - side * 0.16).normalized()
	if _attack_time >= 0.0 and _attack_kind == &"throw":
		var to_t := _attack_target - hand.origin
		axis = (to_t.normalized() + Vector3.UP * 0.12).normalized()
	elif _attack_time >= 0.0 or _cur_anim.begins_with("combat/"):
		var pitch := 0.10
		if _attack_time >= 0.0:
			var to_chest := _attack_target - hand.origin
			pitch = clampf(to_chest.y / maxf(0.7, Vector2(to_chest.x, to_chest.z).length()), -0.42, 0.42)
		axis = (forward + Vector3.UP * pitch).normalized()
	elif is_dead():
		axis = (-forward + Vector3.UP * 0.02).normalized()
	elif _laid_down():
		axis = (forward + side * 0.3).normalized()
	if immediate or _spear_axis == Vector3.ZERO:
		_spear_axis = axis
	else:
		_spear_axis = _spear_axis.lerp(axis, 1.0 - exp(-delta * 12.0)).normalized()
	var across := _spear_axis.cross(forward if absf(_spear_axis.dot(forward)) < 0.8 else side).normalized()
	var grip := hand.origin + hand.basis.y.normalized() * 0.055
	if _laid_down():
		grip = global_position + side * 0.55 + Vector3.UP * 0.05  # laid down beside the sleeper
	_spear.global_transform = Transform3D(Basis(across, _spear_axis, across.cross(_spear_axis)), grip)


## What the eyes follow: the foe, the stranger, the partner, the next step of the path.
func _look_point() -> Vector3:
	var eye := Vector3.UP * 1.55
	if foe and is_instance_valid(foe) and state in [State.COMBAT, State.FLEE]:
		return foe.global_position + Vector3.UP * (1.3 if foe is Animal else 1.55)
	var p := _player()
	if p and awareness > 0.3 and state in [State.SUSPICIOUS, State.INVESTIGATE, State.WARN, State.GREET]:
		return p.global_position + eye
	if state == State.SOCIAL and is_instance_valid(_partner):
		return _partner.global_position + eye
	if state == State.TEND and is_instance_valid(_patient):
		return _patient.global_position + Vector3.UP * 0.6
	if state == State.SIT:
		return home + Vector3.UP * 0.3
	if _speed > 0.3 and _path_i < _path.size():
		return _path[_path_i] + eye
	return global_position + global_transform.basis.z * 4.0 + eye


func _update_look(delta: float) -> void:
	if _look_mods.is_empty():
		return
	var off := is_dead() or state in [State.SLEEP, State.WORK] or (_chores != null and _chores.busy()) or (_attack_time >= 0.0) or _react_t > 0.0 \
		or (state == State.HUNT and _hunt_phase == &"butcher")
	for i in _look_mods.size():
		var want := 0.0 if off else (0.45 if i == 0 else 0.8)
		_look_mods[i].influence = move_toward(_look_mods[i].influence, want, delta * 3.0)
	var want_at := _look_point()
	var to_t := want_at - global_position
	to_t.y = 0.0
	var fwd := global_transform.basis.z
	if to_t.length() > 0.3 and fwd.dot(to_t.normalized()) < -0.2:
		want_at = global_position + fwd * 4.0 + Vector3.UP * 1.55  # behind: the body turns first, not the neck
	_look.global_position = _look.global_position.lerp(want_at, 1.0 - exp(-delta * 6.0))


# ---------------------------------------------------------------- perception

func _player() -> Node3D:
	return world.player as Node3D if world else null


func _sees(p: Node3D) -> float:
	if p.get("spectating") == true:
		return 0.0
	var to_p := p.global_position - global_position
	var d := to_p.length()
	var vis: float = p.visibility_factor() if p.has_method("visibility_factor") else 1.0
	if state == State.SLEEP:
		vis *= 0.0  # eyes closed: only noise wakes a sleeper
	elif chore != &"" and chore != &"watch" and awareness < 0.3:
		vis *= BUSY
	var range := SIGHT * vis
	var s := 0.0
	if d < range:
		var fwd := global_transform.basis.z  # model faces +Z
		var flat := Vector3(to_p.x, 0, to_p.z).normalized()
		if rad_to_deg(Vector3(fwd.x, 0, fwd.z).normalized().angle_to(flat)) <= FOV * 0.5 and _los(p.global_position + Vector3.UP * 1.3):
			s = 1.0 - d / range
	var noise: float = p.noise_level() if p.has_method("noise_level") else 0.3
	var hearing := HEARING * (0.45 if state == State.SLEEP else 1.0)
	if d < hearing * noise:
		s = maxf(s, 0.8 * (1.0 - d / (hearing * noise)))
	return s


func _los(target: Vector3) -> bool:
	if world == null or not is_inside_tree():
		return true
	var from := global_position + Vector3.UP * 1.6
	var under := world.cave_system.line_of_sight(from, target) if world.cave_system else -1
	if under == 0:
		return false
	for i in 3 if under < 0 else 0:  # under the hill the heightmap is overhead, not in the way
		var p := from.lerp(target, float(i + 1) / 4.0)
		if world.height_at(p.x, p.z) > p.y + 0.35:
			return false
	var q := PhysicsRayQueryParameters3D.create(from, target, 1)
	var skip: Array[RID] = [get_rid()]
	var terrain := world.get_node_or_null("TerrainBody") as CollisionObject3D
	if terrain:
		skip.append(terrain.get_rid())
	q.exclude = skip
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## The nearest animal that endangers this person or their kin (predators close by or hunting one of us,
## defensive beasts that are charging).
func _beast_threat() -> Animal:
	var best: Animal = null
	var best_d := 32.0
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if a.is_dead():
			continue
		var d := a.global_position.distance_to(global_position)
		if d >= best_d:
			continue
		var on_us: bool = a.threat == self or (a.threat is HumanNPC and (a.threat as HumanNPC).faction == faction)
		var charging := a.state in [Animal.State.CHASE, Animal.State.ATTACK]
		var danger := false
		if a.is_predator():
			danger = on_us or d < (14.0 if state != State.SLEEP else 6.0)
		elif a.is_defensive():
			danger = charging and (on_us or d < 10.0)
		if danger and (d < 8.0 or on_us or _los(a.global_position + Vector3.UP)):
			best = a
			best_d = d
	return best


## Nearest living prey animal in view (for hunters).
func _find_prey(radius: float) -> Animal:
	var best: Animal = null
	var best_d := radius
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if a.is_dead() or not a.is_prey() or a.max_health > 160.0:
			continue
		var d := a.global_position.distance_to(global_position)
		if d < best_d and _los(a.global_position + Vector3.UP * 0.8):
			best = a
			best_d = d
	return best


# ---------------------------------------------------------------- interaction (offerings & barter)

func get_display_name() -> String:
	return Loc.t("NPC_%s" % String(faction).to_upper())


func get_status_text() -> String:
	if is_dead():
		return Loc.t("NPC_DEAD")
	if state == State.SLEEP:
		return Loc.t("NPC_ASLEEP")
	return Loc.t("STANCE_%s" % String(factions.stance(faction)).to_upper())


func _best_offering(inv: Inventory) -> StringName:
	var best: StringName = &""
	var best_v := 0
	for s: ItemStack in inv.slots:
		if s == null:
			continue
		var v := factions.want_value(faction, s.id)
		if v > best_v:
			best_v = v
			best = s.id
	return best


## What a fallen man carried: a little of his clan's goods, cord, bone, now and then a dressing or a ration.
## Raiders went out for a fight and carry more for it.
func _search_body(player: Node) -> void:
	if looted:
		return
	looted = true
	var found := {}
	var gives: Dictionary = factions.def_of(faction).get("gives", {})
	for k: String in gives.keys():
		var id := StringName(k)
		var d := ItemDB.get_item(id)
		if d and not d.has_durability() and rng.randf() < 0.5:
			found[id] = int(found.get(id, 0)) + maxi(1, int(gives[k]))
	found[&"fiber"] = int(found.get(&"fiber", 0)) + rng.randi_range(1, 3)
	if rng.randf() < 0.55:
		found[&"sinew"] = rng.randi_range(1, 2)
	if rng.randf() < 0.4:
		found[&"flint"] = rng.randi_range(1, 2)
	if rng.randf() < (0.45 if raider else 0.2):
		found[&"bandage"] = 1
	if rng.randf() < (0.4 if raider else 0.25):
		found[&"meat_dried"] = 1
	if rng.randf() < (0.35 if raider else 0.15):
		found[&"rope"] = 1
	if rng.randf() < 0.15:
		found[&"hide"] = 1
	for id: StringName in pack:
		found[id] = int(found.get(id, 0)) + int(pack[id])
	var names: PackedStringArray = []
	for id: StringName in found.keys():
		player.give_item(id, int(found[id]))
		names.append("%s ×%d" % [ItemDB.get_item(id).display_name(), int(found[id])])
	Sfx.play(&"cloth", global_position + Vector3.UP * 0.4, 0.0)
	Events.toast(Loc.t("MSG_SEARCHED", {"items": ", ".join(names)}), &"good")


func _gift() -> StringName:
	var gives: Dictionary = factions.def_of(faction).get("gives", {})
	var keys := gives.keys()
	return StringName(str(keys[rng.randi() % keys.size()])) if not keys.is_empty() else &""


func get_interactions(player: Node) -> Array:
	if is_dead():
		var opts: Array = []
		if not looted:
			opts.append({"action": &"interact", "text": Loc.t("ACT_SEARCH_BODY"), "hold": 1.4, "enabled": true})
		if player.get("carried_body") is Dictionary and (player.carried_body as Dictionary).is_empty():
			var logs: bool = player.has_method("is_carrying_logs") and player.is_carrying_logs()
			opts.append({"action": &"alt_interact", "text": Loc.t("ACT_HANDS_FULL") if logs else Loc.t("ACT_CARRY_BODY"),
				"hold": 0.8, "enabled": not logs})
		return opts
	if state in [State.COMBAT, State.FLEE, State.SLEEP, State.HUNT] or factions.stance(faction) == &"hostile":
		return []
	var inv: Inventory = player.inventory
	var offer := _best_offering(inv)
	var opts: Array = []
	if offer != &"":
		var name := ItemDB.get_item(offer).display_name()
		opts.append({"action": &"interact", "text": Loc.t("ACT_OFFER", {"item": name}), "hold": 0.8, "enabled": true})
		if factions.relation(faction) >= Factions.WARY:
			opts.append({"action": &"alt_interact", "text": Loc.t("ACT_BARTER", {"item": name}), "hold": 0.8, "enabled": true})
	else:
		opts.append({"action": &"interact", "text": Loc.t("ACT_NOTHING_TO_OFFER"), "hold": 0.0, "enabled": false})
	return opts


func perform_interaction(player: Node, action: StringName) -> void:
	if is_dead():
		if action == &"alt_interact":
			if player.has_method("pick_up_body") and not is_queued_for_deletion() \
					and not (player.has_method("is_carrying_logs") and player.is_carrying_logs()):
				player.pick_up_body({"rot": rot, "faction": String(faction), "look": DeadBody.look_of(self)})
				if player.get("carried_body") is Dictionary and not (player.carried_body as Dictionary).is_empty():
					if not looted:
						_search_body(player)  # what he carried comes along with him
					queue_free()
		else:
			_search_body(player)
		return
	var inv: Inventory = player.inventory
	var offer := _best_offering(inv)
	if offer == &"" or not inv.remove_item(offer, 1):
		return
	var value := factions.want_value(faction, offer)
	match action:
		&"interact":
			factions.change(faction, float(value), &"offering")
			_caption("CAPTION_THANKS")
		&"alt_interact":
			var gift := _gift()
			if gift != &"":
				player.give_item(gift, 1)
			factions.change(faction, 1.0, &"barter")
			_caption("CAPTION_BARTER")
	factions.meet(faction)
	_face(player.global_position)
	_set_state(State.GREET)


func _caption(key: String) -> void:
	if bool(Settings.get_value("accessibility", "subtitles")):
		Sfx.caption.emit(Loc.t(key))


# ---------------------------------------------------------------- damage

func is_guarding() -> bool:
	return _guard_t > 0.0


func is_staggered() -> bool:
	return _stagger_t > 0.0


## Damage with hit location. weapon = the item that hit (cutting weapons can sever); heavy = charged blow.
func take_damage(amount: float, source: Node3D = null, hit_pos: Vector3 = Vector3.INF,
		weapon: ItemData = null, heavy: bool = false, projectile: bool = false) -> void:
	_hurt_face_t = 1.4
	var bone := BodyRegions.bone_at(_skel, hit_pos) if hit_pos != Vector3.INF else ""
	var region: StringName = BodyRegions.region_of_bone(bone) if bone != "" else &"torso"
	if region in severed:
		region = &"torso"
	var cutting := weapon != null and weapon.has_tag(&"tool_axe")
	var at := hit_pos if hit_pos != Vector3.INF else global_position + Vector3.UP * 1.2
	_last_hit_at = at
	if is_dead():
		# Corpses can still be dismembered with a cutting weapon.
		if cutting and region != &"torso":
			region_hp[region] = float(region_hp[region]) - amount
			Gore.burst(world, at, Vector3.UP, 10)
			if float(region_hp[region]) <= 0.0 and Gore.enabled():
				sever(region, source)
		return
	var dmg := amount * float(BodyRegions.MULT.get(region, 1.0))
	var blocked := false
	if _guard_t > 0.0 and source and not projectile and region != &"leg_l" and region != &"leg_r":
		var to_src := (source.global_position - global_position).normalized()
		if global_transform.basis.z.dot(to_src) > 0.3:
			blocked = true
			if not heavy:  # caught on the shaft: he answers at once
				_guard_t = minf(_guard_t, 0.22)
				_attack_cd = minf(_attack_cd, 0.2)
			dmg *= 0.35  # blocked with the spear shaft
			Sfx.play(&"parry", at, 0.0)
			if heavy:
				stagger(0.8)
	# Through the skull: only a charged blow or a spear or arrow driven home does it; a quick swipe to the head
	# hurts badly (×2.5) but does not end the fight on its own.
	if not blocked and region not in severed and BodyRegions.is_skull(bone) and amount >= SKULL and (heavy or projectile):
		dmg = maxf(dmg, health)
	health -= dmg
	region_hp[region] = float(region_hp[region]) - dmg
	if _flinch and source and health > 0.0:
		var fold := 0.0 if blocked else (0.32 if heavy else 0.0)
		_flinch.hit(at - source.global_position, clampf(dmg / 18.0, 0.3, 1.0) * (0.35 if blocked else 1.0), region, fold)
	_wary = minf(_wary + 0.5, 1.5)
	_exchange_at = _uptime
	Gore.burst(world, at, (at - (source.global_position if source else at + Vector3.FORWARD)).normalized(), 24 if heavy else 16)
	if not blocked:
		if source is HumanNPC and not projectile:  # (the player's own blows and the arrows bring their own sound)
			Sfx.play(Sfx.body_hit(weapon), at, 0.0 if heavy else -3.0)
		if health > 0.0 and _speaks():
			Sfx.play(_voice(&"hurt"), at, 0.0, 0.04, _voice_pitch)
	if health > 0.0 and not blocked and weapon != null and weapon.has_tag(&"blunt") and heavy:
		knock_down(1.15, source)  # a club puts a man on the ground; the next clean blow ends him
	elif health > 0.0 and heavy:
		stagger(0.6)
	elif _attack_time >= 0.0 and _attack_time < (SHOT_LOOSE if _attack_kind == &"shoot" else _commit_t):
		_cancel_attack()  # a blow during the wind-up spoils the attack
	_hit_reaction(source, at)
	var by_player := source != null and source.is_in_group("player")
	if by_player:
		factions.change(faction, -40.0, &"attacked")
		_rally(source)
	_wound_effects(region)
	# Only a charged blow takes a head or a limb off someone still standing (a corpse can be cut up at leisure).
	if cutting and heavy and region != &"torso" and float(region_hp[region]) <= 0.0 and Gore.enabled():
		sever(region, source)
		if is_dead():
			return
	if health <= 0.0:
		_fold_on_death(source, at, weapon, region, heavy)
		die(by_player)
		return
	if state == State.SLEEP:
		awareness = 1.0
	if health < max_health * _breaks_at() or not armed:
		_avoid_until = _uptime + 90.0
		_flee(source)
	elif source is Animal:
		_engage(source)
		_call_kin(source as Animal)
	elif by_player and state != State.COMBAT:
		_engage(source)
	elif source is HumanNPC and (source as HumanNPC).faction != faction and (state != State.COMBAT or rng.randf() < 0.5):
		_engage(source)  # he turns on the one who struck him, or stays with the one he has


## The share of health at which he runs. A chief (far tougher than a man) fights to the end.
func _breaks_at() -> float:
	return 0.0 if max_health >= 150.0 else _nerve


func _hit_reaction(source: Node3D, at: Vector3) -> void:
	if _anim == null or not _anim.has_animation(&"combat/hit_l") or _attack_time >= 0.0:
		return
	var from := source.global_position if source else at
	var side := (from - global_position).dot(global_transform.basis.x)
	_react_clip = "combat/hit_l" if side > 0.0 else "combat/hit_r"
	_react_t = 0.5
	_cur_anim = ""


## Whether losing the use of `region` costs him his weapon (a bow takes both arms).
func _holds_with(region: StringName) -> bool:
	return region == &"arm_r" or (region == &"arm_l" and weapon == &"bow")


func _wound_effects(region: StringName) -> void:
	if region in [&"leg_l", &"leg_r"] and float(region_hp[region]) < 22.0:
		_limp = 0.55
	if _holds_with(region) and float(region_hp[region]) < 15.0 and armed:
		_drop_weapon()


## A blow's momentum `j` (N·s) along `dir`: a shove by body mass; a hard one staggers (HitPhysics).
func hit_impulse(j: float, dir: Vector3) -> void:
	if _ragdoll:
		_ragdoll.strike(j, dir, _last_hit_at if _last_hit_at != Vector3.INF else global_position + Vector3.UP)
		return
	var dv := HitPhysics.push_velocity(j, dir, HitPhysics.HUMAN_MASS)
	_push_v = (_push_v + dv).limit_length(HitPhysics.MAX_PUSH)
	if not is_dead() and dv.length() > HitPhysics.STAGGER_PUSH:
		stagger(clampf(dv.length() * 0.2, 0.25, 0.8))


func stagger(seconds: float) -> void:
	_stagger_t = maxf(_stagger_t, seconds)
	_cancel_attack()
	if _model:
		if _fall_tw and _fall_tw.is_valid():
			_fall_tw.kill()
		_fall_tw = create_tween()
		_fall_tw.tween_property(_model, "position", Vector3(0, -0.05, -0.15), 0.08)
		_fall_tw.tween_property(_model, "position", Vector3.ZERO, 0.35)


## A club drops him along the blow and leaves him there. He gets back up only after the window.
func knock_down(seconds: float, by: Node3D = null) -> void:
	if is_dead():
		return
	_stagger_t = maxf(_stagger_t, seconds)
	_cancel_attack()
	if _model == null:
		return
	if _fall_tw and _fall_tw.is_valid():
		_fall_tw.kill()
	var lean := 0.0
	if by:
		var side := global_transform.basis.x.dot((by.global_position - global_position).normalized())
		lean = clampf(-side, -1.0, 1.0) * 0.4
	_fall_tw = create_tween()
	_fall_tw.tween_property(_model, "position", Vector3(lean * 0.15, -0.82, -0.12), 0.16)
	_fall_tw.parallel().tween_property(_model, "rotation", Vector3(-1.25, 0.0, lean), 0.16)
	_fall_tw.tween_interval(maxf(seconds - 0.4, 0.45))
	_fall_tw.tween_property(_model, "position", Vector3.ZERO, 0.55)
	_fall_tw.parallel().tween_property(_model, "rotation", Vector3.ZERO, 0.55)


## The killing blow is already in the body when the ragdoll starts: a spear or a knife folds him onto the point,
## a swing folds him along the arc, and he falls away from the weapon.
func _fold_on_death(source: Node3D, at: Vector3, weapon: ItemData, region: StringName, heavy: bool) -> void:
	if source == null:
		return
	var travel := at - source.global_position
	if travel.length() < 0.05:
		travel = global_position - source.global_position
	var onto := weapon != null and (weapon.has_tag(&"spear") or weapon.has_tag(&"tool_knife") or weapon.has_tag(&"fish_strike"))
	# a spear or a knife: he folds onto the point. A swing: he folds along the arc. Written once the clip has stopped.
	if _model == null or _model.rotation.length() < 0.35:
		_death_dir = -travel if onto else travel
		_death_region = region
	if weapon == null:
		return
	var away := global_position - source.global_position
	away.y = 0.0
	if away.length() < 0.05:
		return
	var speed := 0.5 if onto else (1.25 if heavy else 0.85)
	_push_v = (_push_v + away.normalized() * speed).limit_length(2.0)


## Thrown up by horns or a trunk: `vy` m/s upward (gravity brings it down; the shove carries it sideways).
func toss(vy: float) -> void:
	if is_dead() or not is_on_floor():
		return
	velocity.y = clampf(vy, 0.0, 7.0)
	_stagger_t = maxf(_stagger_t, 0.4 + vy * 0.1)
	_cancel_attack()


func _clear_arms() -> void:
	armed = false
	_cancel_attack()
	if is_instance_valid(_spear):
		_spear.hide()
		_spear.queue_free()
		_spear = null
	if is_instance_valid(_bow_pose):
		_bow_pose.bow.queue_free()
		_bow_pose.arrow.queue_free()
		_bow_pose.queue_free()
	_bow_pose = null


func _drop_weapon() -> void:
	_clear_arms()
	var at := global_position + Vector3.UP * 1.0 + global_transform.basis.z * 0.5
	if world == null:
		return
	match weapon:
		&"bow":
			world.spawn_pickup(ItemStack.new(&"bow", 1, 40), at)
			if arrows > 0:
				world.spawn_pickup(ItemStack.new(&"arrow", arrows), global_position + Vector3.UP * 0.4)
				arrows = 0
		&"club":
			world.spawn_pickup(ItemStack.new(&"club", 1, 40), at)
		_:
			for i in spears:  # a spear does not stack
				world.spawn_pickup(ItemStack.new(&"spear", 1, 40), at + global_transform.basis.x * i * 0.35)
			spears = 0


## Cuts a body region off: hides it on the skinned mesh, caps the stump, throws the part away.
func sever(region: StringName, source: Node3D = null) -> void:
	if region in severed or region == &"torso" or _skel == null:
		return
	severed.append(region)
	var bone: String = BodyRegions.SEVER_BONE[region]
	var bi := _skel.find_bone(bone)
	if bi < 0:
		return
	var parent := _skel.get_bone_parent(bi)
	var part_xf := _skel.global_transform * _skel.get_bone_global_pose(bi) * _skel.get_bone_global_rest(bi).affine_inverse()
	_severed_mod.hidden.append(bone)
	Gore.stump(_skel, _skel.get_bone_name(parent), _skel.get_bone_rest(bi).origin, 0.06 if region != &"head" else 0.07)
	var push := Vector3.UP * 2.0
	if source:
		push += (global_position - source.global_position).normalized() * 3.0
	if world:
		var part := Gore.spawn_part(world, "res://assets/models/humans/parts/SM_Part_%s_%s.gltf" % [_body_model, region], part_xf, push)
		if part and BODY_STYLES.has(variant):
			_dye(part, BODY_STYLES[variant], faction)
		Gore.decal(world, global_position, 1.1)
	Sfx.play(&"hit_bone", _skel.global_transform * _skel.get_bone_global_pose(bi).origin, 3.0)
	if _holds_with(region) and armed:
		_drop_weapon()
	if is_dead():
		return
	match region:
		&"head":
			die(source != null and source.is_in_group("player"))
		&"leg_l", &"leg_r":
			health = minf(health, 8.0)
			bleeding = 6.0
			die(source != null and source.is_in_group("player"))
		_:
			bleeding = 3.0
			_avoid_until = _uptime + 300.0
			_flee(source)


func _rally(source: Node3D) -> void:
	for n: HumanNPC in get_tree().get_nodes_in_group("npc"):
		if n.faction == faction and not n.is_dead() and n.global_position.distance_to(global_position) < 40.0:
			n.awareness = 1.0
			n.last_known = source.global_position
			if n != self:
				if n.armed:
					n._engage(source)
				else:
					n._flee(source)


## Kin within 25 m join against a beast; those who can't fight run to the fire.
func _call_kin(beast: Animal) -> void:
	if group == null:
		return
	var big := beast.max_health >= 200.0
	var fighters := 0
	for m: HumanNPC in group.living():
		if m.armed and m.global_position.distance_to(global_position) < 25.0:
			fighters += 1
	for m: HumanNPC in group.living():
		if m == self or m.global_position.distance_to(global_position) > 25.0 or m.state in [State.COMBAT, State.FLEE]:
			continue
		if m.armed and (not big or fighters >= 3):
			m._engage(beast)
		else:
			m._flee(beast)


func die(by_player: bool, limp := true) -> void:
	if is_dead():
		return
	_cancel_attack()
	_drop_carry()
	if group:
		group.release_attack(self)
		group.end_hunt(self)
	state = State.DEAD
	health = 0.0
	if _speaks():
		var last := &"death_woman" if _woman() else (&"raid_scream" if get_instance_id() % 3 == 0 else &"death")
		Sfx.play_voice(last, global_position + Vector3.UP * 1.5, 70.0, 0.0, -1, _voice_pitch)
	if is_inside_tree():
		var down := global_position
		get_tree().create_timer(0.55, false).timeout.connect(func() -> void: Sfx.play(&"body_fall", down, 0.0))
	velocity = Vector3.ZERO
	_stride = Vector3.ZERO
	add_to_group("corpse")  # stays interactable: the body can be searched
	# Corpse stays hittable (dismemberment) but no longer blocks movement.
	collision_layer = 4
	for c in get_children():
		if c is CollisionShape3D:
			c.rotation_degrees = Vector3(90, 0, 0)
			c.position = Vector3(0, 0.25, -0.6)
	if by_player:
		factions.change(faction, -60.0, &"killed")
	if limp and _skel and is_inside_tree():
		_go_limp()
	else:
		_play("death", false)
	died.emit(self)


## The body drops where it stood, as the blow threw it: the clip stops and physical bones take over.
## How he lies now, for the body left behind when he himself is taken out of the world.
func lying_look() -> Dictionary:
	var look := DeadBody.look_of(self)
	if _skel and _model and _model.rotation.length() < 0.01:
		if _ragdoll and _ragdoll.sim:
			_ragdoll.freeze()
		look.merge(DeadBody.read_pose(_skel))
	return look


func _go_limp() -> void:
	if _anim:
		_anim.stop(true)
		_anim.active = false
	for m in _look_mods:
		m.influence = 0.0
	if _fall_tw and _fall_tw.is_valid():
		_fall_tw.kill()  # a drop already under way must not stand the corpse back up
	if _model and _model.rotation.length() < 0.35:
		_model.position = Vector3.ZERO
	if _flinch and _death_dir.length() > 0.05:
		_flinch.plant(_death_dir, 1.0, _death_region)
	elif _flinch:
		_flinch.active = false
	if armed:
		_drop_weapon()  # the hand opens: the spear falls (and can be picked up) instead of standing in the air
	var skip := PackedStringArray()
	for r in severed:
		skip.append(BodyRegions.SEVER_BONE[r])
	var carry := Vector3(velocity.x + _push_v.x, 0.0, velocity.z + _push_v.z)
	_ragdoll = Ragdoll.go_limp(_skel, Ragdoll.HUMAN, skip, carry)
	_push_v = Vector3.ZERO


# ---------------------------------------------------------------- face

## Expression that fits the current state (concept sheet: focused, angry, surprised, pain, happy).
func wanted_expression() -> StringName:
	if is_dead() or _hurt_face_t > 0.0:
		return &"pain"
	match state:
		State.WARN, State.COMBAT:
			return &"angry"
		State.FLEE:
			return &"surprised"
		State.SUSPICIOUS, State.INVESTIGATE, State.WORK, State.TEND:
			return &"focused"
		State.HUNT:
			return &"focused" if _hunt_phase in [&"stalk", &"search"] else &""
		State.GREET:
			return &"happy"
		State.SOCIAL:
			return &"happy" if fmod(state_time, 9.0) < 2.5 else &""
	return &""


func expression_weight(expr: StringName) -> float:
	for mi in _face_meshes:
		var i := mi.find_blend_shape_by_name("expr_" + String(expr))
		if i >= 0:
			return mi.get_blend_shape_value(i)
	return 0.0


func _update_face(delta: float) -> void:
	if _face_meshes.is_empty():
		return
	_hurt_face_t = maxf(_hurt_face_t - delta, 0.0)
	var want := "expr_" + String(wanted_expression())
	var rate := delta * (6.0 if want == "expr_pain" else 3.0)
	for mi in _face_meshes:
		for i in mi.mesh.get_blend_shape_count():
			var n := String(mi.mesh.get_blend_shape_name(i))
			if n.begins_with("expr_"):
				var target := 0.6 if (n == want and is_dead()) else (1.0 if n == want else 0.0)
				mi.set_blend_shape_value(i, move_toward(mi.get_blend_shape_value(i), target, rate))


# ---------------------------------------------------------------- brain

func _set_state(s: State) -> void:
	if state == State.COMBAT and s != State.COMBAT and group:
		group.release_attack(self)
	if state == State.TEND and s != State.TEND and is_instance_valid(_patient):
		_patient.being_tended = false
	state = s
	state_time = 0.0
	_path_goal = Vector3.INF
	_duration = rng.randf_range(12.0, 30.0)
	chore = &""
	_face_at = Vector3.INF
	match s:
		State.PATROL:
			if armed and group:
				var a := rng.randf() * TAU
				var origin := post if group.guards else home
				_goal = origin + Vector3(cos(a), 0, sin(a)) * rng.randf_range(8.0, 13.0)
			else:
				var a := rng.randf() * TAU
				_goal = home + Vector3(cos(a), 0, sin(a)) * rng.randf_range(4.0, 14.0)
		State.GATHER:
			_goal = _forage_spot()
		State.IDLE, State.SIT, State.RECOVER:
			_goal = post
			if s == State.SIT:
				_sit_down()
		State.SLEEP:
			_goal = group.bed_for(self) if group else post
			_drop_carry()
		State.WORK:
			_duration = rng.randf_range(8.0, 16.0)
			if _goal.distance_to(global_position) > 2.0 or carrying == &"":
				# Tending the fire / mending at the store when there is nothing to pick here.
				var at := home if rng.randf() < 0.5 or group == null else group.storage
				_goal = at + (global_position - at).normalized() * 1.3
				var jobs: Array = FIRE_JOBS if at == home else STORE_JOBS
				chore = jobs[rng.randi() % jobs.size()]
				_face_at = at
			else:
				chore = &"pick"
		State.DELIVER:
			var store := group.storage if group else home
			_goal = store + (global_position - store).normalized() * 0.5
		State.SOCIAL:
			_duration = rng.randf_range(14.0, 28.0)
		State.TEND:
			_duration = 8.0
		State.COMBAT:
			if foe == null or not is_instance_valid(foe):
				foe = _player()
		State.RAID:
			_goal = _raid_goal


## By the fire he turns to it and has something to do; away from one he mends what he has.
func _sit_down() -> void:
	var by_fire := Vector2(post.x - home.x, post.z - home.z).length() < 4.5 and not raider
	chore = SIT_JOBS[rng.randi() % (SIT_JOBS.size() if by_fire else 1)] if by_fire else [&"eat", &"sharpen"][rng.randi() % 2]
	_face_at = home if by_fire else Vector3.INF


## The next place of the errand, or the same one again.
func _do_errand() -> void:
	_stop = _stop % errand.size()
	var st: Dictionary = errand[_stop]
	if state != State.WORK:
		_set_state(State.WORK)
		_stop_t = 0.0
	_goal = st.at
	_face_at = st.face
	if _arrived(1.0):
		chore = st.chore
		_stop_t += 0.12
		_restock()
	else:
		chore = st.carry
	if errand.size() > 1 and (_stop_t > float(st.time) or state_time > float(st.time) + 45.0):
		_stop = (_stop + 1) % errand.size()
		_stop_t = 0.0
		state_time = 0.0


## The chore his hands show now: none while he walks, unless it is a load.
func _hands() -> StringName:
	if tower_archer:  # up there the eyes are the work
		return &"watch" if state == State.IDLE and _stagger_t <= 0.0 and _react_t <= 0.0 else &""
	if chore == &"" or state not in [State.SIT, State.WORK] or _stagger_t > 0.0 or _react_t > 0.0:
		return &""
	if chore == &"haul":
		return chore
	return chore if _speed < 0.2 and _arrived(1.3) else &""


## An order from the war party (Raids): where to go and how.
func raid_order(mode: StringName, goal: Vector3) -> void:
	if is_dead():
		return
	raid_mode = mode
	_raid_goal = goal
	_goal = goal
	match mode:
		&"attack":
			_engage(_player())
		&"withdraw":
			_cancel_attack()
			if state != State.RAID:
				_set_state(State.RAID)
		_:
			if state not in [State.COMBAT, State.FLEE]:
				if state != State.RAID:
					_set_state(State.RAID)


## The leader's burning torch: its light moving through the trees is how a raid is first seen at night.
func carry_torch() -> void:
	_show_carry(&"torch")
	if not is_instance_valid(_carry_node):
		_carry_node = Node3D.new()
		_carry_node.top_level = true
		add_child(_carry_node)
	_torch_light = OmniLight3D.new()
	_torch_light.light_color = Color(1.0, 0.62, 0.3)
	_torch_light.light_energy = 2.2
	_torch_light.omni_range = 11.0
	_torch_light.shadow_enabled = false
	_torch_light.position = Vector3(0, 0.45, 0)
	_carry_node.add_child(_torch_light)
	# the flame itself: the shared fire system (flames that stay on the torch, sparks and smoke trailing behind)
	var flame := FireFX.new()
	flame.preset = &"torch"
	flame.light_enabled = false  # _torch_light above
	flame.target_intensity = 0.9
	flame.position = Vector3(0, 0.42, 0)
	_carry_node.add_child(flame)


## Fight `target` (the player or an animal).
func _engage(target: Node3D) -> void:
	if target == null or is_dead():
		return
	foe = target
	last_known = target.global_position
	awareness = maxf(awareness, 1.0 if target.is_in_group("player") else awareness)
	if state != State.COMBAT:
		_set_state(State.COMBAT)
		_exchange_at = _uptime
		if not target is Animal:
			_attack_cd = maxf(_attack_cd, rng.randf_range(0.2, 1.8))  # a band does not throw as one man


## Run from `threat`: toward the fire when that does not mean running at it, otherwise straight away.
func _flee(threat: Node3D) -> void:
	_flee_from = threat
	if threat is Animal:
		foe = threat
	if state != State.FLEE:
		_set_state(State.FLEE)


func _physics_process(delta: float) -> void:
	if PerfMonitor.is_off(&"npcs"):
		if visible:
			set_live(false)
		return
	var t0 := Time.get_ticks_usec()
	_physics_work(delta)
	PerfMonitor.add_usec(&"npcs", int(Time.get_ticks_usec() - t0))


func _physics_work(delta: float) -> void:
	_uptime += delta
	_update_face(delta)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	if is_dead() and _ragdoll:
		# the corpse's capsule (butchering, cutting) lies where the pelvis came to rest; once still, the pose is
		# kept and the physics let go
		_limp_t += delta
		if _ragdoll.sim == null:
			return
		if _limp_t > 1.4 and _limp_t - delta <= 1.4:
			_ragdoll.settle_down()
		if _limp_t > 7.0 or (_limp_t > 2.0 and _ragdoll.settled()):
			_ragdoll.freeze()
			return
		var pel := _ragdoll.pelvis_position()
		for c in get_children():
			if c is CollisionShape3D:
				c.global_position = Vector3(pel.x, pel.y + 0.05, pel.z)
		return
	if is_dead():
		_apply_lean(Vector2.ZERO, delta)
		_push_v = HitPhysics.brake(_push_v, HitPhysics.CORPSE_BRAKE, delta) if is_on_floor() else _push_v
		velocity.x = _push_v.x
		velocity.z = _push_v.z
		move_and_slide()
		return
	state_time += delta
	if collision_layer != 0:
		# in a fight people and beasts block each other (a wolf does not run through a hunter); about the camp
		# people slip past each other
		collision_mask = (1 | 32 | Animal.LAYER_CREATURE) if state in [State.COMBAT, State.FLEE] else (1 | 32)
	_attack_cd = maxf(_attack_cd - delta, 0.0)
	_bolt_t = maxf(_bolt_t - delta, -3.0)
	if is_instance_valid(_bow_pose):
		_bow_pose.laid = _laid_down()
	_stagger_t = maxf(_stagger_t - delta, 0.0)
	_guard_t = maxf(_guard_t - delta, 0.0)
	_wary = maxf(_wary - delta * 0.08, 0.0)
	if _attack_time < 0.0:
		_wind = minf(_wind + WIND_BACK * delta, 1.0)
	_spent = _wind < (0.5 if _spent else 0.25)
	_react_t = maxf(_react_t - delta, 0.0)
	_tick_siege(delta)
	if bleeding > 0.0:
		health -= bleeding * delta
		var stride := Vector2(velocity.x, velocity.z).length()
		_bleed_drip += delta * (0.5 + stride * 0.16)
		if _bleed_drip >= 1.0:
			_bleed_drip = 0.0
			var flat := Vector3(velocity.x, 0.0, velocity.z)
			var along := Vector3.ZERO
			if flat.length() > 1.2:
				along = flat.normalized() * clampf(flat.length() / 2.2, 1.15, 2.2)
			Gore.decal(world, global_position, lerpf(0.08, 0.16, clampf(bleeding / 6.0, 0.0, 1.0)), along)
		if health <= 0.0:
			die(true)
			return
	if tower_archer:
		_tick_tower_archer(delta)
		return
	_dodge_t = maxf(_dodge_t - delta, 0.0)
	if state == State.COMBAT and armed and _attack_time < 0.0 and _guard_t <= 0.0 and _stagger_t <= 0.0 and _dodge_t <= 0.0:
		var pl := _player()
		if pl and foe == pl and pl.has_method("is_winding_up") and pl.is_winding_up() \
				and pl.global_position.distance_to(global_position) < 3.2 and rng.randf() < delta * (2.5 + 5.0 * _wary):
			# it saw the blow coming: either the spear shaft up across it, or a quick skip back and aside out of reach
			# (not on a wounded leg)
			if (weapon == &"bow" or rng.randf() < 0.4) and _limp >= 1.0:  # a bow stops no axe
				var away := global_position - pl.global_position
				away.y = 0.0
				away = away.normalized()
				_dodge_dir = (away + away.cross(Vector3.UP) * (1.0 if rng.randf() < 0.5 else -1.0) * 0.8).normalized()
				_dodge_t = 0.42
				_attack_cd = clampf(_attack_cd, 0.35, 0.6)  # back in as the blow goes by
			elif weapon != &"bow":
				_guard_t = 0.8
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = 0.12
		var t_think := Time.get_ticks_usec()
		_gather_crowd()
		_think(0.12)
		PerfMonitor.add_usec(&"n_think", int(Time.get_ticks_usec() - t_think))
	_update_attack(delta)
	_move(delta)
	_animate()
	_pace_anim(delta)


func _tick_tower_archer(delta: float) -> void:
	_animate()
	_pace_anim(delta)
	move_and_slide()
	if _attack_time >= 0.0:
		if armed and _stagger_t <= 0.0 and is_instance_valid(_shot_at) and _shot_at.get("dead") != true:
			_face(_shot_at.global_position)
			_tick_shot(_shot_at, delta)
		else:
			_cancel_attack()
		return
	_think_t -= delta
	if _think_t > 0.0 or not armed:
		return
	_think_t = 0.35
	var target: Node3D = _beast_threat()
	var p := _player()
	if p and not p.get("dead") and (factions.stance(faction) == &"hostile" or foe == p):
		target = p
	if target == null or global_position.distance_to(target.global_position) > 32.0:
		return
	if not _los(_aim_point(target)):
		return
	_face(_aim_point(target))
	if _attack_cd > 0.0 or _stagger_t > 0.0 or arrows <= 0:
		return
	_shot_at = target
	_begin(&"shoot", target)


## One shot: the bow comes up, the string back, a breath to aim, and away.
func _tick_shot(target: Node3D, delta: float) -> void:
	var before := _attack_time
	_attack_time += delta
	if before < SHOT_LOOSE:
		_attack_target = _aim_point(target)
	_bow_pose.aim = (_attack_target - global_position - Vector3.UP * 1.45).normalized()
	_bow_pose.weight = minf(_attack_time / SHOT_RAISE, clampf((SHOT_END - _attack_time) / 0.35, 0.0, 1.0))
	_bow_pose.draw = smoothstep(SHOT_RAISE, SHOT_DRAWN, _attack_time) if _attack_time < SHOT_LOOSE else 0.0
	_bow_pose.arrow.visible = _attack_time > SHOT_RAISE * 0.6 and _attack_time < SHOT_LOOSE
	if before < SHOT_LOOSE and _attack_time >= SHOT_LOOSE:
		_loose_arrow(target)
	if _attack_time >= SHOT_END:
		_cancel_attack()


func _loose_arrow(target: Node3D) -> void:
	_attack_cd = (0.7 if tower_archer else SHOT_PAUSE) * rng.randf_range(0.8, 1.5)
	_exchange_at = _uptime
	if arrows <= 0 or world == null:
		return
	arrows -= 1
	var origin := global_position + Vector3.UP * 1.45 + _bow_pose.aim * 0.7
	var aim := _aim_point(target)
	var v: Variant = target.get("velocity")
	if v is Vector3:
		aim += Vector3((v as Vector3).x, 0.0, (v as Vector3).z) * origin.distance_to(aim) / ARROW_SPEED * 0.7
	if not target is Animal:
		var off := THROW_SCATTER * origin.distance_to(aim)
		aim += global_transform.basis.x * rng.randfn(0.0, off) + Vector3.UP * rng.randfn(0.0, off * 0.5)
	var arrow := ThrownSpear.new()
	world.pickups_root.add_child(arrow)
	arrow.base_damage = 30.0 if target is Animal else 18.0
	arrow.ref_speed = ARROW_SPEED
	arrow.drag = Player.ARROW_DRAG
	arrow.break_chance = Player.ARROW_BREAK_CHANCE
	var flight := maxf(origin.distance_to(aim) / ARROW_SPEED, 0.05)
	arrow.launch(ItemStack.new(&"arrow", 1), origin, (aim - origin) / flight + Vector3.UP * _gravity * flight * 0.5, self)
	Sfx.play(&"bow_release", origin, 0.0, 0.08)


func _inside_territory(pos: Vector3) -> bool:
	var r := territory_radius if territory_radius >= 0.0 else float(factions.def_of(faction).get("territory", 0))
	return r > 0.0 and Vector2(pos.x - home.x, pos.z - home.z).length() < r


func _think(dt: float) -> void:
	var p := _player()
	if p == null:
		return
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = BEAST_SCAN
		if _think_beasts():
			return
	var stim := _sees(p) if p.get("dead") != true else 0.0
	if stim > 0.0:
		awareness = minf(awareness + stim * dt * 3.0, 1.0)
		last_known = p.global_position
	else:
		awareness = maxf(awareness - 0.1 * dt, 0.0)
	var d := p.global_position.distance_to(global_position)
	if awareness > 0.3 and d < 30.0:
		factions.meet(faction)
	if stim > 0.2 and p.has_method("is_gesturing") and p.is_gesturing() and d < 25.0:
		if factions.gesture_seen(faction):
			_caption("CAPTION_GESTURE_BACK")
		if state in [State.WARN, State.SUSPICIOUS]:
			_set_state(State.GREET)
	var stance := factions.stance(faction)
	if raider:
		_think_raid(p, d)
		return
	match state:
		State.COMBAT:
			_think_combat(p)
			return
		State.FLEE:
			var gone := _flee_from == null or not is_instance_valid(_flee_from) \
				or (_flee_from is Animal and (_flee_from as Animal).is_dead()) \
				or _flee_from.global_position.distance_to(global_position) > 30.0
			if state_time > 14.0 or (gone and state_time > 4.0):
				_set_state(State.RECOVER)
			return
		State.GREET:
			if state_time > 2.5:
				_set_state(State.IDLE)
			return
		State.RECOVER:
			if state_time > 8.0:
				_set_state(State.IDLE)
			return
	if state == State.SLEEP and awareness < 0.55:
		_routine()
		return
	if awareness < 0.3:
		_routine()
		return
	if state == State.SLEEP:
		_set_state(State.IDLE)  # woken by the stranger
	# The player is noticed.
	match temper():
		&"peaceful":
			if stance == &"hostile" or (d < 12.0 and _uptime < _avoid_until):
				_flee(p)
			elif d < 9.0 and _uptime > greeted_until:
				greeted_until = _uptime + 40.0
				_set_state(State.GREET)
			else:
				_watch()
		&"wary":
			if stance == &"hostile" and armed and d < 22.0:
				_engage(p)
			elif stance == &"wary" and d < 7.0:
				_set_state(State.WARN)
			elif stance in [&"neutral", &"friendly"] and d < 8.0 and _uptime > greeted_until:
				greeted_until = _uptime + 40.0
				_set_state(State.GREET)
			else:
				_watch()
		&"territorial":
			var inside := _inside_territory(p.global_position)
			if stance == &"hostile" and armed and d < 30.0:
				_engage(p)
			elif stance == &"hostile" and not armed and d < 15.0:
				_flee(p)
			elif stance == &"friendly":
				if d < 8.0 and _uptime > greeted_until:
					greeted_until = _uptime + 40.0
					_set_state(State.GREET)
				else:
					_watch()
			elif inside:
				if state != State.WARN:
					_set_state(State.WARN)
					_caption("CAPTION_WARNING")
				elif state_time > warn_time and d < 16.0:
					factions.change(faction, -12.0, &"trespass")
					if armed:
						_engage(p)
			else:
				_watch()


## A war party member: the party (Raids) gives the orders; here only the fighting and the hit-and-run.
func _think_raid(p: Node3D, d: float) -> void:
	last_known = p.global_position
	match state:
		State.COMBAT:
			if foe == null or not is_instance_valid(foe) or p.get("dead") == true:
				_end_fight()
			elif foe is HumanNPC and (foe as HumanNPC).is_dead():
				_engage(p)
			elif _is_disarmed():
				_flee(foe)
			elif foe == p and health < max_health * 0.5 and _uptime > _avoid_until and rng.randf() < 0.35:
				_avoid_until = _uptime + 40.0  # badly hurt: back off, catch breath, come back
				_flee(p)
			elif foe is Animal:
				_think_combat(p)
			return
		State.FLEE:
			if raid_mode == &"withdraw":
				_set_state(State.RAID)
			elif state_time > 6.0 and d > 18.0 or state_time > 12.0:
				raid_mode = &"stalk"
				_raid_goal = global_position
				_set_state(State.RAID)
			return
		State.RAID:
			match raid_mode:
				&"feint":
					if _arrived(1.6) or state_time > 6.0:
						# the mock charge: a stop a few metres off, then back to the trees
						var back := global_position - p.global_position
						back.y = 0.0
						raid_mode = &"stalk"
						_raid_goal = p.global_position + back.normalized() * 22.0
						_goal = _raid_goal
						state_time = 0.0
				&"attack":
					_engage(p)
			return
		State.DEAD:
			return
	# woken, greeting, recovering: back to the party's order
	if raid_mode == &"attack":
		_engage(p)
	else:
		_set_state(State.RAID)


## Animals near the person. Returns true when it took over this think step.
func _think_beasts() -> bool:
	if state in [State.COMBAT, State.FLEE] or not world or not world.wildlife:
		return false
	var beast := _beast_threat()
	if beast == null:
		return false
	if state == State.SLEEP:
		awareness = 1.0
	var big := beast.max_health >= 200.0
	var fighters := 0
	if group:
		for m: HumanNPC in group.living():
			if m.armed and m.global_position.distance_to(global_position) < 22.0:
				fighters += 1
	elif armed:
		fighters = 1
	if armed and beast.is_predator() and (not big or fighters >= 3):
		_engage(beast)
	else:
		_flee(beast)
	_call_kin(beast)
	return true


## His spear is gone for good (taken, broken): nothing in the hand and none of his own lying about to fetch.
func _is_disarmed() -> bool:
	if weapon == &"bow":
		return armed and not tower_archer and arrows <= 0 and _attack_time < 0.0
	return armed and weapon == &"spear" and spears <= 0 and _nearest_thrown() == null \
		and not _thrown.any(func(s: Variant) -> bool: return is_instance_valid(s))


func _think_combat(p: Node3D) -> void:
	if foe == null or not is_instance_valid(foe):
		_end_fight()
		return
	if foe is HumanNPC and (foe as HumanNPC).is_dead():
		if p.get("dead") != true and p.global_position.distance_to(global_position) < 22.0:
			_engage(p)  # one is down: the other is next
		else:
			_end_fight()
		return
	if _is_disarmed():
		_flee(foe)
		return
	var d := foe.global_position.distance_to(global_position)
	if foe is Animal:
		var beast := foe as Animal
		if beast.is_dead():
			if _hunting and beast == _prey:
				_hunt_phase = &"butcher"
			_end_fight()
		elif state_time > 30.0 or d > (40.0 if _hunting else 26.0) or beast.state == Animal.State.FLEE and d > 18.0:
			_end_fight()
		elif group and group.should_retreat(foe):
			_flee(foe)
		return
	# nobody walks off in the middle of an exchange: only once there has been none for a while
	var last := _exchange_at
	if group:
		for m: HumanNPC in group.fighters_on(foe):
			last = maxf(last, _uptime - (m._uptime - m._exchange_at))  # nor while his own are still at it
	var quiet := _uptime - last
	var give_up: bool = (state_time > 25.0 and quiet > 12.0) or d > 35.0 or p.get("dead") == true
	if temper() == &"territorial" and not _inside_territory(p.global_position) and state_time > 4.0 and (d > 7.0 or quiet > 6.0):
		give_up = true
	if give_up:
		_end_fight()
	elif _breaks_at() > 0.0 and group and group.should_retreat(foe) and health < max_health * 0.6:
		_avoid_until = _uptime + 60.0
		_flee(foe)
	elif _attack_time < 0.0 and d < 3.4 and not _spent and _attack_cd > 0.25 and _is_open(foe) and rng.randf() < 0.3:
		_attack_cd = 0.2  # a missed swing or an empty chest is the moment to go in


## The player has just swung and missed the moment to recover, or has no strength left to hold a guard.
func _is_open(target: Node3D) -> bool:
	if not target is Player:
		return false
	var p := target as Player
	return p.stats.stamina < 10.0 or (p._swing_cd > 0.2 and not p._swinging and p._reeling <= 0.0)


func _end_fight() -> void:
	_cancel_attack()
	if raider:
		if raid_mode == &"attack":
			raid_mode = &"stalk"
			_raid_goal = global_position
		_set_state(State.RAID)
		return
	if _hunting:
		_set_state(State.HUNT)
		if _hunt_phase in [&"stalk", &"chase", &""]:
			_hunt_phase = &"retrieve"
		return
	_set_state(State.RECOVER)


func _watch() -> void:
	if state in [State.IDLE, State.SIT, State.PATROL, State.GATHER, State.WORK, State.SOCIAL, State.DELIVER]:
		_set_state(State.SUSPICIOUS)
	elif state == State.SUSPICIOUS and awareness > 0.7 and state_time > 3.0:
		_set_state(State.INVESTIGATE)
	elif state == State.INVESTIGATE and (global_position.distance_to(last_known) < 3.0 or state_time > 15.0):
		_set_state(State.RECOVER)
	elif state == State.WARN and awareness < 0.4:
		_set_state(State.RECOVER)


# ---------------------------------------------------------------- the day in camp

func _hour() -> float:
	return world.day_night.time_hours if world and world.day_night else 12.0


func day_phase() -> StringName:
	var h := _hour()
	if h >= 22.0 or h < 5.5:
		return &"night"
	if h < 7.5:
		return &"morning"
	if h < 18.0:
		return &"day"
	return &"evening"


func _arrived(radius := 1.2) -> bool:
	return Vector2(global_position.x - _goal.x, global_position.z - _goal.z).length() < radius


func _routine() -> void:
	match state:
		State.SUSPICIOUS, State.INVESTIGATE, State.WARN:
			_set_state(State.RECOVER)
			return
		State.HUNT:
			_think_hunt()
			return
	var phase := day_phase()
	if not errand.is_empty() and not (phase == &"night" and group and group.guards and not group.on_watch(self)):
		_do_errand()  # those who hold a camp still sleep in turns
		return
	if phase == &"night":
		if group and group.on_watch(self):
			if state not in [State.SIT, State.PATROL]:
				_set_state(State.SIT)
			elif state == State.SIT and state_time > 50.0:
				_set_state(State.PATROL)
			elif state == State.PATROL and (_arrived() or state_time > 40.0):
				_set_state(State.SIT)
			return
		if state != State.SLEEP:
			_set_state(State.SLEEP)
		return
	if state == State.SLEEP:
		_set_state(State.IDLE)  # morning
		return
	match state:
		State.IDLE:
			if _hunting:
				_set_state(State.HUNT)  # interrupted by a stranger or a beast: carry on with the hunt
			elif state_time > rng.randf_range(1.0, 5.0):
				_restock()
				_choose_activity(phase)
		State.SIT:
			if state_time > _duration * (2.0 if phase == &"evening" else 1.0):
				_set_state(State.IDLE)
		State.PATROL:
			if _arrived() or state_time > 40.0:
				_set_state(State.IDLE if rng.randf() < 0.5 else State.PATROL)
		State.GATHER:
			if _arrived(1.0):
				carrying = GATHER_ITEMS[rng.randi() % GATHER_ITEMS.size()]
				_goal = global_position
				_set_state(State.WORK)
			elif state_time > 45.0:
				_set_state(State.IDLE)
		State.WORK:
			if state_time > _duration:
				if carrying != &"":
					_show_carry(carrying)
					_set_state(State.DELIVER)
				else:
					_set_state(State.IDLE)
			elif state_time > 30.0:
				_set_state(State.IDLE)
		State.DELIVER:
			if _arrived(1.4) or state_time > 50.0:
				if group:
					group.deposit(carrying, 1 + rng.randi() % 3)
				_drop_carry()
				_set_state(State.IDLE)
		State.SOCIAL:
			if not is_instance_valid(_partner) or _partner.is_dead() or state_time > _duration:
				_set_state(State.IDLE)
		State.TEND:
			if not is_instance_valid(_patient) or _patient.is_dead():
				_set_state(State.IDLE)
			elif state_time > _duration and global_position.distance_to(_patient.global_position) < 1.8:
				_patient.health = minf(_patient.max_health, _patient.health + 35.0)
				_patient.bleeding = 0.0
				_patient.being_tended = false
				_set_state(State.IDLE)
			elif state_time > 40.0:
				_set_state(State.IDLE)


func _choose_activity(phase: StringName) -> void:
	if group:
		var hurt := group.wounded_near(global_position, 25.0)
		if hurt and hurt != self:
			_patient = hurt
			hurt.being_tended = true
			_set_state(State.TEND)
			return
		if phase == &"day" and _hour() < 15.0:
			var party := group.plan_hunt(world.day_night.day if world and world.day_night else 0)
			if self in party:
				_start_hunt(party)
				return
	if phase == &"evening" or phase == &"morning":
		if rng.randf() < (0.65 if phase == &"evening" else 0.4):
			_set_state(State.SIT)
		elif not _start_social():
			_set_state(State.WORK if phase == &"morning" else State.SIT)
		return
	var plan: Array = DAY_PLAN.get(temper(), DAY_PLAN[&"wary"])
	var total := 0
	for row: Array in plan:
		total += int(row[1])
	var pick := rng.randi() % total
	for row: Array in plan:
		pick -= int(row[1])
		if pick < 0:
			var s: State = row[0]
			if s == State.SOCIAL:
				if not _start_social():
					_set_state(State.SIT)
			elif s == State.PATROL and not armed:
				_set_state(State.GATHER)
			else:
				_set_state(s)
			return


func _start_social() -> bool:
	if group == null:
		return false
	for m: HumanNPC in group.living():
		if m != self and m.state in [State.IDLE, State.SIT] and m.global_position.distance_to(global_position) < 16.0:
			_partner = m
			_set_state(State.SOCIAL)
			if m.state == State.IDLE:
				m._partner = self
				m._set_state(State.SOCIAL)
				m._duration = _duration
			return true
	return false


func _forage_spot() -> Vector3:
	for i in 6:
		var a := rng.randf() * TAU
		var p := home + Vector3(cos(a), 0, sin(a)) * rng.randf_range(9.0, 24.0)
		var g := world.ground_point(p.x, p.z) if world else p
		if g.y > ForestWorld.WATER_LEVEL + 0.3:
			return g
	return post


func _show_carry(item: StringName) -> void:
	_drop_carry()
	carrying = item
	if not ItemDB.items.has(item):
		return
	_carry_node = AssetLib.instance(AssetLib.item_model_path(item))
	if _carry_node:
		_carry_node.name = "Carry"
		_carry_node.top_level = true
		add_child(_carry_node)


func _drop_carry() -> void:
	carrying = &""
	if is_instance_valid(_carry_node):
		_carry_node.queue_free()
	_carry_node = null


# ---------------------------------------------------------------- hunting party

func _start_hunt(party: Array) -> void:
	var lead: HumanNPC = party[0]
	var goal := Vector3.INF
	if lead != self and lead._hunting:
		goal = lead._hunt_goal + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4))
	else:
		for i in 8:
			var a := rng.randf() * TAU
			var p := home + Vector3(cos(a), 0, sin(a)) * rng.randf_range(HUNT_OUT.x, HUNT_OUT.y)
			if world and world.habitat_ok_for_people(p):
				goal = world.ground_point(p.x, p.z)
				break
	if goal == Vector3.INF:
		if group:
			group.end_hunt(self)
		return
	_hunting = true
	_hunt_goal = goal
	_hunt_phase = &"out"
	_hunt_t = 0.0
	_prey = null
	_set_state(State.HUNT)
	for m: HumanNPC in party:
		if m != self and not m._hunting and m.is_idle_for_work():
			m._start_hunt(party)


func _think_hunt() -> void:
	_hunt_t += 0.12
	var going_home := _hunt_phase in [&"home", &"retrieve"]
	if not going_home and (_hunt_t > HUNT_TIME or day_phase() in [&"evening", &"night"]):
		_hunt_phase = &"retrieve"
	match _hunt_phase:
		&"out", &"search":
			var prey := _find_prey(45.0)
			if prey:
				_prey = prey
				_hunt_phase = &"stalk"
				for m: HumanNPC in (group.hunters if group else []):
					if m != self and is_instance_valid(m) and m._hunting and m._hunt_phase in [&"out", &"search"]:
						m._prey = prey
						m._hunt_phase = &"stalk"
			elif _hunt_phase == &"out" and _arrived(4.0):
				_hunt_phase = &"search"
				_goal = _hunt_goal
			elif _hunt_phase == &"search" and (_arrived(2.0) or state_time > 25.0):
				var a := rng.randf() * TAU
				_goal = _hunt_goal + Vector3(cos(a), 0, sin(a)) * rng.randf_range(6.0, 22.0)
				state_time = 0.0
		&"stalk":
			if _prey == null or not is_instance_valid(_prey) or _prey.is_dead():
				_hunt_phase = &"butcher" if is_instance_valid(_prey) and _prey.is_dead() else &"search"
			elif global_position.distance_to(_prey.global_position) < THROW_MAX - 1.0 or _prey.state == Animal.State.FLEE:
				_hunt_phase = &"chase"
				_engage(_prey)
			elif global_position.distance_to(_prey.global_position) > 60.0:
				_hunt_phase = &"search"
		&"butcher":
			if _prey == null or not is_instance_valid(_prey) or _prey.butchered:
				_hunt_phase = &"retrieve"
			elif global_position.distance_to(_prey.global_position) < 1.8:
				if state_time > 8.0:
					var meat := int((_prey.def.get("loot", {}) as Dictionary).get("meat_raw", 2))
					_prey.butchered = true
					_prey.queue_free()
					_prey = null
					for m: HumanNPC in (group.hunters if group else []):
						if is_instance_valid(m) and m._hunting:
							m._hunt_phase = &"retrieve"
							m._show_carry(&"meat_raw")
					if group:
						group.deposit(&"meat_raw", maxi(1, meat))
					_hunt_phase = &"retrieve"
			else:
				state_time = 0.0
		&"retrieve":
			var spear := _nearest_thrown()
			if spear == null:
				_hunt_phase = &"home"
				if carrying == &"" and _prey == null and rng.randf() < 0.35:
					_show_carry(&"meat_raw")  # something was caught out of sight
					if group:
						group.deposit(&"meat_raw", 2)
			elif global_position.distance_to(spear.global_position) < 1.4:
				_take_back(spear)
		&"home":
			var store := group.storage if group else home
			if global_position.distance_to(store) < 2.6:
				_drop_carry()
				_hunting = false
				_hunt_phase = &""
				if group:
					group.end_hunt(self)
				_set_state(State.IDLE)


## Back by his own fire he takes fresh arrows, or another spear for the one that is gone.
func _restock() -> void:
	if not armed or global_position.distance_to(home) > 14.0:
		return
	if weapon == &"bow":
		arrows = maxi(arrows, ARROW_QUIVER)
	elif weapon == &"spear" and _nearest_thrown() == null:
		spears = maxi(spears, 2)


func _nearest_thrown() -> Node3D:
	var best: Node3D = null
	var best_d := 40.0
	for s: Variant in _thrown.duplicate():
		if not is_instance_valid(s) or (s as ThrownSpear).flying:
			if not is_instance_valid(s):
				_thrown.erase(s)
			continue
		var d := (s as Node3D).global_position.distance_to(global_position)
		if d < best_d:
			best = s
			best_d = d
	return best


## Picks a thrown spear back up: it leaves the world and returns to the hand.
func _take_back(spear: Node3D) -> void:
	_thrown.erase(spear)
	spear.queue_free()
	spears += 1
	if is_instance_valid(_spear):
		_spear.show()


func _hunt_goal_now() -> Vector3:
	match _hunt_phase:
		&"out":
			return _hunt_goal
		&"search":
			return _goal
		&"stalk", &"butcher":
			return _prey.global_position if is_instance_valid(_prey) else _goal
		&"retrieve":
			var s := _nearest_thrown()
			return s.global_position if s else (group.storage if group else home)
		&"home":
			return group.storage if group else home
	return _goal


# ---------------------------------------------------------------- combat

func _update_attack(delta: float) -> void:
	var target := foe if foe and is_instance_valid(foe) else _player()
	if (state != State.COMBAT or not armed or _stagger_t > 0.0 or _guard_t > 0.0 or target == null
			or target.get("dead") == true or ((target is Animal or target is HumanNPC) and target.is_dead())
			or not (_weapon_ready() or _attack_time >= 0.0) or _anim == null \
			or not _anim.has_animation(&"combat/thrust")):
		_cancel_attack()
		return
	if _attack_time < 0.0:
		_start_attack(target)
		return
	if _attack_kind == &"shoot":
		_tick_shot(target, delta)
		return
	var clip := _anim.get_animation(&"combat/feint" if _attack_kind == &"punch" else &"combat/" + String(_attack_kind))
	if _attack_time < _commit_t or (_attack_kind == &"throw" and _attack_time < _release_t):
		_attack_target = _aim_point(target)
	var before := _attack_time
	_attack_time = minf(_attack_time + delta, clip.length)
	match _attack_kind:
		&"thrust":
			if before < _hit_t and _attack_time >= _hit_t:
				_anim.seek(_hit_t, true)
				_skel.force_update_all_bone_transforms()
				_pose_spear(delta, true)
				_attack_cd = _next_pause(target)
				_exchange_at = _uptime
				_strafe_dir *= -1.0 if rng.randf() < 0.6 else 1.0
				_try_spear_hit(target)
				if _attack_time < 0.0:  # the player can parry and cancel the thrust on contact
					return
		&"throw":
			if before < _release_t and _attack_time >= _release_t:
				_release_throw(target)
		&"punch":
			if before < 0.3 and _attack_time >= 0.3:
				_attack_cd = 1.0
				_exchange_at = _uptime
				if global_position.distance_to(target.global_position) < 1.6 and target.has_method("take_hit"):
					target.take_hit(6.0, &"human", 0.0, global_position, self)
		&"feint":
			if before < 0.5 and _attack_time >= 0.5:
				_attack_cd = 0.45  # the real thrust follows quickly if the guard drops
				_strafe_dir *= -1.0
	_anim.seek(_attack_time, true)
	if _attack_time >= clip.length:
		_cancel_attack()


func _aim_point(target: Node3D) -> Vector3:
	if target is Animal:
		return target.global_position + Vector3.UP * float((target as Animal).def.get("height", 1.0)) * 0.6
	return target.global_position + Vector3.UP * 1.15


## True when `target` is turned away: this fighter is behind them, close enough to step in.
func _back_is_open(target: Node3D) -> bool:
	var to_me := global_position - target.global_position
	to_me.y = 0.0
	if to_me.length() < 0.6 or to_me.length() > 3.4:
		return false
	var look := target.global_transform.basis.z * (1.0 if target is HumanNPC else -1.0)  # people face +Z
	look.y = 0.0
	if look.length() < 0.01:
		return false
	return look.normalized().dot(to_me.normalized()) < -0.25


## How long until the next thrust: beasts are kept off with a steady rhythm; against a man it is broken, now a
## second thrust on the heels of the first, now a long wait, and slower as the breath goes.
func _next_pause(target: Node3D) -> float:
	if target is Animal:
		return ATTACK_COOLDOWN
	_wind = maxf(_wind - WIND_THRUST, 0.0)
	if _wind > 0.35 and rng.randf() < 0.28:
		return 0.35
	return lerpf(3.0, 1.3, _wind) * rng.randf_range(0.8, 1.3)


## The last spear is never thrown: without it he would stand there with empty hands.
func _may_throw(_target: Node3D) -> bool:
	return weapon == &"spear" and spears > 1


## None of his own between him and the foe.
func _clear_line(target: Node3D) -> bool:
	var a := Vector2(global_position.x, global_position.z)
	var b := Vector2(target.global_position.x, target.global_position.z)
	for n in _crowd:
		if is_instance_valid(n) and n is HumanNPC and n != target:
			var c := Vector2(n.global_position.x, n.global_position.z)
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < 0.45:
				return false
	return true


## Picks the attack: a throw from range, a feint against a raised guard, else the thrust (when this
## fighter holds one of the group's attack tokens, or your back is open).
func _start_attack(target: Node3D) -> void:
	var to_t := target.global_position - global_position
	var flat := Vector3(to_t.x, 0.0, to_t.z)
	var distance := flat.length()
	var facing := global_transform.basis.z.dot(flat.normalized())
	if _attack_cd > 0.0 or absf(to_t.y) > 2.5:
		return
	if weapon == &"bow":
		if distance < 1.5 and facing > 0.7 and not target is Animal:
			_begin(&"punch", target)  # caught: he shoves the man off
		elif distance > 2.5 and distance < BOW_FAR + 6.0 and facing > 0.9 and _speed < WALK and _bolt_t <= 0.0 \
				and _los(target.global_position + Vector3.UP) and _clear_line(target):
			_begin(&"shoot", target)
		return
	if _may_throw(target) and distance > THROW_MIN and distance < THROW_MAX and facing > 0.9 and _speed < RUN * 0.6 and _clear_line(target) \
			and _anim.has_animation(&"combat/throw") and _los(target.global_position + Vector3.UP):
		_begin(&"throw", target)
		return
	if (_speed > WALK * 0.75 or distance < _too_close() or distance > ATTACK_RANGE + 1.0
			or absf(to_t.y) > 1.15 or facing < 0.90 or not _los(target.global_position + Vector3.UP)):
		return
	if group and not _back_is_open(target) and not group.request_attack(self, target):
		return
	if not _clear_line(target):
		return
	if target.get("blocking") == true and _anim.has_animation(&"combat/feint") and rng.randf() < 0.6:
		_begin(&"feint", target)
	elif distance <= (ATTACK_RANGE if target is Animal else _reach_of_step()):
		_begin(&"thrust", target)


func _begin(kind: StringName, target: Node3D) -> void:
	_attack_kind = kind
	_attack_time = 0.0
	_lunge = 0.0
	_attack_target = _aim_point(target)
	_cur_anim = ""
	if kind == &"shoot":
		_play("combat/guard")  # the arms are BowPose's
		return
	_play("combat/feint" if kind == &"punch" else "combat/" + String(kind), false, 0.0)
	_anim.advance(0.0)
	if _speaks() and randf() < 0.65:  # not every blow: they are short of breath
		Sfx.play(_voice(&"shout"), global_position + Vector3.UP * 1.6, 0.0, 0.05, _voice_pitch)
	Sfx.play(&"whoosh_heavy" if kind != &"punch" else &"whoosh", global_position + Vector3.UP * 1.3, -3.0)


## The voice for a kind of cry: women have their own takes.
func _voice(cry: StringName) -> StringName:
	return StringName("%s_woman" % cry) if _woman() else cry


func _woman() -> bool:
	return _body_model in ["SapiensF", "NeanderthalF", "Seya", "Irsa", "Ura"]


## The child has no cries of pain or battle.
func _speaks() -> bool:
	return _body_model != "Nua"


## Their feet are heard: a step for every stride's length, only near the listener.
func _footfalls(delta: float) -> void:
	if _speed < 0.4 or world == null:
		return
	_walked += _speed * delta
	if _walked < lerpf(0.72, 1.25, clampf((_speed - WALK) / 3.0, 0.0, 1.0)):
		return
	_walked = 0.0
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_squared_to(global_position) > HEARD_STEPS * HEARD_STEPS:
		return
	var wet: bool = world.submersion_depth(global_position + Vector3.UP * 0.05) > 0.05
	Sfx.play(&"step_water" if wet else world.step_surface(global_position), global_position, -5.0 if _speed > WALK * 1.5 else -9.0, 0.1)


func _cancel_attack() -> void:
	if _attack_time < 0.0:
		return
	_attack_time = -1.0
	if is_instance_valid(_bow_pose):
		_bow_pose.weight = 0.0
		_bow_pose.draw = 0.0
		_bow_pose.arrow.visible = false
	_attack_cd = maxf(_attack_cd, 0.35)
	_cur_anim = ""
	if group:
		group.release_attack(self)


## How far off he starts his attack: the step under it covers the rest.
func _reach_of_step() -> float:
	return CLUB_RANGE if weapon == &"club" else LUNGE_RANGE


func _too_close() -> float:
	return CLUB_MIN if weapon == &"club" else ATTACK_MIN_RANGE


func _try_spear_hit(target: Node3D) -> void:
	# Check the active length of the tip's thrust (or the whole club) against the target's body.
	var club := weapon == &"club"
	var tip := _spear.global_position + _spear_axis * (CLUB_HEAD if club else SPEAR_TIP)
	var start := _spear.global_position if club else tip - _spear_axis * 0.65
	var bottom := target.global_position + Vector3.UP * 0.35
	var top := target.global_position + Vector3.UP * 1.45
	var reach := 0.45 if club else 0.35
	if target is Animal:
		var h := float((target as Animal).def.get("height", 1.0))
		bottom = target.global_position + Vector3.UP * h * 0.3
		top = target.global_position + Vector3.UP * h * 0.9
		reach = float((target as Animal).def.get("radius", 0.35)) + 0.2
	var contact := Geometry3D.get_closest_points_between_segments(start, tip, bottom, top)
	if contact[0].distance_squared_to(contact[1]) > reach * reach:
		return
	var ray := PhysicsRayQueryParameters3D.create(_spear.global_position, contact[0], 1)
	if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		return
	if target is Animal:
		(target as Animal).take_damage((CLUB_DAMAGE if club else DAMAGE) * 1.6, self, contact[1])
	elif target is HumanNPC:
		(target as HumanNPC).take_damage(CLUB_DAMAGE if club else DAMAGE, self, contact[1])
	elif target.has_method("take_hit"):
		target.take_hit(CLUB_DAMAGE if club else DAMAGE, &"human", 0.05 if club else 0.3, global_position, self)
		if club and target is Player and (target as Player).blocking and _stagger_t <= 0.0:
			var held := (target as Player).stats
			held.use_stamina(minf(CLUB_BREAKS, held.stamina))  # its weight goes through the guard


func _release_throw(target: Node3D) -> void:
	_attack_cd = ATTACK_COOLDOWN * 1.4
	if spears <= 0 or world == null:
		return
	spears -= 1
	if spears <= 0 and is_instance_valid(_spear):
		_spear.hide()  # that was the one in hand
	var from := _spear.global_position + _spear_axis * 0.6 if is_instance_valid(_spear) else global_position + Vector3.UP * 1.7
	var aim := _aim_point(target)
	var lead: Vector3 = target.get("velocity") if target.get("velocity") != null else Vector3.ZERO
	var t := from.distance_to(aim) / THROW_SPEED
	aim += Vector3(lead.x, 0.0, lead.z) * t * 0.8
	aim.y += 0.5 * _gravity * t * t  # lob to cancel the drop
	if not target is Animal:  # a man at a distance is easy to miss
		var off := THROW_SCATTER * from.distance_to(aim)
		aim += global_transform.basis.x * rng.randfn(0.0, off) + Vector3.UP * rng.randfn(0.0, off * 0.5)
	var spear := ThrownSpear.new()
	world.pickups_root.add_child(spear)
	spear.launch(ItemStack.new(&"spear", 1, 40), from, (aim - from).normalized() * THROW_SPEED, self)
	_thrown.append(spear)
	Sfx.play(&"whoosh_heavy", from, -2.0)


# ---------------------------------------------------------------- locomotion & animation

func _face(target: Vector3) -> void:
	var d := target - global_position
	rotation.y = atan2(d.x, d.z)


## Direction toward `goal`, following a path through the camp when one exists.
func _steer(goal: Vector3) -> Vector3:
	var nav: NpcNav = world.npc_nav if world else null
	_path_t -= get_physics_process_delta_time()
	if nav and (_path_goal == Vector3.INF or _path_goal.distance_to(goal) > 1.5 or _path_t <= 0.0):
		_path = nav.path(global_position, goal)
		_path_i = 1 if _path.size() > 1 else 0
		_path_goal = goal
		_path_t = 3.0
	while _path_i < _path.size() and Vector2(_path[_path_i].x - global_position.x, _path[_path_i].z - global_position.z).length() < PICK_NEXT:
		_path_i += 1
	if _path_i < _path.size():
		var to_wp := _path[_path_i] - global_position
		to_wp.y = 0.0
		if _path_i + 1 < _path.size():
			# nearing a corner the walker already heads for the next leg, rounding it like a person does
			var next := _path[_path_i + 1] - global_position
			next.y = 0.0
			var k := 1.0 - clampf(to_wp.length() / 3.0, 0.0, 1.0)
			return to_wp.normalized().lerp(next.normalized(), k * 0.6)
		return to_wp
	return goal - global_position


## Walking speed over the last stretch to a goal `d` metres away: eases off instead of stopping dead.
static func _arrive(d: float, speed: float) -> float:
	return speed * clampf(d / SLOW_DOWN, 0.35, 1.0)


func _desired() -> Dictionary:
	var dropped := _nearest_thrown() if armed and weapon == &"spear" \
		and (spears <= 0 or (spears < 2 and state == State.IDLE)) else null
	if dropped:
		var back := dropped.global_position - global_position
		back.y = 0.0
		if back.length() <= 1.3:
			_take_back(dropped)
		else:
			return {"dir": back.normalized(), "speed": RUN if state == State.COMBAT else WALK}
	var p := _player()
	var dir := Vector3.ZERO
	var speed := 0.0
	match state:
		State.PATROL, State.GATHER, State.IDLE, State.SIT, State.RECOVER, State.SLEEP, State.WORK, State.DELIVER:
			var to_goal := _goal - global_position
			to_goal.y = 0.0
			if to_goal.length() > 0.8:
				dir = _steer(_goal)
				speed = _arrive(to_goal.length(), WALK)
		State.SOCIAL:
			if is_instance_valid(_partner):
				var spot := _partner.global_position + (global_position - _partner.global_position).normalized() * 1.4
				var to_spot := spot - global_position
				to_spot.y = 0.0
				if to_spot.length() > 0.5:
					dir = _steer(spot)
					speed = _arrive(to_spot.length(), WALK)
				else:
					dir = _partner.global_position - global_position
		State.TEND:
			if is_instance_valid(_patient):
				var spot := _patient.global_position + (global_position - _patient.global_position).normalized() * 1.1
				if spot.distance_to(global_position) > 0.6:
					dir = _steer(spot)
					speed = WALK * 1.3
				else:
					dir = _patient.global_position - global_position
		State.HUNT:
			var g := _hunt_goal_now()
			var to_g := g - global_position
			to_g.y = 0.0
			var stop := 1.5 if _hunt_phase == &"butcher" else (1.0 if _hunt_phase == &"retrieve" else 2.0)
			if to_g.length() > stop:
				dir = _steer(g)
				speed = _arrive(to_g.length() - stop + 0.8,
					WALK * (0.75 if _hunt_phase == &"stalk" else (1.25 if _hunt_phase in [&"out", &"home"] else 1.0)))
			else:
				dir = to_g
		State.INVESTIGATE:
			dir = _steer(last_known)
			speed = WALK * 1.2
		State.RAID:
			var to_goal := _goal - global_position
			to_goal.y = 0.0
			var far := to_goal.length()
			var stop := 1.0 if raid_mode != &"approach" else 6.0
			if far > stop:
				dir = _steer(_goal)
				match raid_mode:
					&"feint", &"withdraw":
						speed = RUN
					&"stalk":
						speed = RUN * 0.8 if far > 12.0 else WALK
					_:
						speed = WALK * 1.35 if far > 60.0 else WALK * 1.1
			elif p:
				dir = p.global_position - global_position  # in cover: watch the player
		State.COMBAT:
			var target := foe if foe and is_instance_valid(foe) else p
			if target:
				var r := _combat_move(target)
				dir = r[0]
				speed = r[1]
		State.FLEE:
			var from := _flee_from if _flee_from and is_instance_valid(_flee_from) else p
			if from:
				var away := global_position - from.global_position
				away.y = 0.0
				var to_fire := home - global_position
				to_fire.y = 0.0
				if to_fire.length() > 2.5 and to_fire.normalized().dot(away.normalized()) > -0.3:
					dir = _steer(home)  # the fire keeps beasts (and the angry) at bay
				else:
					dir = away
				speed = RUN
		State.WARN:
			if p:
				dir = p.global_position - global_position
				speed = 0.0
		State.SUSPICIOUS, State.GREET:
			dir = last_known - global_position
	dir.y = 0.0
	return {"dir": dir.normalized() if dir.length() > 0.05 else Vector3.ZERO, "speed": speed}


## [direction, speed] while fighting: the token holder closes in; the others keep their slot around the foe,
## circle and sometimes fake a lunge from outside reach.
func _combat_move(target: Node3D) -> Array:
	var to_p := target.global_position - global_position
	to_p.y = 0.0
	var dist := to_p.length()
	if _attack_time >= 0.0 or _guard_t > 0.0:
		return [Vector3.ZERO, 0.0]
	if _stagger_t > 0.0 or _react_t > 0.25:
		return [-to_p, 0.6]
	if _dodge_t > 0.0:
		return [_dodge_dir, RUN * 0.8]
	if weapon == &"bow":
		return _keep_off(target, to_p, dist)
	if dist < _too_close():
		return [-to_p, 0.8]
	if _attack_cd <= 0.0 and dist > THROW_MIN and dist < THROW_MAX and _may_throw(target) and _clear_line(target):
		return [to_p, 0.0]  # stop and throw
	if not target is Animal:
		return _fence(target, to_p, dist)
	var token := group == null or group.request_attack(self, target)
	var holding := 4.4 if group else 0.0
	if not token and _back_is_open(target):
		return [to_p, RUN * 0.9]  # your back is open: the one behind you steps in
	if token and _attack_cd <= 0.1:
		return [to_p, minf(RUN, maxf(0.0, (dist - 1.65) * 2.6))]
	if _attack_cd > 0.1 and dist < 3.4 and token:
		var inward := to_p.normalized()
		return [inward.cross(Vector3.UP) * _strafe_dir + inward * clampf((dist - 2.15) * 0.9, -0.7, 0.7), SIDE_STEP]
	# Waiting for a turn: take the slot, then circle on it.
	var slot := group.slot_for(self, target) if group else target.global_position - to_p.normalized() * holding
	var to_slot := slot - global_position
	to_slot.y = 0.0
	if to_slot.length() > 1.2:
		return [to_slot, minf(RUN, to_slot.length() * 1.6)]
	var inward2 := to_p.normalized()
	if armed and _attack_cd <= 0.0 and dist < 3.6 and rng.randf() < 0.004 and _anim and _anim.has_animation(&"combat/feint") \
			and is_instance_valid(_spear):
		_begin(&"feint", target)  # a fake lunge from the slot keeps the foe guessing
		return [Vector3.ZERO, 0.0]
	return [inward2.cross(Vector3.UP) * _strafe_dir + inward2 * clampf((dist - holding) * 0.8, -0.6, 0.6), SIDE_STEP * 0.8]


## [direction, speed] of an archer: he stands to shoot, sidles between shots, and runs when someone is on him.
func _keep_off(target: Node3D, to_p: Vector3, dist: float) -> Array:
	var inward := to_p.normalized()
	if _bolt_t > 0.0:
		if dist < BOW_KEEP * 0.75:
			return [-inward + inward.cross(Vector3.UP) * _strafe_dir * 0.5, RUN]
		_bolt_t = -1.0
	elif dist < BOW_NEAR and _bolt_t <= -3.0:
		_bolt_t = BOLT_TIME
	if dist > BOW_FAR or not _los(target.global_position + Vector3.UP):
		return [_steer(target.global_position), RUN * 0.8]
	if _attack_cd <= 0.0 and _clear_line(target):
		return [to_p, 0.0]
	var off := clampf((dist - BOW_KEEP) * 0.4, -1.0, 0.8)
	return [inward.cross(Vector3.UP) * _strafe_dir * 0.7 + inward * off, SIDE_STEP]


## [direction, speed] against a man: run up, slow down out of reach, give and take ground between exchanges. Those
## whose turn it is not go round him to their own side of the ring, never through him.
func _fence(target: Node3D, to_p: Vector3, dist: float) -> Array:
	var inward := to_p.normalized()
	var around := inward.cross(Vector3.UP)
	var behind := _back_is_open(target)
	var turn := not _spent and (behind or group == null or group.request_attack(self, target))
	if turn and _attack_cd <= 0.1:
		if dist > 5.5:
			return [to_p, RUN]
		var step := clampf((dist - _reach_of_step() + 0.35) * 2.6, 0.0, RUN * 0.9 if behind else WALK * 1.25)
		if step < 0.3 and not _clear_line(target):
			return [around * _strafe_dir, SIDE_STEP]  # a friend is in the way: step out from behind him
		return [to_p, step]
	if _spent and group:
		group.release_attack(self)  # someone fresher takes over
	if turn or group == null or group.fighters_on(target).size() <= 1:
		var keep := MEASURE_SPENT if _spent else MEASURE
		if dist > keep + 2.0:
			return [to_p, minf(RUN, (dist - keep) * 1.6)]
		var off := clampf((dist - keep) * 1.2, -1.3, 0.8)
		return [around * _strafe_dir * 0.7 + inward * off, maxf(SIDE_STEP * 0.8, absf(off))]
	var slot := group.slot_for(self, target)
	var radius := TribeGroup.SLOT_RADIUS
	if dist > radius + 3.5:
		return [slot - global_position, RUN]
	var out := slot - target.global_position
	var gap := angle_difference(atan2(-inward.x, -inward.z), atan2(out.x, out.z))  # + is along `around`
	var radial := clampf((dist - radius) * 0.9, -1.2, 1.2)
	if absf(gap) > 0.3:
		return [around * signf(gap) + inward * radial * 0.7, clampf(absf(gap) * radius, SIDE_STEP, WALK * 1.4)]
	if armed and _attack_cd <= 0.0 and rng.randf() < 0.004 and _anim and _anim.has_animation(&"combat/feint") \
			and is_instance_valid(_spear):
		_begin(&"feint", target)
		return [Vector3.ZERO, 0.0]
	return [around * _strafe_dir * 0.5 + inward * radial, SIDE_STEP * 0.7]


## The step under a thrust: enough to bring the point home, fixed once he has committed to it.
func _lunge_step(target: Node3D) -> Vector3:
	if _attack_kind != &"thrust" or _attack_time >= _hit_t or target == null or target is Animal:
		return Vector3.ZERO
	if _attack_time < _commit_t:
		var flat := target.global_position - global_position
		flat.y = 0.0
		_lunge = clampf((flat.length() - (CLUB_STOP if weapon == &"club" else LUNGE_STOP)) / maxf(_hit_t - _attack_time, 0.12), 0.0, LUNGE_SPEED)
	return global_transform.basis.z * _lunge * _limp


func _move(delta: float) -> void:
	var want := _desired()
	var dir: Vector3 = want.dir
	var target_speed: float = want.speed
	_detour_t = maxf(_detour_t - delta, 0.0) if target_speed > 0.0 else 0.0
	if _detour_t > 0.0:
		dir = (_detour + dir * 0.25).normalized()
		target_speed = minf(target_speed, WALK)
	var push := _crowd_push()
	if push != Vector3.ZERO:
		if target_speed > 0.0:
			dir = (dir + push * 0.8).normalized()
		elif push.length() > 0.35 and state not in [State.SIT, State.SLEEP, State.WORK, State.TEND, State.COMBAT, State.WARN]:
			dir = push.normalized()  # someone stepped right up: make room
			target_speed = SIDE_STEP * 0.6
	var face := dir
	var pl := _player()
	var target := foe if foe and is_instance_valid(foe) else pl
	if state == State.COMBAT and target and _bolt_t <= 0.0 and (_attack_time < _commit_t or _attack_kind in [&"throw", &"shoot"]):
		face = (target.global_position - global_position)  # keep facing the opponent while circling
		face.y = 0.0
	elif (state == State.WARN or state == State.RAID and raid_mode == &"stalk" and target_speed < 0.1) and pl:
		face = pl.global_position - global_position
		face.y = 0.0
	elif state == State.SLEEP and _arrived(0.9):
		face = (global_position - home).cross(Vector3.UP)  # lie along the fire's circle
	elif _face_at != Vector3.INF and state in [State.SIT, State.WORK] and target_speed < 0.1:
		face = _face_at - global_position
		face.y = 0.0
	_turning = false
	var want_v := 0.0
	var diff := 0.0
	if face.length() > 0.01:
		diff = angle_difference(rotation.y, atan2(face.x, face.z))
		_turning = absf(diff) > 0.35
		var max_rate := STATIONARY_TURN / (1.0 + _speed * 0.55) * (1.5 if state == State.COMBAT else 1.0)
		want_v = clampf(diff * 6.0, -max_rate, max_rate)
	_yaw_v = move_toward(_yaw_v, want_v, TURN_ACCEL * delta * (1.5 if state == State.COMBAT else 1.0))
	var step := _yaw_v * delta
	if diff != 0.0 and signf(step) == signf(diff) and absf(step) > absf(diff):
		step = diff
		_yaw_v = 0.0
	rotation.y += step
	var fwd := global_transform.basis.z
	var desired := dir * target_speed * _limp
	if state != State.COMBAT:
		# People walk where they face: a big change of direction is a pivot on the spot first.
		desired = fwd * maxf(0.0, fwd.dot(desired))
	# its own stride, not the velocity it was last moved with: that held the previous shove, which was added again
	# every frame and snowballed (a bear's blow threw a hunter at 200 m/s, hundreds of metres)
	var horizontal := _stride
	var rate := DECEL if desired.length_squared() < horizontal.length_squared() else ACCEL
	if state in [State.COMBAT, State.FLEE] or target_speed > WALK * 1.5:
		rate *= 2.2  # fighting and running react faster
	if _dodge_t > 0.0:
		rate = 30.0  # a skip out of reach is a push off one foot, not a run-up
	horizontal = horizontal.move_toward(desired, rate * delta)
	if _attack_time >= 0.0:
		horizontal = _lunge_step(target)
	_stride = horizontal.limit_length(RUN * 1.6)
	horizontal = _stride
	_push_v = HitPhysics.brake(_push_v, HitPhysics.FEET_BRAKE * (0.6 if _stagger_t > 0.0 else 1.0), delta)
	velocity.x = horizontal.x + _push_v.x
	velocity.z = horizontal.z + _push_v.z
	var t_slide := Time.get_ticks_usec()
	move_and_slide()
	PerfMonitor.add_usec(&"n_slide", int(Time.get_ticks_usec() - t_slide))
	if _detour_t <= 0.0 and target_speed > 0.0:
		_step_around_wall(dir)
	var actual := get_real_velocity()
	_travel = Vector3(actual.x, 0.0, actual.z)
	_speed = _travel.length()
	_footfalls(delta)
	var gain := (_speed - _prev_speed) / maxf(delta, 0.001)
	_prev_speed = _speed
	_apply_lean(Vector2(clampf(gain * 0.02 + maxf(_speed - WALK, 0.0) * 0.012, -0.08, 0.1),
		clampf(-_yaw_v * _speed * 0.045, -0.14, 0.14)), delta)


## The body leans forward into a sprint (back when braking) and into its turns; the feet stay where they are.
func _apply_lean(want: Vector2, delta: float) -> void:
	if _model == null or (want == Vector2.ZERO and _lean == Vector2.ZERO):
		return
	_lean = _lean.lerp(want, 1.0 - exp(-delta * 6.0))
	if _lean.length_squared() < 0.00001 and want == Vector2.ZERO:
		_lean = Vector2.ZERO
	_model.basis = Basis.from_euler(Vector3(_lean.x, 0.0, _lean.y)).scaled(_model.basis.get_scale())


## Push away from people (and the player) inside PERSONAL; the list itself is refreshed with each thought.
func _crowd_push() -> Vector3:
	var push := Vector3.ZERO
	for n in _crowd:
		if not is_instance_valid(n):
			continue
		var off := global_position - n.global_position
		off.y = 0.0
		var d := off.length()
		var room := COMBAT_ROOM if state == State.COMBAT else PERSONAL
		if d >= room:
			continue
		if d < 0.01:
			off = global_transform.basis.x
			d = 0.01
		push += off / d * (1.0 - d / room)
	return push


func _gather_crowd() -> void:
	_crowd.clear()
	for n: Node3D in get_tree().get_nodes_in_group("npc"):
		if n != self and n.visible and not (n as HumanNPC).is_dead() \
				and n.global_position.distance_squared_to(global_position) < 9.0:
			_crowd.append(n)
	var p := _player()
	if p and state != State.COMBAT and p.global_position.distance_squared_to(global_position) < 9.0:
		_crowd.append(p)


func _step_around_wall(direction: Vector3) -> void:
	for i in get_slide_collision_count():
		var normal := get_slide_collision(i).get_normal()
		if absf(normal.y) > 0.65 or direction.dot(normal) > -0.2:
			continue
		normal.y = 0.0
		normal = normal.normalized()
		var tangent := normal.cross(Vector3.UP)
		var along := tangent.dot(direction)
		var side := signf(along) if absf(along) > 0.18 else _strafe_dir
		_detour = tangent * side + normal * 0.18
		var col := get_slide_collision(i).get_collider()
		var player_wall := col is BuildingPiece and ForestWorld.is_player_structure((col as BuildingPiece).structure_id) \
			and (col as BuildingPiece).piece_class() in ["wall", "door", "fence"]
		_detour_t = 2.4 if player_wall else 1.15
		if player_wall and raider and raid_mode == &"attack":
			_siege_wall = col as BuildingPiece
			_siege_seen = 0.0
			_detour_t = 0.6  # a war party goes through a wall, not round it
		_path_t = 0.0  # replan after getting around it
		return


## Hacks at the wall in the way while the fight is on the other side of it. A wall gives the player time,
## not safety: it has to be mended in the morning (or in the fight).
func _tick_siege(delta: float) -> void:
	if _siege_wall == null:
		return
	_siege_seen += delta
	if not is_instance_valid(_siege_wall) or not _siege_wall.built or _siege_wall.health <= 0.0 			or _siege_seen > SIEGE_FORGET or raid_mode != &"attack" or is_dead() or _stagger_t > 0.0:
		_siege_wall = null
		return
	_siege_t -= delta
	if _siege_t > 0.0 or _attack_time >= 0.0:
		return
	_siege_t = SIEGE_EVERY * rng.randf_range(0.85, 1.2)
	var to_wall := _siege_wall.global_position - global_position
	to_wall.y = 0.0
	if to_wall.length() > 0.05:
		look_at(global_position + to_wall, Vector3.UP, true)
	if _anim and _anim.has_animation(&"combat/thrust"):
		_react_clip = "combat/thrust"
		_react_t = 0.7
		_cur_anim = ""
	var at := global_position + Vector3.UP * 1.1 + global_transform.basis.z * 0.8
	Sfx.play(&"chop", at, 3.0, 0.12, 0.85)
	_siege_wall.damage(SIEGE_DAMAGE)


func _animate() -> void:
	if _anim == null or state == State.DEAD:
		return
	var hands := _hands() if _attack_time < 0.0 else &""
	if _chores:
		if hands != &"" and (absf(_yaw_v) < 0.3 or hands == &"haul"):
			_chores.start(hands)
		elif hands == &"":
			_chores.stop()
	if _attack_time >= 0.0:
		return
	if _react_t > 0.0 and _react_clip != "":
		_play(_react_clip, false)
		return
	if _guard_t > 0.0:
		_play("combat/guard")
		return
	var still := _speed < 0.2
	if hands != &"" and ChorePose.clip(hands) != "":
		_play_any([ChorePose.clip(hands), "sit"])
		return
	match state:
		State.SIT:
			if still:
				_play("sit")
				return
		State.SLEEP:
			if still and _arrived(1.0):
				_play_any(["life/sleep", "sit"])
				return
		State.WORK, State.TEND:
			if still:
				_play_any(["life/work", "sit"])
				return
		State.HUNT:
			if still and _hunt_phase == &"butcher":
				_play_any(["life/work", "sit"])
				return
		State.DELIVER:
			if still and _arrived(1.4):
				_play_any(["life/work", "sit"])
				return
		State.SOCIAL:
			if still and fmod(state_time + float(npc_id.hash() % 5), 7.0) < 1.8:
				_play("gesture")
				return
		State.GREET:
			_play("gesture")
			return
		State.WARN, State.SUSPICIOUS:
			_play("combat/guard" if armed and state == State.WARN else "alert")
			return
		State.RAID:
			if still and raid_mode in [&"stalk", &"feint"]:
				_play_any(["combat/guard", "alert"])
				return
	if state == State.COMBAT and armed:
		if _speed < 0.13:
			_play("combat/guard")
			return
		var forward := _travel.dot(global_transform.basis.z)
		var sideways := _travel.dot(global_transform.basis.x)
		if absf(sideways) > absf(forward) * 0.85:
			_play("combat/strafe_l" if sideways > 0.0 else "combat/strafe_r", true,
				clampf(absf(sideways) / SIDE_STEP, 0.3, 1.35))
			return
		if forward < -0.13:
			_play("walk", true, -clampf(absf(forward) / WALK, 0.25, 1.1))
			return
	if _speed > WALK * (1.45 if _cur_anim == "run" else 1.65):
		_play("run", true, clampf(_speed / (RUN * _leg), 0.48, 1.4))
	elif _speed > 0.13:
		_play("walk", true, clampf(_speed / (WALK * _leg), 0.18, 1.75))
	elif _turning and _anim.has_animation(&"life/step"):
		_play("life/step")  # stepping round on the spot instead of sliding the feet
	else:
		_play("idle")


func _play_any(names: Array) -> void:
	for n: String in names:
		if _anim.has_animation(n):
			_play(n)
			return


func _play(name: String, blend: bool = true, rate := 1.0) -> void:
	if _anim == null or not _anim.has_animation(name):
		return
	_anim.speed_scale = rate
	if _cur_anim == name:
		return
	# walk <-> run keeps the step's phase, so the feet carry on instead of skipping
	var phase := -1.0
	if blend and _cur_anim in STRIDE_CLIPS and name in STRIDE_CLIPS and _anim.current_animation_length > 0.0:
		phase = _anim.current_animation_position / _anim.current_animation_length
	var gait := blend and (_cur_anim in STRIDE_CLIPS or _cur_anim == "idle") and (name in STRIDE_CLIPS or name == "idle")
	_cur_anim = name
	_anim.play(name, (0.28 if gait else 0.18) if blend else 0.0, 1.0, rate < 0.0)
	if phase >= 0.0:
		_anim.seek(phase * _anim.current_animation_length)


# ---------------------------------------------------------------- persistence

func save_state() -> Dictionary:
	return {"health": health, "dead": is_dead(), "spears": spears, "arrows": arrows}


func load_state(d: Dictionary) -> void:
	health = float(d.get("health", max_health))
	if d.has("spears"):
		spears = int(d.spears)
	if d.has("arrows"):
		arrows = int(d.arrows)
	# what he threw or shot is not saved with him: he has found more since
	if bool(d.get("dead", false)):
		_clear_arms()  # it fell beside him when he died
	elif armed and weapon == &"spear":
		spears = maxi(spears, 1)
	elif armed and weapon == &"bow" and not tower_archer and arrows <= 0:
		arrows = ARROW_QUIVER
	if bool(d.get("dead", false)):
		die(false, false)
		var p := global_position
		position = p
