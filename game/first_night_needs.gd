class_name FirstNightNeeds
extends RefCounted
## Live read of the bound player's survival meters for the first night.
## alive() follows SurvivalStats.dead. hungry() is true when hunger <= 0.

var _player: Player


func bind(player: Player) -> void:
	_player = player


func alive() -> bool:
	return _player != null and not _player.stats.dead


func hungry() -> bool:
	return _player != null and _player.stats.hunger <= 0.0
