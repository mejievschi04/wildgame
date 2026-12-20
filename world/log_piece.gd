class_name LogPiece
extends WorldPickup
## A log bucked off a felled trunk: a real piece of that tree (its bark, fresh-cut ends) that rolls off the
## trunk and lies on the ground. It never goes into the pack: it is shouldered (Player.pick_up_log) and laid
## into a blueprint, or split with an axe into billets of wood. Saved as {"log": true, pos, rot, species}.

const SPLIT_HITS := 3
const SPLIT_BILLETS := 2

## Tree species of the bark (empty: neutral bark).
var species: StringName = &""
var _hits := 0


## A log not cut from a live tree (loaded, dropped, carried): bark, fresh-cut ends, axis along +Y.
static func generic_mesh(p_species: StringName = &"") -> Mesh:
	return TreeNode.log_mesh(p_species, 1)


## The cut slice is in standing tree space. Centre it on the rigid body's axis.
func setup_log(p_stack: ItemStack, mesh: Mesh, radius: float, length: float) -> void:
	stack = p_stack
	add_to_group("interactable")
	add_to_group("pickup")
	collision_layer = 4
	collision_mask = 1
	mass = 18.0
	continuous_cd = true
	angular_damp = 4.0
	linear_damp = 1.2
	# Bark grips: a log rolls a little off the trunk, then stops (it would otherwise roll down every slope).
	var pm := PhysicsMaterial.new()
	pm.friction = 1.0
	pm.rough = true
	physics_material_override = pm
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = -mesh.get_aabb().get_center()
	add_child(mi)
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = length
	Graybox.add_shape(self, shape)

	_log_radius = radius
	_log_length = length

func _ready() -> void:
	var snow_world := get_parent()
	while snow_world and not snow_world is ForestWorld:
		snow_world = snow_world.get_parent()
	if snow_world and snow_world.snow:
		contact_monitor = true
		max_contacts_reported = 4
		_snow = snow_world.snow

var _snow: SnowDeformationManager
var _log_radius := 0.0
var _log_length := 0.0
var _last_mark := Vector3.INF

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not _snow or state.get_contact_count() == 0:
		return
	for i in state.get_contact_count():
		var collider := state.get_contact_collider_object(i)
		if not collider is Node or not collider.is_in_group("terrain"):
			continue
		var at := state.get_contact_collider_position(i)
		if at.distance_squared_to(_last_mark) < 0.012:
			continue
		_last_mark = at
		var axis := state.transform.basis.y
		_snow.stamp(at,atan2(axis.x,axis.z),FootprintProfile.for_species(&"load"),
				state.linear_velocity.length()+state.angular_velocity.length()*_log_radius,false,clampf(_log_length,1,4))


func get_interactions(player: Node) -> Array:
	var can_carry: bool = player.has_method("can_carry_log") and player.can_carry_log()
	var opts: Array = [{"action": &"interact", "text": Loc.t("ACT_TAKE_LOG") if can_carry else Loc.t("ACT_HANDS_FULL"),
		"hold": 0.0, "enabled": can_carry}]
	var inv: Inventory = player.get("inventory")
	if inv and inv.hand and inv.hand.get_data() and inv.hand.get_data().has_tag(&"tool_axe"):
		opts.append({"action": &"primary_action", "text": Loc.t("ACT_SPLIT_LOG"), "hold": 0.0, "enabled": true, "swing": true})
	return opts


func perform_interaction(player: Node, action: StringName) -> void:
	if action != &"interact" or is_queued_for_deletion():
		return
	if player.has_method("can_carry_log") and player.can_carry_log() and player.has_method("pick_up_log"):
		player.pick_up_log(self)


## An axe blow. After SPLIT_HITS the log splits into billets of wood lying where it was.
func on_hit(_player: Node, item: ItemData) -> bool:
	if is_queued_for_deletion() or item == null or not item.has_tag(&"tool_axe"):
		return false
	_hits += 1
	Sfx.play(&"axe_chop", global_position, -2.0)
	if _hits >= SPLIT_HITS:
		split()
	return true


## Splits the log into SPLIT_BILLETS wood pickups along its length.
func split() -> void:
	var world := _world()
	var axis := global_transform.basis.y.normalized()
	var at := global_position
	Sfx.play(&"chop", at, -3.0)
	if world:
		for i in SPLIT_BILLETS:
			var along := (float(i) / maxf(SPLIT_BILLETS - 1, 1) - 0.5) * _log_length * 0.6
			world.spawn_pickup(ItemStack.new(&"wood", 1), at + axis * along + Vector3.UP * 0.15)
	Events.toast(Loc.t("MSG_LOG_SPLIT"), &"info")
	queue_free()


func _world() -> ForestWorld:
	var n := get_parent()
	while n != null and not n is ForestWorld:
		n = n.get_parent()
	return n as ForestWorld


func to_dict() -> Dictionary:
	var p := global_position
	var q := global_transform.basis.orthonormalized().get_rotation_quaternion()
	return {"log": true, "pos": [p.x, p.y, p.z], "rot": [q.x, q.y, q.z, q.w], "species": String(species)}
