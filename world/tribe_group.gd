class_name TribeGroup
extends RefCounted
## The people of one camp or base, working together: where they sleep, cook and store food, what the camp
## has gathered, who goes hunting today, and how fighters share a target (attack slots around it, one
## in your face at a time, the rest a spear-length back). Members are HumanNPC; the group never moves anyone itself.

const MAX_ATTACKERS := 1
const SLOT_RADIUS := 4.4
const FAN := 1.25  # rad between neighbours round the foe

var id := ""
var faction: StringName
var home := Vector3.ZERO      # the fire
var storage := Vector3.ZERO   # store / drying rack
var beds: Array[Vector3] = []
var members: Array = []       # Array[HumanNPC]
var guards := false           # a regional garrison: they keep watch in shifts instead of all sleeping
var stock: Dictionary = {}    # item id -> count brought back to camp
var hunt_day := -1            # in-game day of the last hunting party
var hunters: Array = []       # members out hunting
var _tokens: Dictionary = {}  # foe instance id -> Array of attackers holding an attack token


func _init(p_id: String, p_faction: StringName, p_home: Vector3, p_storage: Vector3) -> void:
	id = p_id
	faction = p_faction
	home = p_home
	storage = p_storage


func living() -> Array:
	return members.filter(func(n: HumanNPC) -> bool: return is_instance_valid(n) and not n.is_dead())


## A sleeping spot by the fire for member i (people slept around the hearth).
func bed_for(n: HumanNPC) -> Vector3:
	var i := members.find(n)
	if i >= 0 and i < beds.size():
		return beds[i]
	var a := TAU * maxi(i, 0) / maxf(1.0, members.size()) + 0.4
	return home + Vector3(cos(a), 0.0, sin(a)) * 3.0


func deposit(item: StringName, count: int) -> void:
	if item == &"" or count <= 0:
		return
	stock[item] = int(stock.get(item, 0)) + count


## Night watch: in a garrison every other guard stays awake; in a camp the first armed member does.
func on_watch(n: HumanNPC) -> bool:
	var i := members.find(n)
	if guards:
		return i % 2 == 0
	for m: HumanNPC in living():
		if m.armed:
			return m == n
	return false


## Starts today's hunting party (two armed members) if none went out yet. Returns the chosen members.
func plan_hunt(day: int) -> Array:
	if hunt_day == day or guards:
		return []
	var armed := living().filter(func(n: HumanNPC) -> bool:
		return n.armed and n.is_idle_for_work())
	if armed.size() < 2:
		return []
	hunt_day = day
	# a club catches no deer: those who throw and shoot go first
	hunters = armed.filter(func(n: HumanNPC) -> bool: return n.weapon != &"club") \
		+ armed.filter(func(n: HumanNPC) -> bool: return n.weapon == &"club")
	hunters = hunters.slice(0, 2)
	return hunters


func end_hunt(n: HumanNPC) -> void:
	hunters.erase(n)


# ---------------------------------------------------------------- fighting together

## Fighters sharing `foe`: each gets a slot around it, spread evenly from where they stand.
func slot_for(n: HumanNPC, foe: Node3D) -> Vector3:
	var fighters := fighters_on(foe)
	if fighters.size() <= 1:
		return foe.global_position + (n.global_position - foe.global_position).normalized() * SLOT_RADIUS
	fighters.sort_custom(func(a: HumanNPC, b: HumanNPC) -> bool: return a.npc_id < b.npc_id)
	# whoever is closing in is the front; the rest fan out from him, each to the side he already stands on
	var lead: HumanNPC = fighters[0]
	for m: Variant in _tokens.get(foe.get_instance_id(), []):
		if is_instance_valid(m) and m in fighters:
			lead = m
	var a0 := _bearing(lead, foe)
	var a := a0
	if n != lead:
		var mine := angle_difference(a0, _bearing(n, foe))
		var rank := 1
		for m: HumanNPC in fighters:
			if m == n or m == lead:
				continue
			var other := angle_difference(a0, _bearing(m, foe))
			if (other >= 0.0) == (mine >= 0.0) and (absf(other) < absf(mine) or (absf(other) == absf(mine) and m.npc_id < n.npc_id)):
				rank += 1
		a += minf(FAN, TAU / float(fighters.size())) * rank * (1.0 if mine >= 0.0 else -1.0)
	return foe.global_position + Vector3(sin(a), 0.0, cos(a)) * SLOT_RADIUS


func _bearing(n: Node3D, foe: Node3D) -> float:
	var d := n.global_position - foe.global_position
	return atan2(d.x, d.z)


## Those who close with `foe` (archers keep their own distance and take no slot).
func fighters_on(foe: Node3D) -> Array:
	return living().filter(func(m: HumanNPC) -> bool:
		return m.state == HumanNPC.State.COMBAT and m.foe == foe and m.weapon != &"bow")


## Only MAX_ATTACKERS close in at once; the rest hold their slot. Tokens are released after an attack.
func request_attack(n: HumanNPC, foe: Node3D) -> bool:
	var key := foe.get_instance_id()
	var holders: Array = (_tokens.get(key, []) as Array).filter(func(m: Variant) -> bool:
		return is_instance_valid(m) and m.state == HumanNPC.State.COMBAT and m.foe == foe and not m.is_dead())
	if n in holders:
		_tokens[key] = holders
		return true
	if holders.size() >= MAX_ATTACKERS:
		_tokens[key] = holders
		return false
	holders.append(n)
	_tokens[key] = holders
	return true


func release_attack(n: HumanNPC) -> void:
	for key in _tokens.keys():
		(_tokens[key] as Array).erase(n)


## Pull back when half of the fighters on this foe are badly hurt or dead.
func should_retreat(foe: Node3D) -> bool:
	var total := 0
	var hurt := 0
	for m: Variant in members:  # a body carried off is freed and still listed
		if not is_instance_valid(m) or m.foe != foe:
			continue
		total += 1
		if m.is_dead() or m.health < m.max_health * 0.4:
			hurt += 1
	return total >= 2 and hurt * 2 >= total


## The closest living member needing care (bleeding or below 60 %) back at camp.
func wounded_near(pos: Vector3, radius: float) -> HumanNPC:
	var best: HumanNPC = null
	var best_d := radius
	for m: HumanNPC in living():
		if (m.health < m.max_health * 0.6 or m.bleeding > 0.0) and m.state in [HumanNPC.State.RECOVER, HumanNPC.State.SIT, HumanNPC.State.IDLE]:
			var d := m.global_position.distance_to(pos)
			if d < best_d and not m.being_tended:
				best = m
				best_d = d
	return best
