class_name AnimalCombat
extends RefCounted
## How one Animal fights (Animal.combat): which move it means to use (by its species' attacks, the situation and
## where each move's blow lands, measured from the clip — AnimalAnatomy.STRIKES), the run-in and the blow itself:
## live for Animal.STRIKE_WINDOW from the measured instant, landing only where teeth, a paw, horns or a hoof touch the
## body. Then what a landed blow does (pin, toss, cripple, combo, the grip — AnimalGrip), counters and dodges.
## The fight state (the move under way, its windup, lunge, cooldown) stays on the Animal, which its movement,
## animation and brain also read.

var a: Animal
var _wolf_jaw_local := Vector3.INF
var _wolf_jaw_previous := Vector3.INF
var _wolf_jaw_current := Vector3.INF


func _init(owner: Animal) -> void:
	a = owner


## m between a wolf's teeth and the body that still count as a bite. The snap closes 4 cm short of whoever stands
## at the wolf's chest (their bodies hold each other off), so a limit of 4 cm let it bite for nothing on uneven ground.
const TEETH_REACH := 0.1


## A point at the front of the lower jaw, transformed by the animated jaw bone.
## The imported jaw bone is its hinge; its origin alone is not the teeth.
func wolf_jaw_point() -> Vector3:
	var sk := a._skeleton()
	if sk == null:
		return Vector3.INF
	var jaw := sk.find_bone("jaw")
	var snout := sk.find_bone("snout")
	var head := sk.find_bone("head")
	if jaw < 0 or snout < 0 or head < 0:
		return Vector3.INF
	if _wolf_jaw_local == Vector3.INF:
		var j := sk.get_bone_global_rest(jaw)
		var s := sk.get_bone_global_rest(snout).origin
		var h := sk.get_bone_global_rest(head).origin
		# The lower incisors are just inside the jaw-weighted mesh (tip z=-0.747,
		# upper lip y=0.670). The snout axis alone runs above the lower teeth.
		var forward := (s - h).slide(Vector3.UP).normalized()
		_wolf_jaw_local = j.basis.inverse() * (forward * 0.23 - Vector3.UP * 0.045)
	return sk.global_transform * sk.get_bone_global_pose(jaw) * _wolf_jaw_local


## Leave a small margin inside the bite's 4 cm surface tolerance. Stopping
## 5 cm short (the generic lunge) can leave the teeth outside the target.
func approach_gap() -> float:
	return 0.015 if a.species == &"wolf" else 0.05


## Where the blow of `clip` lands if it struck now facing `f`, the move carrying it on up to `lunge` m to close the
## gap (the snout, paw or trunk, from the clip as measured).
func strike_landing(clip: String, f: Vector3, lunge: float, target: Node3D) -> Vector3:
	var e: Dictionary = AnimalAnatomy.STRIKES.get(a.species, {}).get(clip, {})
	var at: Vector3 = e.get("at", Vector3(0, float(a.def.get("height", 1.0)) * 0.6, -float(a.def.get("length", 1.2)) * 0.5))
	var right := f.cross(Vector3.UP)
	var p := a.global_position + right * at.x + Vector3.UP * at.y + f * (-at.z)
	if lunge > 0.0 and target:
		p += f * clampf(AnimalAnatomy.contact_gap(p, target) - approach_gap(), 0.0, lunge)
	return p


## How far the blow of `clip` would be from touching `target` (<= 0: it touches), struck facing `f` with up to
## `lunge` m of travel: its leading part, or any part of the limb it strikes with (AnimalAnatomy.LIMBS).
func strike_gap(clip: String, f: Vector3, lunge: float, target: Node3D, moved := Vector3.ZERO) -> float:
	var tip := strike_landing(clip, f, lunge, target) + moved
	var g := AnimalAnatomy.contact_gap(tip, target)
	var e: Dictionary = AnimalAnatomy.STRIKES.get(a.species, {}).get(clip, {})
	var right := f.cross(Vector3.UP)
	for q: Vector3 in e.get("along", []):
		var d: Vector3 = q - e.at
		g = minf(g, AnimalAnatomy.contact_gap(tip + right * d.x + Vector3.UP * d.y - f * d.z, target) - AnimalAnatomy.LIMB_THICK)
	return g


## The same for the blow under way, from where its striking limb is now.
func live_gap(target: Node3D, moved := Vector3.ZERO) -> float:
	var g := AnimalAnatomy.contact_gap(strike_point() + moved, target)
	for b: String in AnimalAnatomy.LIMBS.get(a.species, {}).get(String(a._attack.get("clip", "")), []):
		var p := a.part_pos(b)
		if p != Vector3.INF:
			g = minf(g, AnimalAnatomy.contact_gap(p + moved, target) - AnimalAnatomy.LIMB_THICK)
	return g


## Would a step in bring the blow under way nearer to `target`? Not when the limb already reaches over and past it.
func step_helps(target: Node3D) -> bool:
	if not AnimalAnatomy.LIMBS.get(a.species, {}).has(String(a._attack.get("clip", ""))):
		return true
	var step := AnimalAnatomy.facing_of(a) * 0.1
	if a._windup > 0.0:
		var clip := String(a._attack.clip)
		var f := AnimalAnatomy.facing_of(a)
		return strike_gap(clip, f, 0.0, target, step) < strike_gap(clip, f, 0.0, target)
	return live_gap(target, step) < live_gap(target)


## A blow is coming (`by` started `clip`, landing in `windup` s). A wolf or a cat that sees it would land on it may
## spring aside just before — a short hop, not a teleport, and not again straight after.
func see_strike(by: Animal, windup: float, clip: String = "") -> void:
	if a.lion:
		a.lion.see_strike(by, windup, clip)
		return
	var agile := float(a.fight.get("dodge", 0.0))
	if a.stamina.winded():
		return   # too spent to spring aside
	if agile <= 0.0 or a.is_dead() or a._stagger_t > 0.0 or a._dodge_in >= 0.0 or windup < 0.3 \
			or (a.state == Animal.State.ATTACK and a._windup >= 0.0) or a._uptime < a._dodge_ready:
		return
	if clip != "" and by.combat.strike_gap(clip, AnimalAnatomy.facing_of(by), 0.0, a) > 0.4:
		return   # it would miss anyway: no need
	var heavier := HitPhysics.species_mass(by.species) / HitPhysics.species_mass(a.species)
	if a.rng.randf() < agile * (0.08 + 0.17 * clampf((heavier - 0.8) / 4.0, 0.0, 1.0)):
		a._dodge_in = maxf(windup - 0.2, 0.05)
		a._dodge_from = by
		a._dodge_ready = a._uptime + 3.0


## The weight behind a strike (N·s): the animal's own mass coming in at a lunge's speed, so a bear's swat throws a
## wolf aside and a wolf's bite barely rocks a bear (HitPhysics turns it into a shove by the victim's mass).
func strike_momentum() -> float:
	# its weight behind the blow, and its speed: a charge or a running leap hits harder than a blow from a stand
	return HitPhysics.species_mass(a.species) * (1.6 + 0.25 * maxf(a._speed, 0.0)) * float(a._attack.get("damage", 1.0))


## Spent or hurt, it fights slower and softer: × on the time between blows, × on their force.
func _fatigue_cooldown() -> float:
	var spent := 1.0 - clampf(a.stamina.fraction() / 0.5, 0.0, 1.0)
	return 1.0 + 0.9 * spent + (0.3 if a.health < a.max_health * 0.5 else 0.0)


func _fatigue_damage() -> float:
	return lerpf(0.7, 1.0, clampf(a.stamina.fraction() / AnimalStamina.TIRED, 0.0, 1.0))


## How much it wants move `m` right now (its weight, bent by the situation).
func _move_weight(m: Dictionary) -> float:
	var w := float(m.get("weight", 1.0))
	match String(m.get("when", "")):
		"down":
			w *= 6.0 if foe_is_down() else 0.15
		"flank":
			w *= 3.0 if at_flank() else 0.5
		"far":
			var d := a.reach_dist(a.threat) if a.threat and is_instance_valid(a.threat) else 0.0
			w *= 3.0 if d > 3.0 else 0.4
	if a._combo_left > 0:
		w *= 5.0 if m.get("combo", false) else 0.3
	return w


## Its foe is off its feet (pinned, tossed, staggered): time for the maul.
func foe_is_down() -> bool:
	if a.threat is Animal and is_instance_valid(a.threat):
		return (a.threat as Animal)._pinned_t > 0.0 or (a.threat as Animal)._air > 0.05
	if a.threat is HumanNPC and is_instance_valid(a.threat):
		return (a.threat as HumanNPC)._stagger_t > 0.3
	return false


## It stands at its foe's side or behind it (out of the line of its head).
func at_flank() -> bool:
	if a.threat == null or not is_instance_valid(a.threat):
		return false
	var from := a.global_position - a.threat.global_position
	from.y = 0.0
	return from.length() > 0.01 and AnimalAnatomy.facing_of(a.threat).dot(from.normalized()) < 0.25


## What a landed blow does beyond the damage: pin, toss, cripple, and whether it chains straight into the next.
func on_landed(victim: Node3D) -> void:
	if not is_instance_valid(victim) or victim.call("is_dead"):
		a._combo_left = 0
		return
	# Paired wolf holds and takedowns are not yet animated or validated.
	if a.species == &"wolf":
		return
	var mine := HitPhysics.species_mass(a.species)
	var theirs := HitPhysics.species_mass((victim as Animal).species) if victim is Animal else HitPhysics.HUMAN_MASS
	var pin := float(a._attack.get("pin", 0.0))
	if a.grip._can_mount(victim):
		pin = 0.0   # it lands on the back instead: the animal goes down under it, not at once
	if pin > 0.0 and theirs < mine * 1.3 and victim.has_method("knock_down"):
		victim.call("knock_down", pin * clampf(mine / theirs, 0.6, 1.4), a)
		a._attack_cd = minf(a._attack_cd, 0.3)   # and straight onto it
		a._backstep_in = -1.0
		a._backstep_t = 0.0
		a._engage_d = minf(a._engage_d, 1.6)
	var toss := float(a._attack.get("toss", 0.0))
	if toss > 0.0 and theirs < mine * 0.6 and victim.has_method("toss"):
		victim.call("toss", toss * clampf(1.0 - theirs / mine, 0.35, 1.0))
	var cripple := float(a._attack.get("cripple", 0.0))
	if cripple > 0.0 and victim is Animal:
		(victim as Animal)._limp_t = maxf((victim as Animal)._limp_t, cripple)
	if a._combo_left > 0:
		a._combo_left -= 1
	elif a.rng.randf() < float(a.fight.get("combo", 0.0)):
		a._combo_left = int(a.fight.get("combo_len", 1))
	if a._combo_left > 0:
		a._attack_cd = minf(a._attack_cd, 0.12)   # the next blow follows at once, no stepping back
		a._backstep_in = -1.0
		a._backstep_t = 0.0


## A blow from `source` at its side or back: a bear or a bull may wheel round on it at once.
func counter(source: Node3D) -> void:
	var p := float(a.fight.get("counter", 0.0))
	if p <= 0.0 or a.is_dead() or source == null or not is_instance_valid(source) or source.is_in_group("player") \
			or a._stagger_t > 0.0 or a.state != Animal.State.CHASE or (a.state == Animal.State.ATTACK and a._windup >= 0.0):
		return
	if source.global_position.distance_to(a.global_position) > max_reach() + 0.5 or a.rng.randf() > p:
		return
	a.threat = source
	a._faceoff_t = 0.0
	a._attack_cd = 0.0
	a._set_state(Animal.State.ATTACK)


## Its moves (the species' list, or its one plain attack), each complete with the defaults.
func moves() -> Array[Dictionary]:
	var base := {"clip": "attack", "windup": float(a.def.get("attack_windup", 0.5)), "damage": 1.0,
		"range": float(a.def.get("attack_range", 1.8)), "arc": 0.4}
	var list: Array = a.def.get("attacks", [])
	if list.is_empty():
		list = [base]
	var out: Array[Dictionary] = []
	for m: Dictionary in list:
		if a._anim == null or a._anim.has_animation(String(m.clip)):
			out.append(base.merged(m, true))
	return out


## How close (reach_dist) it must be for move `m`'s blow to land: where its striking part is when the blow lands
## (measured from the clip), plus the lunge that carries it in.
func move_reach(m: Dictionary) -> float:
	var e: Dictionary = AnimalAnatomy.STRIKES.get(a.species, {}).get(String(m.clip), {})
	var fwd := -float((e.at as Vector3).z) if e.has("at") else float(m.get("range", a.def.get("attack_range", 1.8))) - 0.3
	var lunge := float((m.lunge as Array)[2]) if m.has("lunge") else 0.0
	return fwd + lunge + 0.3


## Situation, beyond where the blow lands: what the move is for (see _move_weight), whether it beats a blow
## already coming, the side the foe is on, the foe's size, and not the same move every time.
func _situation(m: Dictionary) -> float:
	var w := _move_weight(m)
	if a.species == &"wolf" and String(m.clip) == "x/running_bite":
		# This clip is built over the run cycle, so never choose it from a standstill.
		if a._speed < float(a.def.get("walk", 1.7)) * 1.5:
			return 0.0
		w *= 3.0
	var foe := a.threat as Animal
	if foe and is_instance_valid(foe) and foe.state == Animal.State.ATTACK and foe._windup > 0.0 and foe.threat == a:
		# it is winding up at us: a quick blow gets in first, a slow one walks into it
		w *= 2.5 if float(m.windup) < foe._windup - 0.05 else 0.5
	var e: Dictionary = AnimalAnatomy.STRIKES.get(a.species, {}).get(String(m.clip), {})
	var side := float((e.at as Vector3).x) if e.has("at") else 0.0
	if a.threat and is_instance_valid(a.threat):
		var to := a.near_spot(a.threat) - a.global_position
		to.y = 0.0
		var f := AnimalAnatomy.facing_of(a)
		var across := f.cross(Vector3.UP).dot(to.normalized()) if to.length() > 0.05 else 0.0   # + right, - left
		if absf(across) > 0.45:
			# the foe is off to one side: a hook or a swipe that way, not a bite at the air in front
			w *= 2.5 if absf(side) > 0.15 and signf(side) == signf(across) else 0.6
		elif absf(side) > 0.25:
			w *= 0.6   # straight ahead: the bite or the ram, not a sideways swipe
	if m.has("lunge") and float((m.lunge as Array)[2]) > 1.5 and (a.stamina.winded() or a.health < a.max_health * 0.5):
		w *= 0.3   # spent or hurt: no long leaps, the short blows it still has in it
	if foe and is_instance_valid(foe):
		var ratio := HitPhysics.species_mass(foe.species) / HitPhysics.species_mass(a.species)
		if ratio > 2.5 and m.has("lunge") and float((m.lunge as Array)[2]) > 1.5:
			w *= 0.4   # no leaping onto a mammoth's back: it goes for the legs and the flanks
	if String(m.clip) == a._last_clip:
		w *= 0.5
	if a.lion:
		w = a.lion.weigh(m, w)
	return w


## The move to strike with now, if one fits: each move's blow is placed where it would land (aimed at the foe's
## nearest part, the lunge closing what it can), and only those that would meet the body are taken, drawn by their
## situation. Empty when none would reach.
func _choose_move() -> Dictionary:
	if a.threat == null or not is_instance_valid(a.threat):
		return {}
	var aim := a.near_spot(a.threat) - a.global_position
	aim.y = 0.0
	aim = aim.normalized() if aim.length() > 0.05 else AnimalAnatomy.facing_of(a)
	var pool: Array[Dictionary] = []
	var scores: Array[float] = []
	var total := 0.0
	for m in moves():
		var lunge := float((m.lunge as Array)[2]) if m.has("lunge") else 0.0
		if lunge > 1.0 and not _leap_clear(aim, move_reach(m)):
			if OS.get_environment("SHOT_" + "TRACE") != "":
				print("BLOCKED leap ", a.species, " ", m.clip)
			continue   # a rock, a trunk or a bank in the way: no leap or charge through it
		var gap := strike_gap(String(m.clip), aim, lunge, a.threat)
		var fit := 1.0
		if gap > Animal.STRIKE_TOL:
			fit = exp(-pow((gap - Animal.STRIKE_TOL) / 0.25, 2.0))
		elif gap < -0.8:
			fit = 0.4   # too close for it: the blow would end inside the body
		if fit < 0.5:
			continue
		var s := fit * _situation(m)
		if s <= 0.0:
			continue   # ruled out by the situation (a zero weight must not win the draw by coming first)
		pool.append(m)
		scores.append(s)
		total += s
	if pool.is_empty():
		return {}
	var pick := a.rng.randf() * total
	for i in pool.size():
		pick -= scores[i]
		if pick <= 0.0:
			return pool[i]
	return pool[-1]


## Plans its next move by the situation and returns the distance (reach_dist) to close to for it, so a wolf
## sometimes leaps from out of reach, sometimes slips in close to snap or go for the legs.
func pick_engage() -> float:
	var pool := moves()
	var total := 0.0
	for m in pool:
		total += _situation(m)
	var pick := a.rng.randf() * total
	for m in pool:
		pick -= _situation(m)
		if pick <= 0.0:
			return move_reach(m) - 0.15
	return move_reach(pool[-1]) - 0.15 if not pool.is_empty() else float(a.def.get("attack_range", 1.8))


## In reach and a move fits: it picks it and goes in. If none fits yet it closes a little more.
func ready_to_strike() -> bool:
	if a.species == &"wolf" and a._wolf_reaction_t > 0.0:
		return false
	a._queued = _choose_move()
	if a._queued.is_empty():
		a._engage_d = maxf(a._engage_d - 0.25, 0.5)
		return false
	return true


## The live position of the part its current blow leads with (the clip's teeth, paw, trunk or horns).
func strike_point() -> Vector3:
	if a.species == &"wolf":
		return wolf_jaw_point()
	var e: Dictionary = AnimalAnatomy.STRIKES.get(a.species, {}).get(String(a._attack.get("clip", "")), {})
	var p := a.part_pos(String(e.get("bone", "")))
	return p if p != Vector3.INF else a.nose()


func update(delta: float) -> void:
	if a.species == &"wolf":
		_wolf_jaw_previous = _wolf_jaw_current
		_wolf_jaw_current = wolf_jaw_point()
	if a.lion and a.lion.drives(delta):
		return   # the lion runs its leap, rearing, holds and dodges itself (LionFighter)
	if a.state != Animal.State.ATTACK:
		a._windup = -1.0
		return
	if a._windup < 0.0 and a.state_time < 0.05:
		a._attack = pick_attack()
		a._windup = float(a._attack.windup)
		a._lunge = {}
		if a._attack.has("lunge") and a.threat and is_instance_valid(a.threat):
			# [start s, end s, max metres, side degrees]: it travels so that the part it strikes with (where the clip
			# will have it when the blow lands) arrives on the body's surface — never past it, never into it
			var spec: Array = a._attack.lunge
			var part := AnimalAnatomy.target_point(a.threat, String(a._attack.get("target", "")))
			var aim := (part if part != Vector3.INF else a.near_spot(a.threat)) - a.global_position
			aim.y = 0.0
			aim = aim.normalized() if aim.length() > 0.05 else AnimalAnatomy.facing_of(a)
			var side := float(spec[3]) if spec.size() > 3 else 0.0
			if part == Vector3.INF and a.threat is Animal and side == 0.0 and AnimalAnatomy.facing_of(a.threat).dot(-aim) > 0.6:
				# head on: it goes past the face for the neck and shoulder (two cats meeting skull to skull read as one)
				side = a.rng.randf_range(18.0, 28.0) * (1.0 if a.rng.randf() < 0.5 else -1.0)
				aim = aim.rotated(Vector3.UP, deg_to_rad(side))
			var gap := AnimalAnatomy.contact_gap(strike_landing(String(a._attack.clip), aim, 0.0, null), a.threat) - approach_gap()
			var dist := clampf(gap, 0.0, float(spec[2]))
			if dist > 0.05:
				a._lunge = {"start": float(spec[0]), "end": float(spec[1]), "side": side,
					"speed": dist / maxf(float(spec[1]) - float(spec[0]), 0.05)}
		a._cur_anim = ""  # the same move twice in a row starts over
		a._play(String(a._attack.clip), false)
		a.voice(&"attack", 0.8)
		a.tally.strikes += 1
		a.stamina.on_strike(float(a._attack.get("damage", 1.0)))
		if a.threat is Animal and is_instance_valid(a.threat):
			(a.threat as Animal).combat.see_strike(a, a._windup, String(a._attack.clip))
	if a._windup >= 0.0:
		a._windup -= delta
		if a._windup > 0.0 and a._windup < 0.32 and _out_of_reach():
			# the foe got away (behind it, or out of reach) before the blow: it does not strike at the air — it
			# breaks off the move and squares up again
			a._windup = -1.0
			a._lunge = {}
			a._attack_cd = 0.25
			a.tally.strikes -= 1
			a._set_state(Animal.State.CHASE if not (a.threat is Animal and (a.threat as Animal).is_prey()) else Animal.State.HUNT_PREY)
			return
		if a._windup < 0.0:
			a._attack_cd = float(a.def.get("attack_cooldown", 2.0)) * float(a._attack.get("cooldown", 1.0)) * _fatigue_cooldown()
			if a.stamina.winded() and a.threat is Animal and not (a.threat as Animal).is_prey():
				# spent: it draws off to get its breath (a wolf or a cat out to the ring, a bear or a bull stands)
				if a.circles():
					a._regroup_t = maxf(a._regroup_t, a.rng.randf_range(1.5, 3.0))
				else:
					a._attack_cd += 1.0
			if a.circles() and not (a.threat is Animal and (a.threat as Animal).is_prey()):
				# bite and pull back out of reach once the clip has landed (wolves and cats never stand in the swing;
				# not from running prey: it stays on its heels)
				var clip_len := a._anim.get_animation(String(a._attack.clip)).length if a._anim and a._anim.has_animation(String(a._attack.clip)) else 0.6
				a._backstep_in = clampf((clip_len - float(a._attack.windup)) * 0.45, 0.08, 0.35)
				a._engage_d = pick_engage()
				if a.rng.randf() < 0.5:
					a._orbit = -a._orbit  # and come round the other way next time
			var reach := float(a._attack.range) + 0.5
			var arc := float(a._attack.arc)
			var damage := float(a.def.get("damage", 10.0)) * float(a._attack.damage) * a.attack_bonus * _fatigue_damage()
			a.attack_bonus = 1.0
			var p := a._player()
			if a.species == &"wolf" and p and a.threat == p:
				# The player must pass the same animated-jaw contact check as other targets.
				a._live_t = Animal.STRIKE_WINDOW
				a._live_on = p
				a._live_dmg = damage
				a._live_hit = []
			elif p and a.threat == p and p.global_position.distance_to(a.global_position) <= reach:
				var dir := (p.global_position - a.global_position).normalized()
				if (-a.global_transform.basis.z).dot(dir) > arc and p.has_method("take_hit"):
					a.tally.landed += 1
					p.take_hit(damage, a.species, float(a._attack.get("bleed", a.def.get("bleed_chance", 0.0))), a.global_position, a)
				else:
					_left_open()  # swung and missed: it stays in front of you
			elif p and a.threat == p:
				_left_open()
			elif (a.threat is HumanNPC or a.threat is Animal) and is_instance_valid(a.threat):
				# the blow is live for a moment: it lands if the teeth, a paw or the horns pass through the body while
				# the clip carries them on (a bear's swat comes down onto a wolf after the paw's highest point)
				a._live_t = Animal.STRIKE_WINDOW
				a._live_on = a.threat
				a._live_dmg = damage
				a._live_hit = []
				if a.circles():
					a._backstep_in = maxf(a._backstep_in, Animal.STRIKE_WINDOW + 0.02)
	if a._live_t > 0.0:
		_live_blow(delta)


## A committed blow that missed the player: it stays planted in front of them, long enough for one overhead.
func _left_open() -> void:
	a._attack_cd = maxf(a._attack_cd, 1.55)
	a._open_t = 1.35
	a._backstep_in = 0.0
	a._backstep_t = 0.0


## Its blow cannot land now: the foe is behind it, or further than the strike carries even with what is left of
## its lunge (the player is judged by the old reach and arc).
func _out_of_reach() -> bool:
	var t := a.threat
	if t == null or not is_instance_valid(t) or t == a._player():
		return false
	var to := t.global_position - a.global_position
	to.y = 0.0
	if to.length() > 0.05 and AnimalAnatomy.facing_of(a).dot(to.normalized()) < 0.75 \
			and AnimalAnatomy.contact_gap(strike_point(), t) > Animal.STRIKE_TOL:
		return true   # well off to one side or behind it, and not already under its teeth or horns
	var left := 0.0
	if not a._lunge.is_empty():
		left = float(a._lunge.speed) * maxf(float(a._lunge.end) - maxf(a.state_time, float(a._lunge.start)), 0.0)
	var gap := strike_gap(String(a._attack.get("clip", "")), AnimalAnatomy.facing_of(a), left, t)
	return gap > 1.0


## A blow in its live moment (see STRIKE_WINDOW): each frame, does it touch the foe (and, for a sweep, anyone beside)?
func _live_blow(delta: float) -> void:
	a._live_t -= delta
	var last := a._live_t <= 0.0
	var main := a._live_on
	if a.state != Animal.State.ATTACK or a._stagger_t > 0.0 or main == null or not is_instance_valid(main):
		a._live_t = 0.0
		a._combo_left = 0
		return
	if a.species == &"wolf" and main == a._player():
		var mouth := touching(main)
		if mouth != Vector3.INF and clear_line(chest(), mouth) and main.has_method("take_hit"):
			a.tally.landed += 1
			Sfx.play_animal(a.species, &"bite", mouth)
			main.take_hit(a._live_dmg, a.species, float(a._attack.get("bleed", a.def.get("bleed_chance", 0.0))), a.global_position, a)
			a._live_t = 0.0
		elif last:
			_left_open()  # the jaws closed on air
		return
	if not main in a._live_hit and strike_body(main, a._live_dmg, 0.0, 0.0, last):
		a._live_hit.append(main)
		on_landed(main)
		if a.species == &"wolf" and a.has_meta("wolf_test_session"):
			var session := a.get_meta("wolf_test_session") as Node
			if is_instance_valid(session) and session.has_method("duel_contact"):
				session.call("duel_contact", a, main)
		if a.species != &"wolf":
			a.grip.take(main)
		if not a._attack.get("sweep", false):
			a._live_t = 0.0
			return
	if a._attack.get("sweep", false):
		# a trunk or a slam takes everyone it passes through, not just the one it aimed at
		for n: Node3D in foes_around(float(a._attack.range) + 2.0):
			if not n in a._live_hit and strike_body(n, a._live_dmg * 0.7, 0.0, 0.0, false):
				a._live_hit.append(n)
	if last:
		a._live_t = 0.0
		if a._live_hit.is_empty():
			a._combo_left = 0


## Lands this blow on `n` (a person or a beast) if the part it leads with — the teeth, the paw, the trunk, the horns,
## where the clip has them at this instant — touches `n`'s body. A blow that meets air does nothing. (`_reach`,
## `_arc`: unused, kept for callers.)
func strike_body(n: Node3D, damage: float, _reach: float = 0.0, _arc: float = 0.0, report := true) -> bool:
	if not is_instance_valid(n) or n.call("is_dead"):
		return false
	var at := touching(n)
	if at != Vector3.INF and not clear_line(chest(), at):
		at = Vector3.INF   # it touches only through a rock or a trunk: nothing lands
		if OS.get_environment("SHOT_" + "TRACE") != "":
			print("BLOCKED blow ", a.species, " ", a._attack.get("clip", ""))
	if at == Vector3.INF:
		at = strike_point()
		if report and OS.get_environment("SHOT_" + "TRACE") != "":
			var to_n := n.global_position - a.global_position
			print("MISS %s %s gap=%.2f cc=%.2f ang=%.0f bone=%s at_local=%s" % [a.species, a._attack.get("clip", ""), AnimalAnatomy.contact_gap(at, n),
				Vector2(to_n.x, to_n.z).length(), rad_to_deg(AnimalAnatomy.facing_of(a).signed_angle_to(Vector3(to_n.x, 0, to_n.z), Vector3.UP)),
				AnimalAnatomy.STRIKES.get(a.species, {}).get(String(a._attack.get("clip", "")), {}).get("bone", "?"), a.global_transform.affine_inverse() * at])
		return false
	var to := n.global_position - a.global_position
	to.y = 0.0
	to = to.normalized() if to.length() > 0.01 else AnimalAnatomy.facing_of(a)
	a.tally.landed += 1
	# teeth go in, or a paw, horns or hooves land: the sound where it lands
	var lead := String(AnimalAnatomy.STRIKES.get(a.species, {}).get(String(a._attack.get("clip", "")), {}).get("bone", ""))
	var bite := a.is_predator() and lead in ["snout4", "snout", "jaw", "head"]
	Sfx.play_animal(a.species, &"bite" if bite else &"strike", at)
	if n is HumanNPC:
		(n as HumanNPC).take_damage(damage, a, at)
		if is_instance_valid(n) and not a._attack.has("grip"):
			(n as HumanNPC).hit_impulse(strike_momentum(), to)
		return true
	var other := n as Animal
	if not other.is_prey():
		# beast on beast: an exchange of blows, never one swat ending it
		damage = minf(damage * Animal.BEAST_DAMAGE, other.max_health * Animal.BEAST_HIT_CAP)
	elif a._attack.has("grip") and String(a._attack.get("target", "")) == "neck":
		# a bite at the throat does not kill outright: it takes hold, and the hold (and the weight on it) brings the
		# animal down — at most ~55 % of its life in the first bite, even counted as a blow to the head (×2.2)
		damage = minf(damage, other.max_health * 0.55 / 2.2)
	other.take_damage(damage, a, at)
	if is_instance_valid(other):
		if not a._attack.has("grip"):   # a bite that takes hold drags the body, it does not shove it away
			other.hit_impulse(strike_momentum(), to)
		if other.is_dead() and other.killed_by != &"player":
			other.killed_by = a.species
	return true


## Where its blow touches `n` (the part the move leads with first, else any other striking part: the other paw,
## the jaw, a hoof), INF if nothing does.
func touching(n: Node3D) -> Vector3:
	if a.lion:
		return a.lion.touching(n)   # its paw, jaw and chest hit spheres, swept
	# A small sphere at the animated lower teeth; no paw or static nose fallback.
	if a.species == &"wolf":
		var mouth := wolf_jaw_point()
		if mouth != Vector3.INF:
			# Sample the actual jaw trajectory between physics ticks to avoid tunnelling through a thin surface.
			if a.state == Animal.State.ATTACK and _wolf_jaw_previous != Vector3.INF:
				var travel := _wolf_jaw_previous.distance_to(mouth)
				if travel < 0.5:
					var steps := clampi(ceili(travel / 0.025), 1, 20)
					for i in steps:
						var point := _wolf_jaw_previous.lerp(mouth, float(i) / float(steps))
						var swept_gap := AnimalAnatomy.contact_gap(point, n)
						if swept_gap >= -0.06 and swept_gap <= TEETH_REACH:
							return point
			var gap := AnimalAnatomy.contact_gap(mouth, n)
			if gap >= -0.06 and gap <= TEETH_REACH:
				return mouth
		return Vector3.INF
	var lead := strike_point()
	if AnimalAnatomy.contact_gap(lead, n) <= Animal.STRIKE_TOL:
		return lead
	var limb: Array = AnimalAnatomy.LIMBS.get(a.species, {}).get(String(a._attack.get("clip", "")), [])
	for b: String in limb + AnimalAnatomy.STRIKE_PARTS:
		var p := a.part_pos(b)
		if p != Vector3.INF and AnimalAnatomy.contact_gap(p, n) <= Animal.STRIKE_TOL + (AnimalAnatomy.LIMB_THICK if b in limb else 0.0):
			return p
	return Vector3.INF


## Those fighting it within `r` m: beasts set on it, people whose foe it is.
func foes_around(r: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n: Node in a.get_tree().get_nodes_in_group("animal"):
		var o := n as Animal
		if o and o != a and not o.is_dead() and o.threat == a and o.global_position.distance_to(a.global_position) < r:
			out.append(o)
	for n: Node in a.get_tree().get_nodes_in_group("npc"):
		var h := n as HumanNPC
		if h and not h.is_dead() and h.foe == a and h.global_position.distance_to(a.global_position) < r:
			out.append(h)
	return out


## How close it has to be to start an attack: the longest reach among its moves, as measured from the clips (a wolf
## can leap from further than it can bite).
func max_reach() -> float:
	var r := 0.0
	for m in moves():
		r = maxf(r, move_reach(m))
	return r if r > 0.0 else float(a.def.get("attack_range", 1.8))


## The move it strikes with: the one it chose because it fits where the foe is now (_ready_to_strike), else the
## best fit there is. Moves in data/animals.json "attacks": {clip, windup (seconds to the blow), damage (× damage),
## arc, weight, cooldown (× attack_cooldown), bleed, lunge [start, end, max m, side deg] (carries it in, up to the
## body), hold (seconds before it may break off), when/combo/pin/toss/cripple/sweep (fight styles)}. Where each one
## reaches is measured from its clip (AnimalAnatomy.STRIKES), not written by hand.
func pick_attack() -> Dictionary:
	var m := a._queued
	a._queued = {}
	if m.is_empty():
		m = _choose_move()
	if m.is_empty():
		var all := moves()
		m = all[a.rng.randi() % all.size()] if not all.is_empty() else {"clip": "attack", "windup": float(a.def.get("attack_windup", 0.5)),
			"damage": 1.0, "range": float(a.def.get("attack_range", 1.8)), "arc": 0.4}
	a._last_clip = String(m.clip)
	return m


# ---------------------------------------------------------------- what is in the way

## Its chest: where its body sends a blow or a leap from.
func chest() -> Vector3:
	return a.global_position + Vector3.UP * float(a.def.get("height", 1.0)) * 0.6


## Is the straight way from `from` to `to` open — no rock, trunk or wall between? The ground does not block (a blow
## at the legs on a slope grazes it), and nor do other animals (they are on their own layer).
func clear_line(from: Vector3, to: Vector3) -> bool:
	if not a.is_inside_tree():
		return true
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [a.get_rid()]
	var hit := a.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or (hit.collider is Node and (hit.collider as Node).is_in_group("terrain"))


## Can it leap or charge `dist` m along `aim`: open the whole way at chest height, and no climb it cannot make in
## one bound (a bank, a rock shelf)?
func _leap_clear(aim: Vector3, dist: float) -> bool:
	var from := chest()
	var to := from + aim * dist
	if not clear_line(from, to):
		return false
	if a.world:
		var rise := a.world.height_at(to.x, to.z) - a.world.height_at(from.x, from.z)
		if rise > float(a.def.get("height", 1.0)) * 1.2:
			return false
	return true
