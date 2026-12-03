class_name LogPiece
extends WorldPickup
## A log bucked off a felled trunk: a real piece of that tree (its bark, fresh-cut ends) that rolls off the
## trunk and lies on the ground until picked up (gives wood). Saved like any other pickup.


## mesh: the log built in its own local space (axis along +Y, centred at the origin).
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
