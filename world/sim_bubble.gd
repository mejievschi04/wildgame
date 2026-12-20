extends Node
## People and animals think only near the player. Tribal camps and towns exist only while the player is
## at them: further away their buildings, fires and smoke are switched off entirely (hidden, no scripts,
## out of the physics world). The player's own camp is never switched off.

const PEOPLE := 185.0
const BEASTS := 120.0
const SCENERY := 340.0
## A base wakes this far beyond its own edge and goes back to sleep a little further out.
const BASE_WAKE := 170.0
const BASE_SLEEP := 210.0
const Layout := preload("res://world/settlement_layout.gd")

var world: ForestWorld
var _t := 0.0
var _bases: Array = []  # {center: Vector2, radius: float, prefixes: PackedStringArray, node: Node, on: bool}


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.5
	if world == null or world.player == null:
		return
	var at: Vector3 = (world.player as Node3D).global_position
	_stream_bases(Vector2(at.x, at.z))
	var tree := get_tree()
	for n in tree.get_nodes_in_group("npc"):
		if n is HumanNPC:
			var npc := n as HumanNPC
			_apply(npc, _close(npc, at, PEOPLE) or npc.state == HumanNPC.State.COMBAT)
	for n in tree.get_nodes_in_group("animal"):
		if n is Animal:
			var beast := n as Animal
			if beast.is_dead():
				var lay := _close(beast, at, SCENERY)
				if beast.is_physics_processing() != lay:
					beast.set_physics_process(lay)
			else:
				var hunting := beast.state in [Animal.State.CHASE, Animal.State.ATTACK]
				_apply(beast, _close(beast, at, BEASTS) or hunting)
	for n in tree.get_nodes_in_group("roofed"):
		if n is Node3D:
			_sleep_body(n as Node3D, at, SCENERY)
	for n in tree.get_nodes_in_group("structure"):
		if n is Node3D:
			var piece := n as Node3D
			var on := _sleep_body(piece, at, SCENERY)
			if piece is BuildingPiece or piece is Campfire:
				if piece.is_processing() != on:
					piece.set_process(on)
			if piece is BuildingPiece and piece.is_physics_processing() != on:
				piece.set_physics_process(on)


func _collect_bases() -> void:
	var camps := world.camps
	if camps == null or camps.factions == null:
		return
	for id: String in Camps.REGIONAL_BASES:
		_bases.append({"center": Camps.site(Camps.REGIONAL_BASES[id]), "radius": Layout.radius(id),
			"prefixes": PackedStringArray(["base_%s_" % id, "city_%s_" % id]),
			"node": camps.get_node_or_null(id.capitalize()), "on": true})
	for f: StringName in camps.factions.defs.keys():
		var d: Dictionary = camps.factions.defs[f]
		if d.has("camp"):
			_bases.append({"center": Camps.site(d), "radius": 14.0,
				"prefixes": PackedStringArray(["camp_%s_" % f]), "node": null, "on": true})


func _stream_bases(at: Vector2) -> void:
	if _bases.is_empty():
		_collect_bases()
	for b: Dictionary in _bases:
		var d := at.distance_to(b.center) - float(b.radius)
		var on: bool = d < (BASE_SLEEP if b.on else BASE_WAKE)
		if on == bool(b.on):
			continue
		b.on = on
		if b.node != null and is_instance_valid(b.node):
			_switch(b.node, on)
		for s in world.structures_root.get_children():
			for prefix: String in b.prefixes:
				if String(s.name).begins_with(prefix):
					_switch(s, on)
					break


## Off: hidden, no _process or _physics_process, and its bodies leave the physics world.
func _switch(n: Node, on: bool) -> void:
	n.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	if n is Node3D:
		(n as Node3D).visible = on


func _close(n: Node3D, at: Vector3, radius: float) -> bool:
	return n.global_position.distance_squared_to(at) <= radius * radius


## Collision and scripts stop. The mesh stays, so a ridge still looks lived-in.
func _sleep_body(n: Node3D, at: Vector3, radius: float) -> bool:
	var on := _close(n, at, radius)
	if n is CollisionObject3D:
		var body := n as CollisionObject3D
		if body.collision_layer != 0:
			body.set_meta(&"sim_layer", body.collision_layer)
		elif not body.has_meta(&"sim_layer"):
			body.set_meta(&"sim_layer", 0)
		var want := int(body.get_meta(&"sim_layer")) if on else 0
		if body.collision_layer != want:
			body.collision_layer = want
		var gate := body.get_node_or_null("CreatureGate") as CollisionObject3D
		if gate:
			gate.collision_layer = 32 if on else 0
	return on


func _apply(n: Node, on: bool) -> void:
	if bool(n.get_meta(&"sim_on", true)) == on:
		return
	n.set_meta(&"sim_on", on)
	n.call(&"set_live", on)
