class_name ThrownSpear
extends WorldPickup
## A thrown spear or a shot arrow with real flight (GDD §10 "suliță aruncată"):
## - ballistic flight under gravity with air drag (a = -k·|v|·v), point first along the velocity;
## - the tip is swept every physics step, so it hits what the point reaches, not what the shaft brushes;
## - it sinks into what it hits by speed, angle and material: deep in soil, less in wood, into flesh, never into
##   stone; it stays there quivering, and moves with what it is stuck in (an animal's bone, a falling tree);
## - glancing, slow or stone hits ricochet: it bounces off and tumbles as a rigid body (mass from the item data);
## - water slows it hard; arrows can snap, spears wear;
## - arrows weathervane onto the flight line after leaving the string askew, spin on their fletching and drift a
##   little in a crosswind; a hit while still side-on bites less.
## Arrows reuse it with their own damage, speed, drag and break chances (player.gd _release_draw).

const BASE_DAMAGE := 72.0
const WEAR := 8
const MAX_FLIGHT := 12.0  # seconds; anything still flying then (fell off the world) is dropped
## Penetration depth (m) at full speed head-on, per material.
const DEPTH := {&"soil": 0.32, &"wood": 0.09, &"flesh": 0.25}
## Restitution of the bounce off each material (the part of the normal speed that comes back).
const BOUNCE := {&"stone": 0.3, &"soil": 0.08, &"wood": 0.15, &"flesh": 0.05}
const WOBBLE_TIME := 0.9
## Arrows weathervane: the fletching swings the shaft back onto the flight line like a damped spring, stiffer the
## faster the air flows past. Off the string the shaft leaves a few degrees askew (the archer's paradox) and
## fishtails for the first metres.
const FLETCH_STIFF := 2600.0  # 1/s² at ref_speed
const FLETCH_DAMP := 22.0     # 1/s
const PARADOX := 0.06         # rad
const SPIN := 25.0            # rad/s about the shaft (the fletching's twist)
const WIND_SPEED := 6.0       # m/s of air at full weather wind
## Arrow path to spear-shaft axis distance that counts as striking the wood (shaft and arrow radii).
const SHAFT_HIT := 0.04
## Spent arrows kept in the world; beyond this the oldest ones out of sight are cleared.
const MAX_SPENT := 30

var thrower: Node3D
var flying := true
var base_damage := BASE_DAMAGE
## Impact speed at which base_damage applies in full (damage grows with the speed, 0.3x..1.3x).
var ref_speed := 22.0
var wear := WEAR
## Air drag coefficient (1/m): a javelin flies clean, fletched arrows slow down more.
var drag := 0.0009
## Below this impact speed (along the shaft) nothing is pierced, it just bounces off.
var stick_speed := 9.0
const AT_PLAYER := 0.5
const AT_PLAYER_MAX := 24.0
## Chance the projectile is destroyed when it hits each material (arrows snap; spears only wear).
var break_chance := 0.0
var stone_break_chance := 0.0
## Spears are hurled with a little wobble; it shows in a slow nose oscillation round the velocity.
var flight_wobble := 0.0
## Share of real gravity the flight feels. Game feel over ballistics (as in the action survival games): a thrown
## spear or a shot arrow flies a flat, readable arc, and the throw is aimed at what the crosshair is on (aim_velocity).
var flight_gravity := 1.0
## Hits are swept with a small sphere, not a hairline: a point that brushes a body bites it.
const HIT_RADIUS := 0.05
var _trail: MeshInstance3D

var _vel := Vector3.ZERO
var _fletched := false
var _axis := Vector3.FORWARD   # where the shaft points (arrows: lags the velocity, see FLETCH_STIFF)
var _axis_w := Vector3.ZERO
var _roll := 0.0
var _weather: Weather
var _tip := 0.9  # body origin → tip, along +Z
var _prev_tip := Vector3.ZERO
var _age := 0.0
var _in_water := false
var _exclude: Array[RID] = []
## Stuck: what it is stuck in (a body, or a skeleton with a bone), and its transform relative to that.
var _host: Node3D
var _host_bone := -1
var _rel := Transform3D.IDENTITY
## The bone as the body really stands or lies: a Skeleton3D shows the finished pose (ragdoll, flinch, look-at) only
## while it updates, at any other time it answers with the clip's (a dead man would still be standing).
var _bone_now := Transform3D.IDENTITY
var _bone_frame := -10
var _stuck_at := Transform3D.IDENTITY
var _seated := false
var _riding := false  # stuck in something that can move or go away (a freed _host reads as null)
var _wobble_t := -1.0
var _wobble_axis := Vector3.RIGHT
var _wobble_amp := 0.0
var _rest_t := 0.0
var _base_xf := Transform3D.IDENTITY  # stuck in something that never moves: where it rests


func launch(p_stack: ItemStack, from: Vector3, vel: Vector3, by: Node3D) -> void:
	setup(p_stack)
	thrower = by
	var data := stack.get_data()
	mass = maxf(data.weight if data else 1.0, 0.03)
	for cs: CollisionShape3D in find_children("*", "CollisionShape3D", false, false):
		if cs.shape is BoxShape3D:
			_tip = (cs.shape as BoxShape3D).size.z * 0.5
	# in flight it is moved by hand (kinematic) and touches nothing until its tip does
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0
	if by is CollisionObject3D:
		_exclude.append((by as CollisionObject3D).get_rid())
	_vel = vel
	_axis = vel.normalized() if vel.length() > 0.01 else Vector3.FORWARD
	_fletched = data != null and data.has_tag(&"arrow")
	if stack.id == &"arrow_fire":
		var glow := OmniLight3D.new()
		glow.name = "ArrowGlow"
		glow.light_color = Color(1.0, 0.38, 0.08)
		glow.light_energy = 1.4
		glow.omni_range = 3.0
		add_child(glow)
	if _fletched:
		if absf(_axis.y) < 0.98:
			_axis = _axis.rotated(Vector3.UP, PARADOX * randf_range(0.6, 1.0) * (1.0 if randf() < 0.5 else -1.0))
		_roll = randf() * TAU
		add_to_group(&"spent_arrow")
		_trim_spent()
	_weather = get_tree().get_first_node_in_group("weather") as Weather
	_add_trail()
	global_position = from
	_orient(1.0)
	_prev_tip = from  # the first sweep starts at the hand, so nothing right in front is skipped
	set_physics_process(true)
	set_process(false)


func _physics_process(delta: float) -> void:
	if not flying and _trail:
		_trail.queue_free()
		_trail = null
	if flying:
		_fly(delta)
	elif _riding:
		_follow_host(delta)
	elif not freeze:
		_settle(delta)


# ---------------------------------------------------------------- flight

func _fly(delta: float) -> void:
	_age += delta
	if _age > MAX_FLIGHT:
		_release(Vector3.ZERO, Vector3.ZERO)
		return
	var g := Vector3.DOWN * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * flight_gravity
	var k := drag * (30.0 if _in_water else 1.0)
	var air := _vel - _wind()  # drag works against the air, so a crosswind carries it a little
	_vel += (g - air * air.length() * k) * delta
	global_position += _vel * delta
	_orient(delta)
	var tip := global_position + _dir() * _tip
	_sweep(_prev_tip, tip)
	if flying:
		_prev_tip = tip


func _dir() -> Vector3:
	return global_transform.basis.z.normalized()


func _wind() -> Vector3:
	if _in_water or _weather == null or not is_instance_valid(_weather):
		return Vector3.ZERO
	var w := _weather.wind_dir * _weather.wind * WIND_SPEED
	return Vector3(w.x, 0.0, w.y)


## Velocity that carries a projectile from `from` to `target` at `speed` under gravity g (the flatter of the two
## arcs). Out of reach it goes at 45°, the farthest it can. Drag is left out: over the ranges this is used for it moves
## the point of impact by centimetres.
static func aim_velocity(from: Vector3, target: Vector3, speed: float, g: float) -> Vector3:
	var d := target - from
	var flat := Vector3(d.x, 0.0, d.z)
	var x := flat.length()
	if x < 0.05 or g <= 0.0:
		return d.normalized() * speed
	var h := flat / x
	var v2 := speed * speed
	var disc := v2 * v2 - g * (g * x * x + 2.0 * d.y * v2)
	var angle := PI * 0.25
	if disc >= 0.0:
		angle = atan((v2 - sqrt(disc)) / (g * x))
	return (h * cos(angle) + Vector3.UP * sin(angle)) * speed


## A faint streak behind it in flight, so you see where it went.
func _add_trail() -> void:
	var length := 1.4 if _fletched else 0.9
	var m := CylinderMesh.new()
	m.top_radius = 0.003
	m.bottom_radius = 0.012 if _fletched else 0.018
	m.height = length
	m.radial_segments = 6
	m.rings = 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.97, 0.9, 0.22)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail = MeshInstance3D.new()
	_trail.mesh = m
	_trail.material_override = mat
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.rotation_degrees.x = -90.0  # its +Y (thin end) toward the tail, along -Z
	_trail.position = Vector3(0, 0, -_tip * 0.8 - length * 0.5)
	add_child(_trail)


## Point along the velocity (fletching and a forward balance keep it there), with a hurled spear's slow wobble.
func _orient(delta: float) -> void:
	if _fletched:
		_orient_arrow(delta)
		return
	if _vel.length() < 0.5:
		return
	var f := _vel.normalized()
	if flight_wobble > 0.0:
		var side := f.cross(Vector3.UP)
		if side.length() > 0.01:
			f = f.rotated(side.normalized(), sin(_age * 9.0) * flight_wobble * exp(-_age * 1.5))
	var up := Vector3.UP if absf(f.y) < 0.98 else Vector3.FORWARD
	var b := Basis.looking_at(-f, up)
	global_transform.basis = b if delta >= 1.0 else global_transform.basis.orthonormalized().slerp(b, minf(delta * 30.0, 1.0))


## The shaft swings toward the flight line (two half steps keep the stiff spring stable) and spins on itself.
func _orient_arrow(delta: float) -> void:
	if delta < 1.0:
		var speed := _vel.length()
		if speed > 0.5:
			var f := _vel / speed
			var q := clampf(speed / ref_speed, 0.2, 1.5)
			var h := delta * 0.5
			for i in 2:
				_axis_w += _axis.cross(f) * FLETCH_STIFF * q * q * h
				_axis_w -= _axis * _axis_w.dot(_axis)
				_axis_w *= exp(-FLETCH_DAMP * h)
				var w := _axis_w.length()
				if w > 0.0001:
					_axis = _axis.rotated(_axis_w / w, w * h).normalized()
		_roll += SPIN * delta
	var up := Vector3.UP if absf(_axis.y) < 0.98 else Vector3.FORWARD
	global_transform.basis = Basis.looking_at(-_axis, up) * Basis(Vector3.BACK, _roll)


func _sweep(a: Vector3, b: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	if not _in_water:
		var wq := PhysicsRayQueryParameters3D.create(a, b, 8)
		wq.collide_with_areas = true
		wq.collide_with_bodies = false
		var w := space.intersect_ray(wq)
		if not w.is_empty():
			_in_water = true
			var glow := get_node_or_null("ArrowGlow")
			if glow:
				glow.queue_free()
			_vel *= 0.45
			Sfx.play(&"step_water", w.position, -4.0)
			var fx := get_tree().get_first_node_in_group("water_fx")
			if fx and fx.has_method("disturb"):
				fx.disturb(w.position, clampf(_vel.length() / 14.0, 0.3, 1.0))
	var mask := 1 | 4 | Animal.LAYER_CREATURE  # 4: carcasses and corpses (pickups and bushes are flown through)
	if thrower is Player and stack.get_data().has_tag(&"fish_strike"):
		mask |= Player.CatchableFish.LAYER
	if not (thrower != null and thrower.is_in_group("player")):
		mask |= 2  # the player can be hit by what others throw
	var shaft := _spear_in_the_way(a, b)
	for i in 8:
		var q := PhysicsRayQueryParameters3D.create(a, b, mask, _exclude)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			hit = _sphere_sweep(space, a, b, mask)
		if not shaft.is_empty() and (hit.is_empty() or a.distance_to(shaft[0]) < a.distance_to(hit.position)):
			_glance_off_shaft(shaft[0], shaft[1])
			return
		if hit.is_empty():
			return
		var body := hit.collider as Node
		if body is Player.CatchableFish and body.catch_fish(thrower):
			flying = false
			if not _wear_out(&"flesh"):
				_release(_vel * 0.15, Vector3.ZERO)
			return
		if _passes_through(body):
			_exclude.append(hit.rid)
			continue
		_impact(body, hit.position, hit.normal)
		return


## The same step swept with a small sphere (a near miss on a body is a hit): {collider, position, normal, rid} or {}.
func _sphere_sweep(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, mask: int) -> Dictionary:
	if a.distance_squared_to(b) < 0.000001:
		return {}
	var p := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = HIT_RADIUS
	p.shape = sphere
	p.transform = Transform3D(Basis(), a)
	p.motion = b - a
	p.collision_mask = mask & ~1  # the ground is hit by the point itself (the ray), not a near miss
	p.exclude = _exclude
	var frac := space.cast_motion(p)
	if frac.size() < 2 or frac[1] >= 1.0:
		return {}
	p.transform = Transform3D(Basis(), a + (b - a) * frac[1])
	p.motion = Vector3.ZERO
	var info := space.get_rest_info(p)
	if info.is_empty():
		return {}
	var body := instance_from_id(int(info.collider_id))
	if body == null:
		return {}
	return {"collider": body, "position": info.point, "normal": info.normal, "rid": info.rid}


## Where this step's path a→b strikes the shaft of a spear someone holds: [point, outward normal], or []. Only a
## real strike on the wood counts; the rest of the body is open whatever the guard.
func _spear_in_the_way(a: Vector3, b: Vector3) -> Array:
	var best: Array = []
	var best_d := INF
	var reach := a.distance_to(b) + 3.5
	for n: HumanNPC in get_tree().get_nodes_in_group("npc"):
		if n == thrower or not n.visible or n.global_position.distance_to(a) > reach or _passes_through(n):
			continue
		var seg := n.spear_segment()
		if seg.is_empty():
			continue
		var pts := Geometry3D.get_closest_points_between_segments(a, b, seg[0], seg[1])
		var gap: Vector3 = pts[0] - pts[1]
		if gap.length() > SHAFT_HIT:
			continue
		var d := a.distance_to(pts[0])
		if d < best_d:
			best_d = d
			best = [pts[0], gap.normalized() if gap.length() > 0.001 else (a - b).normalized()]
	return best


## Struck the shaft: a knock of wood on wood and it glances away (or snaps).
func _glance_off_shaft(point: Vector3, normal: Vector3) -> void:
	flying = false
	var speed := _vel.length()
	var dir := _vel / maxf(speed, 0.001)
	Sfx.play(&"parry", point, 0.0, 0.12)
	if _wear_out(&"wood"):
		return
	_ricochet(point, normal, dir, speed, &"wood")


## Flown through: people of the thrower's own band (the spear flies past them), and on the soft layer everything
## but bodies: pickups (other arrows), bushes, reeds, unbuilt blueprints.
func _passes_through(body: Node) -> bool:
	if body is Player and (body as Player).spectating:
		return true
	if body is HumanNPC and thrower is HumanNPC and not (body as HumanNPC).is_dead():
		return (body as HumanNPC).faction == (thrower as HumanNPC).faction
	if body is CollisionObject3D and (body as CollisionObject3D).collision_layer & 1 == 0 \
			and (body as CollisionObject3D).collision_layer & Animal.LAYER_CREATURE == 0:
		return not (body is Animal or body is HumanNPC or body.is_in_group("player"))
	return false


# ---------------------------------------------------------------- impact

func _impact(body: Node, point: Vector3, normal: Vector3) -> void:
	flying = false
	var speed := _vel.length()
	var dir := _vel / maxf(speed, 0.001)
	if normal == Vector3.ZERO:
		normal = -dir
	var head_on := clampf(dir.dot(-normal), 0.0, 1.0)  # 1 = straight in, 0 = grazing
	var mat := _material(body, normal)
	var data := stack.get_data()
	var special := stack.id in [&"arrow_fire", &"arrow_poison"]
	if mat == &"flesh" and not _is_dead_body(body):
		var dmg := base_damage * clampf(pow(speed / ref_speed, 1.5), 0.3, 1.3) * lerpf(0.6, 1.0, head_on)
		if body is HumanNPC:
			(body as HumanNPC).take_damage(dmg, thrower, point, data, false, true)
		elif body is Animal:
			(body as Animal).take_damage(dmg, thrower, point, data)
		elif body.has_method("take_hit"):
			# the player: a spear that would drop a deer must not end him from across a clearing. No attacker is named:
			# a parry knocks it aside, it does not stagger the thrower twelve metres off
			body.take_hit(minf(dmg * AT_PLAYER, AT_PLAYER_MAX), &"human", 0.5, point - dir * 3.0)
		if is_instance_valid(body) and body.has_method("hit_impulse"):
			body.hit_impulse(HitPhysics.projectile_impulse(mass, speed), dir)
		if special and is_instance_valid(body) and not _is_dead_body(body) and not (_in_water and stack.id == &"arrow_fire"):
			var effect := preload("res://world/arrow_effect.gd").new()
			effect.configure(stack.id, thrower)
			body.add_child(effect)
		Sfx.play(&"hit_stab", point, 1.0)
	elif mat == &"flesh":
		Sfx.play(&"hit_stab", point, -4.0)
	elif mat == &"wood":
		Sfx.play(&"arrow_wood", point, 0.0, 0.1, 1.0 if mass < 0.3 else 0.8)
	elif mat == &"stone":
		Sfx.play(&"stone_knock", point, -6.0, 0.2)
	else:
		Sfx.play(&"arrow_ground" if mass < 0.3 else &"spear_ground", point, 0.0, 0.1)
	if stack.id == &"arrow_fire" and not _in_water:
		StructureFire.ignite(body)
	if special:
		queue_free()
		return
	if _wear_out(mat):
		return
	var along := speed * head_on
	if mat == &"flesh":
		along = speed  # a creature's collider is a rough capsule: its normal says little, and flesh gives way
	var shaft := _dir()
	if _fletched:
		along *= clampf(shaft.dot(dir), 0.0, 1.0)  # still fishtailing it strikes partly side-on
	if DEPTH.has(mat) and along > stick_speed and (head_on > 0.3 or mat == &"flesh") and not body.is_in_group("player"):
		var depth := float(DEPTH[mat]) * clampf(along / ref_speed, 0.25, 1.0)
		_stick(body, point + shaft * depth - shaft * _tip, shaft, point)
	else:
		_ricochet(point, normal, dir, speed, mat)


## soil (terrain, the ground), wood (trees, logs, buildings), flesh (anything alive), stone (rocks, cliffs, caves).
func _material(body: Node, normal: Vector3) -> StringName:
	if body is Animal or body is HumanNPC or body is Carcass or body.is_in_group("player"):
		return &"flesh"
	if body is TreeNode or body is BuildingPiece or body is LogPiece or body is LeafBed or body is Stash \
			or body.has_meta(&"wood"):
		return &"wood"
	if body is ResourceNode:
		return &"wood" if String((body as ResourceNode).kind).begins_with("tree") else &"stone"
	if body.is_in_group("terrain"):
		if body.get_parent() is UndergroundCave:  # the rock of a cave
			return &"stone"
		return &"soil" if normal.y > 0.6 else &"stone"  # steep faces are rock
	return &"stone"


## Wears a spear / maybe snaps an arrow on impact. True when it is gone.
func _wear_out(mat: StringName) -> bool:
	var p := stone_break_chance if mat == &"stone" else break_chance
	if p > 0.0 and randf() < p:
		queue_free()
		return true
	if stack.durability > 0:
		stack.durability -= wear * (2 if mat == &"stone" else 1)
		if stack.durability <= 0:
			Events.toast(Loc.t("MSG_TOOL_BROKE", {"item": stack.get_data().display_name()}), &"danger")
			queue_free()
			return true
	return false


## Stays in what it hit, tip buried, quivering; follows it if it moves (a creature's bone, a falling tree).
func _stick(body: Node, at: Vector3, dir: Vector3, point: Vector3) -> void:
	global_position = at
	collision_layer = 4  # can be pulled out and picked up
	collision_mask = 0
	_host = body as Node3D
	_host_bone = -1
	if body is Animal:
		(body as Animal).lodge(stack.get_data().has_tag(&"spear"), thrower)  # it runs on with it in: slower, and the wound stays open
	if body is Animal or body is HumanNPC:
		var skel := _skeleton_of(body)
		if skel:
			_host = skel
			_host_bone = _nearest_bone(skel, point)
			_stuck_at = global_transform
			_seated = false
			_bone_frame = -10
			skel.skeleton_updated.connect(_on_host_posed)
	if body is StaticBody3D and body.get_class() == "StaticBody3D" and not (body is ResourceNode):
		_host = null  # the ground and rocks never move: no need to follow
	_riding = _host != null
	_rel = _host_xf().affine_inverse() * global_transform if _host else Transform3D.IDENTITY
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	_wobble_axis = side.rotated(dir, randf() * TAU)
	_wobble_amp = deg_to_rad(5.0 if mass < 0.5 else 3.5)
	_wobble_t = 0.0
	if _host == null:
		_base_xf = global_transform
	set_physics_process(true)
	set_process(_host == null)



func _skeleton_of(body: Node) -> Skeleton3D:
	var s: Variant = body.get("_skel")
	if s is Skeleton3D:
		return s
	var found := body.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null


## The bone whose length (parent joint → joint) passes closest to the point: an arrow in the thigh rides the thigh,
## not whichever joint happens to be nearest.
func _nearest_bone(skel: Skeleton3D, point: Vector3) -> int:
	var best := -1
	var best_d := INF
	var xf := skel.global_transform
	for i in skel.get_bone_count():
		if not _is_flesh(skel, i):
			continue
		var o := xf * skel.get_bone_global_pose(i).origin
		var bone := i
		var d := o.distance_squared_to(point)
		var p := skel.get_bone_parent(i)
		if p >= 0 and _is_flesh(skel, p):
			var c := Geometry3D.get_closest_point_to_segment(point, xf * skel.get_bone_global_pose(p).origin, o)
			if c.distance_squared_to(point) < d:
				d = c.distance_squared_to(point)
				bone = p
		if d < best_d:
			best_d = d
			best = bone
	return best


## Not the helpers of the rig: the people's "Root" stands on the ground under them and stays there when they fall.
static func _is_flesh(skel: Skeleton3D, bone: int) -> bool:
	var n := skel.get_bone_name(bone)
	return not n.begins_with("ik_") and n.to_lower() != "root"


func _on_host_posed() -> void:
	var skel := _host as Skeleton3D if is_instance_valid(_host) else null
	if skel == null or _host_bone < 0:
		return
	if not _seated:  # the first finished pose since it struck: that is the body it is in
		_seated = true
		_host_bone = _nearest_bone(skel, _stuck_at * Vector3(0, 0, _tip))
		_rel = (skel.global_transform * _upright(skel.get_bone_global_pose(_host_bone))).affine_inverse() * _stuck_at
	var pose := skel.get_bone_global_pose(_host_bone)
	if pose.basis.x.length() < 0.002:  # that limb was cut off (SeveredBones)
		_let_go.call_deferred()
		return
	_bone_now = _upright(pose)
	_bone_frame = Engine.get_process_frames()


static func _upright(pose: Transform3D) -> Transform3D:
	return Transform3D(pose.basis.orthonormalized(), pose.origin)


## Out of what held it: it tips over as it drops (straight down it would stay standing on its point).
func _let_go() -> void:
	if not _riding:
		return
	if is_inside_tree():
		var w := _world()
		if w:  # it may have been pinned under the body
			global_position.y = maxf(global_position.y, w.ground_point(global_position.x, global_position.z).y + 0.1)
	var a := randf() * TAU
	_release(Vector3(0.0, 0.4, 0.0), Vector3(cos(a), 0.0, sin(a)) * 3.0)


func _host_xf() -> Transform3D:
	if _host_bone >= 0:
		var skel := _host as Skeleton3D
		if Engine.get_process_frames() - _bone_frame > 3:  # no longer updating: the pose it holds is the finished one
			return skel.global_transform * _upright(skel.get_bone_global_pose(_host_bone))
		return skel.global_transform * _bone_now
	return _host.global_transform


func _follow_host(delta: float) -> void:
	if not is_instance_valid(_host) or not _host.is_inside_tree():
		# what it was stuck in is gone (butchered, despawned): it drops
		_let_go()
		return
	var xf := _host_xf() * _rel
	global_transform = _wobble(xf, delta)


func _wobble(xf: Transform3D, delta: float) -> Transform3D:
	if _wobble_t < 0.0:
		return xf
	_wobble_t += delta
	if _wobble_t > WOBBLE_TIME:
		_wobble_t = -1.0
		if _host == null:
			set_physics_process(false)
			set_process(false)
		return xf
	var a := _wobble_amp * exp(-_wobble_t * 6.0) * sin(_wobble_t * 48.0)
	# quiver round the buried tip
	var pivot := xf * Vector3(0, 0, _tip)
	var r := Basis(_wobble_axis, a)
	return Transform3D(r * xf.basis, pivot + r * (xf.origin - pivot))


func _process(delta: float) -> void:
	if _host == null and _wobble_t >= 0.0 and not flying:
		global_transform = _wobble(_base_xf, delta)


## Bounces off: the normal part of the speed comes back by the material's restitution, the rest is scrubbed by
## friction, and the blow on the point sets it tumbling end over end. Then it is an ordinary rigid body.
func _ricochet(point: Vector3, normal: Vector3, dir: Vector3, speed: float, mat: StringName) -> void:
	var v := dir * speed
	var vn := normal * v.dot(normal)
	var vt := v - vn
	var e := float(BOUNCE.get(mat, 0.2))
	var out := vt * 0.55 - vn * e
	global_position = point - dir * (_tip + 0.02) + normal * 0.03
	var spin := dir.cross(normal) * minf(speed * 0.25 / maxf(_tip, 0.2), 8.0)
	_release(out, spin)


func _release(vel: Vector3, spin: Vector3) -> void:
	flying = false
	if is_instance_valid(_host) and _host is Skeleton3D and (_host as Skeleton3D).skeleton_updated.is_connected(_on_host_posed):
		(_host as Skeleton3D).skeleton_updated.disconnect(_on_host_posed)
	_host = null
	_riding = false
	_wobble_t = -1.0
	collision_layer = 4
	collision_mask = 1
	freeze = false
	lock_rotation = false
	if physics_material_override == null:
		physics_material_override = PhysicsMaterial.new()
		physics_material_override.friction = 0.8
		physics_material_override.bounce = 0.15
		physics_material_override.rough = true
	angular_damp = 1.5
	linear_velocity = vel
	angular_velocity = spin
	_rest_t = 0.0
	set_physics_process(true)


func _settle(delta: float) -> void:
	# a long thin body spinning into a heightmap can slip under it: put it back on top
	var w := _world()
	if w:
		var g := w.ground_point(global_position.x, global_position.z)
		if global_position.y < g.y - 0.05:
			global_position.y = g.y + 0.06
			linear_velocity = Vector3(linear_velocity.x, absf(linear_velocity.y) * 0.2, linear_velocity.z)
	_rest_t = _rest_t + delta if linear_velocity.length() < 0.2 and angular_velocity.length() < 0.5 else 0.0
	if _rest_t > 1.0 or sleeping:
		set_physics_process(false)


## Over MAX_SPENT arrows: the oldest one lying or stuck out of the player's sight goes (never one in flight or in a
## creature, which the player may still want back).
func _trim_spent() -> void:
	var spent := get_tree().get_nodes_in_group(&"spent_arrow")
	if spent.size() <= MAX_SPENT:
		return
	var cam := get_viewport().get_camera_3d()
	for a: ThrownSpear in spent:
		if a == self or a.flying or (a._host != null and a._host_bone >= 0):
			continue
		if cam and a.global_position.distance_to(cam.global_position) < 25.0:
			continue
		a.queue_free()
		return


func _world() -> ForestWorld:
	var n := get_parent()
	while n != null and not (n is ForestWorld):
		n = n.get_parent()
	return n as ForestWorld


func _is_dead_body(body: Node) -> bool:
	return body is Carcass or (body.has_method("is_dead") and body.is_dead())
