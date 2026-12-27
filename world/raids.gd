class_name Raids
extends Node
## Night raids (in the manner of The Forest): most nights a war party of a rival tribe comes for the player, and
## now and then one comes by day (at most one a day, at a random hour between 9 and 17, smaller, without torches,
## and it stays until the fight is decided or night falls).
##
##   approach  2-5 armed raiders set out ~130 m away, from their tribe's side of the map, the leader with a burning
##             torch (its light through the trees is the first sign), and track the player down.
##   stalk     at ~45 m (or once they see the player) they spread out on an arc 20-30 m away, each behind a
##             tree trunk when one is near, and watch; they shift position, and one now and then makes a mock
##             charge: runs in to a few metres, stops, and backs off.
##   attack    after a while, or as soon as the player comes close or hurts one of them, all of them fight
##             (HumanNPC combat: attack tokens, slots around the player, spear throws). A badly hurt raider
##             runs, catches their breath and comes back to the stalk (hit and run).
##   withdraw  when half of them are down, at dawn, or after a long fight they run back the way they came
##             and are gone once out of sight.
##
## Who raids: armed tribes with a territorial or wary temper that dislike the player (stance hostile, or wary
## for territorial ones). Better relations stop the raids. Raiders are transient: they are not saved (only the
## plan is: which night and day were drawn, and the hours), and a raid that is due while the player sleeps wakes them with the raiders close by.

const SPAWN_DIST := 130.0
const SPAWN_DIST_ASLEEP := 85.0
const STALK_AT := 45.0
const STALK_RING := Vector2(20.0, 30.0)
const STALK_TIME := Vector2(18.0, 34.0)
const NEAR_TRIGGER := 10.0  # the player walking up to a stalker starts the fight
const MAX_TIME := 330.0
const GONE_DIST := 115.0
const SETTLEMENT_CLEAR := 220.0  # (x0.3 past a town's radius) no raid on a player inside a town
const RAID_START := 22.5
const RAID_END := 3.5
## Now and then a war party comes by day too: at most one a day, at a random hour, smaller odds than at night.
const DAY_START := 9.0
const DAY_END := 17.0
const DAY_CHANCE_MAX := 0.5

var world: ForestWorld
var enabled := true
var party: Array[HumanNPC] = []
var faction: StringName = &""
var phase := &""  # "", approach, stalk, attack, withdraw
var wake_player := false  # set when a raid arrives during the player's sleep (Player.sleep_at stops)
var _group: TribeGroup
var _origin := Vector3.ZERO  # where they came from (and run back to)
var _phase_t := 0.0
var _total_t := 0.0
var _stalk_for := 25.0
var _shift_t := 0.0
var _feint_t := 0.0
var _track_t := 0.0
var _plan_night := -1  # the in-game day whose night is planned
var _plan_hour := -1.0  # hour of tonight's raid (-1 = none tonight)
var _plan_day := -1  # the in-game day whose daylight raid is planned
var _day_hour := -1.0  # hour of today's daylight raid (-1 = none today)
var by_day := false  # the current raid came by daylight: no torch, and it does not end at dawn
var _scarred := false
## Their voices: calls answered across the forest as they close in, chatter while they circle, war cries.
var _voice_t := 0.0
var _said: Array = []  # [seconds left, raider, sound, range, volume]
var _called_out := false
## Their nerve: the man with the torch leads them; losing him, or two men in quick succession, or coming on the
## player's effigies (Effigy) can turn the party back before the fight is decided.
var leader: HumanNPC
var _leader_mourned := false
var _deaths: Array[float] = []  # _total_t of each death
var _seen_dead := 0
var broke := &""  # why they turned back early: "", effigy, leader, losses
const LEADER_BREAK := 0.6
const QUICK_LOSSES := 15.0  # two men down within this many seconds breaks a party of three or more
var _count := 0
var _tick := 0.0
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("time_sim")
	rng.seed = hash(ForestWorld.SEED) ^ 0x5a1d


func active() -> bool:
	return phase != &""


## Tribes that would raid the player tonight, with a weight (hostile ones far more often).
func raiders() -> Dictionary:
	var out := {}
	var fs := world.factions
	if fs == null:
		return out
	for f: StringName in fs.defs.keys():
		var d: Dictionary = fs.def_of(f)
		if not bool(d.get("armed", false)) or d.get("variants", []).is_empty() or _site(f) == Vector2.INF:
			continue
		var stance := fs.stance(f)
		var temper := str(d.get("temper", "wary"))
		if stance == &"hostile":
			out[f] = 3.0
		elif stance == &"wary" and temper == "territorial":
			out[f] = 1.0
	return out


## Where a tribe lives: its field camp or its regional base.
func _site(f: StringName) -> Vector2:
	var d := world.factions.def_of(f)
	if d.has("camp"):
		return Camps.site(d)
	for id: String in Camps.REGIONAL_BASES:
		var faction_of := StringName(id)
		if faction_of == f:
			return Camps.site(Camps.REGIONAL_BASES[id])
	return Vector2.INF


func _hour() -> float:
	return world.day_night.time_hours if world and world.day_night else 12.0


func _pressure_day() -> int:
	return world.day_night.day if world != null and world.day_night != null else 1


func _night_key() -> int:
	# The night of day N runs from its evening into the small hours of day N+1.
	var day := world.day_night.day
	return day - 1 if _hour() < 12.0 else day


## Decides once per night whether and when a war party comes.
## No war party until the player has a fire of their own and a roof. The valley stays quiet through the first days.
func _camp_ready() -> bool:
	return world != null and world.days_done.has("fire") and world.days_done.has("shelter")


## The lit fire the player laid, if they are still near it. That light is what a night party walks toward.
func _player_fire() -> Vector3:
	var pp := _player_pos()
	var best := Vector3.INF
	var best_d := 90.0 * 90.0
	for f: Campfire in get_tree().get_nodes_in_group("campfire"):
		if not f.is_lit() or f.eternal or not ForestWorld.is_player_structure(f.structure_id):
			continue
		var d := f.global_position.distance_squared_to(pp)
		if d < best_d:
			best_d = d
			best = f.global_position
	return best


func _approach_target() -> Vector3:
	var fire := _player_fire()
	if fire != Vector3.INF:
		return fire
	return _player_pos()


func _plan() -> void:
	var key := _night_key()
	if key == _plan_night:
		return
	if not _camp_ready():
		return
	_plan_night = key
	_plan_hour = -1.0
	var who := raiders()
	if who.is_empty():
		return
	var hostile := who.values().count(3.0)
	var chance := clampf(0.35 + 0.12 * key + 0.15 * hostile, 0.0, 0.9) * _calm()
	if rng.randf() > chance:
		return
	_plan_hour = DayPressure.raid_hour(_pressure_day(), rng.randf(), RAID_END)


## Their camp by the river wood is burnt out: fewer of them come this way.
func _calm() -> float:
	return 0.6 if world.story and world.story.done_quest("smoke") else 1.0


## Decides once per day whether a war party comes by daylight, and at what hour.
func _plan_daylight() -> void:
	var day := world.day_night.day
	if day == _plan_day:
		return
	if not _camp_ready():
		return
	_plan_day = day
	_day_hour = -1.0
	var who := raiders()
	if who.is_empty():
		return
	var hostile := who.values().count(3.0)
	if rng.randf() > clampf(0.12 + 0.07 * day + 0.1 * hostile, 0.0, DAY_CHANCE_MAX) * _calm():
		return
	_day_hour = DayPressure.day_raid_hour(_pressure_day(), rng.randf(), DAY_START, DAY_END)


func _due_daylight(hour: float) -> bool:
	return _day_hour >= 0.0 and hour >= _day_hour and hour < DAY_END + 1.5


## Starts whichever raid is due now (night or day). Returns true if one set out.
func _launch_due(dist: float) -> bool:
	if world.story and world.story.leads():
		return false  # the opening has its own night (Story)
	_plan()
	_plan_daylight()
	var h := _hour()
	var night := _due(h)
	var daylight := not night and _due_daylight(h)
	if not (night or daylight) or not _player_ok():
		return false
	if night:
		_plan_hour = -1.0
	else:
		_day_hour = -1.0
	return not start(_pick_faction(), -1, dist).is_empty()


func _due(hour: float) -> bool:
	if _plan_hour < 0.0:
		return false
	# The night wraps over midnight: compare on a clock that starts at noon.
	var now := fposmod(hour - 12.0, 24.0)
	var at := fposmod(_plan_hour - 12.0, 24.0)
	return now >= at and now < fposmod(RAID_END + 1.5 - 12.0, 24.0)


func _player_ok() -> bool:
	var p := world.player as Node3D
	if p == null or p.get("dead") == true:
		return false
	var at := Vector2(p.global_position.x, p.global_position.z)
	for id: String in Camps.REGIONAL_BASES:  # inside a town its guards are the danger, not a war party
		var town := Camps.site(Camps.REGIONAL_BASES[id])
		if town.distance_to(at) < Camps.Layout.radius(id) + SETTLEMENT_CLEAR * 0.3:
			return false
	return world.cave_at(p.global_position) == null if world.has_method("cave_at") else true


func _process(delta: float) -> void:
	if world == null or not is_instance_valid(world.player):
		return
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.25
	_update(0.25)


func _update(dt: float) -> void:
	if not active():
		for c in get_children():  # fallen raiders stay where they fell until the player is far away
			if c is HumanNPC and c.global_position.distance_to((world.player as Node3D).global_position) > 180.0:
				_leave_body(c as HumanNPC)
				c.queue_free()
		if not enabled:
			return
		_launch_due(DayPressure.raid_distance(_pressure_day(), false))
		return
	_total_t += dt
	_phase_t += dt
	_direct(dt)
	_voices(dt)


func _pick_faction() -> StringName:
	var who := raiders()
	var total := 0.0
	for w: float in who.values():
		total += w
	var r := rng.randf() * total
	for f: StringName in who.keys():
		r -= float(who[f])
		if r <= 0.0:
			return f
	return who.keys()[0] if not who.is_empty() else &""


## Sends a war party of `f` for the player now (size <= 0: by the day). Returns the raiders.
func start(f: StringName, size := -1, dist := SPAWN_DIST) -> Array[HumanNPC]:
	if f == &"" or active():
		return party
	var p := world.player as Node3D
	var defs := world.factions.def_of(f)
	var day := world.day_night.day if world.day_night else 1
	var size_was_default := size <= 0
	if size <= 0:
		size = clampi(2 + day / 2 + (1 if world.factions.stance(f) == &"hostile" else 0), 2, 5)
	var site := _site(f)
	var toward := Vector2(site.x - p.global_position.x, site.y - p.global_position.z).normalized()
	if toward == Vector2.ZERO:
		toward = Vector2.RIGHT
	var center := Vector3.INF
	for attempt in 16:
		var a := toward.rotated(rng.randf_range(-0.6, 0.6) + (attempt / 2) * 0.4 * (1 if attempt % 2 else -1))
		var c := p.global_position + Vector3(a.x, 0.0, a.y) * dist
		if world.habitat_ok_for_people(world.ground_point(c.x, c.z)):
			center = world.ground_point(c.x, c.z)
			break
	if center == Vector3.INF:
		return party
	faction = f
	_origin = center
	_scarred = false
	_total_t = 0.0
	by_day = _hour() >= 5.5 and _hour() < 21.0
	if size_was_default and by_day:
		size = maxi(2, size - 1)  # by day a smaller band, out in the open
	_count += 1
	_group = TribeGroup.new("raid_%d" % _count, f, center, center)
	var variants: Array = defs.get("variants", ["M1"])
	party.clear()
	for i in size:
		var a := TAU * i / size + rng.randf() * 0.5
		var pos := world.ground_point(center.x + cos(a) * 2.5, center.z + sin(a) * 2.5) + Vector3.UP * 0.1
		var n := HumanNPC.new()
		n.setup("raider_%d_%d" % [_count, i], f, str(variants[i % variants.size()]), world.factions, world,
			center, pos, rng.randi())
		n.armed = true
		n.group = _group
		n.raider = true
		_group.members.append(n)
		add_child(n)
		n.look_at(Vector3(p.global_position.x, n.global_position.y, p.global_position.z), Vector3.UP, true)
		if i == 0 and not by_day:
			n.carry_torch()
		if i == 0:
			leader = n
		party.append(n)
	_leader_mourned = false
	_deaths.clear()
	_seen_dead = 0
	broke = &""
	_set_phase(&"approach")
	if _player_fire() != Vector3.INF:
		Events.notify.emit(Loc.t("MSG_RAID_FIRE"), &"danger")
	return party


func _set_phase(p: StringName) -> void:
	phase = p
	_phase_t = 0.0
	match p:
		&"approach":
			_track_t = 0.0
			_voice_t = rng.randf_range(2.0, 5.0)
			for n in _alive():
				n.raid_order(&"approach", _approach_target())
		&"stalk":
			_voice_t = rng.randf_range(0.5, 2.0)
			var stalk := DayPressure.stalk_span(_pressure_day())
			_stalk_for = rng.randf_range(stalk.x, stalk.y)
			_shift_t = rng.randf_range(7.0, 11.0)
			_feint_t = rng.randf_range(5.0, 9.0)
			_assign_stalk_spots()
			_caption("CAPTION_RAID_STALK")
		&"attack":
			var i := 0
			for n in _alive():
				n.raid_order(&"attack", _player_pos())
				say(n, &"raid_cry", 130.0, i * 0.35 + rng.randf_range(0.0, 0.3), 2.0)
				i += 1
			_voice_t = rng.randf_range(5.0, 8.0)
			_caption("CAPTION_RAID_ATTACK")
			_scar_the_camp(_player_pos())
		&"withdraw":
			if world.player.get("dead") != true and (party.size() > _alive().size() or broke == &"effigy"):
				world.mark_day("raid")  # they came, some of them fell, and the camp still stands
			if not _alive().is_empty():
				say(_alive()[0], &"raid_call", 160.0, 0.4)
			var away := _origin - _player_pos()
			away.y = 0.0
			var back := _player_pos() + away.normalized() * (GONE_DIST + 60.0)
			for n in _alive():
				n.raid_order(&"withdraw", back)


func _alive() -> Array[HumanNPC]:
	var out: Array[HumanNPC] = []
	for n in party:
		if is_instance_valid(n) and not n.is_dead():
			out.append(n)
	return out


func _player_pos() -> Vector3:
	return (world.player as Node3D).global_position


func _caption(key: String) -> void:
	if bool(Settings.get_value("accessibility", "subtitles")):
		Sfx.caption.emit(Loc.t(key))


func _direct(dt: float) -> void:
	var alive := _alive()
	var p := world.player as Node3D
	var pp := p.global_position
	if phase == &"withdraw":
		for n in alive:
			if n.global_position.distance_to(pp) > GONE_DIST:
				party.erase(n)
				n.queue_free()
		if _alive().is_empty() or _phase_t > 90.0:
			_end()
		return
	if _nerve():
		return
	var down := party.size() - alive.size()
	for n in alive:
		if n.health < n.max_health * 0.4:
			down += 1
	# A night party leaves at dawn; a daylight one at nightfall (the next night has its own).
	var light := _hour() >= 5.5 and _hour() < 21.0
	var over := light != by_day
	if alive.is_empty() or down * 2 >= party.size() or over or _total_t > MAX_TIME or p.get("dead") == true:
		_set_phase(&"withdraw")
		return
	match phase:
		&"approach":
			_track_t -= dt
			var goal := _approach_target()
			if _track_t <= 0.0:
				_track_t = 3.0
				for n in alive:
					n.raid_order(&"approach", goal)
			var fire := _player_fire()
			if fire != Vector3.INF:
				for n in alive:
					if n.global_position.distance_to(fire) < 16.0:
						_scar_the_camp(fire)
						break
			for n in alive:
				if _effigy_near(n.global_position, 25.0, true):
					_break(&"effigy")  # they walked right up to a burning one
					return
			for n in alive:
				if n.global_position.distance_to(pp) < STALK_AT or n.awareness > 0.6 or n.state == HumanNPC.State.COMBAT:
					if _effigy_dread():
						return
					_set_phase(&"stalk")
					return
		&"stalk":
			for n in alive:
				if n.global_position.distance_to(pp) < NEAR_TRIGGER or n.state == HumanNPC.State.COMBAT:
					_set_phase(&"attack")
					return
			if _phase_t > _stalk_for:
				_set_phase(&"attack")
				return
			_shift_t -= dt
			if _shift_t <= 0.0:
				_shift_t = rng.randf_range(7.0, 11.0)
				_assign_stalk_spots()
			_feint_t -= dt
			if _feint_t <= 0.0:
				_feint_t = rng.randf_range(7.0, 12.0)
				var n: HumanNPC = alive[rng.randi() % alive.size()]
				if n.raid_mode == &"stalk":
					var to := (n.global_position - pp)
					to.y = 0.0
					n.raid_order(&"feint", pp + to.normalized() * rng.randf_range(5.0, 7.0))
					say(n, &"raid_cry", 100.0, 0.1, 1.0)
		&"attack":
			for n in alive:
				if n.raid_mode != &"attack":
					n.raid_order(&"attack", pp)


## Effigies of the player's within `radius` of `at` (only burning ones if `lit`).
func _effigy_near(at: Vector3, radius: float, lit: bool) -> int:
	var n := 0
	for e: Node in get_tree().get_nodes_in_group("effigy"):
		if e is Effigy and not e.is_queued_for_deletion() and (e as Effigy).global_position.distance_to(at) < radius:
			if not lit or (e as Effigy).is_burning():
				n += 1
	return n


## On closing in: a burning effigy by the camp turns them back outright; each cold one may (25 % apiece, at most
## 60 %), and if they come on regardless they hang back longer before they rush in.
func _effigy_dread() -> bool:
	var pp := _player_pos()
	if _effigy_near(pp, Effigy.DREAD_RADIUS, true) > 0:
		_break(&"effigy")
		return true
	var cold := _effigy_near(pp, Effigy.DREAD_RADIUS, false)
	if cold > 0 and rng.randf() < minf(0.25 * cold, 0.6):
		_break(&"effigy")
		return true
	return false


## Deaths in the party: the leader falling, or two men going down close together, may break them.
func _nerve() -> bool:
	var dead := party.size() - _alive().size()
	while _seen_dead < dead:
		_seen_dead += 1
		_deaths.append(_total_t)
	if phase not in [&"stalk", &"attack"]:
		return false
	if leader and (not is_instance_valid(leader) or leader.is_dead()) and not _leader_mourned:
		_leader_mourned = true
		if not _alive().is_empty() and rng.randf() < LEADER_BREAK:
			_break(&"leader")
			return true
		for n in _alive():  # or they come on in a fury
			say(n, &"raid_cry", 120.0, rng.randf_range(0.0, 0.6), 2.0)
		if phase == &"stalk":
			_set_phase(&"attack")
		return false
	if party.size() >= 3 and _deaths.size() >= 2 and _deaths[-1] - _deaths[-2] < QUICK_LOSSES and broke == &"":
		_break(&"losses")
		return true
	return false


func _break(why: StringName) -> void:
	broke = why
	var alive := _alive()
	for i in alive.size():
		say(alive[i], &"raid_scream" if why == &"effigy" else &"raid_call", 140.0, i * 0.3)
	_caption("CAPTION_RAID_BREAK_%s" % String(why).to_upper())
	_set_phase(&"withdraw")


## Queues a raider's sound `delay` seconds from now (heard up to `range` metres).
func say(n: HumanNPC, sound: StringName, range: float, delay := 0.0, volume := 0.0) -> void:
	_said.append([delay, n, sound, range, volume])


func _voices(dt: float) -> void:
	for i in range(_said.size() - 1, -1, -1):
		var s: Array = _said[i]
		s[0] = float(s[0]) - dt
		if float(s[0]) > 0.0:
			continue
		_said.remove_at(i)
		var n: HumanNPC = s[1]
		if is_instance_valid(n) and not n.is_dead():
			Sfx.play_voice(s[2], n.global_position + Vector3.UP * 1.6, float(s[3]), float(s[4]), party.find(n))
	var alive := _alive()
	if alive.is_empty() or phase == &"withdraw":
		return
	_voice_t -= dt
	if _voice_t > 0.0:
		return
	var pp := _player_pos()
	var n: HumanNPC = alive[rng.randi() % alive.size()]
	match phase:
		&"approach":
			# far off, one calls and another answers: the first the player hears of them (by day, only close in)
			var d := n.global_position.distance_to(pp)
			_voice_t = rng.randf_range(8.0, 15.0)
			if d > (90.0 if by_day else 160.0):
				return
			say(n, &"raid_call", 180.0)
			if alive.size() > 1:
				say(alive[(alive.find(n) + 1) % alive.size()], &"raid_call", 180.0, rng.randf_range(0.9, 1.8))
			if not _called_out:
				_called_out = true
				_caption("CAPTION_RAID_CALL")
		&"stalk":
			_voice_t = rng.randf_range(3.5, 7.0)
			say(n, &"raid_chatter" if rng.randf() < 0.65 else &"raid_call", 80.0)
		&"attack":
			_voice_t = rng.randf_range(5.0, 9.0)
			say(n, &"raid_cry" if rng.randf() < 0.6 else &"raid_chatter", 110.0, 0.0, 1.0)


## Spots on an arc around the player, on their side, each behind a tree trunk where one is close.
func _assign_stalk_spots() -> void:
	var alive := _alive()
	if alive.is_empty():
		return
	var pp := _player_pos()
	var mid := Vector3.ZERO
	for n in alive:
		mid += n.global_position
	mid /= alive.size()
	var base := atan2(mid.x - pp.x, mid.z - pp.z)
	var spread := deg_to_rad(40.0 + 25.0 * alive.size())
	var trees := _trunks_near(pp, STALK_RING.y + 12.0)
	for i in alive.size():
		var t := 0.5 if alive.size() == 1 else float(i) / (alive.size() - 1)
		var a := base + (t - 0.5) * spread + rng.randf_range(-0.15, 0.15)
		var r := rng.randf_range(STALK_RING.x, STALK_RING.y)
		var spot := pp + Vector3(sin(a), 0.0, cos(a)) * r
		var best_d := 7.0
		for tr: Vector3 in trees:
			var d := Vector2(tr.x - spot.x, tr.z - spot.z).length()
			var tr_r := Vector2(tr.x - pp.x, tr.z - pp.z).length()
			if d < best_d and tr_r > STALK_RING.x - 4.0:
				best_d = d
				var behind := Vector3(tr.x - pp.x, 0.0, tr.z - pp.z).normalized()
				spot = tr + behind * 1.1  # the trunk between them and the player
		alive[i].raid_order(&"stalk", world.ground_point(spot.x, spot.z))


func _trunks_near(at: Vector3, radius: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for n in get_tree().get_nodes_in_group("resource_node"):
		if n is TreeNode and (n as TreeNode).stage == TreeNode.Stage.STANDING:
			var q := (n as Node3D).global_position
			if absf(q.x - at.x) < radius and absf(q.z - at.z) < radius:
				out.append(q)
	return out


## One player-built piece near the fight or the fire comes away damaged, so the morning has something to mend.
func _scar_the_camp(at: Vector3) -> void:
	if _scarred or world == null:
		return
	for p: BuildingPiece in world.pieces_near(at, 14.0):
		if not p.built or p.health <= 0.0 or not ForestWorld.is_player_structure(p.structure_id):
			continue
		if p.piece_class() == "trap" or p.piece_id == &"defensive_spikes":
			continue
		p.damage(minf(p.max_health * 0.4, 80.0))
		_scarred = true
		Events.notify.emit(Loc.t("MSG_CAMP_SCAR"), &"danger")
		return


## A raider who fell by the player's camp does not just vanish when the player walks off: he stays lying there
## (a saved BodyBundle) and rots until he is burned.
func _leave_body(n: HumanNPC) -> void:
	if not n.is_dead() or n.is_queued_for_deletion():
		return
	var home := world.player_home()
	if home == Vector3.INF or n.global_position.distance_to(home) > 45.0:
		return
	var b := world.spawn_structure(&"body", Transform3D(Basis(Vector3.UP, n.rotation.y), n.global_position),
		{"rot": n.rot, "faction": String(n.faction), "look": n.lying_look()})
	if b:
		b.set("looted", n.looted)


## The player came to elsewhere after a death: the war party has what it came for and is gone.
func call_off() -> void:
	if active():
		_end()


func _end() -> void:
	for n in party:
		if is_instance_valid(n) and not n.is_dead():
			n.queue_free()
	party.clear()
	phase = &""
	faction = &""
	_scarred = false
	_said.clear()
	_called_out = false
	leader = null


func save_state() -> Dictionary:
	return {"night": _plan_night, "night_hour": _plan_hour, "day": _plan_day, "day_hour": _day_hour}


## Call after the clock is restored. A save without a plan leaves the night or day already under way quiet.
func load_state(d: Dictionary) -> void:
	call_off()
	wake_player = false
	if d.is_empty():
		var h := _hour()
		var night_ahead := h >= 12.0 and h < DayPressure.raid_start_hour(_pressure_day())
		_plan_night = -1 if night_ahead else _night_key()
		_plan_day = -1 if h < DAY_START else world.day_night.day
		_plan_hour = -1.0
		_day_hour = -1.0
		return
	_plan_night = int(d.get("night", -1))
	_plan_hour = float(d.get("night_hour", -1.0))
	_plan_day = int(d.get("day", -1))
	_day_hour = float(d.get("day_hour", -1.0))


## Time skip (sleep): a raid due in this span arrives now, close, and wakes the player.
func simulate(seconds: float) -> void:
	if not enabled or active() or world == null or world.day_night == null:
		return
	if _launch_due(DayPressure.raid_distance(_pressure_day(), true)):
		wake_player = true
