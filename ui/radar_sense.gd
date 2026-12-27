class_name RadarSense
extends RefCounted
## What moves and what can be gathered round the player, for the minimap: people, beasts and the nearest useful
## things. Creatures are listed a few times a second and drawn where they are now; the gatherables, of which a
## region holds thousands, are read a slice per frame.

const CREATURES := 130.0     # metres: people and beasts
const GATHER := 85.0         # metres: things to pick or break
const FLOOR := 14.0          # further above or below than this is another level (a cave under the hill)
const SLICE := 350           # gatherables looked at per frame
const MOST := 16             # signs of things at once, nearest first
const JOIN := 9.0            # the same thing closer than this shares a sign
const REST := 1.2            # seconds between two readings of the ground

## Node kind -> the item whose picture stands for it. Trees, grass and single stones are everywhere: not told.
const GIVES := {
	&"flint": &"flint", &"stones": &"stone", &"sticks": &"stick", &"deadwood": &"stick", &"reeds": &"reeds",
	&"clay": &"clay", &"herbs": &"herb", &"flax": &"fiber", &"hazel": &"hazelnuts", &"mushroom": &"mushroom",
	&"wild_grain": &"grain", &"wild_carrot": &"wild_carrot", &"bush": &"berries", &"ochre_vein": &"ochre",
	&"calcite": &"calcite", &"obsidian": &"obsidian", &"tusk": &"ivory", &"coal_seam": &"coal",
	&"copper_nugget": &"copper", &"silver_flake": &"silver", &"gold_nugget": &"gold", &"diamond_crystal": &"diamond",
}
## Common enough to give way to anything rarer when the dial is full.
const COMMON: Array[StringName] = [&"stones", &"sticks", &"deadwood"]

const FOE := &"foe"            # will attack, or does
const STRANGER := &"stranger"  # keeps an eye on you
const FRIEND := &"friend"
const BEAST := &"beast"        # a predator that has not noticed you
const PREY := &"prey"

var creatures: Array = []      # [Node3D, what, fighting]
var things: Array = []         # [Vector2, item id]
var _t := 0.0
var _pool: Array[Node] = []
var _at := 0
var _found: Array = []         # [weighted distance, Vector2, item id]
var _rest := 0.0


func update(player: Player, delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = 0.25
		_read_creatures(player)
	if _at < _pool.size():
		_read_slice(player)
		return
	_rest -= delta
	if _rest <= 0.0:
		_rest = REST
		_pool = player.get_tree().get_nodes_in_group("resource_node")
		_at = 0
		_found.clear()


func _read_creatures(player: Player) -> void:
	creatures.clear()
	var here := player.global_position
	var tree := player.get_tree()
	for n: Node in tree.get_nodes_in_group("npc"):
		var man := n as HumanNPC
		if man == null or man.is_dead() or not _near(here, man.global_position, CREATURES):
			continue
		creatures.append([man, side_of(man, player), man.foe == player])
	for n: Node in tree.get_nodes_in_group("animal"):
		var a := n as Animal
		if a == null or a.is_dead() or not _near(here, a.global_position, CREATURES):
			continue
		var after := a.is_hostile() and a.threat == player   # two wolves at each other are not after him
		creatures.append([a, FOE if after else (PREY if a.is_prey() else BEAST), after])


static func side_of(man: HumanNPC, player: Player) -> StringName:
	if man.foe == player:
		return FOE
	if man is Companion:
		return FRIEND
	match man.factions.stance(man.faction) if man.factions else &"neutral":
		&"hostile":
			return FOE
		&"friendly":
			return FRIEND
	return STRANGER


static func _near(a: Vector3, b: Vector3, reach: float) -> bool:
	return absf(a.y - b.y) < FLOOR * 2.0 and Vector2(a.x - b.x, a.z - b.z).length_squared() < reach * reach


func _read_slice(player: Player) -> void:
	var here := player.global_position
	var end := mini(_at + SLICE, _pool.size())
	while _at < end:
		var raw: Variant = _pool[_at]
		_at += 1
		if not is_instance_valid(raw):
			continue
		var n := raw as ResourceNode
		if n == null or n.remaining <= 0 or not GIVES.has(n.kind) or not n.is_inside_tree():
			continue
		var p := n.global_position
		if absf(p.y - here.y) > FLOOR or Vector2(p.x - here.x, p.z - here.z).length_squared() > GATHER * GATHER:
			continue
		if n.kind == &"bush" and not n.bears_fruit():
			continue
		var d := Vector2(p.x - here.x, p.z - here.z).length()
		_found.append([d * (2.5 if n.kind in COMMON else 1.0), Vector2(p.x, p.z), GIVES[n.kind]])
	if _at >= _pool.size():
		_pool = []
		_at = 0
		_settle()


func _settle() -> void:
	_found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	things.clear()
	for f: Array in _found:
		if things.size() >= MOST:
			break
		var joined := false
		for t: Array in things:
			if t[1] == f[2] and (t[0] as Vector2).distance_to(f[1]) < JOIN:
				joined = true
				break
		if not joined:
			things.append([f[1], f[2]])
	_found.clear()
