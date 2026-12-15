class_name RockBreak
extends RefCounted
## Breaking stone with a pick: how many blows a rock takes, what they pay, and how it looks and sounds when it gives.
## Shared by the single boulders (ResourceNode "rock") and the outcrops on the slopes (Vegetation.OutcropRocks).

const TOOL := &"tool_pick"
const LEAST := 3
const BLOWS_PER_METRE := 2.0
const SHARDS := Vector2i(6, 10)

static var _dust_mesh: QuadMesh


## From the rock's longest side in metres.
static func blows(size: Vector3, most: int) -> int:
	return clampi(roundi(maxf(size.x, maxf(size.y, size.z)) * BLOWS_PER_METRE), LEAST, most)


## Blows' worth of work in one swing. Copper bites twice as deep.
static func force(item: ItemData) -> int:
	return 2 if item.id == &"copper_pick" else 1


static func pay(player: Node, worth: int, last: bool) -> void:
	var cfg := ItemDB.get_node_kind(&"rock")
	var book := SkillBook.of(player)
	var extra := book.gather_extra() if book != null else 0
	var yields: Dictionary = cfg.get("hit_yield", {})
	for id: String in yields:
		player.give_item(StringName(id), int(yields[id]) * worth + extra)
	SkillBook.note(player, &"gather")
	if not last:
		return
	var bonus: Dictionary = cfg.get("hit_bonus", {})
	for id: String in bonus:
		if randf() < float(bonus[id]):
			player.give_item(StringName(id), 1)


## Where the player's aim meets `body`, or `fallback` when the blow did not come down his ray.
static func contact(player: Node, body: Node, fallback: Vector3) -> Vector3:
	var point: Variant = player.get("blow_point")
	var shape: Variant = player.get("blow_shape")
	if point is Vector3 and shape is int and int(shape) >= 0:
		return point
	var ray := player.get("ray") as RayCast3D
	return ray.get_collision_point() if ray != null and ray.is_colliding() and ray.get_collider() == body else fallback


static func strike(rock: Node3D, at: Vector3, player: Node) -> void:
	Sfx.play(&"stone_knock", at)
	var away := Vector3.UP
	if player is Node3D:
		away = ((player as Node3D).global_position + Vector3.UP * 1.4 - at).normalized()
	_chips(rock, at, away, 8, 1.0)
	_dust(rock, at, 0.12, 5, 0.35)


## The rock falls apart: shards that drop, lie a moment and are gone, under a puff of dust.
static func shatter(rock: Node3D, middle: Vector3, size: Vector3) -> void:
	var reach := maxf(size.x, maxf(size.y, size.z))
	Sfx.play(&"stone_knock", middle, 4.0, 0.06, 0.62)
	Sfx.play(&"stone_knock", middle, 0.0, 0.1, 0.85)
	_chips(rock, middle, Vector3.UP, 22, 1.5)
	_dust(rock, middle, reach * 0.3, 16, clampf(reach * 0.45, 0.6, 2.2))
	var host := _host(rock)
	if host == null:
		return
	var stones: Array = AssetLib.ROCKS[&"small"]
	var n := randi_range(SHARDS.x, SHARDS.y)
	for i in n:
		var mesh := AssetLib.mesh(stones[i % stones.size()])
		var box := mesh.get_aabb()
		var long := clampf(reach * randf_range(0.09, 0.2), 0.14, 0.7)
		var k := long / maxf(box.size.x, maxf(box.size.y, box.size.z))
		var shard := RigidBody3D.new()
		shard.collision_layer = 0
		shard.collision_mask = 1
		shard.mass = 8.0
		shard.angular_damp = 1.2
		var art := MeshInstance3D.new()
		art.mesh = mesh
		art.scale = Vector3.ONE * k
		art.position = -box.get_center() * k
		shard.add_child(art)
		Graybox.add_shape(shard, Graybox.box_shape(box.size * k * 0.85))
		var a := TAU * (i + randf()) / n
		var out := Vector3(cos(a), 0.0, sin(a))
		shard.position = host.global_transform.affine_inverse() * (middle + out * reach * randf_range(0.08, 0.25) + Vector3.UP * size.y * randf_range(0.05, 0.35))
		shard.rotation = Vector3(randf(), randf(), randf()) * TAU
		shard.linear_velocity = out * randf_range(0.8, 2.4) + Vector3.UP * randf_range(0.8, 2.4)
		shard.angular_velocity = Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5))
		_release.call_deferred(host, shard, art)


static func _release(host: Node3D, shard: RigidBody3D, art: Node3D) -> void:
	if not is_instance_valid(host) or not host.is_inside_tree():
		shard.free()
		return
	host.add_child(shard)
	var tw := shard.create_tween()
	tw.tween_interval(randf_range(3.0, 5.0))
	tw.tween_property(art, "scale", art.scale * 0.01, 0.6)
	tw.tween_callback(shard.queue_free)


static func _host(rock: Node) -> Node3D:
	if not rock.is_inside_tree():
		return null
	var n := rock.get_parent()
	while n != null:
		if n is ForestWorld:
			return n
		n = n.get_parent()
	return rock.get_parent() as Node3D


static func _chips(rock: Node, at: Vector3, away: Vector3, amount: int, size: float) -> void:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.1
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.06 * size
	p.direction = (away + Vector3.UP * 0.5).normalized()
	p.spread = 55.0
	p.initial_velocity_min = 1.4
	p.initial_velocity_max = 4.4
	p.gravity = Vector3(0, -9.8, 0)
	p.angular_velocity_min = -700.0
	p.angular_velocity_max = 700.0
	p.scale_amount_min = 0.5 * size
	p.scale_amount_max = 1.4 * size
	p.mesh = Graybox.box(Vector3(0.035, 0.02, 0.028))
	p.material_override = Graybox.mat(Color(0.46, 0.45, 0.43), 0.95)
	_one_shot(rock, p, at)


static func _dust(rock: Node, at: Vector3, radius: float, amount: int, size: float) -> void:
	if _dust_mesh == null:
		var soft := Gradient.new()
		soft.set_color(0, Color(1, 1, 1, 1))
		soft.set_color(1, Color(1, 1, 1, 0))
		var tex := GradientTexture2D.new()
		tex.gradient = soft
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(0.5, 0.0)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = tex
		_dust_mesh = QuadMesh.new()
		_dust_mesh.material = m
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.8
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, -0.25, 0)
	p.scale_amount_min = size * 0.7
	p.scale_amount_max = size * 1.4
	var fade := Gradient.new()
	fade.set_color(0, Color(0.6, 0.58, 0.54, 0.4))
	fade.set_color(1, Color(0.6, 0.58, 0.54, 0.0))
	p.color_ramp = fade
	p.mesh = _dust_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_one_shot(rock, p, at)


static func _one_shot(rock: Node, p: CPUParticles3D, at: Vector3) -> void:
	var host := _host(rock)
	if host == null:
		p.free()
		return
	p.one_shot = true
	p.explosiveness = 0.95
	host.add_child(p)
	p.global_position = at
	p.finished.connect(p.queue_free)
	p.emitting = true
