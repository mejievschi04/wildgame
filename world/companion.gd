class_name Companion
extends HumanNPC
## Someone who goes with the player: walks in his steps, sits down when he rests, fights what fights him. He does not
## start a fight the player has not started, so a quiet approach stays quiet. He cannot be killed: a man beaten down
## lies where he fell until the player helps him up, or until he gets up by himself long after it is over.
## Story owns him (world/story.gd "mates") and saves how he is.

const START := 4.6        # m from the player before he sets off after him
const STOP := 2.7
const CRUMB := 1.5        # m between the remembered steps of the player
const CRUMBS := 60
const LOST := 45.0        # further than this he turns up behind the player
const STUCK := 7.0        # s without coming closer
const LEASH := 32.0       # a fight that leads him further from the player than this is over
const GET_UP := 90.0      # s on the ground before he manages alone
const TOO_BIG := 400.0    # health of a beast one does not run at with a spear
const HEAL := 0.8

var who := ""
var waiting := false
var down := false
var sent := false  # let go: he lives at the camp until he is called
var lodge := Vector3.ZERO  # his place at the camp

var _down_t := 0.0
var _steps: Array[Vector3] = []
var _moving := false
var _calm_t := 0.0
var _best := INF
var _stuck_t := 0.0
var _wait_at := Vector3.ZERO


func join(id: String, body: String, w: ForestWorld, at: Vector3) -> void:
	who = id
	setup("mate_" + id, &"tua", body, w.factions, w, at, at, hash(id))
	armed = true
	weapon = &"spear"
	spears = 1  # one to hold: he never throws it
	max_health = 140.0
	health = max_health
	_wait_at = at


func get_display_name() -> String:
	return Loc.t("NPC_" + who.to_upper())


func get_status_text() -> String:
	if down:
		return Loc.t("MATE_DOWN")
	if health < max_health * 0.6:
		return Loc.t("MATE_HURT")
	if sent:
		return Loc.t("MATE_HOME")
	return Loc.t("MATE_WAITS") if waiting else ""


## For those who fight him a man on the ground is out of it.
func is_dead() -> bool:
	return down or super()


# ---------------------------------------------------------------- orders and help

func get_interactions(player: Node) -> Array:
	var bandage: bool = (player.inventory as Inventory).count_of(&"bandage") > 0
	if down:
		return [{"action": &"interact", "text": Loc.t("ACT_MATE_LIFT"), "hold": 2.5, "enabled": true},
			{"action": &"alt_interact", "text": Loc.t("ACT_MATE_BIND"), "hold": 1.2, "enabled": bandage}]
	var opts: Array = [{"action": &"interact", "text": Loc.t("ACT_MATE_COME" if waiting else "ACT_MATE_WAIT"), "hold": 0.0, "enabled": true}]
	if health < max_health * 0.6:
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_MATE_BIND"), "hold": 1.2, "enabled": bandage})
	elif not sent:
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_MATE_HOME"), "hold": 0.6, "enabled": true})
	return opts


func perform_interaction(player: Node, action: StringName) -> void:
	if action == &"alt_interact" and not down and health >= max_health * 0.6:
		send_home()
	elif action == &"alt_interact":
		if (player.inventory as Inventory).remove_item(&"bandage", 1):
			rise(0.75)
	elif down:
		rise(0.35)
	elif waiting:
		come()
	else:
		waiting = true
		_wait_at = global_position
		_face(player.global_position)
		_say("SAY_%s_WAIT" % who.to_upper())


## Lets him go: he walks back to the camp and stays there.
func send_home() -> void:
	if down or sent:
		return
	sent = true
	waiting = true
	_wait_at = lodge
	_say("SAY_%s_HOME" % who.to_upper())


## Called: from wherever he is, he comes. From far away he turns up on the player's own trail, out of sight.
func come(answer := true) -> void:
	if down:
		return
	sent = false
	waiting = false
	_best = INF
	_stuck_t = 0.0
	if not visible:  # too far away to think (SimBubble)
		set_meta(&"sim_on", true)
		set_live(true)
	if answer:
		_say("SAY_%s_COME" % who.to_upper())


## Out of the player's sight the walk home takes no time.
func settle() -> void:
	global_position = lodge + Vector3.UP * 0.1
	velocity = Vector3.ZERO
	reset_physics_interpolation()


func _say(key: String) -> void:
	Events.notify.emit("%s: %s" % [get_display_name(), Loc.t(key)], &"good")


func rise(share: float) -> void:
	health = maxf(health, max_health * share)
	bleeding = 0.0
	if not down:
		return
	down = false
	for r: StringName in region_hp:
		region_hp[r] = maxf(float(region_hp[r]), 30.0)
	if is_instance_valid(_spear):
		_spear.show()
	_cur_anim = ""
	_set_state(State.PATROL)
	_say("SAY_%s_UP" % who.to_upper())


# ---------------------------------------------------------------- wounds

func take_damage(amount: float, source: Node3D = null, hit_pos: Vector3 = Vector3.INF,
		weapon_used: ItemData = null, heavy: bool = false, projectile: bool = false) -> void:
	if down or (source != null and source.is_in_group("player")):
		return  # a blow of the player's that goes wide does not land on him
	super(amount, source, hit_pos, weapon_used, heavy, projectile)


func _breaks_at() -> float:
	return 0.0


func _wound_effects(_region: StringName) -> void:
	pass  # he keeps his spear and his legs: he has to keep up


func die(_by_player: bool, _limp := true) -> void:
	if down:
		return
	_cancel_attack()
	down = true
	_down_t = 0.0
	health = 1.0
	bleeding = 0.0
	foe = null
	velocity = Vector3.ZERO
	_stride = Vector3.ZERO
	_push_v = Vector3.ZERO
	if _fall_tw and _fall_tw.is_valid():
		_fall_tw.kill()
	if _model:
		_model.position = Vector3.ZERO
		_model.rotation = Vector3.ZERO
	if is_instance_valid(_spear):
		_spear.hide()
	state = State.SLEEP
	_cur_anim = ""
	_play_any(["life/sleep", "sit"])
	Sfx.play(&"hurt", global_position + Vector3.UP, -2.0)
	Events.notify.emit(Loc.t("MSG_MATE_DOWN", {"name": get_display_name()}), &"danger")


# ---------------------------------------------------------------- following

func _physics_process(delta: float) -> void:
	super(delta)
	var p := _player()
	if p == null:
		return
	_remember(p)
	if down:
		_down_t += delta
		if _down_t > GET_UP and _find_foe() == null:
			rise(0.3)
		return
	if state != State.COMBAT:
		health = minf(health + HEAL * delta, max_health)
	if waiting or state == State.COMBAT:
		_stuck_t = 0.0
		_best = INF
		return
	var d := global_position.distance_to(p.global_position)
	if not _moving or d < _best - 0.5:
		_best = d
		_stuck_t = 0.0
	else:
		_stuck_t += delta
	if d > LOST or (_stuck_t > STUCK and d > 9.0):
		_catch_up(p)


## Where the player has been: the way after him leads round rocks, through caves and over bridges by itself.
func _remember(p: Node3D) -> void:
	if p.get("swimming") == true or (p is CharacterBody3D and not (p as CharacterBody3D).is_on_floor()):
		return
	if _steps.is_empty() or _steps[-1].distance_to(p.global_position) > CRUMB:
		_steps.append(p.global_position)
		if _steps.size() > CRUMBS:
			_steps.pop_front()


## Left behind: he is there again a little way back on the player's own path, where the player is not looking.
func _catch_up(p: Node3D) -> void:
	var look := -p.global_transform.basis.z
	for i in range(_steps.size() - 1, -1, -1):
		var at := _steps[i]
		var to := at - p.global_position
		var d := to.length()
		if d > LOST:
			break
		if d > 7.0 and (to / d).dot(look) < 0.2 or d > 28.0:
			global_position = at + Vector3.UP * 0.1
			velocity = Vector3.ZERO
			reset_physics_interpolation()
			_stuck_t = 0.0
			_best = INF
			return
	if global_position.distance_to(p.global_position) > LOST * 1.5 and not _steps.is_empty():
		global_position = _steps[-1] - look * 1.5 + Vector3.UP * 0.2  # the player was carried somewhere else at once
		_best = INF


func _think(dt: float) -> void:
	var p := _player()
	if p == null or down:
		return
	if state == State.COMBAT:
		if not _worth_fighting(foe) or foe.global_position.distance_to(global_position) > 26.0 \
				or global_position.distance_to(p.global_position) > LEASH:
			foe = null
			_cancel_attack()
			_set_state(State.PATROL)
		return
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = 0.3
		var f := _find_foe()
		if f:
			_engage(f)
			return
	_calm_t = 0.0 if _moving else _calm_t + dt
	var rest := State.SIT if _calm_t > 9.0 else State.PATROL
	if state != rest:
		_set_state(rest)


func _worth_fighting(f: Variant) -> bool:
	if not is_instance_valid(f):
		return false
	if f is Animal:
		return not f.is_dead() and f.state != Animal.State.FLEE and f.max_health < TOO_BIG
	return f is HumanNPC and not f.is_dead() and f.state != State.FLEE


## Whoever is at the player's throat, or at his.
func _find_foe() -> Node3D:
	var p := _player()
	var best: Node3D = null
	var best_d := 24.0
	for h: HumanNPC in get_tree().get_nodes_in_group("npc"):
		if h == self or h.faction == faction or not _worth_fighting(h):
			continue
		var d := h.global_position.distance_to(global_position)
		if d < best_d and h.state == State.COMBAT and (h.foe == p or h.foe == self):
			best = h
			best_d = d
	for a: Animal in get_tree().get_nodes_in_group("animal"):
		if not _worth_fighting(a) or not a.threat in [p, self] or a.state not in [Animal.State.CHASE, Animal.State.ATTACK]:
			continue
		var d := a.global_position.distance_to(global_position)
		if d < best_d:
			best = a
			best_d = d
	return best


func _desired() -> Dictionary:
	if state == State.COMBAT and is_instance_valid(foe):
		return super()
	var p := _player()
	var none := {"dir": Vector3.ZERO, "speed": 0.0}
	if p == null or down:
		return none
	var goal := _wait_at if waiting else p.global_position
	var to := goal - global_position
	to.y = 0.0
	var d := to.length()
	_moving = d > ((1.0 if waiting else STOP) if _moving else (2.0 if waiting else START))
	if not _moving:
		return none
	if not waiting and (d > 7.0 or absf(goal.y - global_position.y) > 1.5):
		goal = _next_step(goal)
	var way := goal - global_position
	way.y = 0.0
	return {"dir": way.normalized(), "speed": clampf((d - STOP + 0.8) * 0.9, WALK, RUN * 1.4)}


## The step of the player's trail to make for: a little ahead of the one nearest to him.
func _next_step(goal: Vector3) -> Vector3:
	var near := -1
	var near_d := INF
	for i in _steps.size():
		var d := _steps[i].distance_squared_to(global_position)
		if d <= near_d:
			near_d = d
			near = i
	if near < 0 or near_d > 144.0 or near + 2 >= _steps.size():
		return goal
	return _steps[near + 2]


func save_state() -> Dictionary:
	return {"health": health, "down": down, "wait": waiting, "sent": sent}


func load_state(d: Dictionary) -> void:
	health = clampf(float(d.get("health", max_health)), max_health * 0.3, max_health)
	sent = bool(d.get("sent", false))
	if sent:
		waiting = true
		_wait_at = lodge
		return
	waiting = false  # he is put beside the player when a save is opened
