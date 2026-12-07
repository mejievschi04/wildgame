class_name CaveFormations
extends RefCounted
## Procedural meshes for what drips and falls in a cave, unit-sized and instanced (MultiMesh) by CaveDressing:
##  · stalactite: hangs from the ceiling (y 0 → -1), a ringed, lumpy cone narrowing to a drip tip;
##  · stalagmite: rises from the floor (y 0 → 1), broad and rounded (splash-built, never a spike);
##  · column: the two grown together (y 0 → 1), waisted, flared at foot and head, fluted;
##  · rubble: a fractured block, flat-ish faces;
##  · root: a thin rootlet hanging through a crack (y 0 → -1).
## Several variants of each (seeded), so no two neighbours repeat.

const VARIANTS := 4
static var _cache: Dictionary = {}


static func mesh(kind: StringName, variant: int) -> ArrayMesh:
	var key := "%s_%d" % [kind, variant % VARIANTS]
	if not _cache.has(key):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(key) & 0x7fffffff
		match kind:
			&"stalactite":
				_cache[key] = _lathe(rng, 12, 9, -1.0, _stalactite_r)
			&"stalagmite":
				_cache[key] = _lathe(rng, 9, 10, 1.0, _stalagmite_r)
			&"column":
				_cache[key] = _lathe(rng, 18, 14, 1.0, _column_r)
			&"rubble":
				_cache[key] = _rubble(rng)
			&"root":
				_cache[key] = _root(rng)
	return _cache[key]


static func _stalactite_r(t: float, a: float, lump: float) -> float:
	# t 0 at the ceiling → 1 at the tip
	var r := pow(1.0 - t, 0.9) * (1.0 + 0.35 * exp(-t * 6.0))
	return maxf(r * (1.0 + lump * 0.16), 0.0)


static func _stalagmite_r(t: float, a: float, lump: float) -> float:
	var r := sqrt(maxf(1.0 - pow(t, 2.4), 0.0)) * (1.0 - 0.3 * t) * (1.0 + 0.4 * exp(-t * 9.0))
	return maxf(r * (1.0 + lump * 0.14), 0.0)


static func _column_r(t: float, a: float, lump: float) -> float:
	var r := 1.0 - 0.5 * pow(sin(PI * t), 1.3) + 0.6 * exp(-t * 7.0) + 0.45 * exp(-(1.0 - t) * 6.0)
	var flute := 0.1 * pow(0.5 + 0.5 * cos(a * 7.0 + t * 2.0), 3.0)
	return maxf(r * (1.0 + lump * 0.12) - flute, 0.05)


## Surface of revolution along y (dir: -1 hangs down, 1 stands up), rings × segments, radius profile f(t, angle,
## lump) with per-vertex lumps and a slight lean, closed at the far end.
static func _lathe(rng: RandomNumberGenerator, rings: int, seg: int, dir: float, f: Callable) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lean := Vector2(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.08, 0.08))
	var phase := rng.randf() * TAU
	var lumps := PackedFloat32Array()
	for i in (rings + 1) * seg:
		lumps.append(rng.randf_range(-1.0, 1.0))
	var pts: Array[PackedVector3Array] = []
	for i in rings + 1:
		var t := float(i) / rings
		var ring := PackedVector3Array()
		var off := lean * t * t
		for j in seg:
			var a := TAU * j / seg + phase
			var lump := lumps[i * seg + j] * 0.6 + sin(t * 9.0 + a * 2.0) * 0.4
			var r: float = f.call(t, a, lump)
			ring.append(Vector3(cos(a) * r + off.x, dir * t, sin(a) * r + off.y))
		pts.append(ring)
	for i in rings:
		for j in seg:
			var j1 := (j + 1) % seg
			var a := pts[i][j]
			var b := pts[i][j1]
			var c := pts[i + 1][j1]
			var d := pts[i + 1][j]
			_tri(st, a, b, c)
			_tri(st, a, c, d)
	# cap the root end (buried in rock anyway) and the tip
	var tip := Vector3(lean.x, dir * 1.0, lean.y)
	for j in seg:
		_tri(st, pts[rings][j], pts[rings][(j + 1) % seg], tip)
	st.generate_normals()
	return st.commit()


## Godot front faces wind clockwise seen from outside: orient each triangle away from the y axis.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var centre := (a + b + c) / 3.0
	var out := Vector3(centre.x, 0.0, centre.z)
	if out.length() < 0.001:
		out = Vector3(0, signf(centre.y), 0)
	if (b - a).cross(c - a).dot(out) > 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## A fractured block: an octahedron sphere subdivided twice, cut by a few planes and pushed about.
static func _rubble(rng: RandomNumberGenerator) -> ArrayMesh:
	var verts: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	var faces: Array = [[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4], [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5]]
	for _s in 2:
		var nf: Array = []
		var mid := {}
		for f: Array in faces:
			var m: Array[int] = []
			for e in 3:
				var a: int = f[e]
				var b: int = f[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mid.has(key):
					mid[key] = verts.size()
					verts.append(((verts[a] + verts[b]) * 0.5).normalized())
				m.append(mid[key])
			nf.append([f[0], m[0], m[2]])
			nf.append([m[0], f[1], m[1]])
			nf.append([m[2], m[1], f[2]])
			nf.append([m[0], m[1], m[2]])
		faces = nf
	var planes: Array[Plane] = []
	for k in 5:
		var n := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1)).normalized()
		planes.append(Plane(n, rng.randf_range(0.55, 0.8)))
	var squash := Vector3(rng.randf_range(0.8, 1.2), rng.randf_range(0.5, 0.8), rng.randf_range(0.8, 1.2))
	for i in verts.size():
		var v := verts[i] * (1.0 + rng.randf_range(-0.08, 0.08))
		for p in planes:
			var d := p.distance_to(v)
			if d > 0.0:
				v -= p.normal * d
		verts[i] = v * squash
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f: Array in faces:
		var a := verts[f[0]]
		var b := verts[f[1]]
		var c := verts[f[2]]
		var centre := (a + b + c) / 3.0
		if (b - a).cross(c - a).dot(centre) > 0.0:
			var t := b
			b = c
			c = t
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)
	st.generate_normals()
	return st.commit()


## A rootlet: a tapering, wandering strand with a couple of side hairs.
static func _root(rng: RandomNumberGenerator) -> ArrayMesh:
	var acc := BuildingVisuals.Acc.new()
	var mat := CaveMaterials.roots()
	var p := Vector3.ZERO
	var d := Vector3(rng.randf_range(-0.2, 0.2), -1.0, rng.randf_range(-0.2, 0.2)).normalized()
	var pts: Array[Vector3] = [p]
	for k in 6:
		d = (d + Vector3(rng.randf_range(-0.35, 0.35), -0.3, rng.randf_range(-0.35, 0.35))).normalized()
		p += d * (1.0 / 6.0)
		pts.append(p)
	for k in pts.size() - 1:
		var t := float(k) / (pts.size() - 1)
		acc.pole(0, mat, pts[k], pts[k + 1], lerpf(0.022, 0.004, t), lerpf(0.022, 0.004, t + 1.0 / 6.0), 5, false)
		if k in [2, 4]:
			var side := pts[k] + Vector3(rng.randf_range(-0.2, 0.2), -0.18, rng.randf_range(-0.2, 0.2))
			acc.pole(0, mat, pts[k], side, 0.006, 0.002, 4, false)
	return acc_mesh(acc)


## The mesh an Acc builds (all its stages in one), without leaving nodes behind.
static func acc_mesh(acc: BuildingVisuals.Acc) -> ArrayMesh:
	var holder := Node3D.new()
	acc.commit(holder)
	var out := ArrayMesh.new()
	for stage in holder.get_children():
		for mi in stage.get_children():
			var m := (mi as MeshInstance3D).mesh as ArrayMesh
			for s in m.get_surface_count():
				var arrays := m.surface_get_arrays(s)
				out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				out.surface_set_material(out.get_surface_count() - 1, m.surface_get_material(s))
	holder.free()
	return out
