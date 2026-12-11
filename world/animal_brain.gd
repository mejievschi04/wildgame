class_name AnimalBrain
extends RefCounted
## What one Animal decides (Animal.brain), ten times a second (`think`): by what it is — prey that grazes, drinks,
## rests with its herd and bolts; a predator that hunts, calls its pack, squares up to rivals and lets a beaten one
## go; a defensive beast (bull, rhino, mammoth) that faces danger down — weighing its needs and fear (AnimalMind),
## its species' habits (AnimalBehavior), the player, people and other beasts. It sets the state; locomotion, combat
## and presentation act on it. Queries other code shares (leader, herd, fire, water, prey, perception) stay on
## the Animal.

var a: Animal
## Seconds it has been in its current fight with a beast (for weighing whether it is worth going on).
var engaged := 0.0
const GIVE_UP_RATIO := 3.0   # a foe this many times the whole pack's weight is one it weighs giving up on


func _init(owner: Animal) -> void:
	a = owner


## It is fighting something other than the player: a person or another beast.
func fighting_other(p: Node3D) -> bool:
	return a.threat != null and is_instance_valid(a.threat) and a.threat != p and (a.threat is HumanNPC or a.threat is Animal)


## In a fight with several, it turns on whoever is on it now: when the one it was after is down, running off
## or further than twice the nearest of those attacking it, that nearest one becomes its foe.
func _retarget() -> void:
	if a.state == Animal.State.ATTACK and a._windup >= 0.0:
		return  # not in the middle of a strike
	var cur := a.threat.global_position.distance_to(a.global_position) if a.threat and is_instance_valid(a.threat) else INF
	if cur < 6.0 and not _foe_out():
		return
	var best: Node3D = null
	var best_d := 9.0
	for n: Node in a.get_tree().get_nodes_in_group("npc"):
		var h := n as HumanNPC
		if h and not h.is_dead() and h.foe == a:
			var dh := h.global_position.distance_to(a.global_position)
			if dh < best_d:
				best = h
				best_d = dh
	for n: Node in a.get_tree().get_nodes_in_group("animal"):
		var o := n as Animal
		if o and o != a and not o.is_dead() and o.threat == a and o.state in [Animal.State.CHASE, Animal.State.ATTACK]:
			var da := o.global_position.distance_to(a.global_position)
			if da < best_d:
				best = o
				best_d = da
	if best and (best_d * 2.0 < cur or _foe_out()):
		a.threat = best
		a.last_known = best.global_position


## The health it runs at. With its own kind still fighting the same foe beside it, it holds on to half that:
## a wolf in a pack hangs on, a lone wolf runs.
## Locked in a fight: its foe is close and fighting it back (it does not lose interest mid-fight).
func _locked() -> bool:
	if a.threat == null or not is_instance_valid(a.threat) or a.threat.global_position.distance_to(a.global_position) > 15.0:
		return false
	if a.threat is Animal:
		var o := a.threat as Animal
		return not o.is_dead() and o.threat == a and o.state in [Animal.State.CHASE, Animal.State.ATTACK, Animal.State.THREAT]
	if a.threat is HumanNPC:
		return not (a.threat as HumanNPC).is_dead() and (a.threat as HumanNPC).foe == a
	return false


func flee_line() -> float:
	var line := float(a.def.get("flee_health", 0.4 if a.is_predator() else 0.25))
	var day := 1
	if a.world != null and a.world.day_night != null:
		day = a.world.day_night.day
	line *= DayPressure.flee_keep(day)
	if a.threat and is_instance_valid(a.threat):
		for m: Animal in a._herd_members():
			if m != a and not m.is_dead() and m.threat == a.threat and m.state in [Animal.State.CHASE, Animal.State.ATTACK]:
				return line * 0.5
	return line


## A fight it will not win: a foe several times its whole pack's weight that is still strong after a long go at it,
## or its own wounds against a foe barely hurt — or its pack's leader has already broken off. (Wolves do not throw
## themselves at a mammoth until they die.)
func _not_worth_it() -> bool:
	var foe := a.threat as Animal
	if foe == null or not is_instance_valid(foe) or foe.is_prey() or a.grip.on != null:
		return false
	var lead := a.leader()
	if lead != a and is_instance_valid(lead) and lead.brain.engaged == 0.0 and lead.calm_until > a._uptime \
			and lead.state in [Animal.State.FLEE, Animal.State.RECOVER, Animal.State.IDLE, Animal.State.PATROL]:
		return true   # the leader has gone: the pack goes with it
	var pack_mass := 0.0
	for m: Animal in a._herd_members():
		if is_instance_valid(m) and not m.is_dead() and m.threat == foe:
			pack_mass += HitPhysics.species_mass(m.species)
	pack_mass = maxf(pack_mass, HitPhysics.species_mass(a.species))
	if HitPhysics.species_mass(foe.species) < pack_mass * GIVE_UP_RATIO:
		return false
	if a._carcass and is_instance_valid(a._carcass):
		return true   # a kill is not worth dying over: the pack leaves it to the bear
	var foe_fit := foe.health / maxf(foe.max_health, 1.0)
	var own_fit := a.health / maxf(a.max_health, 1.0)
	return (engaged > 25.0 and foe_fit > 0.6) or (own_fit < 0.5 and foe_fit > 0.5) or (engaged > 45.0 and foe_fit > 0.35)


## Breaks off a fight: backs away and leaves it alone for a good while.
func give_up() -> void:
	a.calm_until = a._uptime + 90.0
	a._waiting = false
	a.grip.release()
	a._set_state(Animal.State.FLEE)   # (a short run: FLEE ends when it is clear, then it settles)
	engaged = 0.0


## It heard `src` (`event`: roar, growl, hurt, attack, stamp, eat) at `at`. Prey looks up at a predator's voice
## and bolts when it is close; a hungry predator goes to see a hurt animal or one eating (a kill to take); a herd's
## bulls turn to a predator they hear.
func hear(event: StringName, at: Vector3, src: Animal) -> void:
	if a.is_dead() or src == a or a.state in [Animal.State.FLEE, Animal.State.DEAD] or a.grip.on != null:
		return
	var d := at.distance_to(a.global_position)
	var calm := a.state in [Animal.State.IDLE, Animal.State.GRAZE, Animal.State.WANDER, Animal.State.REST,
		Animal.State.DRINK, Animal.State.PATROL]
	if a.is_prey():
		if src.is_predator() or (event == &"hurt" and src.is_prey()):
			a.awareness = maxf(a.awareness, 0.6)
			a.last_known = at
			if src.is_predator() and d < 18.0:
				a.threat = src
				a.mind.scare(0.4)
				a._set_state(Animal.State.FLEE)
			elif calm:
				a._set_state(Animal.State.ALERT)
	elif a.is_predator():
		if calm and a.hungry and a.threat == null and ((event == &"hurt" and src.is_prey()) or event == &"eat") \
				and src.species != a.species:
			a.last_known = at
			a._set_state(Animal.State.INVESTIGATE)   # goes to see: a hurt animal, or a kill to take
	elif src.is_predator() and d < 30.0 and calm:
		a.threat = src
		a.last_known = at
		a.awareness = maxf(a.awareness, 0.6)
		a._set_state(Animal.State.ALERT)


## Another kind is eating the carcass it came for: strong enough (with its pack) against them, it drives them off
## the kill (a bear takes the wolves' deer); otherwise it leaves it to them. True: it handled it.
func _take_kill(carcass: Animal) -> bool:
	var owner := feeder_of(carcass)
	if owner == null or owner.species == a.species:
		return false
	if pack_weight(a) >= pack_weight(owner) * 0.8:
		challenge(owner)
		a.voice(&"roar", 3.0)
	else:
		a.calm_until = a._uptime + 30.0   # not worth the fight: it goes on its way
		a._set_state(Animal.State.PATROL)
	return true


## Who is eating `carcass` (the strongest of them), or null.
func feeder_of(carcass: Animal) -> Animal:
	var best: Animal = null
	for n: Node in a.get_tree().get_nodes_in_group("animal"):
		var o := n as Animal
		if o and o != a and not o.is_dead() and o.state == Animal.State.FEED and o._carcass == carcass \
				and (best == null or HitPhysics.species_mass(o.species) > HitPhysics.species_mass(best.species)):
			best = o
	return best


## The weight of a pack (or a lone animal) together.
static func pack_weight(o: Animal) -> float:
	var w := 0.0
	for m: Animal in o._herd_members():
		if is_instance_valid(m) and not m.is_dead() and m.global_position.distance_to(o.global_position) < 25.0:
			w += HitPhysics.species_mass(m.species)
	return maxf(w, HitPhysics.species_mass(o.species))


## Its foe is beaten: down, or running from it.
func _foe_out() -> bool:
	return _foe_down() or (a.threat is Animal and is_instance_valid(a.threat)
		and (a.threat as Animal).state in [Animal.State.FLEE, Animal.State.RECOVER])


## Whether it may go in now: no more than STRIKERS of its pack are going in on the foe at once (one in front to
## hold its eye, one at its flank), the rest circle and wait their turn.
func may_strike() -> bool:
	if a.threat == null or not is_instance_valid(a.threat):
		return true
	var role := AnimalPack.role_of(a)
	if role == AnimalPack.Role.RECOVER:
		return false   # spent or hurt: it hangs back until it has its breath
	var big := a.threat as Animal
	if role == AnimalPack.Role.LEAD and big and not big.is_prey() and big.threat == a \
			and HitPhysics.species_mass(big.species) > HitPhysics.species_mass(a.species) * 4.0 \
			and a._herd_members().size() > 1:
		return false   # in front of a far bigger beast that watches it: it feints and holds its eye, the flanks bite
	var n := 0
	for m: Animal in a._herd_members():
		if m == a or m.is_dead() or m.threat != a.threat:
			continue
		if m.state == Animal.State.ATTACK or (m.state == Animal.State.CHASE and not m._waiting and m._regroup_t <= 0.0
				and m._attack_cd <= 0.0 and m.global_position.distance_to(a.threat.global_position) < m._engage_d + 2.0):
			n += 1
	return n < Animal.STRIKERS


## The rival broke and ran and nobody else is on it: it lets it go with a display (roar, horn thrown up) and
## settles down.
func _won() -> void:
	a.threat = null
	a._waiting = false
	a.calm_until = a._uptime + 25.0
	a._display_t = 2.5
	a._gestured = false
	a.voice(&"roar" if a.species in [&"lion", &"bear", &"smilodon"] else (&"stamp" if a.is_defensive() else &"growl"), 2.0)
	a._set_state(Animal.State.IDLE if a.is_predator() else Animal.State.ALERT)


func _foe_down() -> bool:
	if a.threat is HumanNPC:
		return (a.threat as HumanNPC).is_dead()
	if a.threat is Animal:
		return (a.threat as Animal).is_dead()
	return false


## Another beast it will not suffer near it: a predator of another kind (wolves and a cat, a bear and wolves)
## within its own fighting distance, alive and not already fleeing. Herbivores face predators down instead
## (_think_defensive).
func find_rival() -> Animal:
	var near := float(a.def.get("rival_range", 9.0))
	# a territorial beast (bear, lion, smilodon) will not suffer another predator it sees on its ground
	var ground := float(a.def.get("territory", 0.0)) * 4.0
	var best: Animal = null
	var best_d := maxf(near, float(a.def.get("sight", 30.0)) if ground > 0.0 else near)
	for o: Animal in a.get_tree().get_nodes_in_group("animal"):
		if o == a or o.is_dead() or o.species == a.species or not o.is_predator() or o.state == Animal.State.FLEE:
			continue
		var d := o.global_position.distance_to(a.global_position)
		var trespass := ground > 0.0 and o.global_position.distance_to(a.home) < ground
		if d > near and not trespass:
			continue
		if d < best_d and (d < 5.0 or a._line_of_sight(o.global_position + Vector3.UP * 0.6)):
			best = o
			best_d = d
	return best


## Squares up to a rival: it and its pack go for it, and the rival turns to fight (unless it is outmatched and
## runs: a lone wolf before a bear).
func challenge(rival: Animal) -> void:
	a.square_up(rival)
	pack_call(rival)
	if rival.state in [Animal.State.CHASE, Animal.State.ATTACK] and rival.threat == a:
		return
	var mine := HitPhysics.species_mass(a.species) * maxf(a._herd_members().size(), 1)
	var theirs := HitPhysics.species_mass(rival.species)
	if theirs * 3.0 < mine and rival.health < rival.max_health:
		rival.threat = a
		rival.last_known = a.global_position
		rival._set_state(Animal.State.FLEE)
	else:
		rival.square_up(a)
		rival.brain.pack_call(a)


func think(dt: float) -> void:
	ambient_voice(dt)
	# a threat freed since the last think (a carcass cleared, a raider gone) is no threat: every `is` / `as` on it would fail
	if not is_instance_valid(a.threat):  # (only is_instance_valid may touch it: even `!= null` casts)
		a.threat = null
	var foe := a.threat as Animal
	if foe and not foe.is_prey() and a.state in [Animal.State.CHASE, Animal.State.ATTACK]:
		engaged += dt
	elif a.state not in [Animal.State.CHASE, Animal.State.ATTACK]:
		engaged = 0.0
	var p := a._player()
	var stim := a.perceive_player(p) if p else 0.0
	if stim > 0.0:
		a.awareness = minf(a.awareness + stim * dt * 3.0, 1.0)
		a.last_known = p.global_position
		if not a.is_predator():
			a.mind.scare(stim * dt * 0.35)   # being watched by a person unsettles prey and herds
	else:
		a.awareness = maxf(a.awareness - 0.12 * dt, 0.0)
	a.mind.update(dt, a.state, a._speed > float(a.def.walk) * 1.6, not a.is_predator())
	if a.is_predator() and a.mind.hunger > 0.65:
		a.hungry = true
	if a.behavior.think(a, dt, p, stim):
		return
	if a.is_predator():
		think_predator(dt, p, stim)
	elif a.is_defensive():
		think_defensive(dt, p, stim)
	else:
		_think_prey(dt, p, stim)


func _think_prey(_dt: float, p: Node3D, stim: float) -> void:
	var d := p.global_position.distance_to(a.global_position) if p else INF
	match a.state:
		Animal.State.IDLE, Animal.State.GRAZE, Animal.State.WANDER, Animal.State.REST, Animal.State.DRINK:
			var person := _person_close(10.0)
			var hunter := a._predator_near()
			var scent := a._scented_predator() if hunter == null else null
			if hunter:
				a.mind.scare(0.5)
				a.mind.remember_danger(hunter.global_position, a._uptime)
				a._alarm_herd(hunter)
				a.threat = hunter
				a._set_state(Animal.State.FLEE)
			elif scent:
				# the wind brought a hunter it cannot see: head up, facing the smell, not yet running
				a.threat = scent
				a.last_known = a._scent_point(scent)
				a.awareness = maxf(a.awareness, 0.5)
				a.mind.scare(0.2)
				a._set_state(Animal.State.ALERT)
				_herd_alert(scent)
			elif a.awareness > a.mind.alert_threshold(0.5 if a.state == Animal.State.REST else 0.35, a._uptime):
				a.threat = p
				a._set_state(Animal.State.ALERT)
				_herd_alert(p)
			elif person:
				a.threat = person
				a._set_state(Animal.State.ALERT)
				_herd_alert(person)
			else:
				herd_routine()
		Animal.State.ALERT:
			var scent := a._scented_predator()
			if scent:
				a.awareness = maxf(a.awareness, 0.5)
				a.last_known = a._scent_point(scent)
			if a.threat is HumanNPC and is_instance_valid(a.threat) and a.threat.global_position.distance_to(a.global_position) < 8.0:
				a._alarm_herd(a.threat)
				a._set_state(Animal.State.FLEE)
			elif scent and a.state_time > 2.2 and scent.global_position.distance_to(a.global_position) < float(a.def.get("smell", 50.0)) * 0.5:
				# the smell stayed and got no weaker: there is a hunter out there
				a.threat = scent
				a.mind.remember_danger(scent.global_position, a._uptime)
				a._alarm_herd(scent)
				a._set_state(Animal.State.FLEE)
			elif a.awareness > a.mind.alert_threshold(0.85, a._uptime) or (d < 9.0 + 6.0 * a.mind.fear and stim > 0.25):
				a.mind.remember_danger(p.global_position, a._uptime)
				a._alarm_herd(p)
				a._set_state(Animal.State.FLEE)
			elif a.awareness < 0.15 and a.state_time > 4.0:
				a._set_state(Animal.State.GRAZE)
		Animal.State.FLEE:
			var hunter := a._predator_near()
			if hunter and hunter != a.threat and (a.threat == null or not is_instance_valid(a.threat)
					or hunter.global_position.distance_to(a.global_position) < a.threat.global_position.distance_to(a.global_position)):
				a.threat = hunter  # run from whatever is closest on our heels
			var far := a.threat == null or a.threat.global_position.distance_to(a.global_position) > 34.0
			if (far and a.state_time > 4.0) or a.state_time > 11.0:
				a._set_state(Animal.State.RECOVER)
		Animal.State.RECOVER:
			a._flee_dir = Vector3.ZERO
			var hunter := a._predator_near()
			if hunter:
				a._alarm_herd(hunter)
				a.threat = hunter
				a._set_state(Animal.State.FLEE)
			elif d < 11.0 and a.awareness > 0.5:
				a._set_state(Animal.State.FLEE)  # still on its heels: bolt again. A watcher further off gets a look, then grazes
			elif a.state_time > 7.0:
				a.home = a.global_position
				a._set_state(Animal.State.GRAZE)


## Calls now and then: herds while grazing, a wolf pack howling at night (one starts, the others join in).
func ambient_voice(dt: float) -> void:
	a._call_t -= dt
	if a._call_t > 0.0:
		return
	a._call_t = a.rng.randf_range(50.0, 140.0)
	if a.species == &"wolf":
		if a._is_night() and a.state in [Animal.State.PATROL, Animal.State.IDLE] and a.leader() == a:
			a.voice(&"howl", 30.0)
			for m: Animal in a._herd_members():
				if m != a:
					m.get_tree().create_timer(a.rng.randf_range(0.8, 3.0)).timeout.connect(func() -> void:
						if is_instance_valid(m) and not m.is_dead():
							m.voice(&"howl", 30.0))
	elif a.state in [Animal.State.GRAZE, Animal.State.WANDER, Animal.State.IDLE] and not a.is_predator():
		a.voice(&"call", 30.0)
	elif a.state == Animal.State.FEED:
		a.voice(&"eat", 3.0)


## Calm-time behaviour shared by prey and defensive herds: graze near the leader, look up now and then, go to
## water when thirsty (the leader decides, the herd follows), bed down at night and get up at dawn.
func herd_routine() -> void:
	var lead := a.leader()
	var near_lead := lead == a or a.global_position.distance_to(lead.global_position) < Animal.HERD_RADIUS
	if a._is_night():
		if a.state != Animal.State.REST and near_lead:
			a._set_state(Animal.State.REST)
		elif not near_lead and a.state != Animal.State.WANDER:
			a._set_state(Animal.State.WANDER)
		return
	if a.state == Animal.State.REST:
		a._set_state(Animal.State.GRAZE)
		return
	if lead == a and a.state != Animal.State.DRINK and a.mind.thirst > 0.7:
		var w := a._water_near()
		if w == Vector3.INF:
			a.mind.thirst = 0.3   # no water in reach: try again later
		else:
			_drink_at(w)
			for m: Animal in a._herd_members():
				if m != a and m.state in [Animal.State.IDLE, Animal.State.GRAZE, Animal.State.WANDER]:
					m.brain._drink_at(w + Vector3(a.rng.randf_range(-6, 6), 0, a.rng.randf_range(-6, 6)))
			return
	match a.state:
		Animal.State.DRINK:
			if a.state_time > 60.0 or (a._arrived(2.5) and a.mind.thirst < 0.05):
				a._set_state(Animal.State.GRAZE)
		Animal.State.GRAZE:
			if not near_lead:
				a._set_state(Animal.State.WANDER)
			elif a.state_time > a.rng.randf_range(6.0, 14.0):
				a._set_state(Animal.State.WANDER)
		Animal.State.IDLE:
			if a.state_time > 5.0:
				a._set_state(Animal.State.GRAZE)
		Animal.State.WANDER:
			if a._arrived(1.5) or a.state_time > 25.0:
				a._set_state(Animal.State.IDLE if a.rng.randf() < 0.4 else Animal.State.GRAZE)


func _drink_at(w: Vector3) -> void:
	a._set_state(Animal.State.DRINK)
	a._goal = w


## Herd mates look up at a threat one of them noticed (defensive herds turn to face it, prey get ready to run).
func _herd_alert(source: Node3D) -> void:
	for o: Animal in a._herd_members():
		if o != a and o.state in [Animal.State.IDLE, Animal.State.GRAZE, Animal.State.WANDER, Animal.State.REST, Animal.State.DRINK] \
				and o.global_position.distance_to(a.global_position) < 35.0:
			o.threat = source
			o.last_known = source.global_position if source else o.last_known
			o.awareness = maxf(o.awareness, 0.5)
			o._set_state(Animal.State.ALERT)


func think_predator(_dt: float, p: Node3D, stim: float) -> void:
	var d := p.global_position.distance_to(a.global_position) if p else INF
	var near_fire := a._fire_near(p.global_position if p else a.global_position)
	var may_engage := a._uptime >= a.calm_until
	if fighting_other(p) and a.state in [Animal.State.CHASE, Animal.State.ATTACK, Animal.State.THREAT]:
		_retarget()
		# Fighting a person or another beast: distances and fire are measured at them, not at the player.
		d = a.threat.global_position.distance_to(a.global_position)
		near_fire = a._fire_near(a.threat.global_position)
		if _foe_down():
			if a.threat is Animal and is_instance_valid(a.threat):
				a._carcass = a.threat as Animal   # the loser is eaten
				a._set_state(Animal.State.FEED)
			else:
				a.hungry = false
				a.calm_until = a._uptime + 90.0
				a._set_state(Animal.State.IDLE)
			return
		if _foe_out() and d > 6.0 and not (a.lion and a.lion.hunting()):
			_won()   # it ran and no one else is on it: let it go
			return
		if _not_worth_it():
			give_up()
			return
	if a.state == Animal.State.CHASE:
		if a._faceoff_t > 0.0 and d < 2.6:
			a._faceoff_t = 0.0   # the rival came on: no more sizing up
		a._waiting = a._herd_members().size() > 1 and not may_strike()
	match a.state:
		Animal.State.PATROL, Animal.State.IDLE:
			var rival := find_rival() if may_engage else null
			if rival:
				challenge(rival)
				return
			var prey := a._find_prey()
			var person := _find_person() if may_engage else null
			var carcass := a._find_carcass() if a.hungry else null
			var lead := a.leader()
			if a.hungry and prey:
				start_hunt(prey)
			elif carcass and _take_kill(carcass):
				return
			elif carcass:
				a._carcass = carcass
				a._set_state(Animal.State.FEED)
			elif a.hungry and a._scent_lead() != Vector3.INF:
				a.last_known = a._scent_lead()
				a._set_state(Animal.State.INVESTIGATE)
			elif person:
				a.threat = person
				a._set_state(Animal.State.CHASE)
			elif may_engage and a.awareness > 0.4:
				a._set_state(Animal.State.SUSPICIOUS)
			elif lead != a and a.global_position.distance_to(lead.global_position) > 25.0 and a.state == Animal.State.IDLE:
				a._goal = lead.global_position + Vector3(a.rng.randf_range(-6, 6), 0, a.rng.randf_range(-6, 6))
				a.state = Animal.State.PATROL  # keep the goal: walk back to the pack
				a.state_time = 0.0
			elif a.state == Animal.State.PATROL and (a.global_position.distance_to(a._goal) < 2.0 or a.state_time > 40.0):
				a._set_state(Animal.State.IDLE)
			elif a.state == Animal.State.IDLE and a.state_time > a.rng.randf_range(4.0, 9.0) and (a.hungry or a.mind.fatigue < 0.75):
				a._set_state(Animal.State.PATROL)   # a tired, fed predator lies up instead of roaming
		Animal.State.SUSPICIOUS:
			if a.awareness > 0.65:
				a._set_state(Animal.State.INVESTIGATE)
			elif a.awareness < 0.2 and a.state_time > 5.0:
				a._set_state(Animal.State.PATROL)
		Animal.State.INVESTIGATE:
			if stim > 0.35 and d < 22.0 and a._wants_to_attack(p) and not near_fire:
				a.threat = p
				pack_call(p)
				var only_territory := not a.hungry and not a._is_night() and a.health >= a.max_health
				if only_territory and d > 6.0:
					a._set_state(Animal.State.THREAT)   # a bear or a cat warns an intruder before it charges
				else:
					a._set_state(Animal.State.STALK if d > 14.0 else Animal.State.CHASE)
			elif a.global_position.distance_to(a.last_known) < 2.5 and a.hungry and a.state_time < 25.0 and stim < 0.2 \
					and a._scent_lead() != Vector3.INF:
				a.last_known = a._scent_lead()   # still on the scent: further upwind, not back to roaming
			elif a.global_position.distance_to(a.last_known) < 2.5 or a.state_time > 18.0:
				a._set_state(Animal.State.PATROL)
		Animal.State.STALK:
			if a.threat == null or not is_instance_valid(a.threat) or (a.threat is Animal and (a.threat as Animal).is_dead()):
				a._set_state(Animal.State.PATROL)
				return
			var dt := a.threat.global_position.distance_to(a.global_position)
			var sprint := float(a.def.get("pounce", 14.0))
			if a.threat is Animal:
				if dt < sprint or (a.threat as Animal).state in [Animal.State.ALERT, Animal.State.FLEE]:
					a._set_state(Animal.State.HUNT_PREY)
				elif dt > 70.0 or a.state_time > 45.0:
					a._set_state(Animal.State.PATROL)
			else:
				if a._fire_near(a.threat.global_position):
					a.calm_until = a._uptime + 30.0
					a._set_state(Animal.State.PATROL)
				elif dt < sprint * 0.85 or a.awareness > 0.95 and dt < sprint * 1.5:
					a._set_state(Animal.State.CHASE)
				elif dt > 50.0 or a.state_time > 40.0:
					a._set_state(Animal.State.PATROL)
		Animal.State.CHASE:
			if a.threat == null or not is_instance_valid(a.threat):
				a._set_state(Animal.State.PATROL)
			elif (a.state_time > float(a.def.give_up) and not _locked()) or d > 45.0 or (a.threat == p and p and p.get("dead") == true):
				a.calm_until = a._uptime + 60.0
				a._set_state(Animal.State.PATROL)
			elif near_fire and d < float(a.def.fire_fear):
				a.calm_until = a._uptime + 30.0
				a._set_state(Animal.State.FLEE)
			elif a.reach_dist(a.threat) <= minf(a.combat.max_reach(), a._engage_d) and a._attack_cd <= 0.0 and not a._waiting and a._regroup_t <= 0.0 and a._faceoff_t <= 0.0 and a.combat.ready_to_strike():
				a._set_state(Animal.State.ATTACK)
		Animal.State.ATTACK:
			if a._windup < 0.0 and a.state_time > float(a._attack.get("hold", 0.9)) and a.grip.on == null:
				if a.threat is Animal and is_instance_valid(a.threat) and (a.threat as Animal).is_prey():
					a._set_state(Animal.State.HUNT_PREY)
				else:
					a._set_state(Animal.State.CHASE if a.threat else Animal.State.PATROL)
		Animal.State.HUNT_PREY:
			var shared := AnimalPack.pack_prey(a)
			if shared and shared != a.threat and a.grip.on == null:
				a.threat = shared   # the pack runs down one animal together: the one its leader is on
			if a.threat == null or not is_instance_valid(a.threat) or a.state_time > 35.0:
				a._set_state(Animal.State.PATROL)
			elif a.threat is Animal and (a.threat as Animal).is_dead():
				a._carcass = a.threat
				a._set_state(Animal.State.FEED)
			elif a.reach_dist(a.threat) <= minf(a.combat.max_reach(), a._engage_d) and a._attack_cd <= 0.0 \
					and AnimalPack.role_of(a) != AnimalPack.Role.RECOVER:
				if a._anim and a._anim.has_animation("attack"):
					if a.combat.ready_to_strike():
						a._set_state(Animal.State.ATTACK)   # a real move on the prey: the leap, the snap, the go at the legs
				else:
					_bite(a.threat as Animal)
			elif a.awareness > 0.7 and may_engage and d < 15.0 and a._wants_to_attack(p):
				a.threat = p  # someone right next to the chase draws the attack
				a._set_state(Animal.State.CHASE)
		Animal.State.FEED:
			if a._carcass == null or not is_instance_valid(a._carcass) or a._carcass.butchered:
				a.hungry = false
				a._set_state(Animal.State.PATROL)
			elif a._uptime > a._feed_until:
				a.hungry = false
				a.mind.eat()
				a.calm_until = a._uptime + 60.0
				a._set_state(Animal.State.PATROL)
			elif p and stim > 0.15 and d < 12.0:
				# someone comes for the kill: fire drives it off, otherwise it guards the carcass
				if near_fire:
					a.calm_until = a._uptime + 30.0
					a._set_state(Animal.State.FLEE)
				else:
					a.threat = p
					a._set_state(Animal.State.CHASE if d < 5.0 else Animal.State.THREAT)
		Animal.State.THREAT:
			_think_threat(p, d, 5.5, 16.0, Animal.State.FEED if a._carcass and is_instance_valid(a._carcass) else Animal.State.PATROL)
		Animal.State.FLEE:
			if a.state_time > 14.0:
				a._set_state(Animal.State.RECOVER)
		Animal.State.RECOVER:
			if a.state_time > 10.0:
				a.home = a.global_position
				a._set_state(Animal.State.PATROL)


## Warning display (a growl, a stamp, the head low): charge if the intruder comes closer or stays, calm down
## and go back to `back_to` if it backs off.
func _think_threat(p: Node3D, d: float, close: float, leave: float, back_to: Animal.State) -> void:
	if p == null or p.get("dead") == true:
		a._set_state(back_to)
	elif a._fire_near(p.global_position) and d < float(a.def.get("fire_fear", 6.0)):
		a.calm_until = a._uptime + 30.0
		a._set_state(Animal.State.FLEE)
	elif d < close and a.state_time > 0.5:
		a.threat = p
		a.calm_until = 0.0
		a._set_state(Animal.State.CHASE)
	elif d > leave and a.state_time > 1.0:
		a._set_state(back_to)
	elif a.state_time > Animal.THREAT_TIME and d < close * 1.6:
		a.threat = p
		a._set_state(Animal.State.CHASE)
	elif a.state_time > Animal.THREAT_TIME * 2.5:
		a._set_state(back_to)


func start_hunt(prey: Animal) -> void:
	a.threat = prey
	a._set_state(Animal.State.STALK)
	pack_call(prey)


## Pack mates nearby join the hunt (or the fight).
func pack_call(target: Node3D) -> void:
	for m: Animal in a._herd_members():
		if m == a or m.global_position.distance_to(a.global_position) > 80.0:
			continue
		if m.state in [Animal.State.PATROL, Animal.State.IDLE, Animal.State.SUSPICIOUS, Animal.State.INVESTIGATE]:
			m.threat = target
			m.hungry = m.hungry or target is Animal
			m.last_known = target.global_position
			m._set_state(Animal.State.STALK)


## A bite on prey: real damage (it bleeds and runs), not an instant kill. A kill is the predator's.
func _bite(prey: Animal) -> void:
	a._attack_cd = float(a.def.get("attack_cooldown", 2.0)) * 0.8
	a._bite_anim_t = 0.45
	a.voice(&"attack", 0.8)
	var at := prey.global_position + Vector3.UP * float(prey.def.get("height", 1.0)) * 0.6
	prey.take_damage(float(a.def.get("damage", 10.0)) * 1.5 * a.attack_bonus, a, at)
	a.attack_bonus = 1.0
	if prey.is_dead() and prey.killed_by != &"player":
		prey.killed_by = a.species


func think_defensive(_dt: float, p: Node3D, stim: float) -> void:
	var d := p.global_position.distance_to(a.global_position) if p else INF
	var foe := p
	if fighting_other(p) and a.state in [Animal.State.CHASE, Animal.State.ATTACK, Animal.State.THREAT]:
		_retarget()
		foe = a.threat
		d = a.threat.global_position.distance_to(a.global_position)
		if _foe_down():
			a._set_state(Animal.State.RECOVER)
			return
		if _foe_out() and d > 6.0 and not (a.lion and a.lion.hunting()):
			_won()
			return
	if a.state == Animal.State.CHASE:
		if a._faceoff_t > 0.0 and d < 2.6:
			a._faceoff_t = 0.0   # the rival came on: no more sizing up
		a._waiting = a._herd_members().size() > 1 and not may_strike()
	var charge := float(a.def.get("charge_range", 8.0))
	var may_engage := a._uptime >= a.calm_until
	match a.state:
		Animal.State.IDLE, Animal.State.GRAZE, Animal.State.WANDER, Animal.State.REST, Animal.State.DRINK:
			var beast := a._predator_near() if may_engage and a.health > a.max_health * 0.5 else null
			if beast and beast.global_position.distance_to(a.global_position) < charge * 1.3:
				# a big herbivore does not run from a wolf or a cat: it turns on it
				a.threat = beast
				a._set_state(Animal.State.THREAT)
				_herd_alert(beast)
			elif a.awareness > a.mind.alert_threshold(0.5 if a.state == Animal.State.REST else 0.35, a._uptime):
				a.threat = p
				a._set_state(Animal.State.ALERT)
				_herd_alert(p)
			else:
				herd_routine()
		Animal.State.ALERT:
			var fire := a._fire_near(p.global_position if p else a.global_position)
			if a.mind.fear > 0.85 and a.health < a.max_health * 0.5:
				a.threat = p
				a._alarm_herd(p)   # badly hurt and frightened: the herd runs instead of standing its ground
				a._set_state(Animal.State.FLEE)
			elif may_engage and a.mind.wants_revenge(a._uptime) and d < charge * 2.0 and stim > 0.1 and not fire:
				a.threat = p
				a._set_state(Animal.State.CHASE)   # it remembers who hurt it: no warning this time
			elif may_engage and d < charge * 1.6 and stim > 0.1 and not fire:
				a.threat = p
				a._set_state(Animal.State.THREAT)
			elif a.awareness < 0.15 and a.state_time > 5.0:
				a._set_state(Animal.State.GRAZE)
		Animal.State.THREAT:
			_think_threat(foe, d, charge, charge * 2.2, Animal.State.ALERT)
		Animal.State.CHASE:
			if a.threat == null or not is_instance_valid(a.threat) or (a.threat == p and p and p.get("dead") == true):
				a._set_state(Animal.State.GRAZE)
			elif (a.state_time > float(a.def.get("give_up", 10.0)) and not _locked()) or d > charge * 3.0:
				a.calm_until = a._uptime + 45.0
				a._set_state(Animal.State.RECOVER)
			elif a._fire_near(a.threat.global_position if a.threat and is_instance_valid(a.threat) else a.global_position) and d < float(a.def.get("fire_fear", 6.0)):
				a.calm_until = a._uptime + 30.0
				a._set_state(Animal.State.FLEE)
			elif a.reach_dist(a.threat) <= minf(a.combat.max_reach(), a._engage_d) and a._attack_cd <= 0.0 and not a._waiting and a._faceoff_t <= 0.0 and a.combat.ready_to_strike():
				a._set_state(Animal.State.ATTACK)
		Animal.State.ATTACK:
			if a._windup < 0.0 and a.state_time > float(a._attack.get("hold", 1.2)):
				a._set_state(Animal.State.CHASE if a.threat else Animal.State.GRAZE)
		Animal.State.FLEE:
			if a.state_time > 10.0:
				a._set_state(Animal.State.RECOVER)
		Animal.State.RECOVER:
			if a.state_time > 12.0:
				a.home = a.global_position
				a._set_state(Animal.State.GRAZE)


## A tribesperson walking up close (prey animals don't let hunters stroll in).
func _person_close(radius: float) -> HumanNPC:
	for n: HumanNPC in a.get_tree().get_nodes_in_group("npc"):
		if not n.is_dead() and n.global_position.distance_to(a.global_position) < radius:
			return n
	return null


## A person worth attacking: wolves and cats on a hungry day or at night go for someone alone and away from
## the fire. Bears (territorial, not hunters) only answer people who come too close.
func _find_person() -> HumanNPC:
	var night: bool = a.world.day_night.is_night() if a.world else false
	var hunts := bool(a.def.get("hunts", true))
	var best: HumanNPC = null
	var best_d := float(a.def.sight) * (0.6 if night else 0.45)
	for n: HumanNPC in a.get_tree().get_nodes_in_group("npc"):
		if n.is_dead():
			continue
		var d := n.global_position.distance_to(a.global_position)
		var intruder := d < float(a.def.get("territory", 0.0))
		if d >= best_d or not (intruder or (hunts and (a.hungry or night))) or a._fire_near(n.global_position):
			continue
		var company := 0
		for m: HumanNPC in a.get_tree().get_nodes_in_group("npc"):
			if m != n and not m.is_dead() and m.armed and m.global_position.distance_to(n.global_position) < 8.0:
				company += 1
		if company >= 2 and a.max_health < 200.0 and not intruder:
			continue  # a wolf won't take on an armed group
		if a._line_of_sight(n.global_position + Vector3.UP):
			best = n
			best_d = d
	return best
