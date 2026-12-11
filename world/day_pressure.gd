class_name DayPressure
extends RefCounted
## How hard the wilds are on a given in-game day.
## Day 1 is the opening, and every count below matches the world as it ships.
## From day 2 the valley tightens. Day 10 is the hard day. Three further steps
## spread across the twenty days after that, and day 30 holds: a long stay keeps changing
## until then, and then the wilds stay at their hardest.
##
## Steps: day 1 = 0, day 2 = 1, day 5 = 4, day 10 = 9, day 30 = 12.

const HARD_DAY := 10
const LAST_DAY := 30

const _EASY_KIND := {
	&"bush": true,
	&"mushroom": true,
	&"herbs": true,
	&"wild_carrot": true,
	&"wild_grain": true,
	&"hazel": true,
}
const _EASY_ITEM := {
	&"berries": true,
	&"mushroom": true,
	&"herb": true,
	&"wild_carrot": true,
	&"grain": true,
	&"hazelnuts": true,
}


static func steps(day: int) -> int:
	var d := clampi(maxi(day, 1), 1, LAST_DAY)
	if d <= HARD_DAY:
		return d - 1
	return 9 + int(float(d - HARD_DAY) * 3.0 / float(LAST_DAY - HARD_DAY))


## One step past midnight. Animals already in the valley take the new day's nerve.
## Fresh spawns read the day themselves.
static func enter(clock: Node) -> void:
	if clock == null:
		return
	var day := int(clock.get("day"))
	var world := clock.get_parent()
	if world == null:
		return
	var wildlife: Variant = world.get("wildlife")
	if wildlife == null or not (wildlife as Object).has_method("living"):
		return
	for a in (wildlife as Object).call("living"):
		if is_instance_valid(a) and (a as Object).get("mind") != null:
			embolden(a, day)


static func embolden(animal: Object, day: int) -> void:
	if animal == null or not is_instance_valid(animal):
		return
	var mind: Object = animal.get("mind")
	if mind == null:
		return
	if not animal.has_meta(&"pressure_bold"):
		animal.set_meta(&"pressure_bold", mind.get("bold"))
		animal.set_meta(&"pressure_aggressive", mind.get("aggressive"))
	mind.set("bold", clampf(float(animal.get_meta(&"pressure_bold")) + bold_add(day), 0.0, 1.0))
	mind.set("aggressive", clampf(float(animal.get_meta(&"pressure_aggressive")) + aggressive_add(day), 0.0, 1.0))


static func bold_add(day: int) -> float:
	return float(steps(day)) * 0.05


static func aggressive_add(day: int) -> float:
	return float(steps(day)) * 0.04


## Share of the old flee line they still respect. Smaller means they fight on with a worse wound.
static func flee_keep(day: int) -> float:
	return maxf(1.0 - float(steps(day)) * 0.04, 0.5)


static func animal_cap(day: int) -> int:
	var s := steps(day)
	if s <= 0:
		return 24
	return 24 + mini(1 + int(float(s) / 3.0), 8)


static func prey_extra(day: int) -> int:
	var s := steps(day)
	if s <= 0:
		return 0
	return mini(1 + int(float(s) / 4.0), 3)


static func prey_room(day: int, data_max: int) -> int:
	return data_max + prey_extra(day)


static func predator_groups(day: int, night: bool) -> int:
	return (2 if night else 1) + mini(int(float(steps(day)) / 4.0), 2)


static func defensive_groups(day: int) -> int:
	return 2 + mini(int(float(steps(day)) / 5.0), 2)


static func pack_extra(day: int) -> int:
	return mini(int(float(steps(day)) / 4.0), 2)


## Metres from the player a war party sets out. Asleep parties are already the closer of the two.
static func raid_distance(day: int, asleep: bool) -> float:
	var s := float(steps(day))
	if asleep:
		return maxf(85.0 - s * 3.0, 52.0)
	return maxf(130.0 - s * 5.0, 70.0)


## Earliest hour a night party can set out. The window opens earlier each day, and never before dusk.
static func raid_start_hour(day: int) -> float:
	return maxf(22.5 - float(steps(day)) * 0.3, 19.5)


## Clock hour of a night raid. `roll` is 0..1. Later days pull it toward the start of the window.
static func raid_hour(day: int, roll: float, end_hour: float) -> float:
	var start := raid_start_hour(day)
	var span := (24.0 - start) + end_hour
	var u := clampf(roll, 0.0, 1.0)
	var pull := clampf(float(steps(day)) / 9.0, 0.0, 1.0)
	u = lerpf(u, u * u, pull)
	return fposmod(start + u * span, 24.0)


## Clock hour of a daylight raid, still inside the day's open window, crowding toward morning.
static func day_raid_hour(day: int, roll: float, first: float, last: float) -> float:
	var t := clampf(float(steps(day)) / 9.0, 0.0, 1.0)
	var late := lerpf(last, lerpf(first, last, 0.4), t)
	return lerpf(first, late, clampf(roll, 0.0, 1.0))


## How long a party watches before it attacks, in seconds (low, high).
static func stalk_span(day: int) -> Vector2:
	var cut := float(steps(day)) * 1.2
	return Vector2(maxf(18.0 - cut, 6.0), maxf(34.0 - cut, 14.0))


## Degrees the coldest hour of the night sits below the opening. Noon is untouched: depth is 0 at 15:00 and 1 at 03:00.
static func night_cold(day: int, hour: float) -> float:
	return float(steps(day)) * 0.6 * _night_depth(hour)


static func _night_depth(hour: float) -> float:
	var warm := cos((hour - 15.0) / 24.0 * TAU)
	return clampf((1.0 - warm) * 0.5, 0.0, 1.0)


static func regrow_for(kind: StringName, base_seconds: float, day: int) -> float:
	if base_seconds <= 0.0 or not _EASY_KIND.has(kind):
		return base_seconds
	return base_seconds * (1.0 + float(steps(day)) * 0.15)


## Handful of an easy food. Building materials and fibre pass through. A handful never falls below one.
static func easy_yield(day: int, item: StringName, base: int) -> int:
	if base <= 0 or not _EASY_ITEM.has(item):
		return base
	return maxi(base - int(float(steps(day)) / 4.0), 1)
