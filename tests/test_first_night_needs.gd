extends TestCase


func _player(hunger: float, dead: bool = false) -> Player:
	var player := Player.new()
	player.stats.hunger = hunger
	player.stats.dead = dead
	return player


func test_fed_player_is_alive_and_not_hungry() -> void:
	var player := _player(100.0)
	var needs := FirstNightNeeds.new()
	needs.bind(player)
	check(needs.alive(), "full stats are alive")
	check(not needs.hungry(), "full hunger is not hungry")
	player.free()


func test_hunger_at_zero_is_hungry() -> void:
	var player := _player(0.0)
	var needs := FirstNightNeeds.new()
	needs.bind(player)
	check(needs.alive(), "empty hunger is not death")
	check(needs.hungry(), "hunger 0 is hungry")
	player.free()


func test_hunger_below_zero_is_hungry() -> void:
	var player := _player(-1.0)
	var needs := FirstNightNeeds.new()
	needs.bind(player)
	check(needs.hungry(), "hunger below 0 is hungry")
	player.free()


func test_hunger_just_above_zero_is_not_hungry() -> void:
	var player := _player(0.01)
	var needs := FirstNightNeeds.new()
	needs.bind(player)
	check(not needs.hungry(), "any hunger left is not hungry")
	player.free()


func test_dead_stats_are_not_alive() -> void:
	var player := _player(40.0, true)
	var needs := FirstNightNeeds.new()
	needs.bind(player)
	check(not needs.alive(), "stats.dead means not alive")
	check(not needs.hungry(), "death does not imply hunger")
	player.free()


func test_meters_are_read_live() -> void:
	var player := _player(50.0)
	var needs := FirstNightNeeds.new()
	needs.bind(player)
	check(needs.alive() and not needs.hungry(), "starts fed and alive")
	player.stats.hunger = 0.0
	check(needs.hungry(), "hunger drop is seen without rebinding")
	player.stats.dead = true
	check(not needs.alive() and needs.hungry(), "death and hunger are independent")
	player.free()


func test_bind_reads_the_latest_player() -> void:
	var first := _player(0.0)
	var second := _player(50.0, true)
	var needs := FirstNightNeeds.new()
	needs.bind(first)
	check(needs.hungry() and needs.alive(), "first player is starving and alive")
	needs.bind(second)
	check(not needs.hungry() and not needs.alive(), "second player is fed and dead")
	first.free()
	second.free()


func test_unbound_is_neither_alive_nor_hungry() -> void:
	var needs := FirstNightNeeds.new()
	check(not needs.alive(), "no player is not alive")
	check(not needs.hungry(), "no player has no hunger meter")
