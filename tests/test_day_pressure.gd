extends TestCase
## Daily pressure. Day 1 matches the opening. Day 2, day 5 and day 10 are the curve.


class WorldHost extends Node:
	var wildlife: Node
	var weather = null


class Herd extends Node:
	var members: Array[Animal] = []

	func living(_species: StringName = &"") -> Array[Animal]:
		return members


func test_day_one_is_the_opening() -> void:
	eq(DayPressure.steps(1), 0, "day 1 has no pressure")
	eq(DayPressure.animal_cap(1), Wildlife.MAX_TOTAL, "the animal cap is the opening cap")
	eq(DayPressure.prey_extra(1), 0, "prey groups stay the data size")
	eq(DayPressure.predator_groups(1, false), Wildlife.PREDATOR_GROUPS_DAY, "one predator group by day")
	eq(DayPressure.predator_groups(1, true), Wildlife.PREDATOR_GROUPS_NIGHT, "two predator groups at night")
	eq(DayPressure.defensive_groups(1), Wildlife.DEFENSIVE_GROUPS, "two defensive groups")
	eq(DayPressure.pack_extra(1), 0, "packs stay the data size")
	near(DayPressure.bold_add(1), 0.0, 0.0001, "temperament is the animal's own")
	near(DayPressure.aggressive_add(1), 0.0, 0.0001, "aggression is the animal's own")
	near(DayPressure.flee_keep(1), 1.0, 0.0001, "they flee on the opening line")
	near(DayPressure.raid_distance(1, false), Raids.SPAWN_DIST, 0.01, "a night party sets out at 130 m")
	near(DayPressure.raid_distance(1, true), Raids.SPAWN_DIST_ASLEEP, 0.01, "a sleeper's party is at 85 m")
	near(DayPressure.raid_start_hour(1), Raids.RAID_START, 0.01, "the night window opens at 22:30")
	var roll := 0.37
	var old_hour := fposmod(Raids.RAID_START + roll * ((24.0 - Raids.RAID_START) + Raids.RAID_END), 24.0)
	near(DayPressure.raid_hour(1, roll, Raids.RAID_END), old_hour, 0.0001, "day 1 picks the opening night hour")
	near(DayPressure.day_raid_hour(1, roll, Raids.DAY_START, Raids.DAY_END), lerpf(Raids.DAY_START, Raids.DAY_END, roll), 0.0001, "day 1 daylight spans 9 to 17")
	var stalk := DayPressure.stalk_span(1)
	near(stalk.x, Raids.STALK_TIME.x, 0.01, "they watch for 18 s")
	near(stalk.y, Raids.STALK_TIME.y, 0.01, "they watch up to 34 s")
	near(DayPressure.night_cold(1, 3.0), 0.0, 0.0001, "the opening night is the opening cold")
	near(DayPressure.regrow_for(&"mushroom", 1800.0, 1), 1800.0, 0.01, "mushrooms return on the opening timer")
	eq(DayPressure.easy_yield(1, &"herb", 2), 2, "a herb handful is whole")
	eq(DayPressure.easy_yield(1, &"stick", 2), 2, "sticks are not easy food")


func test_the_curve_on_day_2_5_and_10() -> void:
	eq(DayPressure.steps(2), 1, "day 2 is the first step")
	eq(DayPressure.steps(5), 4, "day 5 is the fourth step")
	eq(DayPressure.steps(10), 9, "day 10 is the hard day")
	# More animals.
	eq(DayPressure.animal_cap(2), 25, "day 2 holds one more animal")
	eq(DayPressure.animal_cap(5), 26, "day 5 holds two more")
	eq(DayPressure.animal_cap(10), 28, "day 10 holds four more")
	eq(DayPressure.prey_extra(2), 1, "day 2 prey groups are one larger")
	eq(DayPressure.prey_extra(5), 2, "day 5 prey groups are two larger")
	eq(DayPressure.prey_extra(10), 3, "day 10 prey groups are three larger")
	eq(DayPressure.predator_groups(2, false), 1, "day 2 still has one daytime predator group")
	eq(DayPressure.predator_groups(2, true), 2, "day 2 still has two night predator groups")
	eq(DayPressure.predator_groups(5, false), 2, "day 5 has a second daytime predator group")
	eq(DayPressure.predator_groups(5, true), 3, "day 5 has a third night predator group")
	eq(DayPressure.predator_groups(10, false), 3, "day 10 has three daytime predator groups")
	eq(DayPressure.predator_groups(10, true), 4, "day 10 has four night predator groups")
	eq(DayPressure.pack_extra(2), 0, "day 2 packs are the opening size")
	eq(DayPressure.pack_extra(5), 1, "day 5 packs are one larger")
	eq(DayPressure.pack_extra(10), 2, "day 10 packs are two larger")
	eq(DayPressure.defensive_groups(2), 2, "day 2 defensive groups stay two")
	eq(DayPressure.defensive_groups(5), 2, "day 5 defensive groups stay two")
	eq(DayPressure.defensive_groups(10), 3, "day 10 adds a defensive group")
	# Braver.
	near(DayPressure.bold_add(2), 0.05, 0.0001, "day 2 boldness")
	near(DayPressure.bold_add(5), 0.20, 0.0001, "day 5 boldness")
	near(DayPressure.bold_add(10), 0.45, 0.0001, "day 10 boldness")
	near(DayPressure.aggressive_add(2), 0.04, 0.0001, "day 2 aggression")
	near(DayPressure.aggressive_add(5), 0.16, 0.0001, "day 5 aggression")
	near(DayPressure.aggressive_add(10), 0.36, 0.0001, "day 10 aggression")
	near(DayPressure.flee_keep(2), 0.96, 0.0001, "day 2 they flee a little later")
	near(DayPressure.flee_keep(5), 0.84, 0.0001, "day 5 they fight deeper")
	near(DayPressure.flee_keep(10), 0.64, 0.0001, "day 10 they fight down to a worse wound")
	# Raids closer and sooner.
	near(DayPressure.raid_distance(2, false), 125.0, 0.01, "day 2 a party sets out 5 m closer")
	near(DayPressure.raid_distance(5, false), 110.0, 0.01, "day 5 a party sets out at 110 m")
	near(DayPressure.raid_distance(10, false), 85.0, 0.01, "day 10 a party sets out at 85 m")
	near(DayPressure.raid_distance(2, true), 82.0, 0.01, "day 2 a sleeping camp is met at 82 m")
	near(DayPressure.raid_distance(5, true), 73.0, 0.01, "day 5 a sleeping camp is met at 73 m")
	near(DayPressure.raid_distance(10, true), 58.0, 0.01, "day 10 a sleeping camp is met at 58 m")
	near(DayPressure.raid_start_hour(2), 22.2, 0.01, "day 2 the night window opens at 22:12")
	near(DayPressure.raid_start_hour(5), 21.3, 0.01, "day 5 the night window opens at 21:18")
	near(DayPressure.raid_start_hour(10), 19.8, 0.01, "day 10 the night window opens at 19:48")
	near(DayPressure.raid_hour(10, 0.0, Raids.RAID_END), 19.8, 0.01, "a zero roll is the new opening")
	near(DayPressure.raid_hour(10, 0.5, Raids.RAID_END), 21.725, 0.01, "day 10 pulls a mid roll toward dusk")
	near(DayPressure.stalk_span(2).x, 16.8, 0.01, "day 2 they attack sooner")
	near(DayPressure.stalk_span(5).x, 13.2, 0.01, "day 5 the watch is shorter")
	near(DayPressure.stalk_span(10).x, 7.2, 0.01, "day 10 the watch is short")
	near(DayPressure.day_raid_hour(10, 1.0, Raids.DAY_START, Raids.DAY_END), 12.2, 0.01, "day 10 daylight raids end by early afternoon")
	for day in [1, 2, 5, 10, 30, 40]:
		for roll in [0.0, 0.5, 1.0]:
			var hour := DayPressure.day_raid_hour(day, roll, Raids.DAY_START, Raids.DAY_END)
			check(hour >= Raids.DAY_START and hour <= Raids.DAY_END, "day %d daylight stays inside 9 to 17 (%.2f)" % [day, hour])
	# Colder nights, warm afternoons.
	near(DayPressure.night_cold(2, 3.0), 0.6, 0.0001, "day 2 is 0.6 degrees colder at 03:00")
	near(DayPressure.night_cold(5, 3.0), 2.4, 0.0001, "day 5 is 2.4 degrees colder at 03:00")
	near(DayPressure.night_cold(10, 3.0), 5.4, 0.0001, "day 10 is 5.4 degrees colder at 03:00")
	near(DayPressure.night_cold(10, 15.0), 0.0, 0.0001, "15:00 does not get colder")
	# Scarcer easy food. Day 2 slows the return. Day 5 shrinks the handful.
	near(DayPressure.regrow_for(&"mushroom", 1800.0, 2), 2070.0, 0.01, "day 2 mushrooms take 15 percent longer")
	near(DayPressure.regrow_for(&"herbs", 1800.0, 5), 2880.0, 0.01, "day 5 herbs take 60 percent longer")
	near(DayPressure.regrow_for(&"hazel", 2880.0, 10), 6768.0, 0.01, "day 10 hazel takes 2.35 times as long")
	near(DayPressure.regrow_for(&"sticks", 1200.0, 10), 1200.0, 0.01, "sticks keep their timer")
	eq(DayPressure.easy_yield(2, &"herb", 2), 2, "day 2 still gives both herbs")
	eq(DayPressure.easy_yield(2, &"mushroom", 1), 1, "day 2 still gives the mushroom")
	eq(DayPressure.easy_yield(5, &"herb", 2), 1, "day 5 herbs are a smaller handful")
	eq(DayPressure.easy_yield(5, &"hazelnuts", 3), 2, "day 5 hazel is a smaller handful")
	eq(DayPressure.easy_yield(10, &"herb", 2), 1, "day 10 herbs are one")
	eq(DayPressure.easy_yield(10, &"hazelnuts", 3), 1, "day 10 hazel is one")
	eq(DayPressure.easy_yield(10, &"mushroom", 1), 1, "a single mushroom is still worth picking")
	eq(DayPressure.easy_yield(10, &"stick", 2), 2, "day 10 sticks are untouched")
	eq(DayPressure.easy_yield(10, &"fiber", 1), 1, "day 10 fibre is untouched")


func test_a_long_stay_holds_after_day_30() -> void:
	eq(DayPressure.steps(30), 12, "day 30 is three steps past the hard day")
	eq(DayPressure.steps(60), DayPressure.steps(30), "day 60 holds at day 30")
	near(DayPressure.night_cold(60, 3.0), DayPressure.night_cold(30, 3.0), 0.0001, "the cold holds")
	near(DayPressure.raid_distance(60, false), DayPressure.raid_distance(30, false), 0.01, "the raid distance holds")
	check(DayPressure.night_cold(30, 3.0) > DayPressure.night_cold(10, 3.0), "day 30 is colder than day 10")
	check(DayPressure.raid_distance(30, false) < DayPressure.raid_distance(10, false), "day 30 raids come closer than day 10")
	near(DayPressure.raid_start_hour(30), 19.5, 0.01, "the night window stops at dusk")
	near(DayPressure.raid_distance(30, false), 70.0, 0.01, "parties stop at 70 m")


func test_later_nights_are_colder_and_afternoons_stay() -> void:
	var clock := DayNight.new()
	clock.time_hours = 3.0
	clock.day = 1
	var opening := clock.ambient_temperature()
	clock.day = 10
	near(opening - clock.ambient_temperature(), 5.4, 0.0001, "the air at 03:00 on day 10 is 5.4 degrees lower")
	clock.time_hours = 15.0
	clock.day = 1
	var afternoon := clock.ambient_temperature()
	clock.day = 10
	near(clock.ambient_temperature(), afternoon, 0.0001, "15:00 on day 10 matches day 1")
	clock.free()


func test_dawn_sets_the_days_nerve_once() -> void:
	var host := WorldHost.new()
	var herd := Herd.new()
	host.wildlife = herd
	var clock := DayNight.new()
	host.add_child(clock)
	var deer := Animal.new()
	deer.setup(&"deer", null, Vector3.ZERO, 11)
	deer.set_physics_process(false)
	herd.members.append(deer)
	var base_bold := deer.mind.bold
	var base_aggr := deer.mind.aggressive
	clock.time_hours = 23.0
	clock.day = 1
	clock.advance(3.0 * clock.day_length_sec / 24.0)
	eq(clock.day, 2, "the clock rolls to day 2")
	near(deer.mind.bold, base_bold + 0.05, 0.0001, "the living deer takes day 2 boldness")
	near(deer.mind.aggressive, base_aggr + 0.04, 0.0001, "the living deer takes day 2 aggression")
	clock.advance(48.0 * clock.day_length_sec / 24.0)
	eq(clock.day, 4, "two more dawns")
	near(deer.mind.bold, base_bold + DayPressure.bold_add(4), 0.0001, "boldness is the day's, not a sum of dawns")
	near(deer.mind.aggressive, base_aggr + DayPressure.aggressive_add(4), 0.0001, "aggression is the day's")
	deer.free()
	herd.free()
	host.free()
