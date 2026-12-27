class_name TerrainLod
extends Node3D
## Draws the baked terrain (ForestWorld bake, ~2 m grid) in two levels:
##  · near: full-resolution chunks of CHUNK² cells in a (2·RADIUS+1)² window around the camera, streamed a few
##    per frame as the camera moves; each has a skirt so no crack shows against the far mesh.
##  · far: independently culled tiles from every fourth or eighth sample (~8 or 16 m), whose material discards its pixels
##    inside the loaded window (terrain.gdshader "hole").
## Both use the bake grid's triangulation, so what you see matches the collision and ForestWorld.height_at().

const CHUNK := 32            # cells per chunk side (~66 m)
const RADIUS := 3            # chunks on each side of the camera's chunk: a ~460 m window at 2 m
var _far_stride := 8  # must divide BAKE_N - 1
const BUILD_PER_FRAME := 1
const FAR_TILE_CELLS := 64   # independently culled blocks of coarse cells
const SKIRT := 1.5           # metres the chunk edges hang down under the far mesh

var world: ForestWorld
var material: ShaderMaterial
var far_material: ShaderMaterial
var far_mesh: Node3D
var _chunks: Dictionary = {}        # Vector2i -> MeshInstance3D
var _window := Rect2i()             # chunk window being loaded / shown
var _shown := Rect2i()              # window whose chunks are all built (the far mesh's hole)
var _center := Vector2i(-1, -1)
var _chunk_indices := PackedInt32Array()
var _skirt_vertices := PackedInt32Array()
# Retain two recently crossed rows for backtracking, without keeping their nodes alive.
const CACHE_LIMIT := 2 * (2 * RADIUS + 1)
var _recent: Dictionary = {}
var _queue: Array[Vector2i] = []


static func chunks_per_side() -> int:
	return (ForestWorld.BAKE_N - 1) / CHUNK


func build(w: ForestWorld, mat: ShaderMaterial, focus: Vector3) -> void:
	world = w
	material = mat
	far_material = mat.duplicate() as ShaderMaterial
	far_material.set_shader_parameter("far_mesh", true)
	far_mesh = Node3D.new()
	far_mesh.name = "FarTerrain"
	add_child(far_mesh)
	_far_stride = 4 if Settings.feature("view_dist") >= 1 else 8
	var far_cells := (ForestWorld.BAKE_N - 1) / _far_stride
	var indices := PackedInt32Array()
	_grid_indices(FAR_TILE_CELLS + 1, indices)
	for z in range(0, far_cells, FAR_TILE_CELLS):
		for x in range(0, far_cells, FAR_TILE_CELLS):
			var tile := MeshInstance3D.new()
			tile.mesh = _far_tile(x, z, indices)
			tile.material_override = far_material
			# The sun's shadow only reaches the full-resolution ground. The far tiles cover the whole map, so
			# leaving them in the shadow and GI passes shades kilometres of land the camera never resolves.
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tile.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			far_mesh.add_child(tile)
	# the first window is built at once, so the opening frames are not drawn from the coarse mesh
	_recenter(_chunk_of(focus))
	while not _queue.is_empty():
		_build_next()
	_finish_window()


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_process_work(delta)
	PerfMonitor.add_usec(&"terrain", int(Time.get_ticks_usec() - t0))


func _process_work(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var c := _chunk_of(cam.global_position)
	if c != _center:
		_recenter(c)
		_evict_far()
	for i in BUILD_PER_FRAME:
		if _queue.is_empty():
			break
		_build_next()
	if _queue.is_empty() and _shown != _window:
		_finish_window()


## The bake under a new pad changed: rebuild the full-resolution chunks that show it.
func rebuild_around(at: Vector3) -> void:
	var k := _chunk_of(at)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := k + Vector2i(dx, dz)
			_recent.erase(key)
			if not _chunks.has(key):
				continue
			var side := CHUNK * ForestWorld.BAKE_CELL
			var spot := Vector2(at.x, at.z) + Vector2.ONE * ForestWorld.HALF
			if Rect2(Vector2(key) * side, Vector2.ONE * side).grow(24.0).has_point(spot):
				(_chunks[key] as MeshInstance3D).mesh = _chunk_mesh(key)


func _chunk_of(p: Vector3) -> Vector2i:
	var n := chunks_per_side()
	var size := CHUNK * ForestWorld.BAKE_CELL
	return Vector2i(clampi(floori((p.x + ForestWorld.HALF) / size), 0, n - 1),
		clampi(floori((p.z + ForestWorld.HALF) / size), 0, n - 1))


func _recenter(c: Vector2i) -> void:
	_center = c
	var n := chunks_per_side()
	var lo := Vector2i(clampi(c.x - RADIUS, 0, n - 1), clampi(c.y - RADIUS, 0, n - 1))
	var hi := Vector2i(clampi(c.x + RADIUS, 0, n - 1), clampi(c.y + RADIUS, 0, n - 1))
	_window = Rect2i(lo, hi - lo + Vector2i.ONE)
	_queue.clear()
	for z in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var k := Vector2i(x, z)
			if not _chunks.has(k):
				_queue.append(k)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - c).length_squared() < (b - c).length_squared())


func _build_next() -> void:
	var k: Vector2i = _queue.pop_front()
	var mi := MeshInstance3D.new()
	mi.name = "Chunk_%d_%d" % [k.x, k.y]
	if _recent.has(k):
		mi.mesh = _recent[k]
		_recent.erase(k)
	else:
		mi.mesh = _chunk_mesh(k)
	mi.material_override = material
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)
	_chunks[k] = mi


## Every chunk of the new window is built: hide the far mesh under it and drop the chunks left behind (they stay
## until now, so the old window never shows a gap while the new one streams in).
func _finish_window() -> void:
	for k: Vector2i in _chunks.keys():
		if not _window.has_point(k):
			var chunk := _chunks[k] as MeshInstance3D
			if _recent.size() >= CACHE_LIMIT:
				_recent.erase(_recent.keys()[0])
			_recent[k] = chunk.mesh
			chunk.queue_free()
			_chunks.erase(k)
	_shown = _window
	var size := CHUNK * ForestWorld.BAKE_CELL
	var lo := Vector2(_window.position) * size - Vector2.ONE * ForestWorld.HALF
	var hi := Vector2(_window.end) * size - Vector2.ONE * ForestWorld.HALF
	far_material.set_shader_parameter("hole", Vector4(lo.x, lo.y, hi.x, hi.y))


func loaded_chunk_count() -> int:
	return _chunks.size()


func is_full_resolution(x: float, z: float) -> bool:
	return _chunks.has(_chunk_of(Vector3(x, 0.0, z)))


## Chunks more than a ring outside the camera window are dropped even if a new window is still streaming.
## Otherwise walking forever, or oscillating on a boundary, keeps every chunk that was ever built.
func _evict_far() -> void:
	if _center.x < 0:
		return
	var limit := RADIUS + 2
	var removed := false
	for k: Vector2i in _chunks.keys():
		if maxi(absi(k.x - _center.x), absi(k.y - _center.y)) <= limit:
			continue
		(_chunks[k] as Node).queue_free()
		_chunks.erase(k)
		removed = true
	if removed:
		_fit_hole()


func _fit_hole() -> void:
	if _chunks.is_empty():
		return
	var lo := Vector2i(2147483647, 2147483647)
	var hi := Vector2i(-2147483648, -2147483648)
	for k: Vector2i in _chunks.keys():
		lo.x = mini(lo.x, k.x)
		lo.y = mini(lo.y, k.y)
		hi.x = maxi(hi.x, k.x + 1)
		hi.y = maxi(hi.y, k.y + 1)
	var size := CHUNK * ForestWorld.BAKE_CELL
	var a := Vector2(lo) * size - Vector2.ONE * ForestWorld.HALF
	var b := Vector2(hi) * size - Vector2.ONE * ForestWorld.HALF
	far_material.set_shader_parameter("hole", Vector4(a.x, a.y, b.x, b.y))


# ---------------------------------------------------------------- meshes

static func _tangent(nrm: Vector3) -> Vector3:
	# along +x (the UV's u), on the surface
	return Vector3(nrm.y, -nrm.x, 0.0).normalized()


static func _arrays(verts: PackedVector3Array, normals: PackedVector3Array, idx: PackedInt32Array) -> Array:
	var uvs := PackedVector2Array()
	uvs.resize(verts.size())
	var tangents := PackedFloat32Array()
	tangents.resize(verts.size() * 4)
	for i in verts.size():
		uvs[i] = Vector2(verts[i].x, verts[i].z) / 80.0
		var t := _tangent(normals[i])
		tangents[i * 4] = t.x
		tangents[i * 4 + 1] = t.y
		tangents[i * 4 + 2] = t.z
		tangents[i * 4 + 3] = 1.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


## Quads (a b / c d) split along b–c, like the bake's triangulation (u + v <= 1).
static func _grid_indices(n: int, idx: PackedInt32Array) -> void:
	for iz in n - 1:
		for ix in n - 1:
			var a := iz * n + ix
			idx.append_array([a, a + 1, a + n, a + 1, a + n + 1, a + n])


func _far_tile(x: int, z: int, indices: PackedInt32Array) -> ArrayMesh:
	var n := FAR_TILE_CELLS + 1
	var bake := ForestWorld._bake
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(n * n)
	normals.resize(n * n)
	for iz in n:
		var bz := (z + iz) * _far_stride
		for ix in n:
			var bx := (x + ix) * _far_stride
			verts[iz * n + ix] = Vector3(-ForestWorld.HALF + bx * ForestWorld.BAKE_CELL, bake[bz * ForestWorld.BAKE_N + bx],
				-ForestWorld.HALF + bz * ForestWorld.BAKE_CELL)
			normals[iz * n + ix] = ForestWorld.bake_normal(bx, bz, _far_stride)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(verts, normals, indices))
	return mesh


func _chunk_mesh(k: Vector2i) -> ArrayMesh:
	var n := CHUNK + 1
	var bake := ForestWorld._bake
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(n * n + 4 * n)
	normals.resize(n * n + 4 * n)
	for iz in n:
		var bz := k.y * CHUNK + iz
		for ix in n:
			var bx := k.x * CHUNK + ix
			verts[iz * n + ix] = Vector3(-ForestWorld.HALF + bx * ForestWorld.BAKE_CELL, bake[bz * ForestWorld.BAKE_N + bx],
				-ForestWorld.HALF + bz * ForestWorld.BAKE_CELL)
			normals[iz * n + ix] = ForestWorld.bake_normal(bx, bz)
	if _chunk_indices.is_empty():
		_grid_indices(n, _chunk_indices)
		for edge in 4:
			var first: int = [0, (n - 1) * n, 0, n - 1][edge]
			var stride := 1 if edge < 2 else n
			for j in n:
				var a := first + j * stride
				var b := n * n + _skirt_vertices.size()
				_skirt_vertices.append(a)
				if j < n - 1:
					_chunk_indices.append_array([a, a + stride, b, a + stride, b + 1, b])
	for j in _skirt_vertices.size():
		var i := _skirt_vertices[j]
		verts[n * n + j] = verts[i] - Vector3.UP * SKIRT
		normals[n * n + j] = normals[i]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(verts, normals, _chunk_indices))
	return mesh
