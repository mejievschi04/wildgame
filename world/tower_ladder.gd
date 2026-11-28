extends StaticBody3D

const DECK := 6.1
const LIP := Vector3(0.45, DECK + 0.05, 2.8)
const LANDING := Vector3(0.45, DECK + 0.05, 1.0)
var foot: Vector3

func get_interactions(player: Player) -> Array:
	var p := to_local(player.global_position)
	var above := p.y >= DECK - 0.4
	if above and p.distance_to(LANDING) > 2.4:
		return []
	if not above and p.distance_to(foot) > 2.0:
		return []
	return [{"action": &"interact", "enabled": true, "hold": 0.0,
		"text": Loc.t("ACT_LADDER_DOWN" if above else "ACT_LADDER_UP")}]

func perform_interaction(player: Player, _action: StringName) -> void:
	if get_interactions(player).is_empty():
		return
	var path: Array[Vector3] = [to_global(foot), to_global(LIP), to_global(LANDING)]
	if to_local(player.global_position).y >= DECK - 0.4:
		path.reverse()
	player.ladder_path = path
