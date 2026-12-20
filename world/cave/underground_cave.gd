class_name UndergroundCave
extends Node3D
## One baked cave (CaveDefinition → assets/caves/<id>/, written by tools/gen_cave.py). It
##  · streams its chunk meshes and collision in on worker threads once the player comes within preload_distance,
##    and finishes one chunk per frame on the main thread (no frame builds a mesh or a shape from scratch);
##  · shows only the rooms the camera can see into (the bake's room-to-room visibility), and the rock round the
##    openings only while the outside can be seen;
##  · answers the world's questions about the ground under the hill from the bake's grids: floors on several
##    levels, cave air, water, sky light, which room a point is in, and where the heightmap is cut open.
## Props, formations, water, lights and sound are built by CaveDressing once the meshes are in.

signal entered(cave: UndergroundCave)
signal fully_loaded(cave: UndergroundCave)
signal unloaded

const CAVE_GROUP := &"cave_rock"
const MAX_TASKS := 3
const INTEGRATE_USEC := 2500  # main-thread budget per frame for finishing chunks

var def: CaveDefinition
var world: ForestWorld
var meta: Dictionary = {}
var bounds := AABB()
var rooms: Array = []
## How wet each room's rock is (0 dry .. 1 running water), from the authored plan (data/caves/<id>.json).
var room_wet: Dictionary = {}
## What each room's floor is: 0 mud, 1 gravel, 2 sand / silt (the plan's "floor").
var room_floor: Dictionary = {}
var room_index: Dictionary = {}  # id -> index
var dressing: Node3D
## The openings in the hillside: x, z of their middle and (y) their radius.
var openings: Array[Vector3] = []

# fine grid (bake voxel): floors / ceilings per column, the heightmap hole, water
var nx := 0
var nz := 0
var levels := 4
var g_lo := Vector2.ZERO
var vox := 0.5
var floors := PackedFloat32Array()
var ceils := PackedFloat32Array()
var hole := PackedByteArray()
# The baked hillside extends six four-neighbour steps past the aperture.
# Reserve its outer three steps for capsule clearance and the blend into the hill.
const CUT_CELLS := 3
const RIM_CELLS := 14
var rim_distance := PackedByteArray()
var water_level := PackedFloat32Array()
var water_flow := PackedFloat32Array()
# coarse grid (2 m): sky light reaching the air, and the room of each air cell
var cn := Vector3i.ZERO
var c_lo := Vector3.ZERO
var c_step := 2.0
var cam_vis := PackedByteArray()
var cam_room := PackedByteArray()

var rock_material: ShaderMaterial
var _chunks: Array = []          # meta chunk entries
var _nodes: Dictionary = {}      # chunk index -> [MeshInstance3D, StaticBody3D]
var _queued: Array[int] = []
var _tasks: Dictionary = {}      # chunk index -> WorkerThreadPool task id
var _done: Dictionary = {}       # chunk index -> decoded arrays (filled by worker threads)
var _mutex := Mutex.new()
var _state := 0                  # 0 idle, 1 loading, 2 loaded
var _vis_t := 0.0
var _cam_room := -1
var _cam_inside := false
var _visible_rooms: Dictionary = {}
var load_started_msec := 0
var load_finished_msec := 0


func setup(w: ForestWorld, d: CaveDefinition) -> bool:
	world = w
	def = d
	name = "Cave_%s" % d.id
	var text := FileAccess.get_file_as_string(d.bake_dir.path_join("meta.json"))
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("UndergroundCave: %s has no bake (run tools/gen_cave.py %s)" % [d.bake_dir, d.id])
		return false
	meta = parsed
	var lo: Array = meta.lo
	var hi: Array = meta.hi
	bounds = AABB(Vector3(lo[0], lo[1], lo[2]), Vector3(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]))
	rooms = meta.rooms
	for i in rooms.size():
		room_index[rooms[i].id] = i
	_chunks = meta.chunks
	var plan: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/caves/%s.json" % d.id))
	if plan is Dictionary:
		for e: Dictionary in plan.get("elements", []):
			room_wet[String(e.id)] = float(e.get("wet", 0.3))
			room_floor[String(e.id)] = int(e.get("floor", 1))
	_load_grids()
	rock_material = CaveMaterials.rock()
	return true


func _load_grids() -> void:
	var raw := _read_packed(def.bake_dir.path_join("grids.bin"))
	if raw.size() < 16:
		push_error("UndergroundCave: grids.bin missing")
		return
	nx = raw.decode_u32(4)
	nz = raw.decode_u32(8)
	levels = raw.decode_u32(12)
	g_lo = Vector2(raw.decode_float(16), raw.decode_float(20))
	vox = raw.decode_float(24)
	var o := 28
	var n := nx * nz
	floors = raw.slice(o, o + n * levels * 4).to_float32_array()
	o += n * levels * 4
	ceils = raw.slice(o, o + n * levels * 4).to_float32_array()
	o += n * levels * 4
	hole = raw.slice(o, o + n)
	_measure_rim()
	o += n
	water_level = raw.slice(o, o + n * 4).to_float32_array()
	o += n * 4
	water_flow = raw.slice(o, o + n * 12).to_float32_array()
	o += n * 12
	cn = Vector3i(raw.decode_u32(o), raw.decode_u32(o + 4), raw.decode_u32(o + 8))
	c_lo = Vector3(raw.decode_float(o + 12), raw.decode_float(o + 16), raw.decode_float(o + 20))
	c_step = raw.decode_float(o + 24)
	o += 28
	var m := cn.x * cn.y * cn.z
	cam_vis = raw.slice(o, o + m)
	o += m
	cam_room = raw.slice(o, o + m)


## Match the four-neighbour expansion in gen_cave.py. The same field drives
## the terrain cut, the player's collision handover and the exposed soil.
func _measure_rim() -> void:
	rim_distance.resize(hole.size())
	rim_distance.fill(RIM_CELLS)
	var queue := PackedInt32Array()
	for i in hole.size():
		if hole[i]:
			rim_distance[i] = 0
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var next := rim_distance[i] + 1
		if next >= RIM_CELLS:
			continue
		for j: int in [i - 1, i + 1, i - nx, i + nx]:
			if j < 0 or j >= hole.size() or absi(j % nx - i % nx) > 1:
				continue
			if rim_distance[j] > next:
				rim_distance[j] = next
				queue.append(j)


static func _read_packed(path: String) -> PackedByteArray:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 4:
		return PackedByteArray()
	var size := bytes.decode_u32(0)
	return bytes.slice(4).decompress(size, FileAccess.COMPRESSION_DEFLATE)


# ---------------------------------------------------------------- queries

## Index of the bake column nearest (x, z), or -1 outside the cave's box.
func _col(x: float, z: float) -> int:
	var ix := roundi((x - g_lo.x) / vox)
	var iz := roundi((z - g_lo.y) / vox)
	if ix < 0 or iz < 0 or ix >= nx or iz >= nz:
		return -1
	return iz * nx + ix


## Floor and ceiling of the air interval holding height y in column c (Vector2(NAN, NAN) if none).
## A point up to `step` above a floor (standing on it) or `below` under it still counts as on it.
func _interval(c: int, y: float, step := 0.6, below := 0.2) -> Vector2:
	if c < 0:
		return Vector2(NAN, NAN)
	var best := Vector2(NAN, NAN)
	var base := c * levels
	for k in levels:
		var f := floors[base + k]
		if f < -500.0:
			break
		var cl := ceils[base + k]
		if f <= y + step and cl > y - below:
			if is_nan(best.x) or f > best.x:
				best = Vector2(f, cl)
	return best


## The cave floor under p (bilinear over the four columns round it, each on its own matching level); NAN if p is
## not in the cave's air.
func floor_at(p: Vector3) -> float:
	var fx := (p.x - g_lo.x) / vox
	var fz := (p.z - g_lo.y) / vox
	var ix := floori(fx)
	var iz := floori(fz)
	var u := fx - ix
	var v := fz - iz
	var acc := 0.0
	var wsum := 0.0
	for k in 4:
		var dx := k & 1
		var dz := k >> 1
		var cx := ix + dx
		var cz := iz + dz
		if cx < 0 or cz < 0 or cx >= nx or cz >= nz:
			continue
		var iv := _interval(cz * nx + cx, p.y)
		if is_nan(iv.x):
			continue
		var w := (u if dx == 1 else 1.0 - u) * (v if dz == 1 else 1.0 - v)
		acc += iv.x * w
		wsum += w
	if wsum < 0.05:
		var iv0 := _interval(_col(p.x, p.z), p.y)
		return iv0.x
	return acc / wsum


## Headroom over the floor at p (ceiling − floor), INF under the open sky, NAN outside the cave's air.
func clearance_at(p: Vector3) -> float:
	var iv := _interval(_col(p.x, p.z), p.y)
	if is_nan(iv.x):
		return NAN
	return iv.y - iv.x if iv.y < 9000.0 else INF


## True in the cave's own air: under its rock, or in an opening below the hillside it cuts.
func in_cave_air(p: Vector3) -> bool:
	var c := _col(p.x, p.z)
	if c < 0:
		return false
	var iv := _interval(c, p.y, 0.6, 0.3)
	if is_nan(iv.x):
		return false
	if iv.y < 9000.0:
		return true
	return iv.x < world.height_at(p.x, p.z) - 0.3


## Rock right over p (the floor-to-ceiling interval at p has a ceiling).
func roofed_at(p: Vector3) -> bool:
	var iv := _interval(_col(p.x, p.z), p.y + 0.3)
	return not is_nan(iv.x) and iv.y < 9000.0


## The heightmap is cut open here (an opening of the cave): it is neither drawn nor solid for the player.
func hole_at(x: float, z: float) -> bool:
	var c := _col(x, z)
	return c >= 0 and hole[c] != 0


## Whether a body at p should pass through the heightmap (it is in the cave, or over one of its openings).
func terrain_ghost(p: Vector3) -> bool:
	if not bounds.grow(2.0).has_point(p):
		return false
	if not is_ready_near(p):
		return false
	var col := _col(p.x, p.z)
	if col >= 0 and rim_distance[col] <= CUT_CELLS + 1:
		return true
	return in_cave_air(p + Vector3.UP * 0.3)


## Water surface over p (NAN if none) and its flow (x, z, speed).
func water_at(p: Vector3) -> float:
	var c := _col(p.x, p.z)
	if c < 0:
		return NAN
	var lv := water_level[c]
	if lv < -500.0:
		return NAN
	var iv := _interval(c, minf(p.y, lv - 0.05), 0.6, 0.3)
	if is_nan(iv.x) or iv.x > lv:
		return NAN
	if p.y > lv + 2.5:
		return NAN
	return lv


func water_flow_at(p: Vector3) -> Vector3:
	var c := _col(p.x, p.z)
	if c < 0:
		return Vector3.ZERO
	return Vector3(water_flow[c * 3], water_flow[c * 3 + 1], water_flow[c * 3 + 2])


func _cell(p: Vector3) -> int:
	var i := Vector3i(floori((p.x - c_lo.x) / c_step), floori((p.y - c_lo.y) / c_step), floori((p.z - c_lo.z) / c_step))
	if i.x < 0 or i.y < 0 or i.z < 0 or i.x >= cn.x or i.y >= cn.y or i.z >= cn.z:
		return -1
	return (i.z * cn.y + i.y) * cn.x + i.x


## Daylight that reaches the air at p from the sky (0 deep inside … 1 under the open sky), smoothed over the
## 2 m cells round it. Outside the cave's box: 1.
func sky_at(p: Vector3) -> float:
	if not bounds.has_point(p):
		return 1.0
	var f := Vector3((p.x - c_lo.x) / c_step - 0.5, (p.y - c_lo.y) / c_step - 0.5, (p.z - c_lo.z) / c_step - 0.5)
	var i := Vector3i(floori(f.x), floori(f.y), floori(f.z))
	var t := f - Vector3(i)
	var acc := 0.0
	var wsum := 0.0
	for k in 8:
		var d := Vector3i(k & 1, (k >> 1) & 1, (k >> 2) & 1)
		var j := i + d
		if j.x < 0 or j.y < 0 or j.z < 0 or j.x >= cn.x or j.y >= cn.y or j.z >= cn.z:
			continue
		var idx := (j.z * cn.y + j.y) * cn.x + j.x
		if cam_room[idx] == 255 and cam_vis[idx] == 0:
			continue  # rock or the open sky: no cell of air to read
		var w := (t.x if d.x else 1.0 - t.x) * (t.y if d.y else 1.0 - t.y) * (t.z if d.z else 1.0 - t.z)
		acc += cam_vis[idx] / 255.0 * w
		wsum += w
	if wsum < 0.01:
		return 0.0 if in_cave_air(p) else 1.0
	return acc / wsum


## Room index of the air at p (-1 when not in a room).
func room_at(p: Vector3) -> int:
	var idx := _cell(p)
	if idx < 0:
		return -1
	var r := cam_room[idx]
	if r != 255:
		return r
	# the 2 m cell is rock (a narrow passage): look round it
	for d: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var j := _cell(p + d * c_step)
		if j >= 0 and cam_room[j] != 255:
			return cam_room[j]
	return -1


func room_def(p: Vector3) -> Dictionary:
	var r := room_at(p)
	return rooms[r] if r >= 0 else {}


## The footstep sound for a foot at p on a floor of this normal: bare rock where it is steep, else the room's floor.
func step_sound(p: Vector3, normal: Vector3) -> StringName:
	if normal.y < 0.9:
		return &"step_stone"
	match int(room_floor.get(String(room_def(p).get("id", "")), 1)):
		0:
			return &"step_mud"
		2:
			return &"step_sand"
	return &"step_gravel"


## How wet the rock underfoot at p is (0..1): the room's own, and soaked at the edge of the cave's water.
func wet_at(p: Vector3) -> float:
	var r := room_def(p)
	var w := float(room_wet.get(String(r.get("id", "")), 0.3))
	for off: Vector3 in [Vector3.ZERO, Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0), Vector3(0, 0, 1.5), Vector3(0, 0, -1.5)]:
		var lv := water_at(p + off)
		if not is_nan(lv) and absf(lv - p.y) < 1.0:
			return maxf(w, 0.9)
	return w


## Air temperature at p: the cave's steady cold deep in, the weather's near the openings.
func temperature_at(p: Vector3, outside: float) -> float:
	var r := room_def(p)
	var deep := float(r.get("temp", def.deep_temperature))
	return lerpf(deep, outside, clampf(sky_at(p) * 1.6, 0.0, 1.0))


# ---------------------------------------------------------------- streaming

func distance_to(p: Vector3) -> float:
	var q := p.clamp(bounds.position, bounds.end)
	return q.distance_to(p)


## The chunks under p are in (meshes and collision), or the cave is not streaming at all there.
func is_ready_near(p: Vector3) -> bool:
	if _state == 0:
		return false
	if _state == 2:
		return true
	for i in _chunks.size():
		if _nodes.has(i):
			continue
		var a: Array = _chunks[i].aabb
		var box := AABB(Vector3(a[0], a[1], a[2]), Vector3(a[3] - a[0], a[4] - a[1], a[5] - a[2])).grow(3.0)
		if box.has_point(p):
			return false
	return true


func is_loaded() -> bool:
	return _state == 2


## Load every chunk now, on this thread (session start next to the cave, tests).
func load_now() -> void:
	if _state == 2:
		return
	_cancel_tasks()
	for i in _chunks.size():
		if not _nodes.has(i):
			_integrate(i, _decode(i))
	_finish_loading()


func _start_loading(from: Vector3) -> void:
	_state = 1
	load_started_msec = Time.get_ticks_msec()
	_queued.clear()
	for i in _chunks.size():
		if not _nodes.has(i):
			_queued.append(i)
	_queued.sort_custom(func(a: int, b: int) -> bool:
		return _chunk_center(a).distance_squared_to(from) < _chunk_center(b).distance_squared_to(from))


func _chunk_center(i: int) -> Vector3:
	var a: Array = _chunks[i].aabb
	return Vector3((a[0] + a[3]) * 0.5, (a[1] + a[4]) * 0.5, (a[2] + a[5]) * 0.5)


func _unload() -> void:
	for i: int in _nodes:
		for n: Node in _nodes[i]:
			n.queue_free()
	_nodes.clear()
	if dressing:
		dressing.queue_free()
		dressing = null
	_state = 0
	unloaded.emit()


func _process(_delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := cam.global_position
	var d := distance_to(at)
	if _state == 0 and d < def.preload_distance:
		_start_loading(at)
	elif _state != 0 and d > def.unload_distance:
		_cancel_tasks()
		_unload()
	if _state == 1:
		_stream()
	if _state != 0:
		_vis_t -= _delta
		if _vis_t <= 0.0:
			_vis_t = 0.12
			update_visibility(at)
	PerfMonitor.add_usec(&"cave", int(Time.get_ticks_usec() - t0))


func _stream() -> void:
	while _tasks.size() < MAX_TASKS and not _queued.is_empty():
		var i: int = _queued.pop_front()
		_tasks[i] = WorkerThreadPool.add_task(_decode_task.bind(i), false, "cave chunk")
	var t0 := Time.get_ticks_usec()
	var ready: Array = []
	_mutex.lock()
	ready = _done.keys()
	_mutex.unlock()
	for i: int in ready:
		if Time.get_ticks_usec() - t0 > INTEGRATE_USEC:
			break
		WorkerThreadPool.wait_for_task_completion(_tasks[i])
		_tasks.erase(i)
		_mutex.lock()
		var data: Dictionary = _done[i]
		_done.erase(i)
		_mutex.unlock()
		_integrate(i, data)
	if _queued.is_empty() and _tasks.is_empty():
		_finish_loading()


func _cancel_tasks() -> void:
	for i: int in _tasks:
		WorkerThreadPool.wait_for_task_completion(_tasks[i])
	_tasks.clear()
	_mutex.lock()
	_done.clear()
	_mutex.unlock()
	_queued.clear()


func _exit_tree() -> void:
	_cancel_tasks()


func _decode_task(i: int) -> void:
	var data := _decode(i)
	_mutex.lock()
	_done[i] = data
	_mutex.unlock()


## Reads a chunk file into mesh arrays and collision faces (worker thread: no scene or server calls).
func _decode(i: int) -> Dictionary:
	var raw := _read_packed(def.bake_dir.path_join(_chunks[i].file))
	var out := {"surfaces": [], "faces": PackedVector3Array(), "occ_verts": PackedVector3Array(), "occ_idx": PackedInt32Array()}
	if raw.size() < 36:
		return out
	var count := raw.decode_u32(8)
	var o := 12 + 24
	for s in count:
		var kind := raw.decode_u32(o)
		var nv := raw.decode_u32(o + 4)
		var ni := raw.decode_u32(o + 8)
		o += 12
		var verts := raw.slice(o, o + nv * 12).to_vector3_array()
		o += nv * 12
		var normals := raw.slice(o, o + nv * 12).to_vector3_array()
		o += nv * 12
		var colors := raw.slice(o, o + nv * 16).to_color_array()
		o += nv * 16
		var custom := raw.slice(o, o + nv * 4)
		o += nv * 4
		var idx := raw.slice(o, o + ni * 4).to_int32_array()
		o += ni * 4
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = idx
		if kind == 0:
			arrays[Mesh.ARRAY_COLOR] = colors
			arrays[Mesh.ARRAY_CUSTOM0] = custom
		else:
			# the hillside copy: the terrain shader needs tangents (along +x on the surface) and UVs like TerrainLod's
			var tangents := PackedFloat32Array()
			tangents.resize(nv * 4)
			var uvs := PackedVector2Array()
			uvs.resize(nv)
			for k in nv:
				# Keep the carved lip. Ease only the outer, upward-facing skirt onto
				# the live terrain before building either the render or physics mesh.
				var v := verts[k]
				var col := _col(v.x, v.z)
				if col >= 0 and normals[k].y > 0.45:
					var d := float(rim_distance[col])
					var blend := smoothstep(1.0, 4.0, d)
					var h := ForestWorld.bake_height(v.x, v.z)
					if absf(h - v.y) < 0.55:
						verts[k].y = lerpf(v.y, h - 0.035 * smoothstep(4.0, 6.0, d), blend)
						var normal := Vector3(ForestWorld.bake_height(v.x - 0.5, v.z) - ForestWorld.bake_height(v.x + 0.5, v.z),
							1.0, ForestWorld.bake_height(v.x, v.z - 0.5) - ForestWorld.bake_height(v.x, v.z + 0.5)).normalized()
						normals[k] = normals[k].lerp(normal, blend).normalized()
				var t := TerrainLod._tangent(normals[k])
				tangents[k * 4] = t.x
				tangents[k * 4 + 1] = t.y
				tangents[k * 4 + 2] = t.z
				tangents[k * 4 + 3] = 1.0
				uvs[k] = Vector2(verts[k].x, verts[k].z) / 80.0
			arrays[Mesh.ARRAY_TANGENT] = tangents
			arrays[Mesh.ARRAY_TEX_UV] = uvs
		out.surfaces.append([kind, arrays])
		if kind == 0:  # the rock (not the hillside copy) hides what is beyond it: an occluder for the renderer
			var ov: PackedVector3Array = out.occ_verts
			var oi: PackedInt32Array = out.occ_idx
			var vb := ov.size()
			ov.append_array(verts)
			oi.resize(oi.size() + ni)
			for k in ni:
				oi[oi.size() - ni + k] = idx[k] + vb
			out.occ_verts = ov
			out.occ_idx = oi
		var faces: PackedVector3Array = out.faces
		var base := faces.size()
		faces.resize(base + ni)
		for k in ni:
			faces[base + k] = verts[idx[k]]
		out.faces = faces
	return out


func _integrate(i: int, data: Dictionary) -> void:
	if data.surfaces.is_empty():
		_nodes[i] = []
		return
	var mesh := ArrayMesh.new()
	var mats: Array[Material] = []
	for s: Array in data.surfaces:
		var fmt: int = (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) if s[0] == 0 else 0
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s[1], [], {}, fmt)
		mats.append(rock_material if s[0] == 0 else world._terrain_mat)
	var mi := MeshInstance3D.new()
	mi.name = "Chunk%d" % i
	mi.mesh = mesh
	for k in mats.size():
		mi.set_surface_override_material(k, mats[k])
	mi.set_instance_shader_parameter(&"cave_cover", 1.0)  # the hillside copy is the cut: the terrain shader keeps it
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# rock has a back side to the sun: both faces cast, so no light reaches in through a wall
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	mi.visibility_range_end = def.unload_distance
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "Rock%d" % i
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(CAVE_GROUP)
	body.add_to_group("terrain")
	var shape := ConcavePolygonShape3D.new()
	# Each wall already faces its own air. A reverse face underneath the
	# hillside can pin a capsule between the cover and the heightmap.
	shape.backface_collision = false
	shape.set_faces(data.faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.disabled = false
	body.add_child(cs)
	add_child(body)
	_nodes[i] = [mi, body]
	# Occlusion culling: from inside, the rock hides the forest, the hills and the camps beyond it, so only what an
	# opening shows is drawn (a room next to a mouth would otherwise draw the whole valley for a patch of daylight).
	var ov: PackedVector3Array = data.occ_verts
	if not ov.is_empty():
		var occ := ArrayOccluder3D.new()
		occ.set_arrays(ov, data.occ_idx)
		var oi := OccluderInstance3D.new()
		oi.name = "Occluder%d" % i
		oi.occluder = occ
		add_child(oi)
		_nodes[i].append(oi)
	mi.set_meta("rooms", _chunks[i].rooms)
	mi.set_meta("exterior", bool(_chunks[i].get("exterior", false)))


func _finish_loading() -> void:
	if _state == 2:
		return
	_state = 2
	load_finished_msec = Time.get_ticks_msec()
	if dressing == null:
		dressing = CaveDressing.new()
		dressing.name = "Dressing"
		add_child(dressing)
		dressing.call(&"build", self)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam:
		update_visibility(cam.global_position)
	fully_loaded.emit(self)


# ---------------------------------------------------------------- visibility

## Shows the rooms the camera can see into (and the rock round the openings while the outside is in view).
func update_visibility(at: Vector3) -> void:
	var inside := in_cave_air(at)
	var r := room_at(at) if inside else -1
	_cam_inside = inside
	_cam_room = r
	_visible_rooms.clear()
	var sees_outside := true
	if r >= 0:
		var room: Dictionary = rooms[r]
		for id: String in room.pvs:
			_visible_rooms[id] = true
		sees_outside = bool(room.outside)
	else:
		for room: Dictionary in rooms:
			if bool(room.outside):
				for id: String in room.pvs:
					_visible_rooms[id] = true
	for i: int in _nodes:
		var parts: Array = _nodes[i]
		if parts.is_empty():
			continue
		var mi := parts[0] as MeshInstance3D
		var show := sees_outside and bool(mi.get_meta("exterior"))
		if not show:
			for id: String in mi.get_meta("rooms"):
				if _visible_rooms.has(id):
					show = true
					break
		mi.visible = show
	if dressing:
		dressing.call(&"set_visible_rooms", _visible_rooms, sees_outside)


func camera_room() -> int:
	return _cam_room


func camera_inside() -> bool:
	return _cam_inside


func room_visible(id: String) -> bool:
	return _visible_rooms.has(id)
