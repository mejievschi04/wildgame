class_name FirstNight
extends Node
## One evening at player_camp, from 18:00 through sunrise on day 2.
## The same evening is the campaign's opening: its three signal fires across the river.
## The night is won at 05:30, when day is 2 and is_night() is false, the player is alive, and the canopy he built is up.
## The campaign's own shelters do not count. Midnight is still night, so it is not the win.
## The player's death loses the night. Hunger at zero is not death.


## Two hours before sunset. Night, and the wolf, begin after 20:30.
const START_HOUR := DayNight.SUNSET - 2.0


var _session: GameSession
var _needs: FirstNightNeeds
var _camp: FirstNightCamp
var _wolf: FirstNightWolf
var _won := false
var _lost := false
var _dawn_judged := false


static func start(session: GameSession) -> FirstNight:
	var night := FirstNight.new()
	night.name = "FirstNight"
	night._open(session)
	return night


## A save made before the sunrise of day 2 goes on with the same night: its wolf, its lists and its dawn.
static func resume(session: GameSession, saved: Dictionary) -> FirstNight:
	var clock := session.world.day_night
	if clock.day > 2 or (clock.day == 2 and not (clock.is_night() and clock.time_hours < 12.0)):
		return null
	var night := start(session)
	night._lost = bool(saved.get("lost", false))
	return night


func to_dict() -> Dictionary:
	return {"lost": _lost}


func won() -> bool:
	return _won


func lost() -> bool:
	return _lost


## Until the sunrise of day 2, a FirstNight on this node's session hides every recipe and piece outside the evening kit.
## Won, lost or slept through, the lists open at that sunrise and stay open.
static func limits_lists(from: Node) -> bool:
	var night := find_from(from)
	return night != null and not night.is_over()


## The first night is behind him: its dawn was judged, or the clock is past it.
func is_over() -> bool:
	if _won or _dawn_judged:
		return true
	if _session == null or not is_instance_valid(_session) or _session.world == null:
		return false
	var clock := _session.world.day_night
	if clock == null or clock.day < 2:
		return false
	return clock.day > 2 or clock.time_hours > DayNight.SUNRISE or not clock.is_night()


static func find_from(from: Node) -> FirstNight:
	var n := from
	while n != null:
		var hit := n.get_node_or_null("FirstNight") as FirstNight
		if hit != null:
			return hit
		n = n.get_parent()
	return null


func _open(session: GameSession) -> void:
	_session = session
	_needs = FirstNightNeeds.new()
	_camp = FirstNightCamp.new()
	_wolf = FirstNightWolf.new()
	if session == null:
		return
	if session.player != null:
		_needs.bind(session.player)
		if not session.player.died.is_connected(_on_died):
			session.player.died.connect(_on_died)
	if session.world != null:
		_wolf.bind(session.world)
		var clock := session.world.day_night
		if clock != null and not clock.new_day.is_connected(_on_new_day):
			clock.new_day.connect(_on_new_day)
	if not Events.player_died.is_connected(_on_died):
		Events.player_died.connect(_on_died)
	session.add_child(self)


func _process(_delta: float) -> void:
	if _wolf != null:
		_wolf.tick()
	_consider_sunrise()


func _on_new_day(_day: int) -> void:
	_consider_sunrise()


## Sunrise on day 2 is the first moment is_night() is false. The night is judged once then.
func _consider_sunrise() -> void:
	if _won or _dawn_judged:
		return
	if _session == null or not is_instance_valid(_session) or _session.world == null:
		return
	var clock := _session.world.day_night
	if clock == null or clock.day != 2:
		return
	if clock.is_night():
		return
	_dawn_judged = true
	if not _lost and _alive_for_dawn() and _shelter_stands():
		_won = true
		_announce_win()


## Hunger is read with the dawn. An empty meter leaves the player alive, so it does not decide the night.
func _alive_for_dawn() -> bool:
	if _needs == null:
		return false
	var starving := _needs.hungry()
	var living := _needs.alive()
	if starving:
		return living
	return living


## The shelter is a canopy Atek placed. The campaign's hideout and later shelters are not this night's win.
func _shelter_stands() -> bool:
	if _camp == null or _session == null or _session.world == null:
		return false
	if not _camp.has_shelter(_session.world):
		return false
	return _player_canopy(_session.world)


func _player_canopy(world: ForestWorld) -> bool:
	if world.structures_root == null:
		return false
	for node: Node in world.structures_root.get_children():
		var piece := node as BuildingPiece
		if piece == null or not piece.built or piece.piece_id != &"canopy":
			continue
		if ForestWorld.is_player_structure(piece.structure_id):
			return true
	return false


func _announce_win() -> void:
	if _session == null or not is_instance_valid(_session) or _session.world == null:
		return
	_session.world.add_journal("JOURNAL_FIRST_NIGHT")
	Events.toast(Loc.t("JOURNAL_FIRST_NIGHT"), &"good")


func _on_died(_cause: StringName) -> void:
	_lost = true
