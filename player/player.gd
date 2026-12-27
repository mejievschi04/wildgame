class_name Player
extends CharacterBody3D

const CatchableFish := preload("res://world/catchable_fish.gd")
## First-person survivor: movement, look, interaction ray (hold-to-interact), tool swings,
## hotbar, consumables, placement mode and sleeping. Owns SurvivalStats + Inventory models.

signal died(cause: StringName)
signal slept(hours: float)
signal hurt(amount: float)

const WALK_SPEED := 3.6
const SPRINT_SPEED := 6.2
const CROUCH_SPEED := 1.8
const JUMP_VELOCITY := 4.6
const JUMP_COST := 10.0
const SWING_COST := 8.0
const SWING_COOLDOWN := 0.65
const EYE_STAND := 1.62
const EYE_CROUCH := 1.0
const INTERACT_RANGE := 2.7
const CHOP_REACH := 1.45
# Centre of the exposed edge of each axe, in its model's space (tripo_items.py prints the copper one).
const AXE_EDGE := {&"stone_axe": Vector3(-0.193, 0.357, 0.035), &"copper_axe": Vector3(-0.132, 0.443, 0.0)}
var _chop_weight := 0.0
var _chop_point := Vector3.ZERO
const INSULATION := 4.0  # basic hide clothing (°C); clothing items later
const SAFE_FALL_SPEED := 9.0
const WAKE_HOUR := 6.5

var stats := SurvivalStats.new()
var inventory := Inventory.new()
var world: ForestWorld

var head: Node3D
var camera: Camera3D
var ray: RayCast3D
var hand_root: Node3D
const _ViewMotion := preload("res://player/viewmodel_motion.gd")
const _LogCarry := preload("res://player/log_carry.gd")
## Between the camera and hand_root: the held item's sway, bob and sprint pose (hand_root keeps its own tweens).
var view_root: Node3D
var _view = _ViewMotion.new()
var _clip_ray: RayCast3D
var _planar_speed := 0.0
var _sprinting := false
var _aim_w := 0.0
## 0..1: how far the held item has gone from its rest hold into its combat hold (ViewmodelProfile.has_combat).
var _combat_w := 0.0
var _combat_applied := false
var _edge_roll := 0.0  # degrees the held item is turned round its handle for the blow under way (MOVES "roll")
const EDGE_ROLL_SPEED := 600.0  # °/s: the hand turns the edge over as the arm draws back
var _aim_applied := false
var body: PlayerBody
## Rest position of the held item / hand in camera space: low on the right, the fist in view.
const HAND_REST := Vector3(0.33, -0.33, -0.6)
var placement: PlacementController
var build: BuildController

## False while a screen (or an ending) holds the player. Button releases are not heard then, so whatever was held is let go.
var input_enabled := true:
	set(on):
		var taken := input_enabled and not on
		input_enabled = on
		if taken:
			_drop_hands()
var is_sleeping := false
var dead := false
## How deep the feet are (metres). swimming is a surface stroke; diving is the head under, with a breath timer.
var water_depth := 0.0
var swimming := false
var diving := false
var oxygen := 1.0
var _prev_water := 0.0
var _wake_t := 0.0
var _bubble_t := 0.0
var respawn_point := Vector3.ZERO

## Current interaction target state (read by the HUD).
var look_target: Node = null
var look_options: Array = []
var hold_action: StringName = &""
var hold_ratio := 0.0

var _hold_time := 0.0
var _swing_cd := 0.0
var _crouching := false
## Knocked to the ground (game/opening.gd): he can look about and crawl, nothing more.
var floored := false
var _sprint_toggled := false
var _bob_t := 0.0
var _bleed_drip := 0.0
var _last_step_sign := 1.0
var _fall_speed := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _hand_item_id: StringName = &"-"  # nothing drawn yet ("" = empty hands)
var _hand_visual: Node3D
var _hand_models: Dictionary = {}  # owned by hand_root for this play session
var _torch_light: OmniLight3D
var _body_shape: CollisionShape3D
var _low := false            # the capsule is shrunk to a crouch (stays so while there is no room to stand)
var _terrain_ghost := false  # passing through the heightmap: in a cave, or in one of its openings
var _torch_wet_warned := false
var _torch_wear_accum := 0.0
var _noise_burst := 0.0
var _move_noise := 0.05
var aiming := false
## Viewmodel Editor (debug builds): a FOV to try instead of the setting (0 = the setting).
var fov_override := 0.0
## Melee: charge (hold LMB) for a heavy blow; RMB raises a guard (block / perfect parry).
var blocking := false
var _block_started := 0.0
var _charging := false
var _charge_t := 0.0
const HEAVY_CHARGE := 0.4
const PARRY_WINDOW := 0.25
var _gesture_t := 0.0
var _shake := 0.0
var spectating := false  # watching from the beast arena (debug/beast_arena.gd): nothing sees or hunts the player
var _knock_v := Vector3.ZERO  # shove from a hit (m/s, horizontal), see take_hit
var _reeling := 0.0  # >0: a blow just landed on you, the swing is broken and the next one waits
## Footprint under the crosshair (read by the HUD): {species, age, yaw} or {}.
var look_track: Dictionary = {}
var skills := SkillBook.new()


func _ready() -> void:
	skills.changed.connect(apply_skill_body)
	collision_layer = 2
	collision_mask = 1 | Animal.LAYER_CREATURE
	add_to_group("player")
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	cs.shape = capsule
	cs.position.y = 0.9
	add_child(cs)
	_body_shape = cs
	head = Node3D.new()
	head.name = "Head"
	head.position.y = EYE_STAND
	add_child(head)
	camera = Camera3D.new()
	camera.near = 0.02  # the view models are drawn at VIEW_Z_CLIP of their depth: at 0.05 a punch showed the arm cut off
	camera.far = 16000.0  # the border mountains and volcanoes (Backdrop) stand up to ~13 km away
	camera.current = true
	head.add_child(camera)
	ray = RayCast3D.new()
	ray.target_position = Vector3(0, 0, -INTERACT_RANGE)
	ray.collision_mask = 1 | 4 | 8 | Animal.LAYER_CREATURE
	ray.collide_with_areas = true
	ray.add_exception(self)
	camera.add_child(ray)
	_clip_ray = RayCast3D.new()
	_clip_ray.name = "ViewClip"
	_clip_ray.collision_mask = 1 | Animal.LAYER_CREATURE
	_clip_ray.hit_from_inside = true
	_clip_ray.add_exception(self)
	camera.add_child(_clip_ray)
	view_root = Node3D.new()
	view_root.name = "ViewRoot"
	camera.add_child(view_root)
	hand_root = Node3D.new()
	hand_root.position = HAND_REST
	hand_root.rotation_degrees = Vector3(-8, -12, 0)
	hand_root.scale = Vector3.ONE * 0.75
	view_root.add_child(hand_root)
	_torch_light = OmniLight3D.new()
	_torch_light.light_color = Color(1.0, 0.65, 0.35)
	_torch_light.omni_range = 9.0
	_torch_light.light_energy = 1.4
	_torch_light.position = Vector3(0.0, -0.12 + 0.47 * HandModels.VIEW_SCALE, 0.0)  # at the torch head
	_torch_light.visible = false
	hand_root.add_child(_torch_light)
	body = PlayerBody.new()
	add_child(body)
	body.setup(self)
	for item: ItemData in ItemDB.items.values():
		if item.is_equippable():
			_prepare_hand_model(item.id)
	_prepare_hand_model(&"")  # the empty hands
	placement = PlacementController.new()
	placement.player = self
	add_child(placement)
	build = BuildController.new()
	build.player = self
	add_child(build)
	GroundDig.attach(self)

	stats.difficulty = Settings.difficulty_mult()
	stats.died.connect(_on_died)
	inventory.changed.connect(_refresh_hand)
	_refresh_hand.call_deferred()  # empty hands from the start
	Settings.changed.connect(_on_settings_changed)
	_on_settings_changed("", "")


func _on_settings_changed(_section: String, _key: String) -> void:
	camera.fov = float(Settings.get_value("video", "fov"))
	stats.difficulty = Settings.difficulty_mult()


# ---------------------------------------------------------------- input

var _skip_capture_motion := false


func capture_mouse() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_skip_capture_motion = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or dead or is_sleeping or (floored and not event is InputEventMouseMotion):
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Capturing the pointer can send a motion from its desktop position to the window centre.
		if _skip_capture_motion:
			_skip_capture_motion = false
		else:
			_look((event as InputEventMouseMotion).relative * 0.0022 * float(Settings.get_value("gameplay", "mouse_sensitivity")))
	# No hotbar: number keys pick the n-th weapon of the wheel, the mouse wheel cycles through them.
	for i in Inventory.HOTBAR_SIZE:
		if event.is_action_pressed("hotbar_%d" % (i + 1)):
			var ids := equippable_choices()
			if i < ids.size():
				equip_id(ids[i])
			get_viewport().set_input_as_handled()
			return
	if not drawing and not aiming and not _charging and not is_carrying_logs():
		if event.is_action_pressed("hotbar_next"):
			cycle_weapon(1)
		elif event.is_action_pressed("hotbar_prev"):
			cycle_weapon(-1)
	if event.is_action_pressed("gesture") and not is_carrying_logs():
		gesture()
	if event.is_action_pressed("call_mate") and world and world.get("story") and world.story.call_mates():
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("cycle_arrow") and _hand_is(&"bow") and not drawing and not build.active and not placement.active \
			and not is_carrying_logs():
		cycle_arrow()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("sprint") and bool(Settings.get_value("gameplay", "toggle_sprint")):
		_sprint_toggled = not _sprint_toggled
	if event.is_action_pressed("crouch"):
		if bool(Settings.get_value("gameplay", "toggle_crouch")):
			_crouching = not _crouching
	if is_carrying_body() and (event.is_action_pressed("primary_action") or event.is_action_pressed("secondary_action")):
		return  # both hands are on the body
	if is_carrying_logs():
		_log_input(event)
		return
	if event.is_action_pressed("primary_action"):
		if build.active:
			build.confirm()
		elif placement.active:
			placement.confirm()
		elif _hand_is(&"bow"):
			_begin_draw()
		elif aiming:
			throw_spear()
		elif _dig() or GroundDig.try_use(self):
			pass
		else:
			_begin_charge()
	if event.is_action_pressed("secondary_action"):
		if build.active:
			build.cancel()
		elif placement.active:
			placement.cancel()
		elif _holds_spear() or _hand_is(&"bow"):
			aiming = true
		else:
			_set_blocking(true)
	if event.is_action_released("secondary_action"):
		aiming = drawing
		_set_blocking(false)
	if event.is_action_released("primary_action") and _charging:
		_release_charge()
	if event.is_action_released("primary_action") and drawing:
		_release_draw()


func _look(rel: Vector2) -> void:
	var inv := -1.0 if bool(Settings.get_value("gameplay", "invert_y")) else 1.0
	_view.add_look(Vector2(rel.x, rel.y * inv), float(HandModels.feel(_hand_item_id).mass))
	rotate_y(-rel.x)
	head.rotation.x = clampf(head.rotation.x - rel.y * inv, deg_to_rad(-88.0), deg_to_rad(88.0))


# ---------------------------------------------------------------- physics

var ladder_path: Array[Vector3] = []
var _ladder_cool := 0.0
var _ladder_exempt: Array[CollisionObject3D] = []


func teleport_to(destination: Vector3) -> void:
	ladder_path.clear()
	global_position = destination
	velocity = Vector3.ZERO
	_fall_speed = 0.0
	_reset_hold()
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_physics_work(delta)
	PerfMonitor.add_usec(&"player", int(Time.get_ticks_usec() - t0))


func _physics_work(delta: float) -> void:
	if not is_on_floor() and not swimming:  # the water carries a swimmer
		velocity.y -= _gravity * delta
		_fall_speed = maxf(_fall_speed, -velocity.y)
	var active := input_enabled and not dead and not is_sleeping
	var move := Input.get_vector("move_left", "move_right", "move_forward", "move_back") if active else Vector2.ZERO
	if active:
		var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
		if stick.length() > 0.05:
			_look(stick * delta * 2.6 * float(Settings.get_value("gameplay", "mouse_sensitivity")))
		if not bool(Settings.get_value("gameplay", "toggle_crouch")):
			_crouching = Input.is_action_pressed("crouch")
	var sprint_held := _sprint_toggled if bool(Settings.get_value("gameplay", "toggle_sprint")) else Input.is_action_pressed("sprint")
	var sprinting := active and sprint_held and move.y < -0.1 and not _crouching and stats.can_sprint() and is_on_floor() 		and not is_carrying_body() and carried_logs < MAX_LOGS
	if _sprint_toggled and (move.length() < 0.1 or not stats.can_sprint()):
		_sprint_toggled = false

	water_depth = world.submersion_depth(global_position) if world else 0.0
	var entered := water_depth > 0.35 and _prev_water < 0.12
	_prev_water = water_depth
	swimming = water_depth > (0.55 if swimming else 0.95)
	var wading := water_depth > 0.22 and not swimming
	if swimming or wading:
		sprinting = false
	if swimming and is_carrying_logs():
		_drop_all_logs()  # the water takes them off the shoulder
	var speed := SPRINT_SPEED if sprinting else (CROUCH_SPEED if _crouching else WALK_SPEED)
	if floored:
		speed = 0.5
		sprinting = false
	if stats.has_condition(&"fracture"):
		speed *= 0.6
	if is_carrying_body():
		speed *= CARRY_SPEED
	speed *= LOG_SPEED[carried_logs]
	if swimming:
		speed = minf(speed, 2.2)
		if stats.stamina < 8.0 or stats.has_condition(&"hypothermia"):
			speed *= 0.65
	elif wading:
		speed *= 0.72
	var dir := (transform.basis * Vector3(move.x, 0, move.y)).normalized()
	var accel := 8.0 if swimming else (10.0 if is_on_floor() else 2.0)
	velocity.x = move_toward(velocity.x, dir.x * speed, accel * speed * delta)
	velocity.z = move_toward(velocity.z, dir.z * speed, accel * speed * delta)
	floor_snap_length = 0.0 if swimming else 0.1
	if swimming and world:
		var head_under := world.submersion_depth(global_position + Vector3.UP * EYE_STAND) > 0.12
		# he goes where he looks: down with the eyes on the bottom, up with the eyes on the light
		var look := -camera.global_transform.basis.z
		diving = head_under or _crouching or (move.y < -0.1 and look.y < -0.45 and water_depth > 1.25)
		if diving:
			var rise := -look.y * move.y * speed
			if active and Input.is_action_pressed("jump"):
				rise = 2.0
			elif _crouching:
				rise = minf(rise, -1.7)
			elif move.length() < 0.1:
				rise = 0.45  # a chest full of air floats up by itself
			velocity.y = lerpf(velocity.y, rise, 1.0 - exp(-3.2 * delta))
			oxygen = maxf(oxygen - delta / 22.0, 0.0)
			if oxygen <= 0.0:
				stats.damage(5.0 * delta, &"drowning")
			_bubble_t -= delta
			if _bubble_t <= 0.0:
				_bubble_t = 0.75
				_disturb_water(0.22)
		else:
			var surface := global_position.y + water_depth
			var lift := clampf((surface - 1.05) - global_position.y, -1.4, 1.5)
			velocity.y = lerpf(velocity.y, lift * 2.0, 1.0 - exp(-3.5 * delta))
			oxygen = minf(oxygen + delta / 3.5, 1.0)
			diving = false
		var cur := world.water_current(global_position.x, global_position.z, global_position.y + 0.5)
		velocity.x += cur.x * delta * 2.0
		velocity.z += cur.y * delta * 2.0
		if active and Input.is_action_just_pressed("jump") and not diving:
			velocity.y = 2.0
			_disturb_water(0.5)
		if move.length() > 0.1:
			_wake_t -= delta
			if _wake_t <= 0.0:
				_wake_t = 0.42
				_disturb_water(0.28)
				Sfx.play(&"step_water", global_position, -8.0)
	else:
		diving = false
		oxygen = minf(oxygen + delta * 0.5, 1.0)
		if active and not floored and is_on_floor() and Input.is_action_just_pressed("jump") and stats.use_stamina(JUMP_COST):
			velocity.y = JUMP_VELOCITY
			_noise_burst = maxf(_noise_burst, 0.4)
	if entered:
		_disturb_water(clampf(_fall_speed / 12.0, 0.4, 1.0))
		Sfx.play(&"step_water", global_position, -4.0)
	elif wading and move.length() > 0.1:
		_wake_t -= delta
		if _wake_t <= 0.0:
			_wake_t = 0.5
			_disturb_water(0.2)
			Sfx.play(&"step_water", global_position, -10.0)
	var moving := move.length() > 0.1
	_move_noise = 0.05 if not moving else (1.0 if sprinting else (0.12 if _crouching else 0.45))
	_noise_burst = maxf(_noise_burst - delta, 0.0)
	_gesture_t = maxf(_gesture_t - delta, 0.0)
	_reeling = maxf(_reeling - delta, 0.0)
	if _charging:
		_charge_t += delta
		if _charge_t > 1.4:
			_release_charge()
	if blocking and stats.stamina <= 0.5:
		_set_blocking(false)
	if drawing:
		_tick_draw(delta)
	if not (_holds_spear() or _hand_is(&"bow")):
		aiming = false
	# a shove from a blow carries the body on top of its own steps, braked by the feet (less in the air)
	_knock_v = HitPhysics.brake(_knock_v, 14.0 if is_on_floor() else 3.0, delta)
	velocity.x += _knock_v.x
	velocity.z += _knock_v.z
	var was_on_floor := is_on_floor()
	floor_max_angle = deg_to_rad(64.0 if _above_stairs() else 50.0)
	_tick_cave(delta)
	if active and ladder_path.is_empty() and not dead and not is_sleeping:
		_try_mantle(move)
	_tick_ladder(delta, move, active)
	if dead or is_sleeping:
		ladder_path.clear()
	if ladder_path.is_empty():
		var t_slide := Time.get_ticks_usec()
		move_and_slide()
		PerfMonitor.add_usec(&"p_slide", int(Time.get_ticks_usec() - t_slide))
		_planar_speed = Vector2(velocity.x, velocity.z).length()
	else:
		velocity = Vector3.ZERO
		_fall_speed = 0.0
		_planar_speed = 0.0
		global_position = global_position.move_toward(ladder_path[0], delta * 3.2)
		if global_position.is_equal_approx(ladder_path[0]):
			ladder_path.pop_front()
	velocity.x -= _knock_v.x
	velocity.z -= _knock_v.z
	if is_on_floor() and not was_on_floor:
		_on_landed(_fall_speed)
	if is_on_floor():
		_fall_speed = 0.0
	_bleed_trail(delta)

	_update_head(delta, move.length() > 0.1 and is_on_floor(), sprinting)
	_sprinting = sprinting and move.length() > 0.1
	if not dead:
		_env_t -= delta
		if _env_t <= 0.0 or _env.is_empty():
			_env_t = 0.25
			_env = survival_env()
		_env.sleeping = is_sleeping
		_env.sprinting = (sprinting or swimming) and move.length() > 0.1
		if sprinting and is_carrying_logs() and move.length() > 0.1:
			stats.use_stamina(minf(LOG_SPRINT_DRAIN * delta, stats.stamina))
		_env["soaked"] = 1.0 if water_depth > 0.3 else 0.0
		stats.tick(delta, _env)
		_spoil_t += delta
		if _spoil_t >= 5.0:
			_tick_spoil(_spoil_t)
			_spoil_t = 0.0
	_tick_torch(delta)
	_swing_cd = maxf(_swing_cd - delta, 0.0)
	_update_interaction(delta)


## Minecraft ladder: overlap the rungs, hold forward to climb, back to descend, jump to let go.
## A floor or roof directly overhead is ignored while climbing, then the body is set down on top of it.
func _tick_ladder(delta: float, move: Vector2, active: bool) -> void:
	_ladder_cool = maxf(_ladder_cool - delta, 0.0)
	if not ladder_path.is_empty() or dead or is_sleeping or not active or _ladder_cool > 0.0:
		_clear_ladder_exempt()
		return
	var ladder := _ladder_at(global_position) if not is_carrying_logs() else null
	if ladder == null:
		_clear_ladder_exempt()
		return
	var up := move.y < -0.2
	var down := move.y > 0.2
	if Input.is_action_just_pressed("jump"):
		var away := ladder.global_transform.basis.z
		velocity = Vector3(away.x * 2.2 + _knock_v.x, JUMP_VELOCITY * 0.65, away.z * 2.2 + _knock_v.z)
		_ladder_cool = 0.35
		_clear_ladder_exempt()
		return
	var exempt: Array[CollisionObject3D] = []
	var sup: Array = ladder.get("supported_by")
	var wall := world.get_piece(sup[0]) if not sup.is_empty() else null
	if wall:
		exempt.append(wall)
	var deck := _deck_overhead(1.0)
	if deck:
		exempt.append(deck)
	_set_ladder_exempt(exempt)
	var local := ladder.global_transform.affine_inverse() * global_position
	local.x = clampf(local.x + move.x * 1.4 * delta, -0.32, 0.32)
	local.z = ladder.hold_offset() if ladder.has_method("hold_offset") else 0.42
	var held := ladder.global_transform * local
	global_position.x = held.x
	global_position.z = held.z
	floor_snap_length = 0.0
	var climb := 2.3 if up else (-2.1 if down else 0.0)
	if ladder is CaveRope:
		climb *= 0.6  # hand over hand
	velocity = Vector3(_knock_v.x, climb, _knock_v.z)
	_fall_speed = 0.0
	if ladder is CaveRope and up and global_position.y > (ladder as CaveRope).top_y - 0.55:
		# over the lip: knees on the rock, then up onto the floor above (moved there, not popped)
		var exit_at := (ladder as CaveRope).exit_point + Vector3.UP * 0.05
		ladder_path = [Vector3(global_position.x, exit_at.y, global_position.z), exit_at]
		velocity = Vector3.ZERO
		_ladder_cool = 0.4
		_clear_ladder_exempt()
		return
	if deck and up and global_position.y > deck.deck_top_y() - 0.42:
		var top := deck.deck_top_y() + 0.02
		var onto := deck.global_position - global_position
		onto.y = 0.0
		if onto.length() > 0.2:
			global_position += onto.normalized() * minf(onto.length(), 0.55)
		global_position.y = top
		velocity = Vector3(_knock_v.x, 0.0, _knock_v.z)
		_ladder_cool = 0.25
		_clear_ladder_exempt()


## Pulling up onto a ledge: holding jump and forward against rock (or a wall, a deck) whose top is within reach, the
## body rises straight up beside the face and then over the lip (moved along ladder_path, with no collision, so
## every point on the way is checked free first: the eye never passes through the rock). Out of the water too.
const MANTLE_MIN := 0.55
const MANTLE_MAX := 1.95
const MANTLE_COST := 14.0
var _mantle_cool := 0.0


func _try_mantle(move: Vector2) -> void:
	_mantle_cool = maxf(_mantle_cool - get_physics_process_delta_time(), 0.0)
	if _mantle_cool > 0.0 or move.y > -0.3 or not Input.is_action_pressed("jump") or is_carrying_body() \
			or carried_logs >= MAX_LOGS:
		return
	if is_on_floor() and not Input.is_action_just_pressed("jump") and not is_on_wall():
		return
	var ledge := find_ledge()
	if ledge.is_empty() or not stats.use_stamina(MANTLE_COST):
		_mantle_cool = 0.25
		return
	start_mantle(ledge)


## Goes up a ledge found by find_ledge().
func start_mantle(ledge: Dictionary) -> void:
	var rise: Vector3 = ledge.rise
	var top: Vector3 = ledge.top
	if bool(ledge.low):
		_crouching = true
		_set_low(true)
	ladder_path = [rise, top]
	velocity = Vector3.ZERO
	_fall_speed = 0.0
	_mantle_cool = 0.6
	_noise_burst = maxf(_noise_burst, 0.3)
	_view.add_land(4.0, 1.0)  # the arms take the weight: a small dip of the view
	Sfx.play(&"cloth", null, -4.0)


## The ledge in front of the body: {rise, top, low} (where the body goes straight up to, where it ends on top, and
## whether it must stay crouched there), or {} when there is none within reach.
func find_ledge() -> Dictionary:
	var space := get_world_3d().direct_space_state
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var feet := global_position
	var ex: Array[RID] = [get_rid()]
	# a face in front, at the chest
	var q := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.9, feet + Vector3.UP * 0.9 + fwd * 0.85, 1)
	q.exclude = ex
	var face := space.intersect_ray(q)
	if face.is_empty() or absf((face.normal as Vector3).y) > 0.5:
		return {}
	# its top, a little beyond the face
	var over := (face.position as Vector3) + fwd * 0.4
	q = PhysicsRayQueryParameters3D.create(Vector3(over.x, feet.y + MANTLE_MAX + 0.4, over.z), Vector3(over.x, feet.y + MANTLE_MIN - 0.05, over.z), 1)
	q.exclude = ex
	var lip := space.intersect_ray(q)
	if lip.is_empty() or (lip.normal as Vector3).y < 0.75:
		return {}
	var h: float = (lip.position as Vector3).y - feet.y
	if h < MANTLE_MIN or h > MANTLE_MAX:
		return {}
	var top := (lip.position as Vector3) + Vector3.UP * 0.04
	var rise := Vector3(feet.x, top.y, feet.z)
	# the whole way must be free for a crouched body (no pass through rock); standing on top if there is room
	var low_free := _capsule_free(rise, 1.15, ex) and _capsule_free(top, 1.15, ex) and _capsule_free(rise.lerp(top, 0.5), 1.15, ex)
	if not low_free:
		return {}
	# the rise itself, beside the face: from the feet up to the lip
	if not _capsule_free(Vector3(feet.x, (feet.y + top.y) * 0.5, feet.z), 1.15, ex):
		return {}
	return {"rise": rise, "top": top, "low": not _capsule_free(top, 1.78, ex)}


func _capsule_free(feet: Vector3, height: float, ex: Array[RID]) -> bool:
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = height
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.transform = Transform3D(Basis(), feet + Vector3.UP * (height * 0.5 + 0.03))
	q.collision_mask = 1
	var all := ex.duplicate()
	if _terrain_ghost and world:
		var tb := world.get_node_or_null("TerrainBody") as CollisionObject3D
		if tb:
			all.append(tb.get_rid())
	q.exclude = all
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _ladder_at(pos: Vector3) -> Node3D:
	if world == null:
		return null
	for p: BuildingPiece in world.pieces_near(pos, 2.4):
		if p.contains_climber(pos):
			return p
	for r: Node3D in get_tree().get_nodes_in_group("climbable"):  # a rope in a cave
		if r.global_position.distance_squared_to(pos) < 16.0 and r.call("contains_climber", pos):
			return r
	return null


func _above_stairs() -> bool:
	if world == null:
		return false
	for p: BuildingPiece in world.pieces_near(global_position, 3.0):
		if p.piece_id != &"stairs" or not p.built:
			continue
		var local := p.global_transform.affine_inverse() * global_position
		if absf(local.x) < 0.8 and local.z > -1.3 and local.z < 1.3 \
				and local.y > -BuildingPiece.WALL_H - 0.4 and local.y < BuildingVisuals.STORY_DECK + 1.2:
			return true
	return false


## A walkable deck above the feet, close enough that the head meets it on the way up.
func _deck_overhead(min_above: float) -> BuildingPiece:
	var best: BuildingPiece = null
	var best_d := INF
	for p: BuildingPiece in world.pieces_near(global_position, 3.0):
		if not p.built or (p.piece_id not in [&"foundation", &"platform"] and p.piece_class() != "roof"):
			continue
		var top := p.deck_top_y()
		if top < global_position.y + min_above or top > global_position.y + 2.6:
			continue
		var local := p.global_transform.affine_inverse() * global_position
		var half := BuildingVisuals.ROOF_HALF if p.piece_class() == "roof" else 1.05
		if absf(local.x) > half or absf(local.z) > half:
			continue
		var d := top - global_position.y
		if d < best_d:
			best_d = d
			best = p
	return best


func _set_ladder_exempt(bodies: Array[CollisionObject3D]) -> void:
	for b in _ladder_exempt:
		if is_instance_valid(b) and b not in bodies:
			remove_collision_exception_with(b)
	for b in bodies:
		if b and is_instance_valid(b) and b not in _ladder_exempt:
			add_collision_exception_with(b)
	_ladder_exempt = bodies


func _clear_ladder_exempt() -> void:
	for b in _ladder_exempt:
		if is_instance_valid(b):
			remove_collision_exception_with(b)
	_ladder_exempt.clear()


## Air, fire and shelter change slowly; probing them on every physics step only added up.
var _env: Dictionary = {}
var _env_t := 0.0
var _indoors := false
var _indoor_t := 0.0


## Environment for the survival model at the player's position (ambient, fire warmth, clothing + shelter).
func survival_env(sleeping: bool = false, sprinting: bool = false) -> Dictionary:
	if world == null:
		return {"ambient_temp": 15.0, "warmth": 0.0, "insulation": INSULATION + inventory.worn_insulation(),
			"sleeping": sleeping, "sprinting": sprinting}
	var pos := global_position + Vector3.UP * 0.5
	return {
		"ambient_temp": world.ambient_temperature_at(global_position),
		"warmth": world.get_warmth_at(global_position),
		"insulation": INSULATION + inventory.worn_insulation() + world.get_shelter_at(pos),
		"rain": world.weather.rain_at(pos) if world.weather else 0.0,
		"soaked": 1.0 if water_depth > 0.3 else 0.0,
		"sleeping": sleeping, "sprinting": sprinting,
	}


func _begin_charge() -> void:
	if _swing_cd > 0.0 or _swinging or dead or blocking or _reeling > 0.0:
		return
	_charging = true
	_charge_t = 0.0
	_left_fist = false
	_clench(true)
	# Held past a click: the heavy move's wind-up (over the shoulder for an axe) rises while the button is held.
	var wind: Array = MOVES[_swing_move(true)].windup
	var tw := _new_swing_tween()
	tw.tween_interval(HEAVY_SHOW)
	_tween_pose(tw, [(wind[0] as Vector3) * 0.85, (wind[1] as Vector3) * 0.85, float(wind[2])], HEAVY_CHARGE - HEAVY_SHOW + 0.08,
		Tween.TRANS_SINE, Tween.EASE_OUT, (_cams(MOVES[_swing_move(true)])[0] as Vector3) * 0.85, _extra(MOVES[_swing_move(true)], 0))


func _release_charge() -> void:
	if not _charging:
		return
	_charging = false
	swing(_charge_t >= HEAVY_CHARGE)


## True while the player is visibly preparing a blow (NPCs may raise their guard).
func is_winding_up() -> bool:
	return _charging or (_swinging and Time.get_ticks_msec() / 1000.0 < _contact_at)


func _set_blocking(on: bool) -> void:
	if on == blocking:
		return
	if on and (dead or stats.stamina < 5.0 or _swinging):
		return
	blocking = on
	if on:
		_block_started = Time.get_ticks_msec() / 1000.0
	elif _swinging:
		return  # the blow under way owns the arm and brings it back to rest itself
	# The guard is an arm pose like a blow (turned round the elbow, so the forearm stays in the corner of the view):
	# the weapon raised before the face, its shaft across the view, the head out to the left.
	var tw := _new_swing_tween()
	_tween_pose(tw, BLOCK_POSE if on else REST_POSE, 0.12 if on else 0.18, Tween.TRANS_SINE, Tween.EASE_OUT)


## Guard (RMB): [rotation round the elbow, shift, forearm twist], as MOVES. Static so AutoShot can tune it.
static var BLOCK_POSE := [Vector3(25, 0, 20), Vector3(-0.04, 0.12, 0.0), 0.0]


## Open-palm gesture (GDD §7: diplomacy without a shared language).
func gesture() -> void:
	if _gesture_t > 0.0 or dead:
		return
	_gesture_t = 2.2
	Events.toast(Loc.t("MSG_GESTURE"), &"info")
	var tw := create_tween()
	tw.tween_property(hand_root, "position:y", -0.9, 0.2)
	tw.tween_interval(1.6)
	tw.tween_property(hand_root, "position:y", HAND_REST.y, 0.3)


func is_gesturing() -> bool:
	return _gesture_t > 0.0


## How audible the player is right now (0..1): movement + recent actions (chopping, gathering, jumping).
func noise_level() -> float:
	var heard := clampf(maxf(_move_noise, _noise_burst), 0.0, 1.0)
	return heard * (0.65 if skills.has(&"quiet_step") else 1.0)


## How visible the player is (multiplies animal sight range).
func visibility_factor() -> float:
	var v := 1.0
	if _crouching:
		v *= 0.55
	var torch := inventory.hand != null and inventory.hand.id == &"torch"
	if world and world.day_night.is_night():
		v *= 1.3 if torch else 0.5
	if world and world.weather:
		v *= 1.0 - 0.35 * clampf(world.weather.fog_extra / 0.018, 0.0, 1.0)
	return v


## A bleeding wound drips on the spot, and flicks a smear when he runs. Water carries it off.
func _bleed_trail(delta: float) -> void:
	if dead or world == null or not stats.has_condition(&"bleeding") or water_depth > 0.15:
		return
	_bleed_drip += delta * (0.38 + _planar_speed * 0.2)
	if _bleed_drip < 1.0:
		return
	_bleed_drip = 0.0
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var along := Vector3.ZERO
	if flat.length() > 1.3:
		along = flat.normalized() * clampf(flat.length() / 2.0, 1.2, 2.2)
	Gore.decal(world, global_position, 0.09 if along != Vector3.ZERO else 0.13, along)


## Damage from a creature (wolf bite): may cause bleeding.
func take_hit(amount: float, cause: StringName, bleed_chance: float = 0.0, from_pos: Vector3 = Vector3.ZERO,
		attacker: Node = null) -> void:
	if dead:
		return
	if blocking and from_pos != Vector3.ZERO:
		var to_att := from_pos - global_position
		to_att.y = 0.0
		if (-global_transform.basis.z).dot(to_att.normalized()) > 0.3:
			var now := Time.get_ticks_msec() / 1000.0
			if now - _block_started <= PARRY_WINDOW:
				# Perfect parry: no damage, attacker knocked off balance.
				Sfx.play(&"parry", null, 2.0, 0.05)
				Events.toast(Loc.t("MSG_PARRY"), &"good")
				if attacker and attacker.has_method("stagger"):
					attacker.stagger(1.2)
				_hit_stop(0.06)
				return
			stats.use_stamina(minf(15.0, stats.stamina))
			amount *= 0.25
			bleed_chance = 0.0
			Sfx.play(&"parry", null, -2.0, 0.1, 0.85)
			if stats.stamina <= 0.5:
				_set_blocking(false)
				Events.toast(Loc.t("MSG_GUARD_BROKEN"), &"warn")
	amount = _armor_absorb(amount)
	bleed_chance *= 1.0 - inventory.armor() * 1.2
	stats.damage(amount, cause)
	var opened := randf() < bleed_chance
	if opened:
		stats.add_condition(&"bleeding")
		Events.toast(Loc.t("MSG_BLEEDING"), &"danger")
	if world and amount > 0.4:
		var from := from_pos - global_position if from_pos != Vector3.ZERO else global_transform.basis.z
		from.y = 0.0
		var away := -from.normalized() if from.length() > 0.05 else -global_transform.basis.z
		Gore.burst(world, global_position + Vector3.UP * 1.15, away, 16 if opened else 11)
	if not bool(Settings.get_value("accessibility", "reduce_motion")):
		_shake = 1.0
	if from_pos != Vector3.ZERO:
		var push := (global_position - from_pos)
		push.y = 0.0
		# the heavier the attacker, the harder it throws you (a wolf jolts you, a bison or mammoth bowls you over)
		var heft := HitPhysics.species_mass((attacker as Animal).species) if attacker is Animal else HitPhysics.HUMAN_MASS
		var strength := clampf(1.5 + heft / 120.0, 2.5, 8.0)
		_knock_v = push.normalized() * strength
		if heft > 600.0 and is_on_floor():
			velocity.y = maxf(velocity.y, minf(heft / 600.0, 4.5))  # off your feet
		if heft > 450.0:
			_reeling = maxf(_reeling, 0.95)  # a bear or a bull puts you down for a beat
	if not blocking:
		_reel(amount)  # the blow breaks whatever you were swinging and shoves the view
		if from_pos != Vector3.ZERO and cause != &"trap":
			Sfx.play(&"hit_stab" if cause == &"human" and amount > 12.0 else &"hit_club", null, -5.0)
	Sfx.play(&"hurt", null)
	hurt.emit(amount)


## Worn armour takes its share of a blow and wears for it (a heavy blow wears it more).
## Returns the damage that gets through.
func _armor_absorb(amount: float) -> float:
	var a := inventory.armor()
	if a <= 0.0 or amount <= 0.0:
		return amount
	var taken := amount * a
	var worn_name := inventory.worn.get_data().display_name()
	if inventory.wear_worn(maxi(1, ceili(taken / 4.0))):
		Events.toast(Loc.t("MSG_ARMOR_BROKE", {"item": worn_name}), &"warn")
	return amount - taken


## What the crosshair is on (ground, a tree, an animal), or the point straight ahead at `reach`.
func _aim_point(reach: float) -> Vector3:
	var o := camera.global_position
	var f := -camera.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(o, o + f * reach, 1 | 4 | Animal.LAYER_CREATURE, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if not hit.is_empty() else o + f * reach


func throw_spear() -> void:
	if not _holds_spear() or not stats.use_stamina(12.0):
		return
	var st := inventory.hand
	inventory.hand = null
	inventory.changed.emit()
	aiming = false
	var spear := ThrownSpear.new()
	world.pickups_root.add_child(spear)
	spear.flight_wobble = 0.035
	spear.flight_gravity = SPEAR_GRAVITY
	spear.ref_speed = SPEAR_SPEED
	# From the throwing hand, at what the crosshair is on: the arc is solved so it lands there.
	var cb := camera.global_transform.basis
	var from := camera.global_position - cb.z * 0.6 + cb.x * 0.22 - cb.y * 0.1
	var vel := ThrownSpear.aim_velocity(from, _aim_point(SPEAR_AIM_RANGE), SPEAR_SPEED, 9.8 * SPEAR_GRAVITY)
	spear.launch(st, from, vel + Vector3(velocity.x, 0, velocity.z), self)
	_noise_burst = maxf(_noise_burst, 0.6)
	Sfx.play(&"whoosh_heavy", null, -4.0)


# ---------------------------------------------------------------- bow

## Hold LMB to draw (needs an arrow), release to shoot. Power, speed and damage scale with the draw.
const BOW_DRAW_TIME := 0.85
const BOW_MIN_DRAW := 0.2  # releasing earlier just lets the string down, the arrow stays nocked in the quiver
## Thrown spears and arrows fly game arcs, aimed at the crosshair's point (ThrownSpear.aim_velocity).
## A spear is a hand throw: full gravity, and it is only aimed as far as that throw can reach.
const SPEAR_SPEED := 16.0
const SPEAR_GRAVITY := 1.0
const SPEAR_AIM_RANGE := 18.0
const ARROW_GRAVITY := 0.35
const ARROW_AIM_RANGE := 120.0
const ARROW_SPEED_MIN := 16.0
const ARROW_SPEED_MAX := 46.0
const BOW_HOLD_STAMINA := 5.0  # per second while holding a full draw
const ARROW_BREAK_CHANCE := 0.12  # snaps on a hit (flesh, wood, soil)
const ARROW_STONE_BREAK_CHANCE := 0.6  # flint on rock: usually snaps
const ARROW_DRAG := 0.0025  # 1/m: fletching slows an arrow far more than a spear
## How far the nock travels back at full draw (bow model metres). The bow's "Drawn" blend shape pulls the string
## exactly this far (tools/blender/gen_items.py BOW_PULL), so string and arrow stay together.
const BOW_PULL := 0.45
const BOW_SNAP_TIME := 0.07  # string/limbs spring back to rest after a shot or let-down

var drawing := false
var _draw_t := 0.0
var _draw_w := 0.0  # eased draw (0..1): nock offset and bow blend shape
var _nocked: Node3D
var _bow_snap: Tween
var _renock_t := 0.0
const ARROW_TYPES: Array[StringName] = [&"arrow", &"arrow_fire", &"arrow_poison", &"arrow_heavy"]
var selected_arrow: StringName = &"arrow"


func current_arrow() -> StringName:
	if inventory.count_of(selected_arrow) > 0:
		return selected_arrow
	for id: StringName in ARROW_TYPES:
		if inventory.count_of(id) > 0:
			return id
	return selected_arrow


func cycle_arrow() -> void:
	var start := ARROW_TYPES.find(current_arrow())
	for offset in range(1, ARROW_TYPES.size() + 1):
		var id: StringName = ARROW_TYPES[(start + offset) % ARROW_TYPES.size()]
		if inventory.count_of(id) > 0:
			selected_arrow = id
			Events.toast(ItemDB.get_item(id).display_name(), &"info")
			return


func _hand_is(id: StringName) -> bool:
	return inventory.hand != null and inventory.hand.id == id


func _holds_spear() -> bool:
	return inventory.hand != null and inventory.hand.get_data() != null and inventory.hand.get_data().has_tag(&"spear")


## 0..1 how far the bow is drawn (HUD).
func draw_ratio() -> float:
	return clampf(_draw_t / BOW_DRAW_TIME, 0.0, 1.0) if drawing else 0.0


func _begin_draw() -> void:
	if drawing or dead or _swinging or blocking:
		return
	if inventory.count_of(current_arrow()) <= 0:
		Events.toast(Loc.t("MSG_NO_ARROWS"), &"warn")
		return
	drawing = true
	Sfx.play(&"bow_draw", null, 0.0, 0.05)
	if _bow_snap:
		_bow_snap.kill()
	aiming = true
	_draw_t = 0.0
	if _hand_visual and (_nocked == null or not is_instance_valid(_nocked)):
		_nocked = HandModels.nock_arrow(_hand_visual)


func _tick_draw(delta: float) -> void:
	if not _hand_is(&"bow") or dead:
		_cancel_draw()
		return
	_draw_t += delta
	if _draw_t > BOW_DRAW_TIME and not stats.use_stamina(BOW_HOLD_STAMINA * delta):
		_cancel_draw()  # arms give out: the string is let down without a shot
		return
	_draw_w = 1.0 - pow(1.0 - draw_ratio(), 2.0)  # fast at first, heavier toward full draw
	if _nocked and is_instance_valid(_nocked):
		_nocked.position.z = HandModels.NOCK.z + BOW_PULL * _draw_w
	if _hand_visual:
		HandModels.set_bow_draw(_hand_visual, _draw_w)


func _cancel_draw() -> void:
	drawing = false
	_draw_t = 0.0
	aiming = Input.is_action_pressed("secondary_action") and _hand_is(&"bow")
	# let down: the arrow stays on the string (as the bow is carried), back at rest
	if _nocked and is_instance_valid(_nocked):
		_nocked.position.z = HandModels.NOCK.z
	if _hand_visual and is_instance_valid(_hand_visual) and _draw_w > 0.0:
		var bow := _hand_visual
		_bow_snap = create_tween()
		_bow_snap.tween_method(func(w: float) -> void:
			if is_instance_valid(bow):
				HandModels.set_bow_draw(bow, w), _draw_w, 0.0, BOW_SNAP_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_draw_w = 0.0


func _release_draw() -> void:
	var k := draw_ratio()
	_cancel_draw()
	var arrow_id := current_arrow()
	if k < BOW_MIN_DRAW or not _hand_is(&"bow") or not inventory.remove_item(arrow_id, 1):
		return
	if _nocked and is_instance_valid(_nocked):
		_nocked.hide()  # the projectile has its own model
	_nocked = null
	_renock_t = 0.45
	var arrow := ThrownSpear.new()
	world.pickups_root.add_child(arrow)
	var data := ItemDB.get_item(arrow_id)
	arrow.base_damage = data.damage if data else 30.0
	arrow.ref_speed = ARROW_SPEED_MAX * 0.85
	arrow.break_chance = ARROW_BREAK_CHANCE
	arrow.stone_break_chance = ARROW_STONE_BREAK_CHANCE
	arrow.drag = ARROW_DRAG
	arrow.stick_speed = 11.0
	arrow.flight_gravity = ARROW_GRAVITY
	var cb := camera.global_transform.basis
	var from := camera.global_position - cb.z * 0.6 - cb.y * 0.04
	var speed := lerpf(ARROW_SPEED_MIN, ARROW_SPEED_MAX, k)
	var vel := ThrownSpear.aim_velocity(from, _aim_point(ARROW_AIM_RANGE), speed, 9.8 * ARROW_GRAVITY)
	# A weak, hurried draw is less accurate.
	var wobble := (1.0 - k) * (0.012 if skills.has(&"steady_bow") else 0.035)
	vel = (vel.normalized() + cb.x * randf_range(-wobble, wobble) + cb.y * randf_range(-wobble, wobble)).normalized() * speed
	arrow.launch(ItemStack.new(arrow_id, 1), from, vel + Vector3(velocity.x, 0, velocity.z), self)
	_noise_burst = maxf(_noise_burst, 0.3)  # bows are quiet
	Sfx.play(&"bow_release", null, -3.0, 0.06)
	if inventory.wear_hand(1):
		Events.toast(Loc.t("MSG_TOOL_BROKE", {"item": ItemDB.get_item(&"bow").display_name()}), &"danger")
		Sfx.play(&"tool_break", null)


## Sleep needs safety: no hostile/wary armed strangers nearby, no predator hunting you.
func _safe_to_sleep() -> bool:
	return _threat_near() == ""


## Who keeps him from sleeping ("" when nobody does).
func _threat_near() -> String:
	for n: HumanNPC in get_tree().get_nodes_in_group("npc"):
		if n.is_dead() or n is Companion or n.global_position.distance_to(global_position) > 40.0:
			continue
		if n.armed and world.factions and world.factions.stance(n.faction) in [&"hostile", &"wary"]:
			return n.get_display_name()
		if n.state == HumanNPC.State.COMBAT:
			return n.get_display_name()
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if a.is_predator() and not a.is_dead() and a.state in [Animal.State.CHASE, Animal.State.ATTACK]:
			return a.get_display_name()
	return ""


func _on_landed(speed: float) -> void:
	_view.add_land(speed, float(HandModels.feel(_hand_item_id).mass))
	if speed <= SAFE_FALL_SPEED:
		return
	var fall := (speed - SAFE_FALL_SPEED) * 9.0
	if skills.has(&"soft_fall"):
		fall *= 0.55
	stats.damage(fall, &"fall")
	Sfx.play(&"hurt", null)
	var hard := SAFE_FALL_SPEED + (7.0 if skills.has(&"soft_fall") else 4.0)
	if speed > hard:
		stats.add_condition(&"fracture", 600.0)
		Events.toast(Loc.t("MSG_FRACTURE"), &"danger")


func _update_head(delta: float, moving: bool, sprinting: bool) -> void:
	var base_fov := fov_override if fov_override > 0.0 else float(Settings.get_value("video", "fov"))
	camera.fov = lerpf(camera.fov, base_fov * (0.72 if aiming else 1.0), 1.0 - exp(-10.0 * delta))
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 3.0, 0.0)
		camera.h_offset = randf_range(-1, 1) * _shake * 0.05
		camera.v_offset = randf_range(-1, 1) * _shake * 0.05
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
	var target := 0.72 if floored else (EYE_CROUCH if _crouching else EYE_STAND)
	head.rotation.z = lerpf(head.rotation.z, 0.22 if floored else 0.0, 1.0 - exp(-3.0 * delta))
	var reduce := bool(Settings.get_value("accessibility", "reduce_motion"))
	var bob := 0.0
	if moving:
		_bob_t += delta * (11.0 if sprinting else 7.5) * (0.7 if _crouching else 1.0)
		if not reduce:
			bob = sin(_bob_t) * (0.045 if sprinting else 0.025)
		var sgn := signf(sin(_bob_t))
		if sgn != _last_step_sign:  # both feet: one at the top of the sway, one at the bottom
			_footstep(sprinting)
		_last_step_sign = sgn
	head.position.y = lerpf(head.position.y, target + bob, 1.0 - exp(-12.0 * delta))


## The held item lags a turn, steps with the body and tucks when its tip meets a wall. The spring itself is the
## smoothing: a second lerp on top of it was what made every weapon feel like the same piece of rubber.
## Reduce-motion keeps it still. Hold and aiming poses are in the item's ViewmodelProfile.
func _process(delta: float) -> void:
	if _carry_visual:
		_place_carry()
	if view_root == null:
		return
	var calm := 0.0 if bool(Settings.get_value("accessibility", "reduce_motion")) else 1.0
	var feel := HandModels.feel(_hand_item_id)
	var hit_ratio := 1.0
	if _clip_ray and is_inside_tree():
		var reach := float(feel.length)
		_clip_ray.target_position = Vector3(0.0, 0.0, -reach)
		_clip_ray.force_raycast_update()
		if _clip_ray.is_colliding():
			var d := camera.global_position.distance_to(_clip_ray.get_collision_point())
			hit_ratio = clampf(d / maxf(reach, 0.05), 0.0, 1.0)
	var sway := float(feel.sway)
	if (aiming or drawing) and _hand_is(&"bow") and skills.has(&"steady_bow"):
		sway *= 0.45
	_view.step(delta, float(feel.mass), sway, float(feel.bob), float(feel.sprint), float(feel.breath),
		calm, aiming, _swinging or _charging or blocking, _planar_speed, _sprinting, _crouching,
		water_depth > 0.22, not is_on_floor(), velocity.y, _bob_t, hit_ratio)
	view_root.position = _view.pos
	view_root.rotation_degrees = _view.rot
	if _log_carry:
		_log_carry.step(_planar_speed, _bob_t, _view.lag, calm, not is_on_floor(), _sprinting)
	# the body turning with a blow, and the jolt of a blade stopping in something (decays; frozen by a hit stop)
	_cam_kick = _cam_kick.lerp(Vector3.ZERO, 1.0 - exp(-11.0 * delta))
	var turned := swing_cam
	if _left_fist and _hand_item_id == &"":
		turned *= Vector3(1, -1, -1)
	camera.rotation_degrees = (turned + _cam_kick) * calm
	camera.position = swing_step * calm
	# what is hit and how far he reaches do not change with it: the ray stays where the head is
	ray.position = camera.basis.inverse() * -camera.position
	# empty hands hang out of view; they come up only to fight (punch, wind-up, guard)
	var fight := _hand_item_id == &"" and (_swinging or _charging or blocking)
	var were_down := _bare_raise <= 0.0
	_bare_raise = move_toward(_bare_raise, 1.0 if fight else 0.0, delta / (BARE_RAISE_TIME if fight else BARE_LOWER_TIME))
	if were_down != (_bare_raise <= 0.0):
		_sync_arms()
	if _hand_item_id == &"bow":
		_apply_swing_pose()
		_place_bow(delta)
		return
	# aiming pose of the held item's model
	var prof := HandModels.profile(_hand_item_id)
	_aim_w = move_toward(_aim_w, 1.0 if aiming and not drawing else 0.0, delta / prof.aim_time)
	# blows and the guard are tuned from the item's combat hold: eased into as they start, out after
	var fighting := _swinging or _charging or blocking
	_combat_w = move_toward(_combat_w, 1.0 if fighting else 0.0, delta / prof.combat_time)
	# the edge turned to lead the blow under way (MOVES "roll"): the overhead chop comes down edge first
	var roll_goal := 0.0
	var held := inventory.hand.get_data() if inventory.hand else null
	if (_swinging or _charging) and held \
			and (held.has_tag(&"tool_axe") or held.has_tag(&"tool_pick")):   # an edge or a point to turn (a club has none)
		roll_goal = float(MOVES[_move if _swinging else _swing_move(true)].get("roll", 0.0))
	_edge_roll = move_toward(_edge_roll, roll_goal, delta * EDGE_ROLL_SPEED)
	var shifting := (prof.has_aim and (_aim_w > 0.0 or _aim_applied)) or (prof.has_combat and (_combat_w > 0.0 or _combat_applied)) \
		or _edge_roll != 0.0
	if _hand_visual and is_instance_valid(_hand_visual) and shifting:
		_aim_applied = _aim_w > 0.0
		_combat_applied = _combat_w > 0.0
		HandModels.apply_hold(_hand_item_id, _hand_visual, _aim_w, _combat_w, _edge_roll)
	_apply_swing_pose()


## The bow in the view: raised before the eye while aiming or drawing, lowered on the left otherwise. The hands
## follow: the bow hand's forearm toward the lower left, the draw hand's back toward the cheek on the right.
func _place_bow(delta: float) -> void:
	if _hand_visual == null or not is_instance_valid(_hand_visual):
		return
	var m := _hand_visual.get_node_or_null("Model") as Node3D
	if m == null:
		return
	_aim_w = move_toward(_aim_w, 1.0 if aiming or drawing else 0.0, delta / 0.22)
	# carried with an arrow on the string while there are arrows (as in Far Cry Primal)
	_renock_t = maxf(_renock_t - delta, 0.0)
	var has_arrow := inventory.count_of(current_arrow()) > 0
	if (_nocked == null or not is_instance_valid(_nocked)) and has_arrow and _renock_t <= 0.0:
		_nocked = HandModels.nock_arrow(_hand_visual)
	elif _nocked and is_instance_valid(_nocked) and not has_arrow and not drawing:
		_nocked.hide()
		_nocked = null
	var view := HandModels.bow_view_transform(_aim_w, _draw_w)
	m.transform = (hand_root.transform * _hand_visual.transform).affine_inverse() * view
	var left := m.get_node_or_null("HandL") as Node3D
	if left:
		left.basis = Basis(Vector3.UP, deg_to_rad(HandModels.forearm_yaw_in(view.basis.orthonormalized(),
			Vector3(-0.35, -0.75, 0.55)))).scaled(Vector3.ONE * HandModels.BOW_HAND_SCALE / HandModels.BOW_VIEW_SCALE)
	var draw := m.get_node_or_null("Nock/DrawHand") as Node3D
	if draw:
		draw.basis = Basis(Vector3.UP, deg_to_rad(HandModels.forearm_yaw_in(view.basis.orthonormalized(),
			Vector3(0.55, -0.35, 0.75)))).scaled(Vector3.ONE * HandModels.BOW_HAND_SCALE / HandModels.BOW_VIEW_SCALE)


func _disturb_water(strength: float) -> void:
	var fx := get_tree().get_first_node_in_group("water_fx") if is_inside_tree() else null
	if fx and fx.has_method("disturb"):
		fx.disturb(global_position, strength)


func _footstep(sprinting: bool) -> void:
	if world and world.snow and water_depth < 0.12 and world.snow.depth_at(global_position) > 0.012:
		for i in get_slide_collision_count():
			if get_slide_collision(i).get_collider().is_in_group("terrain"):
				return  # the planted foot emits its snow sound
	var surface := &"step_water"
	if water_depth <= 0.12:
		var on_wood := false
		for i in get_slide_collision_count():
			if get_slide_collision(i).get_collider() is BuildingPiece:
				on_wood = true
				break
		if on_wood:
			surface = &"step_wood"
		else:
			surface = world.step_surface(global_position) if world else &"step_grass"
	var vol := -12.0 if sprinting else (-20.0 if _crouching else -15.0)
	Sfx.play(surface, global_position, vol, 0.12)


# ---------------------------------------------------------------- interaction

func _find_interactable(n: Node) -> Node:
	while n != null:
		if n.is_in_group("interactable"):
			return n
		n = n.get_parent()
	return null


func _stone_below_water() -> ResourceNode:
	# Water has its own interaction surface. Check for a loose stone along the same sight line.
	var query := PhysicsRayQueryParameters3D.create(ray.global_position, ray.to_global(ray.target_position), 1 | 4, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var stone := hit.get("collider") as ResourceNode
	return stone if stone and stone.kind == &"loose_stone" else null


func _update_interaction(delta: float) -> void:
	var target: Node = null
	if ladder_path.is_empty() and input_enabled and not dead and not is_sleeping and not placement.active and not build.active and ray.is_colliding():
		target = _find_interactable(ray.get_collider() as Node)
		if target is WaterBody:
			var stone := _stone_below_water()
			if stone:
				target = stone
	look_target = target
	look_options = target.get_interactions(self) if target else []
	_indoor_t -= delta
	if _indoor_t <= 0.0:
		_indoor_t = 0.25
		_indoors = world != null and world.is_indoors(global_position)
	if target == null and _indoors:
		look_options = [{"action": &"interact", "text": Loc.t("ACT_SLEEP"), "hold": 0.0, "enabled": true, "op": &"sleep_here"}]
	if is_carrying_body():  # with a body on the shoulder there are two things to do: burn it, or set it down
		if target is Campfire and (target as Campfire).is_lit():
			look_options = [{"action": &"interact", "text": Loc.t("ACT_BURN_BODY"), "hold": 1.0, "enabled": true, "op": &"burn_body"}]
		else:
			var sticks := inventory.count_of(&"stick")
			look_options = [
				{"action": &"interact", "text": Loc.t("ACT_RAISE_EFFIGY", {"n": sticks, "need": EFFIGY_STICKS}),
					"hold": 2.0, "enabled": sticks >= EFFIGY_STICKS, "op": &"raise_effigy"},
				{"action": &"alt_interact", "text": Loc.t("ACT_DROP_BODY"), "hold": 0.0, "enabled": true, "op": &"drop_body"}]
	elif is_carrying_logs() and ladder_path.is_empty() and not placement.active and not build.active \
			and not look_options.any(func(o: Dictionary) -> bool: return o.get("action") == &"alt_interact"):
		look_options = look_options + [{"action": &"alt_interact", "text": Loc.t("ACT_DROP_LOG"), "hold": 0.0, "enabled": true, "op": &"drop_log"}]
	look_track = {}
	var ground := ray.get_collider() as Node if ray.is_colliding() else null
	if target == null and input_enabled and ground and world and world.tracks \
			and ground.is_in_group("terrain"):
		look_track = world.tracks.nearest(ray.get_collision_point(), 0.8)
	var pressed_opt := {}
	for opt: Dictionary in look_options:
		if opt.get("swing", false) or not opt.enabled:
			continue
		if Input.is_action_pressed(opt.action):
			pressed_opt = opt
			break
	if pressed_opt.is_empty():
		_reset_hold()
		return
	if hold_action != pressed_opt.action:
		_reset_hold()
		hold_action = pressed_opt.action
		if float(pressed_opt.hold) <= 0.0:
			# Instant actions fire once per press.
			if Input.is_action_just_pressed(pressed_opt.action):
				if pressed_opt.get("op", &"") == &"sleep_here":
					sleep_at(self)
				elif pressed_opt.get("op", &"") == &"drop_body":
					drop_body()
				elif pressed_opt.get("op", &"") == &"drop_log":
					drop_log()
				elif target:
					target.perform_interaction(self, pressed_opt.action)
			return
	if float(pressed_opt.hold) <= 0.0:
		return
	_hold_time += delta
	hold_ratio = clampf(_hold_time / float(pressed_opt.hold), 0.0, 1.0)
	if hold_ratio >= 1.0:
		if pressed_opt.get("op", &"") == &"burn_body":
			burn_body(target as Campfire)
			_reset_hold()
			return
		if pressed_opt.get("op", &"") == &"raise_effigy":
			raise_effigy()
			_reset_hold()
			return
		target.perform_interaction(self, pressed_opt.action)
		_noise_burst = maxf(_noise_burst, 0.5)
		_hold_time = 0.0  # holding keeps repeating (e.g. gathering several times)
		hold_ratio = 0.0


func _reset_hold() -> void:
	hold_action = &""
	_hold_time = 0.0
	hold_ratio = 0.0


## Gives items to the player; anything that does not fit is dropped at their feet.
func award_xp(kind: StringName) -> void:
	if skills.add_xp(kind) > 0:
		Events.toast(Loc.t("MSG_SKILL_POINT", {"n": skills.level}), &"good")


func apply_skill_body() -> void:
	stats.health_bonus = 30.0 if skills.has(&"thick_blood") else 0.0
	stats.stamina_bonus = 30.0 if skills.has(&"long_wind") else 0.0


func give_item(id: StringName, count: int, durability: int = -1) -> void:
	var leftover := inventory.add_item(id, count, durability)
	if leftover < count:
		Events.item_gained.emit(id, count - leftover)
	if leftover > 0:
		Events.toast(Loc.t("MSG_INVENTORY_FULL"), &"warn")
		if world:
			world.spawn_pickup(ItemStack.new(id, leftover, durability), global_position + Vector3(0, 0.6, 0) - transform.basis.z * 0.6)


## Melee moves. Each pose is [rotation round the elbow (degrees), shift of the whole arm, twist of the forearm round
## its own axis (degrees: turns the blade's edge, the fist stays on the grip)]; t = [wind-up s, strike s, recover s].
## The arm turns round the elbow (HandModels.swing_pivot), as an arm does: the forearm stays rooted in the corner of
## the view. Every strike pose ends with the striking part ON the crosshair: the ray decides what is hit, so the
## blade has to be seen biting into that same spot (otherwise you hit one place and the tree is cut in another).
## Axes and clubs as in The Forest: a click is a sideways swing (right to left, the edge leading), holding the button
## winds up over the shoulder for a heavy overhead blow straight down.
##
## A blow is a big arc, not a nudge (melee animation rules: Aztez "Anatomy of a successful attack", MoCap Online's
## melee guide, the 12 principles in games): the wind-up draws the tool far back and holds a beat at the top, the
## strike accelerates all the way to the contact (fastest at ~2/3 of the whole arc), and a miss carries on 30–40°
## past the target ("through") before the arm is lifted back. Optional keys: "through" (follow-through pose on a
## miss), "cam" ([wind-up, through] view offset, degrees pitch/yaw/roll: the body coils and uncoils with the arm; it
## is zero at the contact so the hit ray is where the player aimed), "kick" (the view's jolt when the blade stops in
## something), "hold" (seconds held at the top of the wind-up), "roll" (degrees the item turns round its handle from
## its combat hold for this blow, the fist kept). The axe's local -X edge leads both blows.
## "cock" ([wind-up, through], degrees) turns the weapon in the fist: the head hangs back behind the hand as the arm
## comes round and whips through at the last moment (at the contact it is zero, on the crosshair); after a miss it
## runs on ahead of the hand. "step" ([wind-up, strike, through], metres) moves the eyes: the weight goes back on the
## rear foot and then forward into the blow. "small" keeps the short recovery of a light weapon.
const MOVES := {
	# cocked up and to the right with the fist still in the corner, swept edge-first onto the crosshair, and on a
	# miss on to the left. The arc stays short enough that the hand never leaves the view.
	&"side": {"windup": [Vector3(18, -32, -10), Vector3(-0.02, 0.05, 0.02), 0.0],
		"strike": [Vector3(-7, -1, 0), Vector3(0.025, 0.02, -0.03), 0.0],
		"through": [Vector3(-18, 36, 6), Vector3(-0.05, 0.04, -0.04), 0.0],
		"cam": [Vector3(1.2, -2.5, -1.5), Vector3(-1.5, 2.5, 2.0)], "kick": Vector3(0.8, -1.4, -1.2),
		"cock": [Vector3(8, -34, -14), Vector3(-6, 30, 10)],
		"step": [Vector3(0.03, 0.01, 0.05), Vector3(-0.03, -0.03, -0.12), Vector3(-0.05, -0.05, -0.13)],
		"hold": 0.05, "t": [0.17, 0.1, 0.36]},
	# raised over the right shoulder with the head still in view, then brought down edge-first (roll) onto the
	# crosshair, and on a miss a short way past it. The hand stays in the frame the whole way.
	&"overhead": {"windup": [Vector3(24, -18, -4), Vector3(0.04, 0.09, 0.02), 0.0], "roll": 15.0,
		"strike": [Vector3(-5, -2, 2), Vector3(0.02, 0.02, -0.04), 0.0],
		"through": [Vector3(-40, 14, -4), Vector3(-0.02, 0.14, -0.04), 0.0],
		"cam": [Vector3(3.0, -1.0, -1.0), Vector3(-3.5, 0.5, 1.0)], "kick": Vector3(1.8, -0.3, -0.4),
		"cock": [Vector3(34, -6, 0), Vector3(-26, 0, 0)],
		"step": [Vector3(0.0, 0.04, 0.07), Vector3(0.0, -0.07, -0.16), Vector3(0.0, -0.12, -0.17)],
		"hold": 0.07, "t": [0.3, 0.12, 0.44]},
	# a pick always comes down from over the shoulder, point first: short on a click, the whole body behind it when held
	&"pick": {"windup": [Vector3(20, -16, -4), Vector3(0.04, 0.07, 0.02), 0.0], "roll": 60.0,
		"strike": [Vector3(-3, -8, 2), Vector3(0.03, 0.05, -0.06), 0.0],
		"through": [Vector3(-30, 4, -4), Vector3(0.0, 0.1, -0.05), 0.0],
		"cam": [Vector3(2.0, -0.8, -0.6), Vector3(-2.5, 0.4, 0.8)], "kick": Vector3(1.6, -0.3, -0.4),
		"cock": [Vector3(24, 0, 0), Vector3(-16, 0, 0)],
		"step": [Vector3(0.0, 0.02, 0.04), Vector3(0.0, -0.04, -0.08), Vector3(0.0, -0.06, -0.08)],
		"hold": 0.04, "t": [0.22, 0.11, 0.38]},
	&"pick_heavy": {"windup": [Vector3(30, -20, -4), Vector3(0.04, 0.1, 0.03), 0.0], "roll": 60.0,
		"strike": [Vector3(-3, -8, 2), Vector3(0.03, 0.05, -0.08), 0.0],
		"through": [Vector3(-42, 6, -4), Vector3(-0.02, 0.14, -0.06), 0.0],
		"cam": [Vector3(3.5, -1.0, -1.0), Vector3(-4.0, 0.5, 1.0)], "kick": Vector3(2.4, -0.4, -0.5),
		"cock": [Vector3(34, 0, 0), Vector3(-20, 0, 0)],
		"step": [Vector3(0.0, 0.04, 0.06), Vector3(0.0, -0.08, -0.13), Vector3(0.0, -0.12, -0.13)],
		"hold": 0.08, "t": [0.34, 0.12, 0.5]},
	# a spade of earth: drawn up, driven down into the ground under the crosshair, then levered up and tipped aside
	&"dig": {"windup": [Vector3(16, 4, 0), Vector3(0.0, 0.08, 0.14), 0.0],
		"strike": [Vector3(9, 9, 0), Vector3(-0.06, 0.1, -0.18), 0.0],
		"lift": [Vector3(24, 2, -10), Vector3(0.0, 0.08, 0.0), 0.0],
		"cam": [Vector3(0.8, 0.0, 0.0), Vector3(1.4, -0.8, -0.8)], "kick": Vector3(-0.7, 0.0, 0.3),
		"t": [0.2, 0.12, 0.3]},
	# knives and torches: alternating slashes, forehand (right to left) then backhand
	# (re-tuned in the ViewmodelTestLab for the knives' fist-forward hold: the blade crosses the crosshair at the strike)
	&"slash_r": {"windup": [Vector3(12, -38, 14), Vector3(0.08, 0.06, 0.05), 0.0],
		"strike": [Vector3(8, 18, 0), Vector3(-0.03, 0.0, -0.06), 0.0],
		"through": [Vector3(-6, 52, -10), Vector3(-0.12, -0.04, -0.06), 0.0], "small": true,
		"cock": [Vector3(6, -40, -20), Vector3(0, 36, 10)],
		"cam": [Vector3(0.6, -2.0, -1.2), Vector3(-0.8, 2.4, 1.6)],
		"step": [Vector3(0.03, 0.0, 0.03), Vector3(-0.02, -0.02, -0.09), Vector3(-0.04, -0.03, -0.09)], "t": [0.14, 0.08, 0.22]},
	&"slash_l": {"windup": [Vector3(14, 34, -10), Vector3(-0.04, 0.03, 0.03), 0.0],
		"strike": [Vector3(8, 4, 10), Vector3(0.0, 0.02, -0.06), 0.0],
		"through": [Vector3(0, -34, 16), Vector3(0.1, -0.02, -0.05), 0.0], "small": true,
		"cock": [Vector3(4, 38, 20), Vector3(0, -34, -10)],
		"cam": [Vector3(0.4, 2.0, 1.2), Vector3(-0.6, -2.2, -1.5)],
		"step": [Vector3(-0.03, 0.0, 0.02), Vector3(0.02, -0.02, -0.09), Vector3(0.04, -0.03, -0.09)], "t": [0.14, 0.08, 0.22]},
	# a torch pushed at the face of whatever comes close: drawn back low, then jabbed forward and in to the crosshair
	&"jab": {"windup": [Vector3(-8, -6, 4), Vector3(0.02, -0.06, 0.03), 0.0],
		"strike": [Vector3(6, 34, -10), Vector3(-0.18, 0.05, -0.14), 0.0], "t": [0.16, 0.09, 0.26]},
	# driven along its own shaft (hand anchor space (-0.35, 0.18, -0.92)), the whole body behind it
	&"thrust": {"windup": [Vector3(2, 3, 0), Vector3(0.09, -0.05, 0.24), 0.0],
		"strike": [Vector3(3, 4, 0), Vector3(-0.14, 0.11, -0.33), 0.0],
		"through": [Vector3(1, 5, 0), Vector3(-0.15, 0.1, -0.36), 0.0], "small": true,
		"cam": [Vector3(0.5, -2.2, -1.0), Vector3(-1.0, 1.2, 0.8)], "kick": Vector3(1.2, -0.4, -0.5),
		"step": [Vector3(0.03, 0.0, 0.08), Vector3(-0.02, -0.06, -0.2), Vector3(-0.02, -0.07, -0.2)], "t": [0.22, 0.09, 0.3]},
	# the fists have poses of their own (FIST_*): "reach" is how far the striking one is out, -1 drawn back .. 1 landed.
	# Left and right in turn; a held blow is the right with the shoulder behind it
	&"punch": {"windup": [Vector3(1, 0, 0), Vector3.ZERO, 0.0], "strike": [Vector3(-1, 0, 0), Vector3.ZERO, 0.0],
		"through": [Vector3(-1, 0, 0), Vector3.ZERO, 0.0], "small": true, "reach": [-1.0, 1.0, 0.9],
		"cam": [Vector3(0.4, -2.4, -1.2), Vector3(-0.8, 2.0, 1.4)], "kick": Vector3(1.0, -0.6, -0.6),
		"step": [Vector3(0.02, 0.0, 0.04), Vector3(-0.02, -0.03, -0.13), Vector3(-0.02, -0.03, -0.12)], "t": [0.12, 0.07, 0.18]},
}
## Held this long the press becomes a heavy blow (a different move for axes and clubs: overhead instead of sideways).
const HEAVY_SHOW := 0.12  # before this a press is a click: the arm only starts to rise once it is clearly held

var _swinging := false
var _heavy := false
var _move: StringName = &"punch"
var _combo := 0  # alternates the light slashes
## Current swing pose of the held item: rotation (degrees, round the elbow), shift and forearm twist.
var swing_rot := Vector3.ZERO
var swing_pos := Vector3.ZERO
var swing_twist := 0.0
## The view turned with the blow (degrees pitch/yaw/roll, on the camera, so the head's own look is untouched): the
## body's coil and uncoil, tweened with the pose. _cam_kick is the jolt of a blade stopping in wood or flesh.
var swing_cam := Vector3.ZERO
var _cam_kick := Vector3.ZERO
var swing_cock := Vector3.ZERO  # the weapon turned in the fist (MOVES "cock")
var swing_step := Vector3.ZERO  # the eyes moved by the weight of the body (MOVES "step")
var swing_reach := 0.0          # the striking fist, bare-handed (MOVES "reach")
var _left_fist := false
var _swing_tw: Tween
var _contact_at := 0.0  # Time (s) the blade of the blow under way reaches the target
var _glanced := false  # the blow under way was caught on a raised guard (it bounces off instead of biting)
var _fatal := false  # the blow under way killed: the weapon stays in the body a beat longer
## What the blow under way struck, for its follow-through: &"wood" (the blade bites and sticks, is wrenched free),
## &"stone" (it does not bite: it jars and bounces back, the view snaps), &"flesh" (it sinks in; longer if it
## killed), &"soft" (brush: it cuts through with little check), &"" (nothing: the arm carries through).
var _hit_on: StringName = &""
## Where the blow under way landed, set before on_hit is called: the point and face normal in the world, and the
## shape index on the struck body (one body can hold many boulders). A target that breaks in places reads them.
var blow_point := Vector3.ZERO
var blow_normal := Vector3.UP
var blow_shape := -1


## The move a blow uses with the item in hand.
func _swing_move(heavy: bool) -> StringName:
	return move_for(inventory.hand.id if inventory.hand else &"", heavy, _combo)


## The move (MOVES) an item uses for a light or heavy blow; `combo` alternates the slashes.
static func move_for(id: StringName, heavy: bool, combo := 0) -> StringName:
	if id != &"" and id != &"bow":
		return HandModels.profile(id).move(heavy, combo)
	match id:
		&"stone_axe", &"club", &"digging_stick":
			return &"overhead" if heavy else &"side"
		&"stone":
			return &"overhead"
		&"flint_knife", &"torch", &"bone_knife", &"sickle":
			return &"slash_l" if combo % 2 == 1 else &"slash_r"
		&"fishing_spear", &"spear":
			return &"thrust"
	return &"punch"


## One tween drives the swing pose at a time (a new phase replaces the old one, they never fight).
func _new_swing_tween() -> Tween:
	if _swing_tw and _swing_tw.is_valid():
		_swing_tw.kill()
	_swing_tw = create_tween()
	return _swing_tw


## Tweens the swing pose to `pose` ([rot, pos, twist]) and the view to `cam` in `seconds`, after what `tw` already
## holds. Every pose that names no view offset brings the view back to straight.
func _tween_pose(tw: Tween, pose: Array, seconds: float, trans: Tween.TransitionType, easing: Tween.EaseType,
		cam := Vector3.ZERO, extra: Array = NO_EXTRA) -> void:
	tw.tween_property(self, "swing_rot", pose[0], seconds).set_trans(trans).set_ease(easing)
	tw.parallel().tween_property(self, "swing_pos", pose[1], seconds).set_trans(trans).set_ease(easing)
	tw.parallel().tween_property(self, "swing_twist", pose[2], seconds).set_trans(trans).set_ease(easing)
	tw.parallel().tween_property(self, "swing_cam", cam, seconds).set_trans(trans).set_ease(easing)
	# in the strike the head stays back until the hand is nearly there, then whips round
	tw.parallel().tween_property(self, "swing_cock", extra[0], seconds) \
		.set_trans(Tween.TRANS_QUART if easing == Tween.EASE_IN else trans).set_ease(easing)
	tw.parallel().tween_property(self, "swing_step", extra[1], seconds).set_trans(Tween.TRANS_SINE if easing == Tween.EASE_IN else trans).set_ease(easing)
	tw.parallel().tween_property(self, "swing_reach", extra[2], seconds).set_trans(trans).set_ease(easing)


const NO_EXTRA := [Vector3.ZERO, Vector3.ZERO, 0.0]


## The rest of a move's pose at phase 0 wind-up, 1 strike, 2 through: [cock, step, reach].
static func _extra(mv: Dictionary, phase: int) -> Array:
	var cock: Array = mv.get("cock", [Vector3.ZERO, Vector3.ZERO])
	var step: Array = mv.get("step", [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	var reach: Array = mv.get("reach", [0.0, 0.0, 0.0])
	return [Vector3.ZERO if phase == 1 else cock[mini(phase, 1)], step[phase], reach[phase]]


## `a` carried on past `b` by `k` of the way from `b` to `a` (k < 0) or drawn back toward `b` (0..1): poses lerped.
static func _pose_lerp(a: Array, b: Array, k: float) -> Array:
	return [(a[0] as Vector3).lerp(b[0], k), (a[1] as Vector3).lerp(b[1], k), lerpf(a[2], b[2], k)]


## The move's follow-through pose and its view offsets, with defaults for moves that do not name them.
static func _through(mv: Dictionary) -> Array:
	return mv.get("through", _pose_lerp(mv.strike, mv.windup, -0.22))


static func _cams(mv: Dictionary) -> Array:
	return mv.get("cam", [Vector3.ZERO, Vector3.ZERO])


const REST_POSE := [Vector3.ZERO, Vector3.ZERO, 0.0]


## The held item turned round the elbow by swing_rot, its forearm twisted by swing_twist, and shifted by swing_pos.
func _apply_swing_pose() -> void:
	if _hand_visual == null or not is_instance_valid(_hand_visual):
		return
	var pivot := HandModels.swing_pivot(_hand_item_id)
	var b := Basis.from_euler(swing_rot * (PI / 180.0))
	if swing_twist != 0.0:
		b = b * Basis(HandModels.forearm_toward(_hand_item_id).normalized(), deg_to_rad(swing_twist))
	if _hand_item_id == &"":
		_place_fists()
		return
	var arm := Transform3D(b, pivot - b * pivot + swing_pos)
	if swing_cock != Vector3.ZERO:  # the weapon turned about the fist, where the fist is now
		var fist := HandModels.profile(_hand_item_id).position(false, true)
		var c := Basis.from_euler(swing_cock * (PI / 180.0))
		arm = arm * Transform3D(c, fist - c * fist)
	_hand_visual.transform = arm

	if _hand_item_id not in [&"stone_axe", &"copper_axe"]:
		return
	for mat: BaseMaterial3D in _hand_visual.get_meta(&"axe_materials", []):
		var bias := lerpf(HandModels.VIEW_Z_CLIP, 1.0, _chop_weight)
		if not is_equal_approx(mat.z_clip_scale, bias):
			mat.z_clip_scale = bias
	if _chop_weight <= 0.0:
		return
	var model := _hand_visual.get_node_or_null("Model") as Node3D
	if not model:
		return
	# The first-person arm uses compressed depth. Preserve its apparent
	# size as the edge moves onto the surface, including during camera kick.
	var edge := model.to_global(AXE_EDGE[_hand_item_id])
	var depth := -camera.to_local(edge).z
	var goal := -camera.to_local(_chop_point).z
	if depth < camera.near or goal < camera.near:
		return
	var ratio := lerpf(1.0, clampf(goal / depth, 0.75, 1.4), _chop_weight)
	var pose := _hand_visual.global_transform
	pose.basis = pose.basis.scaled(Vector3.ONE * ratio)
	pose.origin = edge.lerp(_chop_point, _chop_weight) + (pose.origin - edge) * ratio
	_hand_visual.global_transform = pose


## A bush can overlap a trunk or stream in mid-swing. Prefer the reachable
## tree on the same sight line, but keep the brush target everywhere else.
func _refresh_blow_ray() -> void:
	ray.force_raycast_update()
	if _hand_item_id not in [&"stone_axe", &"copper_axe"]:
		return
	var brush: Array[CollisionObject3D] = []
	while brush.size() < 4 and ray.is_colliding() and _material_of(ray.get_collider()) == &"soft":
		var body := ray.get_collider() as CollisionObject3D
		if not body:
			break
		brush.append(body)
		ray.add_exception(body)
		ray.force_raycast_update()
	for body in brush:
		ray.remove_exception(body)
	if not brush.is_empty() and (not ray.get_collider() is TreeNode or ray.global_position.distance_to(ray.get_collision_point()) > CHOP_REACH):
		ray.force_raycast_update()


func _track_chop(weight: float) -> void:
	_chop_weight = 0.0
	if _hand_item_id not in [&"stone_axe", &"copper_axe"]:
		return
	_refresh_blow_ray()
	if not ray.is_colliding() or not ray.get_collider() is StaticBody3D:
		return
	_chop_point = ray.get_collision_point()
	if ray.global_position.distance_to(_chop_point) <= CHOP_REACH:
		_chop_weight = weight
		_apply_swing_pose()


func _release_chop(tw: Tween, duration: float) -> void:
	if _chop_weight > 0.0:
		tw.parallel().tween_property(self, "_chop_weight", 0.0, duration).set_trans(Tween.TRANS_SINE)


## The bare fists in the view (camera space, the right one; the left is its mirror image): [place, thumb side of the
## fist]. Guard: both up before the chest. Back: drawn to the ribs. Out: at arm's length on the crosshair, turned
## over. The other hand comes back to the chin meanwhile. The wrist stays straight: the fist follows the forearm that
## ArmIK will draw (_forearm_of).
static var FIST_GUARD := [Vector3(0.15, -0.14, -0.45), Vector3(0.3, 0.3, 0.9)]
static var FIST_BACK := [Vector3(0.23, -0.2, -0.38), Vector3(0.3, 0.5, 0.8)]
static var FIST_OUT := [Vector3(0.0, -0.045, -0.64), Vector3(-0.95, 0.3, 0.1)]
static var FIST_CHIN := [Vector3(0.12, -0.12, -0.4), Vector3(0.2, 0.35, 0.9)]
## In the hand model (gen_fp_hand.py): from the wrist to the elbow with the wrist straight, and the thumb's side.
const FIST_ARM := Vector3(0.0, -0.52, 0.854)
const FIST_THUMB := Vector3(0.2, 0.9, 0.3)
const ARM_HALF := 0.33  # upper arm, forearm: metres as drawn in the view


## From the fist toward the elbow, for the arm ArmIK bends (camera space, right arm).
static func _forearm_of(at: Vector3) -> Vector3:
	return ArmIK.elbow(ArmIK.SHOULDER, at, ArmIK.POLE, ARM_HALF, ARM_HALF) - at


func _place_fists() -> void:
	_hand_visual.transform = Transform3D.IDENTITY
	var e := _bare_raise * _bare_raise * (3.0 - 2.0 * _bare_raise)
	var guard := clampf(swing_rot.x / float(BLOCK_POSE[0].x), 0.0, 1.0) if not _swinging and not _charging else 0.0
	for left: bool in [false, true]:
		var node := _hand_visual.get_node_or_null("ModelL" if left else "Model") as Node3D
		if node == null:
			continue
		var pose: Array
		if left == _left_fist:
			pose = _fist_between(FIST_GUARD, FIST_OUT if swing_reach > 0.0 else FIST_BACK, absf(swing_reach))
		else:
			pose = _fist_between(FIST_GUARD, FIST_CHIN, maxf(swing_reach, 0.0))
		pose = _fist_between(pose, FIST_CHIN, guard)
		var flip := Vector3(-1, 1, 1) if left else Vector3.ONE
		var at := (pose[0] as Vector3) * flip + BARE_LOWERED * flip * (1.0 - e)
		var along := _forearm_of((pose[0] as Vector3) + BARE_LOWERED * (1.0 - e)).normalized()
		var thumb: Vector3 = pose[1]
		thumb -= along * thumb.dot(along)
		var built := ViewmodelProfile.frame(FIST_THUMB - FIST_ARM * FIST_THUMB.dot(FIST_ARM), FIST_ARM)
		var turn := ViewmodelProfile.frame(thumb, along) * built.inverse()
		if left:  # the mirror image of that turn; the hand's own scale mirrors the hand
			var m := Basis.from_scale(flip)
			turn = m * turn * m
		var size := hand_root.scale.x * (1.0 if left else HandModels.VIEW_SCALE)
		node.transform = hand_root.transform.affine_inverse() * Transform3D(turn.scaled(Vector3.ONE * size), at)
		var hand := node.get_child(0) as Node3D
		hand.basis = Basis.from_scale(HandModels.mirror_left(Vector3.ONE * HandModels.VIEW_SCALE * HandModels.HAND_SCALE)
			if left else Vector3.ONE * HandModels.HAND_SCALE)


static func _fist_between(a: Array, b: Array, w: float) -> Array:
	return [(a[0] as Vector3).lerp(b[0], w), (a[1] as Vector3).normalized().slerp((b[1] as Vector3).normalized(), w)]


## Empty hands: how far below the view they hang at rest (camera space), and how fast they come up / go down.
const BARE_LOWERED := Vector3(0.05, -0.5, 0.15)
const BARE_RAISE_TIME := 0.1
const BARE_LOWER_TIME := 0.45
var _bare_raise := 0.0


## Phased swing: wind-up (the tool drawn far back) → a beat held at the top → the strike, accelerating all the way to
## the contact → impact (hit resolved NOW, not on click) → the blade bites and stops in what it hit, the view jolts,
## and it is wrenched free; or on a miss the arm carries on past the target and is lifted back. The next blow can
## start once the recovery is half done (it picks the arm up from wherever it is).
func swing(heavy: bool = false) -> void:
	if _swing_cd > 0.0 or dead or _swinging or _reeling > 0.0:
		return
	_heavy = heavy
	if not stats.use_stamina(SWING_COST * (1.8 if heavy else 1.0)):
		Events.toast(Loc.t("MSG_NO_STAMINA"), &"warn")
		_lower_arm()  # a weapon drawn back while charging
		return
	_move = _swing_move(heavy)
	_left_fist = not heavy and _combo % 2 == 0
	_combo += 1
	_clench(true)
	var mv: Dictionary = MOVES[_move]
	var big := mv.has("through") and not mv.has("small")  # a tool swung in a full arc (axe, club), not a jab or a slash
	var t: Array = mv.t
	# a heavy blow was already wound up while the button was held
	var windup: float = float(t[0]) * (0.45 if heavy else 1.0)
	var hold: float = float(mv.get("hold", 0.0)) * (1.3 if heavy else 1.0)
	var strike: float = float(t[1]) * (1.1 if heavy else 1.0)
	var recover: float = float(t[2]) * (1.25 if heavy else 1.0)
	_swing_cd = windup + hold + strike + 0.6  # until the blow lands; _after_impact sets the real end
	_swinging = true
	_contact_at = Time.get_ticks_msec() / 1000.0 + windup + hold + strike
	_noise_burst = maxf(_noise_burst, 0.7)
	var cams := _cams(mv)
	var tw := _new_swing_tween()
	# drawn back: fast off the rest, slowing into the top of the arc
	_tween_pose(tw, mv.windup, windup, Tween.TRANS_CUBIC if big else Tween.TRANS_SINE, Tween.EASE_OUT, cams[0], _extra(mv, 0))
	if hold > 0.0:
		# loaded: not a dead stop, the arm still creeps a little further back while the weight settles
		_tween_pose(tw, _pose_lerp(mv.windup, mv.strike, -0.05), hold, Tween.TRANS_SINE, Tween.EASE_IN_OUT,
			(cams[0] as Vector3) * 1.1, _extra(mv, 0))
	if body:
		body.strike(_hand_item_id, windup + hold + strike)
	tw.tween_callback(func() -> void: Sfx.play(&"whoosh_heavy" if heavy or big else &"whoosh", null, -5.0, 0.08))
	# the strike speeds up all the way to the contact; the view comes back straight at that moment (the ray aims)
	_tween_pose(tw, mv.strike, strike, Tween.TRANS_CUBIC if big else Tween.TRANS_QUAD, Tween.EASE_IN, Vector3.ZERO, _extra(mv, 1))
	if _hand_item_id in [&"stone_axe", &"copper_axe"]:
		tw.parallel().tween_method(_track_chop, 0.0, 1.0, strike).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		var hit := _resolve_swing()
		_after_impact(hit, mv, recover))


## Back to the rest pose without a blow.
func _lower_arm() -> void:
	_tween_pose(_new_swing_tween(), REST_POSE, 0.2, Tween.TRANS_SINE, Tween.EASE_IN_OUT)
	_clench(false)


## After the blow: on a hit the tool bites a little deeper, stops dead in the wood or body (the view jolts back
## against the swing), stays stuck for a moment and is wrenched free; on a miss the arm carries on past the target
## at full speed, slowing to a stop low on the other side, before it is lifted back.
func _after_impact(hit: bool, mv: Dictionary, recover: float) -> void:
	var wind: Array = mv.windup
	var strike: Array = mv.strike
	var big := mv.has("through") and not mv.has("small")
	var landed := _extra(mv, 1)
	var tw := _new_swing_tween()
	var lead := 0.0  # seconds before the recovery starts
	var pace := -1.0  # the lead the swing cooldown counts from, when it differs from the animation's (see below)
	if hit and _glanced:
		# caught on the shaft of a raised guard: the blow rebounds the way it came, the arm jars, the view jolts back
		_glanced = false
		var rebound := _pose_lerp(strike, wind, 0.35)
		_tween_pose(tw, rebound, 0.09, Tween.TRANS_QUAD, Tween.EASE_OUT, Vector3.ZERO, [_extra(mv, 0)[0] * 0.5, landed[1] * 0.6, 0.3])
		tw.tween_interval(0.08)
		lead = 0.17
		var k: Vector3 = mv.get("kick", Vector3(0.8, 0.0, 0.0))
		_kick(Vector3(-absf(k.x) * 1.2, -k.y * 1.5, -k.z) * (1.4 if _heavy else 1.0))
		recover *= 1.3  # thrown off: the next blow comes later
	elif hit and mv.has("lift") and _hit_on != &"flesh":
		lead = _lever_up(tw, mv)
	elif hit and _hit_on == &"stone":
		# stone does not take the blade: the blow stops dead, jars the arm and bounces back off the face
		var jar := _pose_lerp(strike, wind, 0.28)
		_tween_pose(tw, jar, 0.06, Tween.TRANS_QUAD, Tween.EASE_OUT, Vector3.ZERO, [_extra(mv, 0)[0] * 0.3, landed[1] * 0.8, 0.5])
		_release_chop(tw, 0.06)
		tw.tween_interval(0.05)
		lead = 0.11
		pace = 0.035 + (0.14 if _heavy else 0.09) + 0.12  # the same rhythm as a blow that bites: only the look differs
		var kj: Vector3 = mv.get("kick", Vector3(0.8, 0.0, 0.0))
		_kick(Vector3(-absf(kj.x) * 1.4, -kj.y * 1.2, kj.z + randf_range(-0.6, 0.6)) * (1.3 if _heavy else 1.0))
		if not bool(Settings.get_value("accessibility", "reduce_motion")):
			_shake = maxf(_shake, 0.4)
	elif hit and _hit_on == &"soft":
		# brush gives: the blade cuts on through with hardly a check
		_tween_pose(tw, _pose_lerp(strike, wind, -0.18), 0.06, Tween.TRANS_SINE, Tween.EASE_OUT, Vector3.ZERO, landed)
		_release_chop(tw, 0.06)
		tw.tween_interval(0.03)
		lead = 0.09
		pace = 0.035 + (0.14 if _heavy else 0.09) + 0.12
		_kick(mv.get("kick", Vector3(0.8, 0.0, 0.0)) * 0.35)
	elif hit:
		var bite := _pose_lerp(strike, wind, -0.1 if _fatal else -0.04)
		_tween_pose(tw, bite, 0.035, Tween.TRANS_SINE, Tween.EASE_OUT, Vector3.ZERO, landed)
		if _chop_weight > 0.0 and _hit_on == &"wood":
			var into := (blow_point - camera.global_position).normalized()
			var seat := blow_point + into * (0.065 if _heavy else 0.04)
			var trunk := ray.get_collider() as TreeNode
			if trunk and trunk.stage == TreeNode.Stage.STANDING and trunk._in_notch(blow_point):
				seat = trunk.notch_seat()
			tw.parallel().tween_property(self, "_chop_point", seat, 0.035).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		var stuck := 0.34 if _fatal else (0.14 if _heavy else 0.09)
		_fatal = false
		tw.tween_interval(stuck)  # the blade stuck in the wood, longer when the blow killed
		# wrenched out: a short tug back toward the wind-up (and toward the body) before the arm comes home
		var tug := _pose_lerp(strike, wind, 0.2)
		tug[1] = (strike[1] as Vector3).lerp(wind[1], 0.3) + Vector3(0, 0, 0.04)
		_tween_pose(tw, tug, 0.12, Tween.TRANS_BACK, Tween.EASE_OUT, Vector3.ZERO, [Vector3.ZERO, landed[1] * 0.45, 0.2])
		_release_chop(tw, 0.12)
		lead = 0.035 + stuck + 0.12
		_kick(mv.get("kick", Vector3(0.8, 0.0, 0.0)) * (1.8 if stuck > 0.2 else (1.4 if _heavy else 1.0)))
	elif big:
		var cams := _cams(mv)
		var through := _through(mv)
		var carry := 0.18 if _heavy else 0.16
		# leaves the contact as fast as the strike reached it (expo out starts steep), then brakes hard
		_tween_pose(tw, through, carry, Tween.TRANS_EXPO, Tween.EASE_OUT, cams[1], _extra(mv, 2))
		tw.tween_interval(0.05)  # the weight of the tool at the end of the arc
		lead = carry + 0.05
	else:
		_tween_pose(tw, _through(mv), 0.1, Tween.TRANS_SINE, Tween.EASE_OUT, _cams(mv)[1], _extra(mv, 2))
		lead = 0.1
	# lifted back: slow out of the low pose, settling into the hold
	_tween_pose(tw, REST_POSE, recover, Tween.TRANS_CUBIC if big else Tween.TRANS_SINE, Tween.EASE_IN_OUT)
	tw.parallel().tween_callback(_clench.bind(false)).set_delay(recover * 0.4)
	# the next blow may start halfway through the recovery
	tw.parallel().tween_callback(func() -> void: _swinging = false).set_delay(recover * 0.55)
	_swing_cd = (pace if pace >= 0.0 else lead) + recover * 0.55


## The spade stands in the ground a moment, then comes up with its load and tips it aside. Returns the seconds taken.
func _lever_up(tw: Tween, mv: Dictionary) -> float:
	tw.tween_interval(0.07)
	_tween_pose(tw, mv.lift, 0.2, Tween.TRANS_BACK, Tween.EASE_OUT, _cams(mv)[1])
	tw.tween_interval(0.04)
	_kick(mv.get("kick", Vector3.ZERO))
	return 0.31


## A digging tool aimed at open ground: the scoop is taken when the blade goes in, not on the click.
func _dig() -> bool:
	var item := inventory.hand.get_data() if inventory.hand else null
	if GroundDig.action_for(item) != &"dig" or GroundDig._terrain_hit(self).is_empty():
		return false
	if _swing_cd > 0.0 or _swinging or dead or blocking or _reeling > 0.0:
		return true
	_heavy = false
	_move = &"dig"
	var mv: Dictionary = MOVES[_move]
	var t: Array = mv.t
	_swinging = true
	_swing_cd = float(t[0]) + float(t[1]) + 0.6
	_contact_at = Time.get_ticks_msec() / 1000.0 + float(t[0]) + float(t[1])
	var tw := _new_swing_tween()
	_tween_pose(tw, mv.windup, float(t[0]), Tween.TRANS_SINE, Tween.EASE_OUT, _cams(mv)[0])
	_tween_pose(tw, mv.strike, float(t[1]), Tween.TRANS_QUAD, Tween.EASE_IN)
	tw.tween_callback(_dig_lands.bind(item.id, mv, float(t[2])))
	return true


func _dig_lands(tool_id: StringName, mv: Dictionary, recover: float) -> void:
	_hit_on = &"soft"
	_after_impact(_hand_is(tool_id) and GroundDig.try_use(self), mv, recover)


## Empty hands: the right hand closes into a fist for a punch and opens again after it.
func _clench(on: bool) -> void:
	if _hand_item_id != &"" or _hand_visual == null:
		return
	for path in ["Model/Hand", "ModelL/HandL"]:
		var fist := _hand_visual.get_node_or_null(path)
		if fist == null:
			continue
		HandModels.set_fingers(fist, &"Fist" if on else &"Partial", 0.07 if on else 0.2)


## Impact: the view jolts back against the swing (degrees pitch/yaw/roll, decays in _process) and shakes a little.
func _kick(jolt := Vector3(0.8, 0.0, 0.0)) -> void:
	if not bool(Settings.get_value("accessibility", "reduce_motion")):
		_shake = maxf(_shake, 0.25)
		_cam_kick += jolt


## The stuff a blow lands on (see _hit_on).
func _material_of(hit: Object) -> StringName:
	if hit == null:
		return &""
	if hit is Animal or hit is HumanNPC:
		return &"flesh"
	var target := _find_interactable(hit as Node) if hit is Node else null
	var node: Object = target if target != null else hit
	if node is ResourceNode:
		var kind := String((node as ResourceNode).kind)
		if node is TreeNode or kind.begins_with("tree") or kind in ["deadwood", "log", "stump", "sticks", "hazel"]:
			return &"wood"
		if kind in ["bush", "shrub", "wild_grass", "reeds", "fiber"]:
			return &"soft"
		return &"stone"   # rock, stone, flint, loose_stone, ore, clay banks…
	if hit is Node and ((hit as Node).has_meta(&"wood") or hit is BuildingPiece or (hit as Node).get_parent() is BuildingPiece):
		return &"wood"
	return &"stone"   # terrain, cliffs, boulders


## Returns true when the swing hit something solid.
func _resolve_swing() -> bool:
	if dead or ray == null:
		return false
	# The camera can turn between physics ticks; resolve the blow against its aim at the contact instant.
	_refresh_blow_ray()
	var item := inventory.hand.get_data() if inventory.hand else null
	if item and item.has_tag(&"fish_strike"):
		var query := PhysicsRayQueryParameters3D.create(ray.global_position, ray.to_global(ray.target_position),
			(ray.collision_mask & ~8) | CatchableFish.LAYER, [get_rid()])
		var fish := get_world_3d().direct_space_state.intersect_ray(query).get("collider") as CatchableFish
		if fish and fish.catch_fish(self):
			if inventory.wear_hand(1):
				Events.toast(Loc.t("MSG_TOOL_BROKE", {"item": item.display_name()}), &"danger")
			return true
	if not ray.is_colliding():
		return false
	var hit := ray.get_collider()
	blow_point = ray.get_collision_point()
	blow_normal = ray.get_collision_normal()
	blow_shape = ray.get_collider_shape()
	var creature := (hit is Animal and not (hit as Animal).is_dead()) or hit is HumanNPC
	_hit_on = _material_of(hit)
	if creature:
		_glanced = hit is HumanNPC and (hit as HumanNPC).is_guarding() \
			and (hit as Node3D).global_transform.basis.z.dot(((global_position - (hit as Node3D).global_position) * Vector3(1, 0, 1)).normalized()) > 0.3
		var gap := (hit as Node3D).global_position.distance_to(global_position)
		# A haft needs room: in your chest an axe or a club only glances. A knife is the weapon for that distance.
		var haft := item != null and (item.has_tag(&"tool_axe") or item.has_tag(&"tool_pick") or item.has_tag(&"blunt")) and not item.has_tag(&"spear")
		var knife := item != null and item.has_tag(&"tool_knife")
		var cramped := haft and gap < 1.05
		var dmg := (item.damage if item and item.damage > 0.0 else 3.0) * (1.8 if _heavy else 1.0)
		if cramped:
			dmg *= 0.45
			_glanced = true  # no room to swing: the haft bounces off instead of biting
		elif knife and gap < 1.45:
			dmg *= 1.55
		var heavy_blow := _heavy and not cramped
		# A man already staggered, or a wolf already off its feet, dies on the next clean blow.
		if not _glanced and not cramped and dmg >= 8.0 and _open_for_finish(hit):
			if hit is HumanNPC:
				dmg = maxf(dmg, (hit as HumanNPC).health)
			elif hit is Animal:
				dmg = maxf(dmg, (hit as Animal).health)
		var alive := (hit is Animal and not (hit as Animal).is_dead()) or (hit is HumanNPC and not (hit as HumanNPC).is_dead())
		hit.take_damage(dmg, self, ray.get_collision_point(), item, heavy_blow)
		_fatal = alive and is_instance_valid(hit) and ((hit is Animal and (hit as Animal).is_dead()) \
			or (hit is HumanNPC and (hit as HumanNPC).is_dead()))
		# the weight of the blow: shoves the body away along the swing (staggers a wolf, not a mammoth)
		if is_instance_valid(hit) and hit.has_method("hit_impulse") and not cramped:
			hit.hit_impulse(HitPhysics.melee_impulse(item, heavy_blow), -camera.global_transform.basis.z)
		if not _glanced:  # a parried blow only knocks on the shaft (HumanNPC plays that)
			Sfx.play(Sfx.body_hit(item), ray.get_collision_point(), 1.0 if heavy_blow else -2.0)
		_hit_stop(0.12 if _fatal else (0.07 if _heavy else 0.04))
		if item and inventory.wear_hand(1):
			Events.toast(Loc.t("MSG_TOOL_BROKE", {"item": item.display_name()}), &"danger")
		return true
	if item and item.has_tag(&"tool_axe"):
		if ray.global_position.distance_to(blow_point) > CHOP_REACH:
			return false
		if hit is StaticBody3D:
			if not _swinging or _hand_item_id != item.id or not is_instance_valid(_hand_visual):
				return false
			# Tweens run after _process. Commit this frame's pose before
			# the object opens a notch or emits chips.
			_chop_point = blow_point
			_chop_weight = 1.0
			_apply_swing_pose()
			var model := _hand_visual.get_node_or_null("Model") as Node3D
			if not model or model.to_global(AXE_EDGE[_hand_item_id]).distance_to(blow_point) > 0.01:
				_chop_weight = 0.0
				return false
	var target := _find_interactable(hit as Node)
	if target == null and hit.has_method("on_hit"):
		target = hit as Node
	var ignited := item != null and item.id == &"torch" and StructureFire.ignite(target)
	if ignited or (target and target.has_method("on_hit") and target.on_hit(self, item)):
		_hit_stop(0.05 if _heavy else 0.03)  # the blade bites: a beat of weight before it is pulled free
		if inventory.wear_hand(1):
			Events.toast(Loc.t("MSG_TOOL_BROKE", {"item": item.display_name()}), &"danger")
			Sfx.play(&"tool_break", null)
		return true
	return hit is StaticBody3D


## A staggered person, or a wolf, lion or sabre-cat already knocked off its stride, is open for the killing blow.
func _open_for_finish(hit: Object) -> bool:
	if hit is HumanNPC:
		return (hit as HumanNPC).is_staggered()
	if hit is Animal:
		var beast := hit as Animal
		return beast.species in [&"wolf", &"lion", &"smilodon"] and beast._stagger_t > 0.15
	return false


## A blow that got through: the arm drops, the view jolts, and nothing new starts until it passes.
func _reel(amount: float) -> void:
	_reeling = maxf(_reeling, 0.34 if amount < 18.0 else 0.62)
	if _charging or _swinging:
		_charging = false
		_swinging = false
		_chop_weight = 0.0
		_swing_cd = _reeling
		if _swing_tw and _swing_tw.is_valid():
			_swing_tw.kill()
		swing_rot *= 0.35
		swing_pos = Vector3(0.04, -0.08, 0.08)
		# the arm, the weapon in the fist and the eyes all come back from the broken blow
		_tween_pose(_new_swing_tween(), REST_POSE, _reeling, Tween.TRANS_SINE, Tween.EASE_IN_OUT)
		_clench(false)
	if not bool(Settings.get_value("accessibility", "reduce_motion")):
		_shake = maxf(_shake, 0.85)
		_cam_kick += Vector3(clampf(amount * 0.055, 0.5, 2.2), 0.4, 0.12)


## Brief freeze on impact — sells the weight of a blow.
func _hit_stop(seconds: float) -> void:
	if not is_inside_tree() or Engine.time_scale < 1.0:
		return
	Engine.time_scale = 0.08
	get_tree().create_timer(seconds, true, false, true).timeout.connect(func() -> void: Engine.time_scale = 1.0)


func shake(strength: float) -> void:
	if not bool(Settings.get_value("accessibility", "reduce_motion")):
		_shake = maxf(_shake, strength)


# ---------------------------------------------------------------- items

## Hotbar / inventory "use": consume, equip/unequip, or start placement.
## Weapon wheel order: weapons first, then tools, then the rest that can be held (torch, a stone).
const WHEEL_ORDER := [&"weapon", &"tool"]


## One entry per kind of item you can hold (the hand item included), in wheel order: [StringName ids].
func equippable_choices() -> Array[StringName]:
	var ids: Array[StringName] = []
	var all: Array = inventory.slots.duplicate()
	all.append(inventory.hand)
	for s: ItemStack in all:
		if s != null and s.get_data() != null and s.get_data().is_equippable() and not s.id in ids:
			ids.append(s.id)
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var ca := WHEEL_ORDER.find(ItemDB.get_item(a).category)
		var cb := WHEEL_ORDER.find(ItemDB.get_item(b).category)
		ca = ca if ca >= 0 else 9
		cb = cb if cb >= 0 else 9
		return ca < cb if ca != cb else String(a) < String(b))
	return ids


## Takes an item of this kind in hand (the least worn one); &"" puts the hand item away.
func equip_id(id: StringName) -> void:
	if is_carrying_logs():
		Events.toast(Loc.t("ACT_HANDS_FULL"), &"info")
		return
	if id == &"":
		inventory.unequip()
		return
	if inventory.hand != null and inventory.hand.id == id:
		return
	var best := -1
	for i in inventory.size:
		var s := inventory.get_slot(i)
		if s != null and s.id == id and (best < 0 or s.durability > inventory.get_slot(best).durability):
			best = i
	if best >= 0:
		inventory.equip_slot(best)
		Sfx.play(&"ui_click", null, -8.0)


## Mouse wheel / shoulder buttons: next or previous weapon without opening the wheel.
func cycle_weapon(step: int) -> void:
	var ids := equippable_choices()
	if ids.is_empty():
		return
	var cur := ids.find(inventory.hand.id) if inventory.hand else -1
	equip_id(ids[posmod(cur + step, ids.size())])


func use_slot(i: int) -> void:
	var s := inventory.get_slot(i)
	if s == null:
		if i < Inventory.HOTBAR_SIZE and inventory.hand != null:
			inventory.unequip()
		return
	var data := s.get_data()
	if data.id == &"ochre" and world and world.cave_system:
		_mark_wall(i)
	elif data.is_consumable():
		consume_slot(i)
	elif data.is_wearable():
		if inventory.wear_slot(i):
			Sfx.play(&"rustle", null, -6.0)
			Events.toast(Loc.t("MSG_WORN", {"item": data.display_name()}), &"good")
	elif data.is_equippable():
		if is_carrying_logs():
			Events.toast(Loc.t("ACT_HANDS_FULL"), &"info")
		else:
			inventory.equip_slot(i)
	elif data.category == &"placeable":
		placement.begin(i, data)
	else:
		Events.toast(Loc.t("MSG_CANNOT_USE"), &"info")


## Ochre from the hotbar: a mark of dots and a point on the cave rock in front, the arrow the way one looks along
## the wall (straight at it: up). One lump of ochre makes CaveSystem.MARKS_PER_OCHRE marks.
func _mark_wall(i: int) -> void:
	var cs := world.cave_system
	var from := camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from - camera.global_transform.basis.z * 2.6, 1)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var rock: bool = not hit.is_empty() and hit.collider is Node and (hit.collider as Node).is_in_group(UndergroundCave.CAVE_GROUP)
	if not rock:
		Events.toast(Loc.t("MSG_MARK_NEED_ROCK"), &"info")
		return
	if cs.mark_charges <= 0:
		if inventory.take_from_slot(i, 1) == null:
			return
		cs.mark_charges = CaveSystem.MARKS_PER_OCHRE
	if cs.mark(hit.position, hit.normal, -camera.global_transform.basis.z):
		cs.mark_charges -= 1
		Sfx.play(&"rustle", hit.position, -12.0, 0.15, 1.4)
		Events.toast(Loc.t("MSG_MARKED", {"n": cs.mark_charges}), &"info")


func consume_slot(i: int) -> void:
	var s := inventory.get_slot(i)
	if s == null:
		return
	var data := s.get_data()
	if not data.is_consumable():
		return
	inventory.take_from_slot(i, 1)
	Sfx.play(&"drink" if data.category == &"drink" else &"eat", null, -4.0)
	var sick := stats.consume(data)
	if skills.has(&"food_boost"):
		stats.hunger = minf(stats.hunger + data.food * 0.5, SurvivalStats.MAX)
		stats.thirst = minf(stats.thirst + data.water * 0.5, SurvivalStats.MAX)
	if data.use_result != &"":
		# Put the container back into the same slot when possible.
		if inventory.get_slot(i) == null:
			inventory.slots[i] = ItemStack.new(data.use_result, 1)
			inventory.changed.emit()
		else:
			give_item(data.use_result, 1)
	if sick:
		Events.toast(Loc.t("MSG_FEEL_SICK"), &"danger")


## Throws out `count` pieces of the slot (-1: all of them).
func drop_slot(i: int, count := -1) -> void:
	if world:
		_toss(inventory.take_from_slot(i, count))


## Onto the ground in front, each a little aside, so that several do not lie in one spot.
func _toss(st: ItemStack) -> void:
	if st == null:
		return
	var b := camera.global_transform.basis
	var p: WorldPickup = world.spawn_pickup(st, camera.global_position - b.z * 0.8 + b.x * randf_range(-0.3, 0.3))
	if p and not p is LogPiece:
		p.linear_velocity = -b.z * randf_range(0.6, 1.6) + b.x * randf_range(-0.7, 0.7)
	Sfx.play(&"rustle", null, -8.0, 0.1)


func drop_hand() -> void:
	if inventory.hand == null or world == null:
		return
	var st := inventory.hand
	inventory.hand = null
	inventory.changed.emit()
	_toss(st)


func drop_worn() -> void:
	if inventory.worn == null or world == null:
		return
	var st := inventory.worn
	inventory.worn = null
	inventory.changed.emit()
	_toss(st)


func _prepare_hand_model(id: StringName) -> Node3D:
	if id == &"":
		var bare := HandModels.build_bare()
		bare.hide()
		bare.process_mode = Node.PROCESS_MODE_DISABLED
		hand_root.add_child(bare)
		_hand_models[id] = bare
		return bare
	var visual := HandModels.build(id)
	visual.hide()
	visual.process_mode = Node.PROCESS_MODE_DISABLED
	if id == &"bow":
		var nock := HandModels.nock_arrow(visual)
		if nock:
			nock.hide()
	hand_root.add_child(visual)
	_hand_models[id] = visual
	AssetLib.item_icon(id)
	return visual


## Called only behind the opaque loading screen. Submit the actual meshes and materials
## to this viewport before input can trigger their first draw.
func warm_hand_rendering() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tree := get_tree()
	for id: StringName in _hand_models:
		var visual: Node3D = _hand_models[id]
		if visual == _hand_visual:
			continue
		var nock := visual.get_node_or_null("Model/Nock") as Node3D
		if nock:
			nock.show()
		visual.show()
		await tree.process_frame
		visual.visible = visual == _hand_visual
		if nock:
			nock.visible = nock == _nocked


## Viewmodel Editor: the held item's model built again from its (edited) profile.
func rebuild_viewmodel(id: StringName) -> void:
	var old: Node = _hand_models.get(id)
	if old:
		if old == _hand_visual:
			_hand_visual = null
		old.queue_free()
	_hand_models.erase(id)
	_prepare_hand_model(id)
	_hand_item_id = &"-"
	_refresh_hand()


## Viewmodel Editor: take any item in hand to look at it (added to the inventory if missing).
func preview_equip(id: StringName) -> void:
	if id == &"":
		inventory.unequip()
		return
	if inventory.count_of(id) <= 0 and not (inventory.hand and inventory.hand.id == id):
		inventory.add_item(id)
	if not (inventory.hand and inventory.hand.id == id):
		inventory.equip_slot(inventory.first_slot_of(id))


func current_item_id() -> StringName:
	return _hand_item_id


func current_visual() -> Node3D:
	return _hand_visual


func _refresh_hand() -> void:
	var id: StringName = inventory.hand.id if inventory.hand else &""
	if id == _hand_item_id:
		return
	if _hand_visual:
		if _hand_item_id == &"bow":
			if _bow_snap:
				_bow_snap.kill()
			HandModels.set_bow_draw(_hand_visual, 0.0)
			if drawing:
				aiming = false
			drawing = false
			_draw_t = 0.0
			_draw_w = 0.0
			if _nocked:
				_nocked.hide()
				_nocked = null
		_hand_visual.hide()
		_hand_visual.process_mode = Node.PROCESS_MODE_DISABLED
		_hand_visual = null
	_chop_weight = 0.0
	_hand_item_id = id
	_torch_light.visible = id == &"torch"
	# the held item draws its own hand: the body's arm makes way (the bow is held in the left hand)
	# (empty hands draw both forearms)
	_sync_arms()
	_hand_visual = _hand_models.get(id)
	if _hand_visual == null:
		_hand_visual = _prepare_hand_model(id)
	_hand_visual.process_mode = Node.PROCESS_MODE_INHERIT
	_hand_visual.show()
	_aim_applied = HandModels.profile(id).has_aim
	_combat_applied = HandModels.profile(id).has_combat
	_combat_w = 0.0
	_draw_hand_in(id)
	_apply_swing_pose()


## A newly taken item comes up from below into the view while the fingers close round it (empty hands half close,
## ready: the "Partial" pose).
const DRAW_IN := 0.28


func _draw_hand_in(id: StringName) -> void:
	HandModels.set_fingers(_hand_visual, &"Open", 0.0)
	HandModels.set_fingers(_hand_visual, &"Partial" if id == &"" else &"Grip", DRAW_IN * 0.8)
	if _swinging or _charging or id == &"bow" or bool(Settings.get_value("accessibility", "reduce_motion")):
		return
	swing_rot = Vector3(-28, 0, 6)
	swing_pos = Vector3(0.02, -0.24, 0.06)
	swing_twist = 0.0
	var tw := _new_swing_tween()
	_tween_pose(tw, REST_POSE, DRAW_IN, Tween.TRANS_CUBIC, Tween.EASE_OUT)


var _spoil_t := 0.0


## Carried meat and fish go off with time (dried meat keeps): a drying rack or a smoker is how food lasts.
func _tick_spoil(seconds: float) -> void:
	if world == null or world.day_night == null:
		return
	var turned := inventory.spoil(seconds, world.day_night.day_length_sec)
	if not turned.is_empty():
		Events.toast(Loc.t("MSG_FOOD_SPOILED"), &"warn")
		world.add_journal("JOURNAL_SPOILED")


## Caves (world/cave): the heightmap is not solid over an opening nor anywhere inside, where the cave's own rock is
## the ground. A crouched body takes less room, and stays crouched where there is no headroom to stand up.
func _tick_cave(_delta: float) -> void:
	var cs := world.cave_system if world else null
	var ghost := cs != null and cs.terrain_ghost(global_position)
	if ghost != _terrain_ghost:
		_terrain_ghost = ghost
		var tb := world.get_node_or_null("TerrainBody") as CollisionObject3D
		if tb:
			if ghost:
				add_collision_exception_with(tb)
				ray.add_exception(tb)
			else:
				remove_collision_exception_with(tb)
				ray.remove_exception(tb)
	var want_low := _crouching or (swimming and diving)
	if want_low != _low:
		if want_low:
			_set_low(true)
		elif _room_to_stand():
			_set_low(false)
	if _low and not _crouching and not _room_to_stand():
		_crouching = true  # no room overhead: stay down (the eye follows _crouching)
	_tick_slip(_delta, cs)


## Wet rock on a slope gives under the feet: the body drifts downhill, more at a run, less crouched. The first time
## in a while a warning says so before it matters (no fall comes without one).
var _slip := 0.0
var _slip_warned_at := -1000.0


func _tick_slip(delta: float, cs: CaveSystem) -> void:
	_slip = 0.0
	if cs == null or not _terrain_ghost or not is_on_floor() or swimming:
		return
	var n := get_floor_normal()
	var steep := 1.0 - n.y
	if steep < 0.06:
		return
	var wet := cs.wet_at(global_position + Vector3.UP * 0.3)
	_slip = clampf((steep - 0.06) * 5.0, 0.0, 1.0) * clampf((wet - 0.25) / 0.6, 0.0, 1.0)
	if _slip < 0.05:
		return
	var downhill := Vector3(n.x, 0.0, n.z)
	if downhill.length() < 0.01:
		return
	var gait := 1.8 if _sprinting else (0.45 if _crouching else 1.0)
	var push := downhill.normalized() * _slip * gait * 2.6
	velocity.x += push.x * delta * 6.0
	velocity.z += push.z * delta * 6.0
	var now := Time.get_ticks_msec() / 1000.0
	if _slip > 0.3 and now - _slip_warned_at > 90.0:
		_slip_warned_at = now
		Events.toast(Loc.t("CAVE_SLIPPERY"), &"warn")


func _set_low(low: bool) -> void:
	_low = low
	var cap := _body_shape.shape as CapsuleShape3D
	cap.height = 1.15 if low else 1.8
	_body_shape.position.y = cap.height * 0.5


func _room_to_stand() -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.33
	cap.height = 1.75
	q.shape = cap
	q.transform = Transform3D(Basis(), global_position + Vector3.UP * 0.91)
	q.collision_mask = 1
	var ex: Array[RID] = [get_rid()]
	if _terrain_ghost:
		var tb := world.get_node_or_null("TerrainBody") as CollisionObject3D
		if tb:
			ex.append(tb.get_rid())
	q.exclude = ex
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _tick_torch(delta: float) -> void:
	if _hand_item_id != &"torch":
		return
	# under the hill the torch is the only light: let it throw shadows there (one omni shadow, cheap enough)
	var ug: float = world.day_night.underground if world and world.day_night else 0.0
	_torch_light.shadow_enabled = ug > 0.25
	_torch_light.omni_range = lerpf(14.0, 11.0, ug)  # in the open there is no rock near to throw the light back
	# water puts it out: the head of the torch is about at the shoulder
	if world and world.submersion_depth(_torch_light.global_position) > 0.02:
		inventory.wear_hand(100000)
		Events.toast(Loc.t("MSG_TORCH_DOUSED"), &"warn")
		Sfx.play(&"fire_hiss", global_position, -4.0)
		return
	if water_depth > 0.9 and not _torch_wet_warned:
		_torch_wet_warned = true
		Events.toast(Loc.t("MSG_TORCH_WATER"), &"warn")
	elif water_depth < 0.4:
		_torch_wet_warned = false
	_torch_wear_accum += delta
	if _torch_wear_accum >= 1.0:
		_torch_wear_accum -= 1.0
		if inventory.wear_hand(1):
			Events.toast(Loc.t("MSG_TORCH_OUT"), &"warn")
	_torch_light.light_energy = (1.3 + sin(Time.get_ticks_msec() * 0.013) * 0.12) * lerpf(1.7, 1.0, ug)


# ---------------------------------------------------------------- carrying a body

## A dead man over the shoulder (as in The Forest): slow, no fighting. Set him down (R) or throw him on a lit fire,
## which is how the dead are got rid of before they rot by the camp (Corpses).
const CARRY_SPEED := 0.62
var carried_body: Dictionary = {}
var _carry_visual: Node3D


func is_carrying_body() -> bool:
	return not carried_body.is_empty()


func pick_up_body(info: Dictionary) -> void:
	if is_carrying_body():
		return
	_drop_all_logs()  # the body needs both hands and the shoulder: the logs go down first
	carried_body = info.duplicate()
	carried_body["rot"] = float(info.get("rot", 0.0))
	_drop_hands()
	_show_carry(true)
	Sfx.play(&"rustle", null, -2.0)
	Events.toast(Loc.t("MSG_CARRY_BODY", {"key": InputSetup.label(&"alt_interact")}), &"info")


## Sets the body down in front of him (it goes on rotting where it lies).
func drop_body() -> BodyBundle:
	if not is_carrying_body() or world == null:
		return null
	var f := -global_transform.basis.z
	f.y = 0.0
	var at := global_position + (f.normalized() if f.length() > 0.01 else Vector3.FORWARD) * 1.1
	var b := world.spawn_structure(&"body", Transform3D(Basis(Vector3.UP, rotation.y + PI * 0.5), world.ground_point(at.x, at.z)),
		{"rot": float(carried_body.get("rot", 0.0)), "faction": str(carried_body.get("faction", "")),
			"look": carried_body.get("look", {})}) as BodyBundle
	carried_body = {}
	_show_carry(false)
	Sfx.play(&"place", at, -4.0)
	return b


## Throws the body on a burning fire: gone, and the fire flares on it for a while.
func burn_body(fire: Campfire) -> bool:
	if not is_carrying_body() or fire == null or not fire.is_lit():
		return false
	carried_body = {}
	_show_carry(false)
	fire.add_fuel(90.0)
	Sfx.play(&"fire_ignite", fire.global_position)
	Events.toast(Loc.t("MSG_BODY_BURNED"), &"good")
	if world:
		world.add_journal("JOURNAL_BURNED")
	return true


## Lashes the carried body to a cross of stakes in front of him: an effigy (raiders fear it, more so burning).
const EFFIGY_STICKS := 6


func raise_effigy() -> Effigy:
	if not is_carrying_body() or world == null or inventory.count_of(&"stick") < EFFIGY_STICKS:
		return null
	var f := -global_transform.basis.z
	f.y = 0.0
	var at := global_position + (f.normalized() if f.length() > 0.01 else Vector3.FORWARD) * 1.6
	inventory.remove_item(&"stick", EFFIGY_STICKS)
	var e := world.spawn_structure(&"effigy", Transform3D(Basis(Vector3.UP, rotation.y + PI), world.ground_point(at.x, at.z)),
		{"look": carried_body.get("look", {}), "faction": str(carried_body.get("faction", ""))}) as Effigy
	carried_body = {}
	_show_carry(false)
	Sfx.play(&"build", at)
	Events.toast(Loc.t("MSG_EFFIGY_RAISED"), &"good")
	world.add_journal("JOURNAL_EFFIGY")
	return e


## The body seen over the right shoulder: the hips and legs across the bottom of the view, the hand item put away.
const CARRY_HIPS := Vector3(0.4, -0.24, -0.3)  # from the eyes
const CARRY_YAW := 0.12


## He lies on the shoulder, not in the eyes: looking up or down mostly leaves him where he is.
func _place_carry() -> void:
	var pitch := head.rotation.x
	var walk := Vector2(velocity.x, velocity.z).length()
	var t := Time.get_ticks_msec() * 0.001
	var sway := minf(walk / 3.0, 1.0)
	_carry_visual.transform = Transform3D(Basis(Vector3.RIGHT, -pitch * 0.85), Vector3.ZERO)
	_carry_visual.position = _carry_visual.basis * Vector3(sin(t * 5.0) * 0.008, sin(t * 10.0) * 0.012, 0.0) * sway


func _show_carry(on: bool) -> void:
	if _carry_visual:
		_carry_visual.queue_free()
		_carry_visual = null
	if on and head:
		var look: Dictionary = carried_body.get("look", {})
		if look.is_empty():
			look = DeadBody.some_look(StringName(str(carried_body.get("faction", ""))), world.factions if world else null)
			carried_body["look"] = look
		_carry_visual = Node3D.new()
		_carry_visual.name = "CarriedBody"
		head.add_child(_carry_visual)
		var dead_man := DeadBody.build(look)
		_carry_visual.add_child(dead_man)
		dead_man.hang()
		# belly down across the shoulder, the head behind him, the legs in front
		var turn := Basis(Vector3.UP, CARRY_YAW) * Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN)
		var hips := dead_man.skel.global_transform.affine_inverse() * dead_man.middle()
		hips = dead_man.global_transform.affine_inverse() * dead_man.skel.global_transform * hips
		dead_man.transform = Transform3D(turn, CARRY_HIPS - turn * hips)
		HandModels._no_shadows(dead_man)
		_place_carry()
	if hand_root:
		hand_root.visible = not on and not is_carrying_logs()


# ---------------------------------------------------------------- carrying logs

## Logs go on the right shoulder, not into the pack (as in Sons of the Forest): one or two at a time, carried to a
## blueprint and laid in it (E), or dropped (LMB, or R when the target offers nothing on R). The hands are on the
## load: no blows, guard, aim or weapon change while it is up. Two are heavy: no running and no pulling up a ledge.
const MAX_LOGS := 2
const LOG_SPEED := [1.0, 0.82, 0.66]
const LOG_SPRINT_DRAIN := 4.0  # stamina/s on top of the sprint's own cost, with one log up
var carried_logs := 0
var _log_species: Array[StringName] = []  # the tree each carried log was cut from (its bark), bottom one first
var _log_carry: _LogCarry
var _log_hint_shown := false


func is_carrying_logs() -> bool:
	return carried_logs > 0


func can_carry_log() -> bool:
	return not dead and not swimming and not is_carrying_body() and carried_logs < MAX_LOGS


## Takes a log lying in the world onto the shoulder. False (and the log stays) when it cannot be carried now.
func pick_up_log(piece: LogPiece) -> bool:
	if piece == null or not can_carry_log():
		return false
	_drop_hands()
	carried_logs += 1
	_log_species.append(piece.species)
	piece.queue_free()
	_show_logs(true)
	_noise_burst = maxf(_noise_burst, 0.4)
	Sfx.play(&"place", null, -3.0, 0.08, 0.85)
	Sfx.play(&"cloth", null, -6.0)
	if not _log_hint_shown:
		_log_hint_shown = true
		Events.toast(Loc.t("MSG_CARRY_LOG", {"key": InputSetup.label(&"primary_action")}), &"info")
	return true


## Takes up to `n` logs off the shoulder (laid into a blueprint). Returns how many were taken.
func take_carried_logs(n: int) -> int:
	var taken := clampi(n, 0, carried_logs)
	if taken > 0:
		carried_logs -= taken
		_log_species.resize(carried_logs)
		_show_logs(true)
	return taken


## Lets one log go: tossed down about a metre in front at chest height, lying across the view.
func drop_log() -> LogPiece:
	if carried_logs <= 0 or world == null:
		return null
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var chest := global_position + Vector3.UP * (0.85 if _crouching else 1.25)
	var reach := 1.0
	var q := PhysicsRayQueryParameters3D.create(chest, chest + fwd * (reach + 0.3), 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		reach = clampf(chest.distance_to(hit.position) - 0.3, 0.35, reach)
	var across := Vector3.UP.cross(fwd).normalized()
	var xf := Transform3D(Basis(across.cross(fwd), across, fwd), chest + fwd * reach)
	var piece := world.spawn_log(xf, _log_species.pop_back() if not _log_species.is_empty() else &"")
	carried_logs -= 1
	_show_logs(true)
	if piece:
		piece.linear_velocity = Vector3(velocity.x, 0.0, velocity.z) + fwd * 2.0 + Vector3.DOWN * 0.3
		piece.angular_velocity = across.cross(Vector3.UP) * randf_range(-0.6, 0.6)
	_noise_burst = maxf(_noise_burst, 0.5)
	Sfx.play(&"cloth", null, -5.0)
	return piece


## Everything on the shoulder put down (death, the water, a body taken up).
func _drop_all_logs() -> void:
	while carried_logs > 0:
		var before := carried_logs
		drop_log()
		if carried_logs == before:
			carried_logs = 0
			_show_logs(false)


## Whatever the hands were holding (guard, drawn string, aim, charged blow) is let go, without a shot or a blow: a load
## or a screen takes them. A swing under way goes on.
func _drop_hands() -> void:
	if _charging:
		_charging = false
		_lower_arm()
	_set_blocking(false)
	if drawing:
		_cancel_draw()
	aiming = false  # last: _cancel_draw reads the aim button again


## With logs up, LMB lets one go (in build or placement mode it still confirms the ghost, RMB cancels it).
func _log_input(event: InputEvent) -> void:
	if event.is_action_pressed("primary_action"):
		if build.active:
			build.confirm()
		elif placement.active:
			placement.confirm()
		else:
			drop_log()
	elif event.is_action_pressed("secondary_action"):
		if build.active:
			build.cancel()
		elif placement.active:
			placement.cancel()


## The logs on the shoulder in view; the held item is put out of sight while they are up.
func _show_logs(animate: bool) -> void:
	if _log_carry == null and is_carrying_logs() and camera:
		_log_carry = _LogCarry.new()
		camera.add_child(_log_carry)
	if _log_carry:
		_log_species.resize(carried_logs)
		_log_carry.set_count(carried_logs, _log_species, animate)
	if hand_root:
		hand_root.visible = not is_carrying_logs() and not is_carrying_body()
	_sync_arms()


## The body's own arms make way for the hands drawn in the view (the held item's, or the right one on the logs).
func _sync_arms() -> void:
	if body == null:
		return
	var id := _hand_item_id
	if id == &"-":
		return
	if is_carrying_logs():
		body.set_hidden_arms(true, false)
	else:
		# empty hands hang at the body's sides (look down and they are there); the view's own fists come up to fight
		var bare := id == &"" and _bare_raise <= 0.0
		body.set_hidden_arms(not bare and (HandModels.shows_hand(id) or id == &"bow"), not bare and HandModels.shows_left_hand(id))


# ---------------------------------------------------------------- sleep

func can_sleep() -> Dictionary:
	if world and world.is_indoors(global_position):
		return {"ok": true, "reason": ""}
	if stats.rest > 85.0 and not world.day_night.is_night():
		return {"ok": false, "reason": Loc.t("SLEEP_NOT_TIRED")}
	if swimming or is_carrying_body() or is_carrying_logs() or not ladder_path.is_empty():
		return {"ok": false, "reason": Loc.t("SLEEP_BUSY")}
	var threat := _threat_near()
	if threat != "":
		return {"ok": false, "reason": Loc.t("SLEEP_UNSAFE", {"who": threat})}
	if world.weather and world.weather.rain_at(global_position + Vector3.UP * 0.5) > 0.1:
		return {"ok": false, "reason": Loc.t("SLEEP_RAIN")}
	var env := survival_env(true)
	var eff: float = env.ambient_temp + env.warmth + env.insulation
	if eff < 8.0:
		return {"ok": false, "reason": Loc.t("SLEEP_TOO_COLD")}
	if stats.hunger < 8.0 or stats.thirst < 8.0:
		return {"ok": false, "reason": Loc.t("SLEEP_NEEDS")}
	return {"ok": true, "reason": ""}


## Time skip until morning (or until rested), simulated in 10 s steps so fires can burn
## out mid-sleep and the cold then wakes the player.
func sleep_at(bed: Node3D) -> void:
	if not can_sleep().ok:
		return
	if bed != self or world.is_indoors(global_position):  # a nap on bare ground is no home
		respawn_point = bed.global_position + Vector3(0, 0.4, 0)
	is_sleeping = true
	var total := world.day_night.seconds_until(WAKE_HOUR)
	if not world.day_night.is_night():
		total = minf(total, (SurvivalStats.MAX - stats.rest) / stats.rest_regen_sleeping + 1.0)
	var elapsed := 0.0
	var woke_cold := false
	const STEP := 10.0
	while elapsed < total and not stats.dead:
		var dt := minf(STEP, total - elapsed)
		world.advance_time(dt)
		stats.tick(dt, survival_env(true))
		_tick_spoil(dt)
		elapsed += dt
		if stats.body_temp < 35.8:
			woke_cold = true
			break
		if world.raids and world.raids.wake_player:
			break
	is_sleeping = false
	var hours := elapsed * 24.0 / world.day_night.day_length_sec
	slept.emit(hours)
	if not woke_cold and not (world.raids and world.raids.wake_player) and hours >= 3.0 and world.has_roof_at(global_position):
		world.mark_day("sleep")
	if world.raids and world.raids.wake_player:
		world.raids.wake_player = false
		Events.toast(Loc.t("MSG_WOKE_RAID"), &"danger")
	elif woke_cold:
		Events.toast(Loc.t("MSG_WOKE_COLD"), &"danger")
	else:
		Events.toast(Loc.t("MSG_SLEPT", {"h": snappedf(hours, 0.1)}), &"good")


# ---------------------------------------------------------------- life & death

func _on_died(cause: StringName) -> void:
	drop_body()
	_drop_all_logs()
	dead = true
	placement.cancel()
	build.cancel()
	died.emit(cause)
	Events.player_died.emit(cause)


## Comes to at `at` after a death, weak but alive. Tools, weapons and what is worn stay with him; the rest
## of the pack (materials, food, medicine, kits) is left where he fell. Returns those stacks.
func revive(at: Vector3) -> Array[ItemStack]:
	var left: Array[ItemStack] = []
	for i in inventory.size:
		var st := inventory.get_slot(i)
		if st == null or st.get_data() == null:
			continue
		if st.get_data().category in [&"tool", &"weapon", &"clothing"]:
			continue
		left.append(st)
		inventory.slots[i] = null
	inventory.changed.emit()
	for c: StringName in stats.conditions.keys():
		stats.remove_condition(c)
	stats.dead = false
	stats.death_cause = &""
	stats.health = stats.max_health() * 0.6
	stats.stamina = stats.max_stamina()
	stats.hunger = maxf(stats.hunger, 35.0)
	stats.thirst = maxf(stats.thirst, 35.0)
	stats.rest = maxf(stats.rest, 50.0)
	stats.body_temp = SurvivalStats.NORMAL_TEMP
	stats.wetness = 0.0
	dead = false
	blocking = false
	_reeling = 0.0
	_knock_v = Vector3.ZERO
	teleport_to(at)
	return left


func to_dict() -> Dictionary:
	var p := global_position
	return {
		"pos": [p.x, p.y, p.z], "yaw": rotation.y, "pitch": head.rotation.x,
		"respawn": [respawn_point.x, respawn_point.y, respawn_point.z],
		"crouch": _crouching, "stats": stats.to_dict(), "inventory": inventory.to_dict(),
		"skills": skills.to_dict(), "carry": carried_body.duplicate(), "logs": carried_logs, "log_species": _log_species.map(func(sp: StringName) -> String: return String(sp)),
		"ground": GroundDig.save_of(world),
	}


func from_dict(d: Dictionary) -> void:
	var p: Array = d.get("pos", [0, 5, 0])
	global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	rotation.y = float(d.get("yaw", 0.0))
	head.rotation.x = float(d.get("pitch", 0.0))
	var r: Array = d.get("respawn", p)
	respawn_point = Vector3(float(r[0]), float(r[1]), float(r[2]))
	_crouching = bool(d.get("crouch", false))
	stats.from_dict(d.get("stats", {}))
	inventory.from_dict(d.get("inventory", {}))
	skills.from_dict(d.get("skills", {}))
	apply_skill_body()
	carried_body = (d.get("carry", {}) as Dictionary).duplicate()
	_show_carry(is_carrying_body())
	carried_logs = 0 if is_carrying_body() else clampi(int(d.get("logs", 0)), 0, MAX_LOGS)
	_log_species.clear()
	for sp: Variant in d.get("log_species", []):
		_log_species.append(StringName(str(sp)))
	_show_logs(false)
	stats.health = minf(stats.health, stats.max_health())
	stats.stamina = minf(stats.stamina, stats.max_stamina())
	dead = stats.dead
	if world:
		GroundDig.apply_saved(world, d.get("ground", {}))
