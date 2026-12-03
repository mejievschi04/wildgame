class_name SnowInteractor3D
extends SkeletonModifier3D
## Physics samples animated toe positions; the modifier applies the small remaining
## crust height to planted feet. Pose corrections are transient Skeleton3D modifiers.
var actor: CharacterBody3D
var manager: SnowDeformationManager
var profile: FootprintProfile
var _animated := {}
var _feet: Array[int] = []
var _last := {}
var _lift := {}
var _sole := {}
var _speed_y := 0.0
var _torso := -1
var _joint := {}
var _side := {}
var contact_count := 0
var _tracking_point := Vector3.INF

class VisibleFeet extends SkeletonModifier3D:
	var contacts: SnowInteractor3D
	func _process_modification() -> void:
		contacts._apply_lift(get_skeleton())


static func attach(body: CharacterBody3D, sk: Skeleton3D, snow: SnowDeformationManager, species: StringName, mixer: AnimationPlayer, visible_copy: Skeleton3D = null) -> void:
	var p := FootprintProfile.for_species(species)
	if snow == null or sk == null or p == null:
		return
	var node := SnowInteractor3D.new()
	node.actor = body
	node.manager = snow
	node.profile = p
	sk.add_child(node)
	if visible_copy:
		var mirror := VisibleFeet.new()
		mirror.contacts = node
		visible_copy.add_child(mirror)
	if mixer:
		mixer.mixer_applied.connect(node._pose_applied)
	for side: String in ["L","R"]:
		var groups := [["ball_"+side.to_lower()]] if species == &"human" else [
			["hoof_f_toe."+side,"hoof_f."+side,"hand."+side],["hoof_h_toe."+side,"hoof_h."+side,"foot."+side]]
		for aliases: Array in groups:
			for bone: String in aliases:
				var id := sk.find_bone(bone)
				if id >= 0:
					node._feet.append(id)
					node._joint[id] = sk.get_bone_parent(id) if "toe" in bone or "ball" in bone else id
					node._side[id] = -1.0 if side == "L" else 1.0
					var rest := sk.to_global(sk.get_bone_global_rest(id).origin)
					node._sole[id] = clampf(rest.y-body.global_position.y,0.015,p.size.y*0.75)
					break
	for name_: String in ["pelvis","hips","spine"]:
		node._torso = sk.find_bone(name_)
		if node._torso >= 0:
			break

## Emitted by AnimationMixer after applying a blended clip. Keep the pose in
## skeleton space so the physics tick can apply the latest actor transform.
func _pose_applied() -> void:
	if manager.active.is_empty() or not manager.world.player or actor.global_position.distance_squared_to(manager.world.player.global_position)>100:
		return
	var sk := get_skeleton()
	for id: int in _feet:
		_animated[id] = sk.get_bone_global_pose(id).origin

func _physics_process(_dt: float) -> void:
	if not manager.world.player or actor.global_position.distance_squared_to(manager.world.player.global_position)>100 or not actor.is_visible_in_tree():
		_lift.clear()
		_last.clear()
		return
	if manager.active.is_empty():
		_lift.clear()
		return
	var sk := get_skeleton()
	var limp := actor is Animal and actor._ragdoll != null
	var speed := actor.velocity.length()
	var positions := _feet.duplicate()
	if limp and _torso >= 0:
		positions.append(_torso)
	for id: int in positions:
		var pose: Vector3 = _animated[id] if not limp and _animated.has(id) else sk.get_bone_global_pose(id).origin
		var sole := sk.to_global(pose) - Vector3.UP*float(_sole.get(id,profile.size.y*0.6))
		var query := PhysicsRayQueryParameters3D.create(sole+Vector3.UP*0.32,sole-Vector3.UP*0.48,1,[actor.get_rid()])
		var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or not hit.collider.is_in_group("terrain"):
			_last.erase(id)
			_lift.erase(id)
			continue
		var point: Vector3 = hit.position
		var depth := manager.depth_at(point)
		var gap := sole.y-point.y
		if depth < 0.012 or gap > depth + 0.012 or gap < -0.20:
			_last.erase(id)
			_lift.erase(id)
			continue
		var planted: bool = actor.is_on_floor() or limp
		if not planted:
			_last.erase(id)
			_lift.erase(id)
			continue
		var old: Vector3 = _last.get(id,Vector3.INF)
		if not old.is_finite() or point.distance_squared_to(old)>pow(profile.size.y*0.8,2):
			var slide := (old.is_finite() and gap < 0.04 and speed > 3.8) or id == _torso
			var marked := manager.stamp(point,actor.rotation.y + profile.toe_angle * float(_side.get(id,0)),
					profile,maxf(speed,absf(_speed_y)),actor is Player,1.65 if slide else 1.0)
			if not marked:
				continue
			contact_count += 1
			_last[id] = point
			if actor is Animal and point.distance_squared_to(_tracking_point)>1.21:
				manager.world.tracks.add(actor.species,str(actor.def.get("track","hoof")),point,actor.rotation.y,true)
				_tracking_point = point
		if not limp:
			_lift[id] = clampf(depth*(1.0-0.94*manager.compression_at(point))-gap,0,0.09)
	_speed_y = actor.velocity.y

func _process_modification() -> void:
	_apply_lift(get_skeleton())

func _apply_lift(sk: Skeleton3D) -> void:
	for id: int in _lift:
		var joint := int(_joint.get(id,id))
		var parent := sk.get_bone_parent(joint)
		if parent < 0:
			continue
		var basis := sk.global_basis * sk.get_bone_global_pose(parent).basis
		sk.set_bone_pose_position(joint,sk.get_bone_pose_position(joint)+basis.inverse()*(Vector3.UP*float(_lift[id])))
