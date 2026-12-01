extends RefCounted
## Additional moving collision volumes for the isolated wolf duel.
## The normal Animal capsule covers only the torso, so the skull and muzzle need their own guards.

const HEAD_RADIUS := 0.18
const MUZZLE_RADIUS := 0.13


static func install(wolf: Animal) -> void:
	for entry in [["WolfHeadGuard", HEAD_RADIUS], ["WolfMuzzleGuard", MUZZLE_RADIUS]]:
		var shape := CollisionShape3D.new()
		shape.name = entry[0]
		var sphere := SphereShape3D.new()
		sphere.radius = entry[1]
		shape.shape = sphere
		wolf.add_child(shape)
	update(wolf)


static func update(wolf: Animal) -> void:
	for entry in [["WolfHeadGuard", "head"], ["WolfMuzzleGuard", "snout"]]:
		var shape := wolf.get_node_or_null(entry[0]) as CollisionShape3D
		if shape == null:
			continue
		var point := wolf.part_pos(entry[1])
		if point != Vector3.INF:
			shape.position = wolf.to_local(point)
