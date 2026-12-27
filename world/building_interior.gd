class_name BuildingInterior
extends RefCounted
## The house models are exterior shells: from inside you see the back of the thatch and a flat black
## panel in the doorway. This lines the room (floor, walls, ceiling) with tiled materials and hides that panel.


## Gable rooms: half extents, eave, ridge, door width, door height, wall material, ceiling material.
const GABLE := {
	"Player_Hall": [4.0, 5.5, 1.52, 6.85, 1.45, 2.0, "Wattle", "Thatch"],
	"Player_House": [2.5, 3.2, 1.22, 4.45, 1.1, 1.75, "Wattle", "Thatch"],
	"Stone_Hall": [4.0, 5.75, 1.82, 6.05, 1.45, 2.0, "Rock", "Thatch"],
	"Stone_House": [2.6, 3.3, 1.52, 3.9, 1.1, 1.75, "Rock", "Thatch"],
	"Red_Hall": [4.0, 5.75, 1.25, 6.7, 1.45, 2.0, "Leather", "Leather"],
	"Red_House": [2.5, 3.3, 0.55, 4.05, 1.1, 1.7, "Leather", "Leather"],
	"Red_Hut": [2.0, 2.5, 0.5, 3.25, 1.0, 1.55, "Leather", "Leather"],
}
## Round rooms: radii, door width, door height, apex, wall material, ceiling material; then, where the shell is not a
## straight one about its own middle, how narrow the walls get at the top and how far back (z) the room sits.
const DOME := {
	"Player_Hut": [1.9, 1.9, 1.05, 1.7, 2.75, "Leather", "Leather", 0.78, -0.35],
	"Stone_Hut": [2.05, 2.05, 1.0, 1.6, 2.8, "Wattle", "Thatch"],
	"North_Hut": [1.85, 1.85, 0.95, 1.5, 2.5, "Leather", "Leather"],
	"North_House": [2.35, 2.7, 1.1, 1.7, 3.2, "Leather", "Leather"],
	"North_Hall": [3.2, 4.6, 1.35, 1.85, 4.55, "Leather", "Leather"],
}

const AGE := [Color.WHITE, Color("e6dfd1"), Color("d0c4b3"), Color("d0cecb")]
static var _shells: Dictionary = {}
static var _skins: Dictionary = {}
static var _blank: StandardMaterial3D


static func add(root: Node3D, model: String, tone: int = 0) -> void:
	_hide_shadow(root)
	_seal_shell(root, tone)
	if root.get_node_or_null("Interior"):
		return
	var room := Node3D.new()
	room.name = "Interior"
	if GABLE.has(model):
		root.add_child(room)
		_gable(room, GABLE[model])
	elif DOME.has(model):
		root.add_child(room)
		_dome(room, DOME[model])
	else:
		room.free()


static func _hide_shadow(root: Node) -> void:
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "Interior" or (mi.get_parent() and mi.get_parent().name == "Interior"):
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			if _is_shadow(mat):
				mi.set_surface_override_material(s, _shadow_blank())


static func _is_shadow(mat: Material) -> bool:
	if mat == null:
		return false
	if "Shadow" in mat.resource_name:
		return true
	if mat is BaseMaterial3D:
		var b := mat as BaseMaterial3D
		return b.albedo_texture == null and b.albedo_color.r < 0.06 and b.albedo_color.g < 0.05
	return false


static func _shadow_blank() -> StandardMaterial3D:
	if _blank == null:
		_blank = StandardMaterial3D.new()
		_blank.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_blank.alpha_scissor_threshold = 0.5
		_blank.albedo_color = Color(0, 0, 0, 0)
		_blank.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _blank


## The shell is built to be seen from outside, so its roof faces the wrong way. From inside those
## back faces vanish and the sky and the far trees show through. Draw them from both sides.
static func _seal_shell(root: Node3D, tone: int) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i)
			if mat is BaseMaterial3D:
				var key := [mat, tone]
				if not _shells.has(key):
					var m := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
					m.cull_mode = BaseMaterial3D.CULL_DISABLED
					m.albedo_color *= AGE[tone]
					m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					_shells[key] = m
				mi.set_surface_override_material(i, _shells[key])


static func _skin(name: String, scale: float) -> StandardMaterial3D:
	var key := "%s|%.2f" % [name, scale]
	if not _skins.has(key):
		var m := Graybox.tex(name, Color(0.92, 0.9, 0.86), scale).duplicate() as StandardMaterial3D
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		_skins[key] = m
	return _skins[key]


static func _gable(room: Node3D, s: Array) -> void:
	# Full footprint, not inset: a smaller liner left a ring of roof you could see the sky and the
	# trees through.
	var hx: float = s[0] + 0.08
	var hz: float = s[1] + 0.08
	var eave: float = s[2]
	var ridge: float = s[3]
	var door_w: float = s[4]
	var door_h: float = s[5]
	var wall := _skin(str(s[6]), 1.15)
	var ceil := _skin(str(s[7]), 0.85)
	var floor := SurfaceTool.new()
	floor.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(floor, Vector3(-hx, 0.04, -hz), Vector3(hx, 0.04, -hz), Vector3(hx, 0.04, hz), Vector3(-hx, 0.04, hz))
	_finish(room, floor, _skin("Mud", 0.65), "Floor")
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(walls, Vector3(-hx, 0.04, -hz), Vector3(-hx, eave, -hz), Vector3(-hx, eave, hz), Vector3(-hx, 0.04, hz))
	_quad(walls, Vector3(hx, 0.04, hz), Vector3(hx, eave, hz), Vector3(hx, eave, -hz), Vector3(hx, 0.04, -hz))
	_end_wall(walls, -hz, hx, eave, ridge, 0.0, 0.0, false)
	_end_wall(walls, hz, hx, eave, ridge, door_w, door_h, true)
	_finish(room, walls, wall, "Walls")
	var roof := SurfaceTool.new()
	roof.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(roof, Vector3(-hx, eave, -hz), Vector3(-hx, eave, hz), Vector3(0, ridge, hz), Vector3(0, ridge, -hz))
	_quad(roof, Vector3(hx, eave, hz), Vector3(hx, eave, -hz), Vector3(0, ridge, -hz), Vector3(0, ridge, hz))
	_finish(room, roof, ceil, "Ceiling")


## One gable end. `front` cuts a door on the +Z side (z is already the wall plane).
static func _end_wall(st: SurfaceTool, z: float, hx: float, eave: float, ridge: float,
		door_w: float, door_h: float, front: bool) -> void:
	var dw := door_w * 0.5 if front else 0.0
	var roof_at: Callable = func(x: float) -> float:
		return ridge + (eave - ridge) * absf(x) / maxf(hx, 0.01)
	if front:
		var edge: float = roof_at.call(dw)
		_quad(st, Vector3(-hx, 0.04, z), Vector3(-dw, 0.04, z), Vector3(-dw, edge, z), Vector3(-hx, eave, z))
		_quad(st, Vector3(dw, 0.04, z), Vector3(hx, 0.04, z), Vector3(hx, eave, z), Vector3(dw, edge, z))
		if door_h < edge - 0.05:
			_quad(st, Vector3(-dw, door_h, z), Vector3(dw, door_h, z), Vector3(dw, edge, z), Vector3(-dw, edge, z))
	else:
		_quad(st, Vector3(-hx, 0.04, z), Vector3(0, 0.04, z), Vector3(0, ridge, z), Vector3(-hx, eave, z))
		_quad(st, Vector3(0, 0.04, z), Vector3(hx, 0.04, z), Vector3(hx, eave, z), Vector3(0, ridge, z))


static func _dome(room: Node3D, s: Array) -> void:
	var rx: float = s[0] + 0.12
	var rz: float = s[1] + 0.12
	var door_w: float = s[2]
	var door_h: float = s[3]
	var apex: float = s[4]
	var wall_m := _skin(str(s[5]), 1.05)
	var ceil_m := _skin(str(s[6]), 0.8)
	var n := 20
	var door_a := atan2(door_w * 0.5, rz) + PI / n
	var floor := SurfaceTool.new()
	floor.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ceil := SurfaceTool.new()
	ceil.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lean: float = s[7] if s.size() > 7 else 1.0
	var back := Vector3(0, 0, s[8] if s.size() > 8 else 0.0)
	var top := Vector3(0, apex, 0) + back
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		var p0 := Vector3(sin(a0) * rx, 0.04, cos(a0) * rz) + back
		var p1 := Vector3(sin(a1) * rx, 0.04, cos(a1) * rz) + back
		var u0 := Vector3(sin(a0) * rx * lean, door_h, cos(a0) * rz * lean) + back
		var u1 := Vector3(sin(a1) * rx * lean, door_h, cos(a1) * rz * lean) + back
		_tri(floor, Vector3(0, 0.04, 0) + back, p0, p1)
		var gap := absf(wrapf((a0 + a1) * 0.5, -PI, PI)) < door_a
		if not gap:
			_quad(walls, p0, u0, u1, p1)
		_tri(ceil, u1, u0, top)
	_finish(room, floor, _skin("Mud", 0.65), "Floor")
	_finish(room, walls, wall_m, "Walls")
	_finish(room, ceil, ceil_m, "Ceiling")


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(st, a, b, c)
	_tri(st, a, c, d)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 0.000001:
		return
	n = n.normalized()
	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_normal(n)
	st.add_vertex(c)


static func _finish(parent: Node3D, st: SurfaceTool, mat: Material, node_name: String) -> void:
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	parent.add_child(mi)
