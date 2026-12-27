class_name TreeNode
extends ResourceNode
## Fellable tree. Lifecycle:
##   STANDING  — axe hits deepen a notch on the chopper's side, chips fly, the crown shudders
##   FALLING   — creak, then the trunk rotates around a hinge at the stump with gravity (α = 3g/2L·sinθ),
##               lands on the terrain with a small rebound, dust + leaves, camera shake, hurts anyone underneath
##   FALLEN    — buck the lying trunk into logs (wood per hit); branches dropped as sticks on landing
##   CLEARED   — only the stump remains; the tree regrows after `regrow` simulated seconds
## Visuals are the scanned/generated tree assets; physics of the fall is kinematic (deterministic, saveable).

enum Stage { STANDING, FALLING, FALLEN, CLEARED }
const DEFAULT_CUT := 0.6
const CREAK_TIME := 0.9
const FALL_RUSH_LEAD := 0.94
const FALL_DAMAGE := 45.0

var stage: Stage = Stage.STANDING
var species: StringName
var fell_hits := 6
var chop := 0
var fall_dir := Vector3(0, 0, 1)
var fall_angle := 0.0
var fall_vel := 0.0
var final_angle := deg_to_rad(86.0)
var height := 12.0
## Height of the cut = height of the first axe impact (you chop where you aim).
var cut_h := DEFAULT_CUT

var _pivot: Node3D
var _tree: Node3D
var _stump: Node3D
var _notch: MeshInstance3D
var _log_shape: CollisionShape3D
var _creak_t := 0.0
var _bounced := false
var _fall_rush_played := false
var _player_struck := false
var _wobble := 0.0
var _wobble_t := 0.0
var _trunk_r := 0.3  # real bark radius at the cut height (from the model, see _trunk_at)
var _trunk_c := Vector2.ZERO  # trunk centre (x, z) at the cut height, node space
var _trunk_bias := Vector2.ZERO  # model-space slide that puts the trunk at chop height on the node axis
var _holder: Node3D
var _stump_post: MeshInstance3D
var _stump_top: MeshInstance3D
var _size := 1.0
var _tree_path := ""
var _debris: Node3D  # wood chips left on the ground by chopping (visual only)
## Felled trees keep their crown until it is cut off (LIMB_HITS blows on the lying tree): then the branches drop
## as sticks and the bare trunk can be bucked into logs.
const LIMB_HITS := 2
var limb := 0

## Trunk cross-sections per tree asset: [[y, cx, cz, r], ...] (unscaled model space, sorted by y).
static var _trunk_profiles: Dictionary = {}
## Measured slices for the jungle tree, whose irregular mesh has no modeled bark rings.
## The last three columns are the generated bark UV, facet count and facet rotation.
const JUNGLE_TRUNK_PROFILE := [
	[0.45, 0.08, 0.11, 1.30, 0.60, 16, 0.0],
	[0.80, 0.10, 0.14, 1.12, 0.28, 16, 0.0],
	[1.10, 0.12, 0.19, 1.02, 0.01, 16, 0.0],
	[1.60, 0.12, 0.16, 0.76, -0.44, 16, 0.0],
	[2.00, 0.04, 0.18, 0.66, -0.80, 16, 0.0],
	[3.00, 0.06, 0.16, 0.53, -1.70, 16, 0.0],
	[5.00, 0.05, 0.17, 0.45, -3.50, 16, 0.0],
	[8.00, 0.08, 0.16, 0.39, -6.20, 16, 0.0],
	[11.00, 0.10, 0.22, 0.34, -8.90, 16, 0.0],
]
static var _chip_mesh: Mesh
static var _chip_mat: Material
static var _bark_chip_mat: Material
const MAX_DEBRIS := 36
## Trees are sunk this far so the root flare meets the ground on slopes (model y=0 is the base of the trunk).
const SINK := 0.3
static var _notch_mat: Material


# ---------------------------------------------------------------- build

func _build(s: float) -> void:
	if species == &"":
		species = &"alder"
		if kind == &"tree_pine":
			species = &"pine" if absi(hash(node_id + "sp")) % 10 < 3 else &"spruce"
	fell_hits = int(cfg.get("fell_hits", 6))
	_pivot = Node3D.new()
	_pivot.name = "FallPivot"
	_pivot.position = Vector3(0, cut_h, 0)
	add_child(_pivot)
	var holder := Node3D.new()
	holder.position = Vector3(0, -cut_h, 0)
	holder.rotation.y = _visual.rotation.y
	_pivot.add_child(holder)
	_holder = holder
	_tree_path = AssetLib.pick(AssetLib.TREES[species], node_id)
	_tree = AssetLib.instance(_tree_path)
	_size = s * AssetLib.TREE_MODEL_SCALE
	_tree.scale = Vector3.ONE * _size
	_tree.position.y = -SINK  # root flare into the ground so the base never floats on a slope
	holder.add_child(_tree)
	_align_trunk()
	height = maxf(AssetLib.aabb(_tree).size.y * _size, 6.0)
	capacity = logs_for_height(height)
	remaining = capacity
	_add_lod()
	# Stump = scanned root flare + a bark post up to the cut + fresh-wood cut face.
	_stump = Node3D.new()
	add_child(_stump)
	var roots := AssetLib.instance(AssetLib.pick(AssetLib.TREES[&"stump"], node_id))
	roots.scale = Vector3.ONE * 0.42
	roots.rotation.y = _visual.rotation.y
	_stump.add_child(roots)
	_stump_post = Graybox.part_mat(_stump, Graybox.cylinder(1, 1, 1, 14), Graybox.tex("Log", Color.WHITE, 2.0))
	_stump_top = Graybox.part_mat(_stump, Graybox.cylinder(1, 1, 1, 14), Graybox.tex("CutWood", Color(1.15, 1.05, 0.9), 4.0))
	_notch = MeshInstance3D.new()
	_notch.material_override = _notch_material()
	_notch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_notch.visible = false
	add_child(_notch)
	_debris = Node3D.new()
	_debris.name = "ChipDebris"
	add_child(_debris)
	_apply_cut_height()
	var t1 := _trunk_at(1.0)
	_shape = Graybox.add_shape(self, Graybox.cyl_shape(t1.z, height), Vector3(t1.x, height * 0.5, t1.y))
	_log_shape = Graybox.add_shape(self, Graybox.cyl_shape(t1.z * 0.95, height - cut_h))
	_log_shape.disabled = true


func _apply_cut_height() -> void:
	_pivot.position.y = cut_h
	_holder.position.y = -cut_h
	var t := _trunk_at(cut_h)
	_trunk_c = Vector2(t.x, t.y)
	_trunk_r = t.z
	var r := _trunk_r * 0.98
	_stump_post.scale = Vector3(r, cut_h, r)
	_stump_post.position = Vector3(_trunk_c.x, cut_h * 0.5, _trunk_c.y)
	_stump_top.scale = Vector3(r * 0.97, 0.012, r * 0.97)
	_stump_top.position = Vector3(_trunk_c.x, cut_h, _trunk_c.y)
	if _log_shape and _log_shape.shape is CylinderShape3D:
		(_log_shape.shape as CylinderShape3D).height = height - cut_h


## Trunk at height y (node space): Vector3(centre x, centre z, bark radius), measured from the tree model's
## bark rings and interpolated, so the notch, chips and collision sit on the real bark of this exact tree.
## Model-space centre and radius of the stem at unscaled height `uy`: [cx, cz, r].
func _ring(uy: float) -> Array:
	var prof := _trunk_profile()
	var a: Array = prof[0]
	var b: Array = prof[prof.size() - 1]
	for i in prof.size() - 1:
		if float(prof[i + 1][0]) >= uy:
			a = prof[i]
			b = prof[i + 1]
			break
	var k := clampf((uy - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001), 0.0, 1.0)
	return [lerpf(a[1], b[1], k), lerpf(a[2], b[2], k), lerpf(a[3], b[3], k)]


## Slide the model so the stem at chop height grows out of the node, not off to one side of it.
func _align_trunk() -> void:
	var ring: Array = _ring((DEFAULT_CUT + SINK) / _size)
	_trunk_bias = Vector2(ring[0], ring[1])
	_tree.position.x -= _trunk_bias.x * _size
	_tree.position.z -= _trunk_bias.y * _size


func _trunk_at(y: float) -> Vector3:
	var ring: Array = _ring((y + SINK) / _size)
	var c := Vector3(ring[0] - _trunk_bias.x, 0.0, ring[1] - _trunk_bias.y) * _size
	c = Basis(Vector3.UP, _visual.rotation.y) * c
	return Vector3(c.x, c.z, ring[2] * _size)


## [sides, phase] of the model trunk's facets at height y (from the nearest measured ring below).
func _facets(y: float) -> Array:
	var prof := _trunk_profile()
	var uy := (y + SINK) / _size
	var best: Array = prof[0]
	for e: Array in prof:
		if float(e[0]) <= uy + 0.01:
			best = e
	return [int(best[5]), float(best[6])]


## Radius of the model's faceted (flat-sided) trunk in model-space direction a, given its vertex radius.
static func _poly_r(a: float, vertex_r: float, facet: Array) -> float:
	var step := TAU / float(facet[0])
	var local := fposmod(a - float(facet[1]), step) - step * 0.5
	return vertex_r * cos(step * 0.5) / cos(local)


## Bark texture v at height y (node space), interpolated from the model's own rings.
func _bark_v(y: float) -> float:
	var prof := _trunk_profile()
	var uy := (y + SINK) / _size
	for i in prof.size() - 1:
		if float(prof[i + 1][0]) >= uy:
			var k := clampf((uy - float(prof[i][0])) / maxf(float(prof[i + 1][0]) - float(prof[i][0]), 0.001), 0.0, 1.0)
			return lerpf(prof[i][4], prof[i + 1][4], k)
	var l: Array = prof[prof.size() - 1]
	return float(l[4]) - 0.9 * (uy - float(l[0]))


## Scans lack horizontal rings. Sample the bark at regular heights, following
## the nearest stem through a fork instead of assuming it stays on the Y axis.
func _scan_profile(arrays: Array, xf: Transform3D) -> Array:
	var verts: PackedVector3Array = xf * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var slices := {}
	const STEP := 0.4
	for f in range(0, idx.size(), 3):
		for k in 3:
			var a := verts[idx[f + k]]
			var b := verts[idx[f + (k + 1) % 3]]
			for j in range(maxi(1, ceili(a.y / STEP)), ceili(b.y / STEP)):
				var p := a.lerp(b, (j * STEP - a.y) / (b.y - a.y))
				if not slices.has(j):
					slices[j] = []
				slices[j].append(Vector2(p.x, p.z))
	var levels := slices.keys()
	levels.sort()
	var result := []
	var centre := Vector2.ZERO
	var radius := 0.35
	for j: int in levels:
		var pts: Array = slices[j]
		if pts.size() < 3:
			continue
		if result.is_empty():
			for p: Vector2 in pts:
				centre += p
			centre /= pts.size()
		var nearest := INF
		for p: Vector2 in pts:
			nearest = minf(nearest, p.distance_to(centre))
		var limit := nearest + maxf(radius * 1.6, 0.28)
		var ring := PackedVector2Array()
		for p: Vector2 in pts:
			if p.distance_to(centre) <= limit:
				ring.append(p)
		centre = Vector2.ZERO
		for p in ring:
			centre += p
		centre /= ring.size()
		radius = 0.0
		for p in ring:
			radius += centre.distance_to(p)
		radius = clampf(radius / ring.size(), 0.09, 0.65)
		result.append([j * STEP, centre.x, centre.y, radius, 1.0 - 0.9 * j * STEP, 12, 0.0])
	return result


func _trunk_profile() -> Array:
	if _tree_path == AssetLib.JUNGLE_TREE:
		return JUNGLE_TRUNK_PROFILE
	if _trunk_profiles.has(_tree_path):
		return _trunk_profiles[_tree_path]
	var rings := {}
	var ring_v := {}  # texture v of each ring, so our cut section continues the model's bark exactly
	var bark := _tree.find_children("*", "MeshInstance3D", true, false)
	if not bark.is_empty():
		var mi := bark[0] as MeshInstance3D
		var xf := Transform3D()
		var n: Node = mi
		while n != null and n != _tree:  # model space, without the per-tree scale on _tree itself
			xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var arrays := mi.mesh.surface_get_arrays(0)  # surface 0 = bark
		if species in [&"jungle", &"pine", &"palm"] and arrays[Mesh.ARRAY_INDEX] != null:
			var scanned := _scan_profile(arrays, xf)
			if scanned.size() >= 2:
				_trunk_profiles[_tree_path] = scanned
				return scanned
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var tex: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		for i in verts.size():
			var w := xf * verts[i]
			if w.y < 12.0:
				var key := snappedf(w.y, 0.05)
				if not rings.has(key):
					rings[key] = []
					ring_v[key] = []
				rings[key].append(w)
				if i < tex.size():
					ring_v[key].append(tex[i].y)
	var prof: Array = []
	var keys := rings.keys()
	keys.sort()
	for key: float in keys:
		var pts: Array = rings[key]
		if pts.size() < 6:  # branch stubs, not a trunk ring
			continue
		var c := Vector3.ZERO
		for w: Vector3 in pts:
			c += w
		c /= pts.size()
		var r := 0.0
		for w: Vector3 in pts:
			r += Vector2(w.x - c.x, w.z - c.z).length()
		# Mean vertex radius of a ~10-sided ring; the flat faces sit a little further in.
		var vv := 0.0
		for x: float in ring_v.get(key, []):
			vv += x
		vv = vv / ring_v[key].size() if not (ring_v.get(key, []) as Array).is_empty() else 1.0 - 0.9 * key
		# Facets: how many sides the model trunk has and how they are turned (so our section matches it exactly).
		var angs: Array[float] = []
		for w: Vector3 in pts:
			var an := fposmod(atan2(w.x - c.x, w.z - c.z), TAU)
			var dup := false
			for q in angs:
				if absf(wrapf(q - an, -PI, PI)) < 0.05:
					dup = true
			if not dup:
				angs.append(an)
		var sides := maxi(angs.size(), 3)
		var phase := fposmod(angs[0], TAU / sides) if not angs.is_empty() else 0.0
		var rr := r / pts.size() * 0.96
		# Follow the single stem only: stop where the rings jump sideways or swell (a fork or a branch whorl).
		if not prof.is_empty():
			var last: Array = prof[prof.size() - 1]
			if Vector2(c.x - float(last[1]), c.z - float(last[2])).length() > maxf(float(last[3]), 0.1) * 1.2 or rr > float(last[3]) * 1.25:
				break
			if vv > float(last[4]):  # texture v runs down the trunk; a ring on a uv seam would jump back
				vv = float(last[4]) - 0.9 * (key - float(last[0]))
		prof.append([key, c.x, c.z, rr, vv, sides, phase])
	if prof.size() < 2:
		prof = [[0.0, 0.0, 0.0, 0.32, 1.0, 10, 0.0], [4.0, 0.0, 0.0, 0.26, -2.6, 10, 0.0]]
	_trunk_profiles[_tree_path] = prof
	return prof


func _ready() -> void:
	set_physics_process(stage == Stage.FALLING or (stage == Stage.STANDING and _wobble > 0.0))


func _refresh() -> void:
	_set_simulating(regrow_seconds > 0.0 and stage in [Stage.FALLING, Stage.CLEARED])
	set_physics_process(stage == Stage.FALLING or (stage == Stage.STANDING and _wobble > 0.0))
	if _pivot == null:
		return
	_pivot.visible = stage != Stage.CLEARED
	_stump.visible = stage in [Stage.FALLEN, Stage.CLEARED]
	_notch.visible = false  # superseded by the real cut geometry below
	if chop > 0 or stage != Stage.STANDING:
		_enter_cut_mode()
		if _stem.is_empty() or stage != Stage.FALLEN:
			_rebuild_cut()
	elif _cut_mode:
		_exit_cut_mode()
	match stage:
		Stage.STANDING:
			_pivot.basis = Basis()
			cut_h = cut_h if chop > 0 else DEFAULT_CUT
			_shape.disabled = false
			var t1 := _trunk_at(1.0)
			_shape.shape = Graybox.cyl_shape(t1.z, height)
			_shape.position = Vector3(t1.x, height * 0.5, t1.y)
			_log_shape.disabled = true
		Stage.FALLEN, Stage.CLEARED:
			_shape.shape = Graybox.cyl_shape(_trunk_r, cut_h)
			_shape.position = Vector3(_trunk_c.x, cut_h * 0.5, _trunk_c.y)
			if stage == Stage.FALLEN:
				_pivot.basis = Basis(_axis(), final_angle)
				if limbed():
					_make_bare_trunk()
			# After the mesh is final: the collider has to cover the trunk that is actually lying there.
			_place_log_shape()
			_log_shape.disabled = stage != Stage.FALLEN


## Felling notch: a lens-shaped V wedge on the bark, on the chopper's side. The sloped upper cut faces down-out,
## the flatter lower cut faces up-out (shaded like real cut faces), a dark slit where the wedge came out.
## It hugs the real bark radius (just outside the ~10-sided trunk so it never sinks in or floats off).
func _notch_mesh(progress: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_angle := lerpf(0.4, 1.2, progress)
	var h := lerpf(0.06, 0.22, progress)
	var segs := 14
	var r := _trunk_r * 1.03 + 0.003
	var face_tilt: Array[float] = [-0.75, 0.0, 0.55]  # upper face, slit, lower face
	for i in segs:
		for k in 3:
			var a0 := lerpf(-half_angle, half_angle, float(i) / segs)
			var a1 := lerpf(-half_angle, half_angle, float(i + 1) / segs)
			var p0 := _lens(a0, half_angle, h, r, k)
			var p1 := _lens(a1, half_angle, h, r, k)
			var q0 := _lens(a0, half_angle, h, r, k + 1)
			var q1 := _lens(a1, half_angle, h, r, k + 1)
			var col := Color(0.09, 0.065, 0.045) if k == 1 else (Color(0.62, 0.56, 0.48) if k == 0 else Color(0.95, 0.9, 0.82))  # upper face in shade, dark slit, lit lower face
			for v: Vector3 in [p0, p1, q1, p0, q1, q0]:
				var radial := Vector3(v.x, 0, v.z).normalized()
				st.set_color(col)
				st.set_normal((radial + Vector3.UP * face_tilt[k]).normalized())
				st.set_uv(Vector2(atan2(v.x, v.z) * r * 3.0, v.y * 3.0))
				st.add_vertex(v)
	return st.commit()


## Point on the notch lens: rows 0..3 = top edge, slit top, slit bottom, bottom edge.
func _lens(a: float, half_angle: float, h: float, r: float, row: int) -> Vector3:
	var w := sqrt(maxf(1.0 - pow(a / half_angle, 2.0), 0.0))
	var y: float = [h * 0.62 * w, h * 0.05 * w, -h * 0.06 * w, -h * 0.38 * w][row]
	return Vector3(sin(a) * r, y, cos(a) * r)


# ---------------------------------------------------------------- the real cut
# Every blow takes a chunk out of the tree's own trunk. The model's bark mesh is carved by the notch's two planes
# (a flat lower cut and a sloped upper cut that deepen with each blow): everything around the notch is still the
# original geometry with its own texture and UVs, so the trunk looks exactly as before except for the wedge that
# is really gone. Flat fresh-wood faces close the notch. When it goes over, the same mesh is split at the lower
# cut: the stump keeps the base with a flat cut top, the falling trunk carries the sloped face and the torn hinge.

## Notch depth when the tree goes over, in trunk radii (just past the heart; the rest tears as it falls).
const NOTCH_MAX := 1.1
## Height of the sloped upper face per unit of depth (~45 degree face).
const NOTCH_SLOPE := 0.95
const CUT_SEGS := 32
## Cut faces reach a hair past the bark, so no sliver of the hollow inside ever shows at their edge.
const FACE_PAD := 1.015
const FACE_SEGS := 40

var _cut_mode := false
var _cut_lower: MeshInstance3D  # felled: flat cut top of the stump (stays)
var _stump_bark: MeshInstance3D  # felled: the model's own trunk base below the cut (stays)
var _cut_upper: MeshInstance3D  # fresh-wood faces that move with the tree: the notch, then the butt end
var _bark_mi: MeshInstance3D
var _bark_src: Material
var _bark_orig: Mesh
var _surf_mats: Array[Material] = []
var _cut_end: MeshInstance3D  # remaining original bark and the newly exposed end grain
var _stem: Array = []  # original bark triangles, without the crown, in mesh space
var _mesh_xf := Transform3D()  # bark mesh space -> node space, tree standing
var _upper_arrays: Array = []  # bark above the lower cut, notch removed (the part that falls)


## Current notch depth (metres into the trunk from the chopper's side).
func notch_depth() -> float:
	var k := 1.0 if stage != Stage.STANDING else clampf(float(chop) / float(fell_hits), 0.0, 1.0)
	return k * NOTCH_MAX * _trunk_r


## Seat the edge just inside the sloping cut as the notch grows.
func notch_seat() -> Vector3:
	var depth := notch_depth()
	var centre := Vector3(_trunk_c.x, cut_h + depth * NOTCH_SLOPE * 0.24, _trunk_c.y)
	return to_global(centre + _toward() * (_notch_off(depth) + depth * 0.18))


## Far LOD: the detailed model up to LOD_DIST, the same tree with far fewer, bigger leaf cards beyond (crossfaded).
## Once the tree is worked on, only the detailed model is used (chopping and felling rebuild its meshes).
const LOD_DIST := 40.0  # default; the view-distance setting moves it (lod_dist)


## Where the detailed model hands over to the LOD one, by the view-distance setting (26 m low … 55 m ultra).
static func lod_dist() -> float:
	return float(Settings.quality().get("tree_lod", LOD_DIST))
## Beyond this the real tree fades out: FarForest's impostors carry the forest from FarForest.BEGIN (95 m) on.
const FAR_DIST := 105.0
var _tree_lod: Node3D
var _tree_shadow: Node3D  # near the camera the shadow is cast by the cheap LOD (the detailed crown costs ~8×)


func _add_lod() -> void:
	var lp := AssetLib.lod_path(_tree_path)
	if lp == "":
		return
	_tree_lod = AssetLib.instance(lp)
	_tree_shadow = AssetLib.instance(lp)
	for n: Node3D in [_tree_lod, _tree_shadow]:
		n.scale = _tree.scale
		n.position = _tree.position
		_tree.get_parent().add_child(n)
	for mi: GeometryInstance3D in _tree.find_children("*", "GeometryInstance3D", true, false):
		mi.visibility_range_end = lod_dist()
		mi.visibility_range_end_margin = 6.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Shadows reach the quality's shadow distance (65 m on medium). Behind the camera too: every caster
	# is in the shadow pass. The crown is a perforated cone, not the leaf cards: alpha-tested needles in the
	# shadow map were most of a spruce stand's frame, and the canopy light is the colour pass.
	var casters: Array[Node] = [_tree_shadow]
	casters.append_array(_tree_shadow.find_children("*", "GeometryInstance3D", true, false))
	for node in casters:
		var mi := node as GeometryInstance3D
		if mi == null:
			continue
		mi.visibility_range_end = shadow_reach()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_cheap_shadow(mi as MeshInstance3D)
	for mi: GeometryInstance3D in _tree_lod.find_children("*", "GeometryInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_begin = lod_dist()
		mi.visibility_range_begin_margin = 6.0
		mi.visibility_range_end = FAR_DIST
		mi.visibility_range_end_margin = 10.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## How far trees cast shadows: just past the sun's shadow distance for the quality setting.
static func shadow_reach() -> float:
	return float(Settings.quality().shadow_dist) + 10.0


## Bark-only shadow mesh and one crown cone, shared by every shadow tree of that model.
static var _canopy_shadow: ShaderMaterial
static var _shadow_proxy: Dictionary = {}  # mesh key -> {bark: ArrayMesh, cone: CylinderMesh, at: Vector3}


static func _shadow_key(src: Mesh) -> String:
	if src.resource_path != "":
		return src.resource_path
	var n := 0
	for s in src.get_surface_count():
		n += src.surface_get_array_index_len(s)
	return "%d|%d|%s" % [src.get_surface_count(), n, src.get_aabb()]


## The leaf cards stay on the visible tree. The shadow keeps the bark and a capped cone the size of the crown,
## so a stand still sits in shade without testing every needle in the shadow map.
static func _shadow_proxy_for(mi: MeshInstance3D) -> Dictionary:
	var src := mi.mesh
	var key := _shadow_key(src)
	if _shadow_proxy.has(key):
		return _shadow_proxy[key]
	var bark := ArrayMesh.new()
	var crown := AABB()
	var have := false
	for s in src.get_surface_count():
		var mat := mi.get_active_material(s)
		var arrays := src.surface_get_arrays(s)
		var leaf := mat is ShaderMaterial and (mat as ShaderMaterial).shader == AssetLib.FOLIAGE_SHADER
		if leaf:
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for p in verts:
				if not have:
					crown = AABB(p, Vector3.ZERO)
					have = true
				else:
					crown = crown.expand(p)
			continue
		var si := bark.get_surface_count()
		bark.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mat:
			bark.surface_set_material(si, mat)
	var cone: CylinderMesh = null
	var at := Vector3.ZERO
	if have and crown.size.y > 0.4 and maxf(crown.size.x, crown.size.z) > 0.4:
		var footprint := maxf(crown.size.x, crown.size.z)
		var wide := footprint / crown.size.y
		cone = CylinderMesh.new()
		if _canopy_shadow == null:
			_canopy_shadow = ShaderMaterial.new()
			_canopy_shadow.shader = preload("res://world/shaders/crown_shadow.gdshader")
		cone.material = _canopy_shadow
		cone.bottom_radius = footprint * 0.445
		cone.top_radius = cone.bottom_radius * clampf((wide - 0.25) * 1.1, 0.08, 0.8)
		cone.height = crown.size.y
		cone.radial_segments = 8
		cone.rings = 1
		cone.cap_top = true
		cone.cap_bottom = true
		at = crown.get_center()
	var built := {"bark": bark, "cone": cone, "at": at}
	_shadow_proxy[key] = built
	return built


func _cheap_shadow(mi: MeshInstance3D) -> void:
	if mi == null or mi.mesh == null:
		return
	var built: Dictionary = _shadow_proxy_for(mi)
	var bark: ArrayMesh = built.bark
	var cone: CylinderMesh = built.cone
	if bark.get_surface_count() > 0:
		mi.mesh = bark
		for s in mi.get_surface_override_material_count():
			mi.set_surface_override_material(s, null)
	elif cone != null:
		mi.mesh = cone
		mi.position += built.at
		return
	if cone == null:
		return
	var crown := MeshInstance3D.new()
	crown.name = "CrownShadow"
	crown.mesh = cone
	crown.position = built.at
	crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	crown.visibility_range_end = mi.visibility_range_end
	mi.add_child(crown)


func _drop_lod() -> void:
	if _tree_lod == null:
		return
	_tree_lod.queue_free()
	_tree_shadow.queue_free()
	_tree_lod = null
	_tree_shadow = null
	for mi: GeometryInstance3D in _tree.find_children("*", "GeometryInstance3D", true, false):
		mi.visibility_range_end = 0.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _enter_cut_mode() -> void:
	if _cut_mode:
		return
	_cut_mode = true
	_drop_lod()
	var meshes := _tree.find_children("*", "MeshInstance3D", true, false)
	if not meshes.is_empty():
		_bark_mi = meshes[0]
		_bark_src = _bark_mi.get_active_material(0)
		_bark_orig = _bark_mi.mesh
		_surf_mats.clear()
		for si in _bark_orig.get_surface_count():
			_surf_mats.append(_bark_mi.get_active_material(si))
	_cut_lower = MeshInstance3D.new()
	_cut_lower.name = "CutStump"
	add_child(_cut_lower)
	_stump_bark = MeshInstance3D.new()
	_stump_bark.name = "StumpBark"
	_cut_lower.add_child(_stump_bark)
	_cut_upper = MeshInstance3D.new()
	_cut_upper.name = "CutButt"
	_pivot.add_child(_cut_upper)
	_cut_end = MeshInstance3D.new()
	_cut_end.name = "CutEnd"
	_pivot.add_child(_cut_end)
	_stem = []
	_stump_post.visible = false
	_stump_top.visible = false


func _exit_cut_mode() -> void:
	_cut_mode = false
	if _bark_mi and _bark_orig:
		_bark_mi.mesh = _bark_orig
		_bark_mi.visible = true
	for m in [_cut_lower, _cut_upper, _cut_end]:
		if m and is_instance_valid(m):
			m.queue_free()
	_cut_lower = null
	_stump_bark = null
	_cut_upper = null
	_cut_end = null
	_upper_arrays = []
	_stem = []
	_stump_post.visible = true
	_stump_top.visible = true


## Bark mesh space -> node space with the tree standing upright (the fall pivot's rotation left out).
func _bark_xf() -> Transform3D:
	var xf := Transform3D()
	var n: Node = _bark_mi
	while n != null and n != _pivot:
		xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return Transform3D(Basis(), _pivot.position) * xf


## A node-space plane (normal n through point p) expressed in bark mesh space.
func _mesh_plane(n: Vector3, p: Vector3) -> Plane:
	return Plane((_mesh_xf.basis.transposed() * n).normalized(), _mesh_xf.affine_inverse() * p)


func _toward() -> Vector3:
	return Vector3(-fall_dir.x, 0, -fall_dir.z).normalized()


## Distance from the trunk centre (along the chopper's direction) of the notch's inner edge.
func _notch_off(depth: float) -> float:
	return _trunk_r / 0.96 - depth


## The sloped upper cut faces down and out of the notch.
func _slope_normal() -> Vector3:
	return (_toward() - Vector3.UP / NOTCH_SLOPE).normalized()


## Bark above the lower cut with the notch wedge taken out: the wedge is above the flat cut and beyond the
## sloped one. Only the trunk is notched: branch wood above the notch or far out beside it is kept.
func _minus_notch(above: Array, depth: float) -> Array:
	if depth <= 0.0:
		return above
	var tw := _toward()
	var c := Vector3(_trunk_c.x, cut_h, _trunk_c.y)
	var root := c + tw * _notch_off(depth)
	var keep := _clip_arrays(above, _mesh_plane(_slope_normal(), root), false)
	var gone := _clip_arrays(above, _mesh_plane(_slope_normal(), root), true)
	var top := _mesh_plane(Vector3.UP, c + Vector3.UP * (depth * NOTCH_SLOPE + 0.01))
	keep = _concat(keep, _clip_arrays(gone, top, true))
	var low := _clip_arrays(gone, top, false)
	# The facing bark is the furthest point along the blow, so a plane there used to put the trunk's own
	# surface back into the notch. Only wood clearly off the stem (a branch) stays.
	return _concat(keep, _off_stem(low))


## The bark surface (arrays) plus the model's other surfaces (the crown), with the model's own materials.
func _with_crown(bark: Array, crown := true) -> ArrayMesh:
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bark)
	out.surface_set_material(0, _surf_mats[0])
	if crown:
		for si in range(1, _bark_orig.get_surface_count()):
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _bark_orig.surface_get_arrays(si))
			out.surface_set_material(si, _surf_mats[si])
	return out


## Point on the trunk's faceted outline at angle a (node space, around the trunk centre at height y).
func _section_pt(a: float, y: float) -> Vector3:
	var t := _trunk_at(y)
	var r := _poly_r(a - _visual.rotation.y, t.z / 0.96, _facets(y)) * FACE_PAD
	return Vector3(t.x + sin(a) * r, y, t.y + cos(a) * r)


## How far the outline at angle a reaches past the notch's inner edge (> 0: inside the notch).
func _past_edge(a: float, off: float) -> float:
	return (_section_pt(a, cut_h) - Vector3(_trunk_c.x, cut_h, _trunk_c.y)).dot(_toward()) - off


## Angles across the notch, edge to edge, where the cut planes meet the bark (empty: the notch is still too
## shallow to reach past the flat facets).
func _notch_arc(off: float) -> Array[float]:
	var best_a := 0.0
	var best := -INF
	for i in 96:
		var a := TAU * i / 96.0
		var f := _past_edge(a, off)
		if f > best:
			best = f
			best_a = a
	var arc: Array[float] = []
	if best <= 0.0:
		return arc
	var edges: Array[float] = []
	for sgn: float in [-1.0, 1.0]:
		var lo := 0.0
		var hi := PI
		for k in 22:
			var mid := (lo + hi) * 0.5
			if _past_edge(best_a + sgn * mid, off) > 0.0:
				lo = mid
			else:
				hi = mid
		edges.append(best_a + sgn * lo)
	for i in FACE_SEGS + 1:
		arc.append(lerpf(edges[0], edges[1], float(i) / FACE_SEGS))
	return arc


## Outline of the notch's sloped face: each bark point lifted onto the sloped cut plane.
func _slope_pts(arc: Array[float], off: float) -> Array:
	var c := Vector3(_trunk_c.x, cut_h, _trunk_c.y)
	var tw := _toward()
	var pts := []
	for a in arc:
		var p := _section_pt(a, cut_h)
		for it in 2:  # the trunk tapers a little over the face's height: settle onto it
			var y := cut_h + NOTCH_SLOPE * maxf((p - c).dot(tw) - off, 0.0)
			p = _section_pt(a, y)
		p.y = cut_h + NOTCH_SLOPE * maxf((p - c).dot(tw) - off, 0.0)
		pts.append(p)
	return pts


## Outline at the cut height over the angles in arc (the flat floor of the notch).
func _flat_pts(arc: Array[float]) -> Array:
	var pts := []
	for a in arc:
		pts.append(_section_pt(a, cut_h))
	return pts


## The rest of the cross-section outside the notch (the torn hinge on the butt); the whole ring if no notch.
func _hinge_pts(arc: Array[float]) -> Array:
	var a0 := 0.0
	var a1 := TAU
	if not arc.is_empty():
		a0 = arc[arc.size() - 1]
		a1 = arc[0] + TAU
	var ring: Array[float] = []
	for i in FACE_SEGS + 1:
		ring.append(lerpf(a0, a1, float(i) / FACE_SEGS))
	return _flat_pts(ring)


func _rebuild_cut() -> void:
	if not _cut_mode or _bark_mi == null:
		return
	_mesh_xf = _bark_xf()
	var depth := notch_depth()
	var off := _notch_off(depth)
	var src := _bark_orig.surface_get_arrays(0)
	var at_cut := _mesh_plane(Vector3.UP, Vector3(_trunk_c.x, cut_h, _trunk_c.y))
	var below := _clip_arrays(src, at_cut, false)
	_upper_arrays = _minus_notch(_clip_arrays(src, at_cut, true), depth)
	var arc: Array[float] = []
	if depth > 0.0:
		arc = _notch_arc(off)
	var wood := Graybox.tex("CutWood", Color(1.22, 1.1, 0.94), 4.0)
	var faces := _CutMesh.new(_section_bark(), wood)
	var planes := _cut_planes(depth)
	if stage == Stage.STANDING:
		var carved := _concat(below, _upper_arrays)
		_bark_mi.mesh = _with_crown(carved)
		if not arc.is_empty():
			faces.fan(_flat_pts(arc), Vector3.UP)
			faces.fan(_slope_pts(arc, off), _slope_normal())
		# The round cap follows the measured trunk. Where the real bark is wider, seal the opening that is left.
		_seal(carved, planes, [Vector3.UP, _slope_normal()], faces)
		_stump_bark.mesh = null
		_cut_lower.mesh = null
	else:
		if not limbed():
			_bark_mi.mesh = _with_crown(_upper_arrays)  # a limbed trunk is rebuilt bare by _make_bare_trunk
			_bark_mi.visible = true
			_cut_upper.visible = true
			_cut_end.mesh = null
		faces.fan(_hinge_pts(arc), Vector3.DOWN)
		if not arc.is_empty():
			faces.fan(_slope_pts(arc, off), _slope_normal())
		_seal(_upper_arrays, planes, [Vector3.DOWN, _slope_normal()], faces)
		var stump := ArrayMesh.new()
		stump.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, below)
		stump.surface_set_material(0, _surf_mats[0])
		_stump_bark.mesh = stump
		_stump_bark.transform = _mesh_xf
		var cap := _CutMesh.new(_section_bark(), wood)
		var whole: Array[float] = []
		cap.fan(_hinge_pts(whole), Vector3.UP)
		_seal(below, [planes[0]], [Vector3.UP], cap)
		_cut_lower.mesh = cap.commit()
	_cut_upper.mesh = faces.commit()
	_cut_upper.position = Vector3(0, -cut_h, 0)


## The flat cut and, once the notch has any depth, the sloped face. Both in node space.
func _cut_planes(depth: float) -> Array[Plane]:
	var c := Vector3(_trunk_c.x, cut_h, _trunk_c.y)
	var planes: Array[Plane] = [Plane(Vector3.UP, c)]
	if depth > 0.0:
		planes.append(Plane(_slope_normal(), c + _toward() * _notch_off(depth)))
	return planes


## The round cut cap is the measured trunk. Real bark is faceted, flared or forked, so the boolean leaves a rim
## the cap does not reach and the trunk reads as a hole. Close every opening that actually lies on a cut plane.
## `outward[i]` is the direction that face should look (so it is not a back face, and not invisible).
func _seal(arrays: Array, planes: Array, outward: Array, faces: _CutMesh) -> void:
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] != null else PackedVector3Array()
	if pos.size() < 3 or planes.is_empty():
		return
	var uniq: Array[Vector3] = []
	var index_of := {}
	for i in range(0, pos.size() - 2, 3):
		var tri: Array[int] = []
		for k in 3:
			var v: Vector3 = pos[i + k]
			var q := Vector3i(roundi(v.x * 400.0), roundi(v.y * 400.0), roundi(v.z * 400.0))
			var id := int(index_of.get(q, -1))
			if id < 0:
				id = uniq.size()
				index_of[q] = id
				uniq.append(_mesh_xf * v)
			tri.append(id)
		for e in 3:
			var a: int = tri[e]
			var b: int = tri[(e + 1) % 3]
			if a == b:
				continue
			var key := Vector2i(mini(a, b), maxi(a, b))
			index_of[key] = int(index_of.get(key, 0)) + 1  # reuse: edge keys are Vector2i, vertex keys are Vector3i
	var nbr: Array = []
	nbr.resize(uniq.size())
	for i in nbr.size():
		nbr[i] = []
	for key in index_of.keys():
		if not key is Vector2i or int(index_of[key]) != 1:
			continue
		var ek: Vector2i = key
		var pa: Vector3 = uniq[ek.x]
		var pb: Vector3 = uniq[ek.y]
		# A notch plane can also cross a branch well beyond the trunk.
		if planes.size() > 1 and (planes[1] as Plane).normal != Vector3.UP:
			var limit := cut_h + notch_depth() * NOTCH_SLOPE + 0.1
			var centre := Vector2(_trunk_c.x, _trunk_c.y)
			if maxf(pa.y, pb.y) > limit:
				continue
			if stage != Stage.STANDING and Vector2(pa.x, pa.z).distance_to(centre) > maxf(_trunk_r * 1.6, _size * 0.55):
				continue
		var on_plane := false
		for p in planes.size():
			var pl: Plane = planes[p]
			if absf(pl.distance_to(pa)) < 0.07 and absf(pl.distance_to(pb)) < 0.07:
				on_plane = true
				break
		if not on_plane:
			continue
		(nbr[ek.x] as Array).append(ek.y)
		(nbr[ek.y] as Array).append(ek.x)
	var seen := {}
	for start in uniq.size():
		if (nbr[start] as Array).is_empty() or seen.has(start):
			continue
		var loop: Array[int] = []
		var cur := start
		var prev := -1
		for _guard in uniq.size():
			seen[cur] = true
			loop.append(cur)
			var nxt := -1
			var back := -1
			for cand in (nbr[cur] as Array):
				var c := int(cand)
				if c == prev:
					continue
				if c == start:
					back = start
				elif not seen.has(c):
					nxt = c
					break
			if nxt < 0:
				nxt = back
			if nxt < 0 or nxt == start:
				break
			prev = cur
			cur = nxt
		if loop.size() < 3:
			continue
		var pts: Array = []
		var acc := Vector3.ZERO
		for id in loop:
			var p: Vector3 = uniq[id]
			pts.append(p)
			acc += p
		acc /= float(pts.size())
		var which := 0
		var best := INF
		for p in planes.size():
			var d := absf((planes[p] as Plane).distance_to(acc))
			if d < best:
				best = d
				which = p
		var n: Vector3 = outward[mini(which, outward.size() - 1)]
		var lift := n * 0.001
		for j in pts.size():
			pts[j] = (pts[j] as Vector3) + lift
		faces.fan(pts, n)


## Triangles on the kept side of a plane (over it = the side its normal points to); triangles crossing it are
## clipped and their attributes interpolated, so the cut edge lies exactly on the plane. Output is unindexed.
static func _clip_arrays(arrays: Array, plane: Plane, keep_over: bool) -> Array:
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var tan: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		for i in pos.size():
			idx.append(i)
	var dist := PackedFloat32Array()
	dist.resize(pos.size())
	for i in pos.size():
		dist[i] = plane.distance_to(pos[i]) * (1.0 if keep_over else -1.0)
	var o_pos := PackedVector3Array()
	var o_nrm := PackedVector3Array()
	var o_tan := PackedFloat32Array()
	var o_uv := PackedVector2Array()
	var emit := func(i: int, j: int, t: float) -> void:
		o_pos.append(pos[i].lerp(pos[j], t))
		if not nrm.is_empty():
			o_nrm.append(nrm[i].lerp(nrm[j], t).normalized())
		if not tan.is_empty():
			for k in 4:
				o_tan.append(lerpf(tan[i * 4 + k], tan[j * 4 + k], t) if k < 3 else tan[i * 4 + 3])
		if not uv.is_empty():
			o_uv.append(uv[i].lerp(uv[j], t))
	for f in range(0, idx.size(), 3):
		var tri := [idx[f], idx[f + 1], idx[f + 2]]
		if dist[tri[0]] >= 0.0 and dist[tri[1]] >= 0.0 and dist[tri[2]] >= 0.0:
			for k in 3:
				emit.call(tri[k], tri[k], 0.0)
			continue
		# Sutherland-Hodgman against the plane, keeping the positive side; then fan back to triangles.
		var poly: Array = []  # [i, j, t] = point at lerp(vertex i, vertex j, t)
		for k in 3:
			var a: int = tri[k]
			var b: int = tri[(k + 1) % 3]
			var ia := dist[a] >= 0.0
			var ib := dist[b] >= 0.0
			if ia:
				poly.append([a, a, 0.0])
			if ia != ib:
				poly.append([a, b, dist[a] / (dist[a] - dist[b])])
		for k in range(1, poly.size() - 1):
			for e: Array in [poly[0], poly[k], poly[k + 1]]:
				emit.call(e[0], e[1], e[2])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = o_pos
	if not nrm.is_empty():
		out[Mesh.ARRAY_NORMAL] = o_nrm
	if not tan.is_empty():
		out[Mesh.ARRAY_TANGENT] = o_tan
	if not uv.is_empty():
		out[Mesh.ARRAY_TEX_UV] = o_uv
	return out


## Two unindexed surfaces (from _clip_arrays) joined into one.
static func _concat(a: Array, b: Array) -> Array:
	var out := a.duplicate()
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV]:
		if a[k] == null and b[k] == null:
			continue
		var v = a[k].duplicate() if a[k] != null else b[k].duplicate()
		if a[k] != null and b[k] != null:
			v.append_array(b[k])
		out[k] = v
	return out


## Triangles of `arrays` (mesh space, unindexed) whose centre sits well clear of the stem. Bark in the notch
## is on the stem and is dropped; a branch crossing the wedge is kept.
func _off_stem(arrays: Array) -> Array:
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] if arrays.size() > Mesh.ARRAY_VERTEX else PackedVector3Array()
	if pos.is_empty():
		return arrays
	var keep := PackedInt32Array()
	for f in range(0, pos.size() - 2, 3):
		var c := (_mesh_xf * pos[f] + _mesh_xf * pos[f + 1] + _mesh_xf * pos[f + 2]) / 3.0
		var t := _trunk_at(c.y)
		if Vector2(c.x - t.x, c.z - t.y).length() > t.z * 1.55:
			keep.append(f)
	return _take_tris(arrays, keep)


## The generated trees have separate tubes for the trunk and each bough. Follow
## shared positions across UV seams so even a bent, narrow tip stays intact.
func _split_stem() -> Array:
	var top := _mesh_plane(Vector3.UP, Vector3.UP * _log_top(capacity))
	var lower := _clip_arrays(_upper_arrays, top, false)
	var pos: PackedVector3Array = lower[Mesh.ARRAY_VERTEX]
	var connected := {}
	if species in [&"alder", &"spruce"] and not pos.is_empty():
		var adjacent := {}
		var start := 0
		for i in pos.size():
			var key := pos[i].snapped(Vector3.ONE * 0.0001)
			if not adjacent.has(key):
				adjacent[key] = []
			adjacent[key].append(i - i % 3)
			if pos[i].y < pos[start].y:
				start = i
		var pending := [start - start % 3]
		while not pending.is_empty():
			var f: int = pending.pop_back()
			if connected.has(f):
				continue
			connected[f] = true
			for i in range(f, f + 3):
				var key := pos[i].snapped(Vector3.ONE * 0.0001)
				if adjacent.has(key):
					pending.append_array(adjacent[key])
					adjacent.erase(key)
	var trunk := PackedInt32Array()
	var limbs := PackedInt32Array()
	for f in range(0, pos.size(), 3):
		var keep := connected.has(f) or species == &"palm"
		if species in [&"pine", &"jungle"]:
			# Scanned bark has disconnected patches and fused forks.
			var c := _mesh_xf * ((pos[f] + pos[f + 1] + pos[f + 2]) / 3.0)
			var ring := _trunk_at(c.y)
			var margin := 0.48 if species == &"jungle" else 0.14
			keep = Vector2(c.x - ring.x, c.z - ring.y).length() <= ring.z + margin * _size
		if keep:
			trunk.append(f)
		else:
			limbs.append(f)
	_stem = _take_tris(lower, trunk)
	return _concat(_clip_arrays(_upper_arrays, top, true), _take_tris(lower, limbs))


static func _take_tris(arrays: Array, keep: PackedInt32Array) -> Array:
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
		if arrays[k] == null:
			continue
		var src = arrays[k]
		var dst = src.duplicate()
		dst.resize(keep.size() * 3)
		var n := 0
		for f in keep:
			for j in 3:
				dst[n] = src[f + j]
				n += 1
		out[k] = dst
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var ts: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		var td := PackedFloat32Array()
		for f in keep:
			for j in 3:
				for q in 4:
					td.append(ts[(f + j) * 4 + q])
		out[Mesh.ARRAY_TANGENT] = td
	return out


## One ring of the trunk at height y, carved by the notch plane: [positions, cut flags, uvs, centre].
func _cut_ring(y: float, dep: float) -> Array:
	var t := _trunk_at(y)
	var c := Vector3(t.x, y, t.y)
	var big_r := t.z / 0.96  # vertex radius of the model's faceted trunk
	var facet := _facets(y)
	var toward := Vector3(-fall_dir.x, 0, -fall_dir.z).normalized()
	var yaw := _visual.rotation.y
	var wrap := 1.5 if species == &"alder" else 2.0
	var v := _bark_v(y)
	var pts: Array[Vector3] = []
	var cuts: Array[bool] = []
	var uvs: Array[Vector2] = []
	var off := big_r - dep
	# Where the cut plane meets the bark: two angles either side of the chopper's direction.
	var a_t := atan2(toward.x, toward.z)
	var half := acos(clampf(off / big_r, -1.0, 1.0)) if dep > 0.0 else 0.0
	var state: Array[int] = []  # 0 bark, 1 cut wood, 2 exactly on the cut edge (both)
	var angles: Array[float] = []
	for i in CUT_SEGS + 1:
		var a := TAU * i / CUT_SEGS
		var da := absf(wrapf(a - a_t, -PI, PI))
		angles.append(a)
		state.append(1 if dep > 0.0 and da < half else 0)
	# Snap bark vertices next to the cut onto the exact edge, so the cut outline is smooth, not stepped.
	if dep > 0.0 and half > 0.0:
		for i in CUT_SEGS + 1:
			if state[i] != 0:
				continue
			var nb_cut := (i > 0 and state[i - 1] == 1) or (i < CUT_SEGS and state[i + 1] == 1)
			if nb_cut:
				var e1 := a_t + half
				var e2 := a_t - half
				var d1 := absf(wrapf(angles[i] - e1, -PI, PI))
				var d2 := absf(wrapf(angles[i] - e2, -PI, PI))
				var e := e1 if d1 < d2 else e2
				angles[i] = angles[i] + wrapf(e - angles[i], -PI, PI)
				state[i] = 2
	for i in CUT_SEGS + 1:
		var a := angles[i]
		var d := Vector3(sin(a), 0, cos(a))
		var r := _poly_r(a - yaw, big_r, facet)
		if state[i] == 1:
			var tt := d.dot(toward)
			r = minf(r, clampf(off / tt, 0.0, big_r)) if tt > 0.001 else 0.0
		pts.append(c + d * r)
		cuts.append(state[i] == 1)
		# Continuous along the ring (no wrap in the middle): the texture repeats anyway.
		uvs.append(Vector2((rad_to_deg(a - yaw) - 90.0) / 360.0 * wrap, v))
	var ring_state := state
	# Normal of the cut face through this ring: the sloped upper face looks down and out of the notch.
	var slope_n := (toward - Vector3.UP / NOTCH_SLOPE).normalized() if y > cut_h + 0.001 else Vector3.UP
	return [pts, cuts, uvs, c, slope_n, ring_state]


static var _section_mats: Dictionary = {}


## Bark for our cut section: the model's material with a softer normal map. Our smooth lathe catches light
## differently from the model's faceted trunk; at full strength the band reads darker than the bark above it.
func _section_bark() -> Material:
	if _tree_path == AssetLib.JUNGLE_TREE:
		# Generated logs use wrapping UVs, while the jungle tree uses a baked atlas.
		return Graybox.tex("Log", Color(0.8, 0.75, 0.7), 1.0)
	var b := _bark_src as BaseMaterial3D
	if b == null:
		return _bark_src
	if not _section_mats.has(b):
		var m := b.duplicate() as BaseMaterial3D
		m.normal_scale = b.normal_scale * 0.3
		_section_mats[b] = m
	return _section_mats[b]


## Builds a lathed trunk section (bark outside, fresh wood where the notch cuts it) plus flat cut caps.
class _CutMesh:
	var bark := SurfaceTool.new()
	var wood := SurfaceTool.new()
	var bark_mat: Material
	var wood_mat: Material
	var counts := {}  # SurfaceTool -> triangles added

	func _init(p_bark: Material, p_wood: Material) -> void:
		bark_mat = p_bark
		wood_mat = p_wood
		bark.begin(Mesh.PRIMITIVE_TRIANGLES)
		wood.begin(Mesh.PRIMITIVE_TRIANGLES)

	func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
			ua: Vector2, ub: Vector2, uc: Vector2) -> void:
		if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:  # Godot front faces wind clockwise
			var t := b
			b = c
			c = t
			var tn := nb
			nb = nc
			nc = tn
			var tu := ub
			ub = uc
			uc = tu
		counts[st] = int(counts.get(st, 0)) + 1
		for e: Array in [[a, na, ua], [b, nb, ub], [c, nc, uc]]:
			st.set_normal(e[1])
			st.set_uv(e[2])
			st.add_vertex(e[0])

	## Bark normal: radial, tilted up a little like the model's (its trunk tapers), so both catch the same light.
	func _bark_n(rv: Vector3) -> Vector3:
		return (Vector3(rv.x, 0, rv.z).normalized() + Vector3.UP * 0.06).normalized()

	func lathe(rings: Array) -> void:
		for j in rings.size() - 1:
			var r0: Array = rings[j]
			var r1: Array = rings[j + 1]
			var p0: Array = r0[0]
			var p1: Array = r1[0]
			for i in p0.size() - 1:
				var q := [p0[i], p0[i + 1], p1[i + 1], p1[i]]
				var uvq := [r0[2][i], r0[2][i + 1], r1[2][i + 1], r1[2][i]]
				var st4 := [r0[5][i], r0[5][i + 1], r1[5][i + 1], r1[5][i]]
				var has_cut: bool = 1 in st4
				var has_bark: bool = 0 in st4
				if has_cut and has_bark:
					# Straddles the edge (rows differ): split by triangle so each side keeps its own material.
					for tri: Array in [[0, 1, 2], [0, 2, 3]]:
						var tw := 0
						for k: int in tri:
							tw += 1 if st4[k] == 1 else (-1 if st4[k] == 0 else 0)
						if tw > 0:
							var nn: Vector3 = r1[4]
							_tri(wood, q[tri[0]], q[tri[1]], q[tri[2]], nn, nn, nn, uvq[tri[0]], uvq[tri[1]], uvq[tri[2]])
						else:
							var nb := []
							for k: int in tri:
								var ax: Vector3 = r0[3] if k < 2 else r1[3]
								var rv: Vector3 = q[k] - ax
								nb.append(_bark_n(rv))
							_tri(bark, q[tri[0]], q[tri[1]], q[tri[2]], nb[0], nb[1], nb[2], uvq[tri[0]], uvq[tri[1]], uvq[tri[2]])
					continue
				if has_cut:
					# Fresh wood on the cut plane: one shared normal per face so it reads as a clean flat cut.
					var n: Vector3 = r1[4]
					_tri(wood, q[0], q[1], q[2], n, n, n, uvq[0], uvq[1], uvq[2])
					_tri(wood, q[0], q[2], q[3], n, n, n, uvq[0], uvq[2], uvq[3])
				else:
					var ns := []
					for k in 4:
						var ax: Vector3 = r0[3] if k < 2 else r1[3]
						var rv: Vector3 = q[k] - ax
						ns.append(_bark_n(rv))
					_tri(bark, q[0], q[1], q[2], ns[0], ns[1], ns[2], uvq[0], uvq[1], uvq[2])
					_tri(bark, q[0], q[2], q[3], ns[0], ns[2], ns[3], uvq[0], uvq[2], uvq[3])

	## Flat cut face across a ring (fan from the centroid of what is left of the cross-section).
	func cap(ring: Array, n: Vector3) -> void:
		var pts: Array = ring[0]
		var centre := Vector3.ZERO
		for p: Vector3 in pts:
			centre += p
		centre /= pts.size()
		for i in pts.size() - 1:
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			if a.distance_to(b) < 1e-5:
				continue
			_tri(wood, centre, a, b, n, n, n, Vector2(centre.x, centre.z) * 3.0, Vector2(a.x, a.z) * 3.0, Vector2(b.x, b.z) * 3.0)

	## Flat face over a closed convex outline (fan from its centroid), wood texture laid flat on the face.
	func fan(pts: Array, n: Vector3) -> void:
		if pts.size() < 3:
			return
		var centre := Vector3.ZERO
		for p: Vector3 in pts:
			centre += p
		centre /= pts.size()
		var ax := n.cross(Vector3.FORWARD if absf(n.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
		var ay := n.cross(ax)
		var uv := func(p: Vector3) -> Vector2: return Vector2(p.dot(ax), p.dot(ay)) * 3.0
		for i in pts.size():
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[(i + 1) % pts.size()]
			if a.distance_to(b) < 1e-5:
				continue
			_tri(wood, centre, a, b, n, n, n, uv.call(centre), uv.call(a), uv.call(b))

	func commit() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for e: Array in [[bark, bark_mat], [wood, wood_mat]]:
			if int(counts.get(e[0], 0)) > 0:
				(e[0] as SurfaceTool).generate_tangents()  # the bark normal map needs them
				(e[0] as SurfaceTool).commit(mesh)
				mesh.surface_set_material(mesh.get_surface_count() - 1, e[1])
		return mesh


# ---------------------------------------------------------------- bucking (felled trunk -> logs)

## A fixed bucking interval along the original, tapered stem.
const LOG_LEN := 1.5
const LOG_R := 0.2
const LOG_TRUNK_FRAC := 0.7
const LOG_MIN := 2
const LOG_MAX := 12
const LOG_TINT := {
	&"spruce": Color(0.58, 0.46, 0.38),
	&"pine": Color(0.9, 0.58, 0.42),
	&"alder": Color(0.78, 0.76, 0.72),
	&"jungle": Color(0.7, 0.62, 0.5),
	&"palm": Color(0.92, 0.82, 0.64),
}
static var _log_meshes: Dictionary = {}


## How many logs a tree of this height gives (fixed per tree, independent of where it was cut).
static func logs_for_height(h: float) -> int:
	return clampi(int((h - CUT_MAX) * LOG_TRUNK_FRAC / LOG_LEN), LOG_MIN, LOG_MAX)


## Height (along the trunk, node space as if standing) of the trunk's end with n logs left on it.
func _log_top(n: int) -> float:
	return cut_h + LOG_LEN * float(n)


## n logs end to end (axis +Y, centred on the origin): bark of this species, fresh-cut wood on both ends.
func _log_mesh(n: int) -> ArrayMesh:
	return TreeNode.log_mesh(species, n)


## Same, for any species (an unknown one gets a neutral bark). Shared and cached: safe without a tree.
static func log_mesh(p_species: StringName, n: int) -> ArrayMesh:
	var key := "%s|%d" % [p_species, n]
	if _log_meshes.has(key):
		return _log_meshes[key]
	var length := LOG_LEN * float(n)
	var bark := CylinderMesh.new()
	bark.top_radius = LOG_R
	bark.bottom_radius = LOG_R
	bark.height = length
	bark.radial_segments = 14
	bark.rings = maxi(n, 1)
	bark.cap_top = false
	bark.cap_bottom = false
	var ends := CylinderMesh.new()  # its sides sit inside the bark: only the two end discs show
	ends.top_radius = LOG_R * 0.97
	ends.bottom_radius = LOG_R * 0.97
	ends.height = length + 0.004
	ends.radial_segments = 14
	ends.rings = 0
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bark.get_mesh_arrays())
	m.surface_set_material(0, Graybox.tex("Log", LOG_TINT.get(p_species, Color(0.75, 0.68, 0.6)), 1.6))
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ends.get_mesh_arrays())
	m.surface_set_material(1, Graybox.tex("CutWood", Color(1.22, 1.1, 0.94), 4.0))
	_log_meshes[key] = m
	return m


## Clip the actual bark between two saw cuts. Keep the UVs, normals and tangents.
## The butt already has its angled face on _cut_upper.
func _section(lo: float, hi: float, pickup: bool) -> ArrayMesh:
	var bark := _clip_arrays(_stem, _mesh_plane(Vector3.UP, Vector3.UP * hi), false)
	var planes := [Plane(Vector3.UP, hi)]
	var normals := [Vector3.UP]
	if lo > cut_h:
		bark = _clip_arrays(bark, _mesh_plane(Vector3.UP, Vector3.UP * lo), true)
		planes.append(Plane(Vector3.UP, lo))
		normals.append(Vector3.DOWN)
	var mesh := ArrayMesh.new()
	var verts: PackedVector3Array = bark[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		return mesh
	var faces := _CutMesh.new(_bark_src, Graybox.tex("CutWood", Color(1.22, 1.1, 0.94), 4.0))
	_seal(bark, planes, normals, faces)
	var basis := _mesh_xf.basis.orthonormalized()
	var ns: PackedVector3Array = bark[Mesh.ARRAY_NORMAL]
	var ts: PackedFloat32Array = bark[Mesh.ARRAY_TANGENT] if bark[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	for i in verts.size():
		verts[i] = _mesh_xf * verts[i]
		ns[i] = basis * ns[i]
		if not ts.is_empty():
			var j := i * 4
			var tangent := basis * Vector3(ts[j], ts[j + 1], ts[j + 2])
			ts[j] = tangent.x
			ts[j + 1] = tangent.y
			ts[j + 2] = tangent.z
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bark)
	mesh.surface_set_material(0, _bark_src)
	var caps := faces.commit()
	if pickup and lo == cut_h:
		_append_faces(caps, _cut_upper.mesh)
	_append_faces(mesh, caps)
	return mesh


static func _append_faces(mesh: ArrayMesh, src: Mesh) -> void:
	for i in src.get_surface_count():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(i))
		mesh.surface_set_material(mesh.get_surface_count() - 1, src.surface_get_material(i))


func _make_bare_trunk() -> void:
	if not _cut_mode or _cut_end == null or remaining <= 0:
		return
	if _stem.is_empty():
		_split_stem()
	var section := _section(cut_h, _log_top(remaining), false)
	if section.get_surface_count() == 0:
		return
	_bark_mi.visible = false
	_cut_upper.visible = true
	_cut_end.mesh = section
	_cut_end.position = Vector3.DOWN * cut_h


## Cuts the top log off the felled trunk: the same bark slice rolls away, to be shouldered or split.
func _buck_log() -> void:
	var world := _world()
	if world == null:
		return
	var section := _section(_log_top(remaining - 1), _log_top(remaining), true)
	var box := section.get_aabb()
	var c := box.get_center()
	var radius := clampf((box.size.x + box.size.z) * 0.25, 0.06, 0.8)
	var log := LogPiece.new()
	log.name = "Log_%s_%d" % [node_id, remaining]
	log.species = species
	log.setup_log(ItemStack.new(&"log", 1), section, radius, LOG_LEN)
	# The new log overlaps the trunk it was cut from until the trunk's collider is shortened: without an
	# exception the physics pushes them apart violently (the log used to shoot metres into the air).
	log.add_collision_exception_with(self)
	world.pickups_root.add_child(log)
	var xf := _pivot.global_transform * Transform3D(Basis(), Vector3(0, -cut_h, 0)) * Transform3D(Basis(), c)
	var o := xf.origin
	o.y = maxf(o.y, world.height_at(o.x, o.z) + radius + 0.05)
	log.global_transform = Transform3D(xf.basis.orthonormalized(), o)
	# Rolls off sideways a little, as a freshly cut log does, then settles.
	var side := _axis() * (1.0 if randf() < 0.5 else -1.0)
	log.linear_velocity = side * 0.8 + Vector3.UP * 0.3
	log.angular_velocity = Vector3.ZERO
	# Weak references: the log may be picked up (freed) before the timer fires.
	var log_ref: WeakRef = weakref(log)
	var me_ref: WeakRef = weakref(self)
	get_tree().create_timer(1.5).timeout.connect(func() -> void:
		var l := log_ref.get_ref() as LogPiece
		var t := me_ref.get_ref() as TreeNode
		if l and t:
			l.remove_collision_exception_with(t))


## Direction of the felled trunk (butt to top), node space.
func _trunk_dir() -> Vector3:
	return Basis(_axis(), final_angle) * Vector3.UP


func _axis() -> Vector3:
	return Vector3.UP.cross(fall_dir).normalized()


func _place_log_shape() -> void:
	var b := Basis(_axis(), final_angle)
	var length := height - cut_h
	if stage == Stage.FALLEN and limbed() and _cut_end.mesh:
		_log_shape.shape = _cut_end.mesh.create_trimesh_shape()
		_log_shape.transform = _pivot.transform * _cut_end.transform
		return
	if stage == Stage.FALLEN and _bark_mi != null and _bark_mi.mesh != null:
		# The measured "single stem" stops at the first branch whorl, a metre or two up. The trunk you see
		# lying there is the whole thing, and the axe has to be able to hit it.
		length = clampf(_fallen_reach(b), 1.2, maxf(height, 1.2))
	var cyl := CylinderShape3D.new()
	cyl.height = maxf(length, 0.3)
	cyl.radius = maxf(_trunk_r, 0.22)
	_log_shape.shape = cyl
	_log_shape.transform = Transform3D(b, _log_base() + b * Vector3(0, length * 0.5, 0))


## How far the bark mesh reaches along the fallen trunk, from the hinge (node space, metres).
func _fallen_reach(b: Basis) -> float:
	var pos: PackedVector3Array = _bark_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if pos.is_empty():
		return height - cut_h
	var axis := b * Vector3.UP
	var hinge := Vector3(0, cut_h, 0)
	var far := 0.0
	for v in pos:
		var standing: Vector3 = _mesh_xf * v
		var fallen := hinge + b * (standing - hinge)
		far = maxf(far, (fallen - _log_base()).dot(axis))
	return far


## Hinge of the felled trunk (node space): the trunk centre at the cut.
func _log_base() -> Vector3:
	return Vector3(_trunk_c.x, cut_h, _trunk_c.y)


# ---------------------------------------------------------------- interaction

func get_display_name() -> String:
	match stage:
		Stage.FALLEN: return Loc.t("NODE_FALLEN_TRUNK")
		Stage.CLEARED: return Loc.t("NODE_STUMP")
	return Loc.t("TREE_%s" % String(species).to_upper())


func get_status_text() -> String:
	match stage:
		Stage.STANDING:
			return Loc.t("STATUS_CHOPPED", {"n": chop, "m": fell_hits}) if chop > 0 else ""
		Stage.FALLEN:
			if not limbed():
				return Loc.t("STATUS_LIMB", {"n": limb, "m": LIMB_HITS})
			return Loc.t("STATUS_LOGS_LEFT", {"n": remaining})
	return ""


func get_interactions(player: Node) -> Array:
	if stage in [Stage.FALLING, Stage.CLEARED]:
		return []
	var hand: ItemStack = player.inventory.hand
	var ok := hand != null and hand.get_data().has_tag(&"tool_axe")
	var act := "ACT_FELL" if stage == Stage.STANDING else ("ACT_LIMB" if not limbed() else "ACT_BUCK")
	var text := Loc.t(act) if ok else Loc.t("NEED_TOOL_AXE")
	return [{"action": &"primary_action", "text": text, "hold": 0.0, "enabled": ok, "swing": true}]


func perform_interaction(_player: Node, _action: StringName) -> void:
	pass


func on_hit(player: Node, item: ItemData) -> bool:
	if stage in [Stage.FALLING, Stage.CLEARED]:
		return false
	if item == null or not item.has_tag(&"tool_axe"):
		Events.toast(Loc.t("NEED_TOOL_AXE"), &"warn")
		return false
	var p3 := player as Node3D
	var point := _impact_point(player)
	if stage == Stage.STANDING:
		var on_me := _ray_hits_me(player)
		if chop == 0:
			# The notch opens exactly where the first blow bit: at its height, on the side it struck.
			var away := global_position - p3.global_position
			if on_me:
				var side := to_local(point) - Vector3(_trunk_c.x, 0.0, _trunk_c.y)
				away = -Vector3(side.x, 0.0, side.z)
			away.y = 0.0
			fall_dir = away.normalized() if away.length() > 0.01 else Vector3(0, 0, 1)
			cut_h = clampf(point.y - global_position.y, CUT_MIN, CUT_MAX)
			_apply_cut_height()
		elif on_me and not _in_notch(point):
			# Off the notch: the axe bites the bark right there (a fresh scar, chips from that spot) but the felling
			# cut only deepens where it was started.
			_glancing_blow(point)
			return true
		chop += 1
		_wobble = 1.0
		# Every blow lands in the notch: chips burst out of it, along the bark, toward the chopper.
		var out := -fall_dir
		# Chips fly out of the notch itself: inside the cut, just above the flat lower face.
		var dep := clampf(float(chop) / float(fell_hits), 0.0, 1.0) * NOTCH_MAX * _trunk_r
		var notch := to_global(Vector3(_trunk_c.x, cut_h + dep * NOTCH_SLOPE * 0.3, _trunk_c.y) + out * maxf(_trunk_r - dep * 0.6, 0.0))
		_chips(notch, out, false)
		_sawdust(notch, out)
		_drop_debris(out, 3)
		_shed_crown(chop >= fell_hits)
		Sfx.play(&"axe_chop", notch)
		if regrow_seconds > 0.0 and regrow_left <= 0.0:
			regrow_left = 0.0
		if chop >= fell_hits:
			_start_fall()
		_refresh()
		return true
	# FALLEN, crown still on: lop the branches off first (leaves fly, sticks drop beside the trunk).
	if not limbed():
		limb += 1
		var crown := _crown_point()
		_dust(crown, true)
		Sfx.play(&"rustle", crown, 2.0)
		Sfx.play(&"branch_break", crown, 0.0)
		if limbed():
			_crown_collapse()
			_drop_branches()
			_refresh()
		return true
	# FALLEN: buck into logs -- chips come off the log's surface where the axe bit.
	var ray := player.get("ray") as RayCast3D
	var normal := ray.get_collision_normal() if _ray_hits_me(player) else Vector3.UP
	_chips(point, normal, true)
	_sawdust(point, normal)
	Sfx.play(&"axe_chop", point, -2.0)
	_buck_log()
	remaining -= 1
	if remaining <= 0:
		_clear()
	_refresh()
	return true


## The lopped crown doesn't blink out: right where it lies, its leaves thin out and vanish (the foliage's alpha
## cut rises, so the sparse leaf tips go first) while a shower of leaves bursts off it; the lopped branches and
## the thin top fade with it. Only the crown: the trunk itself stays exactly where it is.
const CROWN_FADE := 1.6


func _crown_collapse() -> void:
	if _bark_mi == null or not is_inside_tree() or _upper_arrays.is_empty():
		return
	var twigs := _split_stem()
	var m := ArrayMesh.new()
	var mats: Array[Material] = []
	if (twigs[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() >= 3:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, twigs)
		mats.append(_surf_mats[0])
	for si in range(1, _bark_orig.get_surface_count()):
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _bark_orig.surface_get_arrays(si))
		mats.append(_surf_mats[si])
	if m.get_surface_count() == 0:
		return
	var ghost := MeshInstance3D.new()
	ghost.name = "LoppedCrown"
	ghost.mesh = m
	_bark_mi.get_parent().add_child(ghost)
	ghost.transform = _bark_mi.transform
	var tw := ghost.create_tween()
	var fading := false
	for si in mats.size():
		var mat := mats[si].duplicate() as Material if mats[si] else null
		var prop: PropertyTweener = null
		if mat is ShaderMaterial and _has_uniform(mat as ShaderMaterial, &"alpha_cut"):
			ghost.set_surface_override_material(si, mat)
			prop = tw.tween_property(mat, "shader_parameter/alpha_cut", 1.05, CROWN_FADE)
		elif mat is BaseMaterial3D:
			(mat as BaseMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
			ghost.set_surface_override_material(si, mat)
			prop = tw.tween_property(mat, "albedo_color:a", 0.0, CROWN_FADE)
		if prop == null:
			continue
		prop.set_ease(Tween.EASE_IN)
		if not fading:
			tw.set_parallel(true)  # the first fade has to exist before the others can run with it
			fading = true
	if fading:
		tw.chain().tween_callback(ghost.queue_free)
	else:
		ghost.queue_free()
	# Leaves burst off the whole length of the crown, not only its middle.
	var b := Basis(_axis(), final_angle)
	for k: float in [0.45, 0.7, 0.92]:
		_dust(to_global(_log_base() + b * Vector3(0, (height - cut_h) * k, 0)), true)


static func _has_uniform(mat: ShaderMaterial, uniform: StringName) -> bool:
	if mat.shader == null:
		return false
	for u: Dictionary in mat.shader.get_shader_uniform_list():
		if StringName(u.name) == uniform:
			return true
	return false


func limbed() -> bool:
	return limb >= LIMB_HITS


## The middle of the crown of the felled tree (world).
func _crown_point() -> Vector3:
	var b := Basis(_axis(), final_angle)
	return to_global(_log_base() + b * Vector3(0, (height - cut_h) * 0.7, 0))


func _impact_point(player: Node) -> Vector3:
	var ray: RayCast3D = player.get("ray")
	if ray and ray.is_colliding():
		return ray.get_collision_point()
	return global_position + Vector3.UP * cut_h - fall_dir * 0.33


## The felling cut starts where the first blow lands, anywhere from knee to chest height.
const CUT_MIN := 0.3
const CUT_MAX := 1.6
## A later blow still lands in the notch this far below / above its flat floor, and within this angle round the trunk
## of the notch's middle (degrees): an axe aimed at the notch counts, one on the far side or a metre up does not.
const NOTCH_REACH_DOWN := 0.25
const NOTCH_REACH_UP := 0.45
const NOTCH_REACH_ANGLE := 70.0
const MAX_SCARS := 10


func _ray_hits_me(player: Node) -> bool:
	var ray: RayCast3D = player.get("ray")
	return ray != null and ray.is_colliding() and ray.get_collider() == self


## Whether a blow at `point` (world) lands in the felling notch.
func _in_notch(point: Vector3) -> bool:
	var q := to_local(point)
	if q.y < cut_h - NOTCH_REACH_DOWN or q.y > cut_h + notch_depth() * NOTCH_SLOPE + NOTCH_REACH_UP:
		return false
	var side := Vector3(q.x - _trunk_c.x, 0.0, q.z - _trunk_c.y)
	if side.length() < 0.02:
		return true
	return side.normalized().dot(_toward()) >= cos(deg_to_rad(NOTCH_REACH_ANGLE))


var _scars := 0
var _notch_hint_shown := false


## An axe blow off the notch: chips burst from the bark where it struck and leave a pale scar of fresh wood there;
## the tree shudders a little. The felling cut is not deepened.
func _glancing_blow(point: Vector3) -> void:
	var q := to_local(point)
	var side := Vector3(q.x - _trunk_c.x, 0.0, q.z - _trunk_c.y)
	var out_local := side.normalized() if side.length() > 0.02 else _toward()
	var out := (global_basis * out_local).normalized()
	_chips(point, out, true)
	_sawdust(point, out)
	_drop_debris(out, 1)
	_wobble = maxf(_wobble, 0.45)
	Sfx.play(&"axe_chop", point, -2.0)
	if _scars < MAX_SCARS and _pivot:
		_scars += 1
		_ensure_chip_assets()
		var scar := MeshInstance3D.new()
		scar.name = "Scar"
		scar.mesh = _scar_mesh()
		scar.material_override = _notch_material()
		scar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pivot.add_child(scar)
		var r := _trunk_at(clampf(q.y, 0.05, height)).z
		var at := Vector3(_trunk_c.x, q.y, _trunk_c.y) + out_local * (r * 0.97)
		# a blade-wide sliver across the trunk, a little tilted like a real axe bite
		var b := Basis.looking_at(-out_local, Vector3.UP).rotated(out_local, randf_range(-0.25, 0.25))
		scar.transform = Transform3D(b, at - _pivot.position)
	if not _notch_hint_shown:
		_notch_hint_shown = true
		Events.toast(Loc.t("HINT_HIT_NOTCH"), &"info")


static var _scar_m: Mesh


static func _scar_mesh() -> Mesh:
	if _scar_m == null:
		var m := BoxMesh.new()
		m.size = Vector3(0.11, 0.025, 0.012)
		_scar_m = m
	return _scar_m


# ---------------------------------------------------------------- felling

func _start_fall() -> void:
	stage = Stage.FALLING
	_creak_t = CREAK_TIME
	fall_angle = 0.0
	fall_vel = 0.0
	_player_struck = false
	_bounced = false
	_fall_rush_played = false
	final_angle = _landing_angle()
	Sfx.play(&"tree_creak", global_position + Vector3.UP * 3.0, 2.0, 0.0)
	Events.toast(Loc.t("MSG_TIMBER"), &"warn")


## Angle at which the crown meets the terrain in the fall direction.
func _landing_angle() -> float:
	var world := _world()
	if world == null:
		return deg_to_rad(86.0)
	var base := global_position + Vector3.UP * cut_h
	for deg in range(55, 101):
		var b := Basis(_axis(), deg_to_rad(deg))
		var tip := base + b * Vector3(0, (height - cut_h) * 0.85, 0)
		if tip.y <= world.height_at(tip.x, tip.z) + 1.2:
			return deg_to_rad(deg)
	return deg_to_rad(100.0)


func _physics_process(delta: float) -> void:
	if stage == Stage.STANDING and _wobble > 0.0:
		_wobble = maxf(_wobble - delta * 2.2, 0.0)
		_wobble_t += delta
		_pivot.basis = Basis(_axis(), sin(_wobble_t * 16.0) * 0.012 * _wobble)
		if _wobble <= 0.0:
			set_physics_process(false)
	if stage != Stage.FALLING:
		return
	if _creak_t > 0.0:
		# Fibres give way: a slow, small lean before the real fall.
		_creak_t -= delta
		fall_angle = lerpf(fall_angle, deg_to_rad(3.0), delta * 2.0)
		_pivot.basis = Basis(_axis(), fall_angle)
		return
	var length := maxf(height - cut_h, 2.0)
	var alpha := 1.5 * 9.8 / length * sin(fall_angle)
	if not _fall_rush_played and not _bounced:
		var reach := fall_vel * FALL_RUSH_LEAD + 0.5 * alpha * FALL_RUSH_LEAD * FALL_RUSH_LEAD
		if final_angle - fall_angle <= reach:
			_fall_rush_played = true
			var crown := global_position + Vector3.UP * cut_h + Basis(_axis(), fall_angle) * Vector3.UP * length * 0.7
			Sfx.play(&"tree_rush", crown, 1.0, 0.0)
	fall_vel += alpha * delta
	var prev := fall_angle
	fall_angle += fall_vel * delta
	if fall_angle >= final_angle:
		fall_angle = final_angle
		if not _bounced:
			_bounced = true
			fall_vel = -fall_vel * 0.16
			_impact()
		elif absf(fall_vel) < 0.05 or fall_vel > 0.0:
			complete_fall()
			return
	_strike_along(prev, fall_angle)
	_pivot.basis = Basis(_axis(), fall_angle)


func _impact() -> void:
	var world := _world()
	var base := global_position + Vector3.UP * cut_h
	var b := Basis(_axis(), final_angle)
	var tip := base + b * Vector3(0, height - cut_h, 0)
	Sfx.play(&"tree_landing", base.lerp(tip, 0.6), 2.0, 0.04)
	_shed_twigs(base, tip)
	for k in [0.35, 0.6, 0.85]:
		_dust(base.lerp(tip, k), k > 0.5)
	if world and world.player:
		var p := world.player as Node3D
		var d := p.global_position.distance_to(base.lerp(tip, 0.5))
		if d < 30.0 and p.has_method("shake"):
			p.shake(clampf(1.0 - d / 30.0, 0.15, 0.8))
	_strike_along(final_angle, final_angle)


## Twigs the crown snaps off when it hits the ground: TWIGS_MIN..TWIGS_MAX sticks thrown out of the crown, falling
## and tumbling as real pickups to either side of the trunk (only a live fall, not a load or a time skip).
const TWIGS_MIN := 10
const TWIGS_MAX := 20


func _shed_twigs(base: Vector3, tip: Vector3) -> void:
	var world := _world()
	if world == null:
		return
	var side := fall_dir.cross(Vector3.UP).normalized()
	var crown_r := clampf(height * 0.2, 2.0, 5.0)  # they snap off and land around the crown's edge, in sight
	var n := randi_range(TWIGS_MIN, TWIGS_MAX)
	for i in n:
		var along := base.lerp(tip, randf_range(0.35, 1.05))
		var lateral := (1.0 if i % 2 == 0 else -1.0) * maxf(_trunk_r + 0.5, randf_range(crown_r * 0.75, crown_r * 1.4))
		var at := along + side * lateral
		at.y = world.height_at(at.x, at.z) + randf_range(0.8, 2.6)
		var twig := world.spawn_pickup(ItemStack.new(&"stick", 1), at)
		twig.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		twig.linear_velocity = side * signf(lateral) * randf_range(0.5, 2.5) + fall_dir * randf_range(0.0, 1.5) \
			+ Vector3.UP * randf_range(0.5, 2.0)
		twig.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))


## The trunk between two angles of the fall. One hit per fall: the body has to meet the wood in 3D,
## so someone standing on the ground under it is hit and someone high above the same spot is not.
func _strike_along(a0: float, a1: float) -> void:
	if _player_struck:
		return
	var world := _world()
	if world == null or world.player == null:
		return
	var p := world.player as Node3D
	if not p.has_method("take_hit"):
		return
	var steps := 1 if is_equal_approx(a0, a1) else 4
	for i in steps:
		var a := lerpf(a0, a1, float(i + 1) / float(steps))
		if not _trunk_reaches(p, a):
			continue
		_player_struck = true
		var ends := _trunk_ends(a)
		p.take_hit(FALL_DAMAGE, &"tree", 0.3, ends[0])
		return


func _trunk_ends(angle: float) -> Array:
	var base := global_position + Vector3.UP * cut_h
	var tip := base + Basis(_axis(), angle) * Vector3(0, height - cut_h, 0)
	return [base, tip]


func _trunk_reaches(body: Node3D, angle: float) -> bool:
	var ends: Array = _trunk_ends(angle)
	var feet := body.global_position
	var reach := _trunk_r + 0.4
	return _seg_seg(ends[0], ends[1], feet, feet + Vector3.UP * 1.75) <= reach


static func _seg_seg(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3) -> float:
	var u := a1 - a0
	var v := b1 - b0
	var w0 := a0 - b0
	var a := u.dot(u)
	var b := u.dot(v)
	var c := v.dot(v)
	var d := u.dot(w0)
	var e := v.dot(w0)
	var denom := a * c - b * b
	var sN: float
	var sD := denom
	var tN: float
	var tD := denom
	if denom < 1e-6:
		sN = 0.0
		sD = 1.0
		tN = e
		tD = c
	else:
		sN = b * e - c * d
		tN = a * e - b * d
		if sN < 0.0:
			sN = 0.0
			tN = e
			tD = c
		elif sN > sD:
			sN = sD
			tN = e + b
			tD = c
	if tN < 0.0:
		tN = 0.0
		if -d < 0.0:
			sN = 0.0
		elif -d > a:
			sN = sD
		else:
			sN = -d
			sD = a
	elif tN > tD:
		tN = tD
		if -d + b < 0.0:
			sN = 0.0
		elif -d + b > a:
			sN = sD
		else:
			sN = -d + b
			sD = a
	var sc := 0.0 if absf(sN) < 1e-6 else sN / sD
	var tc := 0.0 if absf(tN) < 1e-6 else tN / tD
	return (w0 + u * sc - v * tc).length()


## Finishes the fall immediately (also used for loading saves and time skips).
func complete_fall() -> void:
	var was_falling := stage == Stage.FALLING
	stage = Stage.FALLEN
	_wobble = 0.0
	fall_angle = final_angle
	fall_vel = 0.0
	remaining = capacity
	limb = 0
	_refresh()


func _drop_branches() -> void:
	var world := _world()
	if world == null:
		return
	var b := Basis(_axis(), final_angle)
	var base := global_position + Vector3.UP * cut_h
	var span := height - cut_h
	var side := fall_dir.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var branches: Dictionary = cfg.get("branches", {})
	for id: String in branches.keys():
		var count := int(branches[id])
		for n in count:
			var along := 0.2 + 0.75 * (float(n) + 0.5) / float(maxi(count, 1))
			var lateral := sin(float(n) * 2.399) * randf_range(0.35, 1.7)
			var at := base + b * Vector3(0, span * along, 0)
			at += side * lateral + fall_dir * randf_range(-0.35, 0.55)
			at.y = world.height_at(at.x, at.z) + 0.35
			world.spawn_pickup(ItemStack.new(StringName(id), 1), at)


func _clear() -> void:
	stage = Stage.CLEARED
	remaining = 0
	if _pivot:
		for s in _pivot.get_children():
			if s.name.begins_with("Scar"):
				s.queue_free()
	_scars = 0
	if regrow_seconds > 0.0:
		regrow_left = regrow_seconds
	Sfx.play(&"dismantle", global_position + Vector3.UP, -6.0)


func simulate(seconds: float) -> void:
	if stage == Stage.FALLING and seconds > 2.0:
		complete_fall()
	if stage != Stage.CLEARED or regrow_seconds <= 0.0:
		return
	regrow_left -= seconds
	if regrow_left <= 0.0:
		regrow_left = 0.0
		stage = Stage.STANDING
		chop = 0
		remaining = capacity
		cut_h = DEFAULT_CUT
		_apply_cut_height()
		for c in _debris.get_children():
			c.queue_free()
		_refresh()


# ---------------------------------------------------------------- effects

## Wood chips out of the cut. `out` = outward bark normal at the bite. Fresh-wood chips fly out and up in a
## cone and tumble; a few dark bark flakes peel off and drop almost straight down. They spawn from a small
## patch *on* the bark (just outside the surface), never in the air in front of it.
func _chips(at: Vector3, out: Vector3, on_log: bool) -> void:
	_ensure_chip_assets()
	var start := at + out * 0.02
	for bark in [false, true]:
		var p := CPUParticles3D.new()
		p.one_shot = true
		p.explosiveness = 0.97
		p.amount = (5 if bark else 12) if not on_log else (3 if bark else 9)
		p.lifetime = 1.4 if not bark else 1.1
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.035
		p.direction = (out + Vector3.UP * (0.55 if not bark else 0.1)).normalized()
		p.spread = 38.0 if not bark else 60.0
		p.initial_velocity_min = 1.8 if not bark else 0.4
		p.initial_velocity_max = 4.2 if not bark else 1.2
		p.gravity = Vector3(0, -9.8, 0)
		p.damping_min = 0.6  # light, flat chips lose speed in the air
		p.damping_max = 1.4
		p.angular_velocity_min = -900.0
		p.angular_velocity_max = 900.0
		p.scale_amount_min = 0.5
		p.scale_amount_max = 1.3
		var shrink := Curve.new()
		shrink.add_point(Vector2(0, 1))
		shrink.add_point(Vector2(0.8, 1))
		shrink.add_point(Vector2(1, 0))
		p.scale_amount_curve = shrink
		p.mesh = _chip_mesh
		p.material_override = _bark_chip_mat if bark else _chip_mat
		_one_shot(p, start)


## A short puff of fine sawdust where the blade bites.
func _sawdust(at: Vector3, out: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 10
	p.lifetime = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.04
	p.direction = out
	p.spread = 45.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.3
	p.damping_min = 1.5
	p.damping_max = 2.5
	p.gravity = Vector3(0, -0.6, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.5))
	grow.add_point(Vector2(1, 1.4))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(0.72, 0.6, 0.44, 0.28))
	fade.set_color(1, Color(0.78, 0.66, 0.48, 0.0))
	p.color_ramp = fade
	p.mesh = _puff_quad(0.07)
	_one_shot(p, at + out * 0.03)


## Chips that land stay on the ground on the chopper's side of the trunk until the tree grows back.
func _drop_debris(out: Vector3, n: int) -> void:
	var world := _world()
	if world == null or _debris.get_child_count() >= MAX_DEBRIS:
		return
	_ensure_chip_assets()
	var side := out.cross(Vector3.UP)
	for i in n:
		var c := Vector3(_trunk_c.x, 0, _trunk_c.y) + out * randf_range(_trunk_r + 0.25, _trunk_r + 1.4) \
			+ side * randf_range(-0.7, 0.7)
		var g := to_global(c)
		var chip := MeshInstance3D.new()
		chip.mesh = _chip_mesh
		chip.material_override = _chip_mat if randf() > 0.25 else _bark_chip_mat
		chip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_debris.add_child(chip)
		chip.global_position = Vector3(g.x, world.height_at(g.x, g.z) + 0.004, g.z)
		chip.rotation = Vector3(randf_range(-0.25, 0.25), randf() * TAU, randf_range(-0.25, 0.25))
		chip.scale = Vector3.ONE * randf_range(1.3, 2.4)


## Each blow shakes a few leaves / needles out of the crown; the final ones loosen a shower.
func _shed_crown(last: bool) -> void:
	var lv := CPUParticles3D.new()
	lv.one_shot = true
	lv.explosiveness = 0.6
	lv.amount = 16 if last else 5
	lv.lifetime = 4.5
	lv.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	lv.emission_sphere_radius = 1.8 if species == &"alder" else 1.2
	lv.direction = Vector3.DOWN
	lv.spread = 40.0
	lv.initial_velocity_min = 0.1
	lv.initial_velocity_max = 0.5
	lv.gravity = Vector3(0, -0.9, 0)  # flutter down slowly
	lv.damping_min = 0.3
	lv.damping_max = 0.8
	lv.angular_velocity_min = -220.0
	lv.angular_velocity_max = 220.0
	lv.mesh = Graybox.box(Vector3(0.045, 0.004, 0.03) if species == &"alder" else Vector3(0.006, 0.004, 0.04))
	lv.material_override = Graybox.mat(Color(0.35, 0.42, 0.18) if species == &"alder" else Color(0.26, 0.32, 0.17))
	_one_shot(lv, global_position + Vector3.UP * height * (0.62 if species == &"alder" else 0.5))


## Fresh-cut wood that takes the notch mesh's vertex colours (shaded upper face, dark slit, lit lower face).
static func _notch_material() -> Material:
	if _notch_mat == null:
		var m := Graybox.tex("CutWood", Color(1.15, 1.06, 0.92), 6.0).duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = true
		_notch_mat = m
	return _notch_mat


static func _ensure_chip_assets() -> void:
	if _chip_mesh:
		return
	_chip_mesh = Graybox.box(Vector3(0.026, 0.006, 0.042))
	_chip_mat = Graybox.tex("CutWood", Color(1.25, 1.14, 0.98), 8.0)
	_bark_chip_mat = Graybox.tex("Log", Color(0.8, 0.75, 0.7), 8.0)


static var _puff_quads: Dictionary = {}


## Camera-facing soft round quad (vertex colour = particle colour ramp).
static func _puff_quad(size: float) -> QuadMesh:
	if _puff_quads.has(size):
		return _puff_quads[size]
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	m.albedo_texture = gt
	quad.material = m
	_puff_quads[size] = quad
	return quad


func _dust(at: Vector3, leaves: bool) -> void:
	var dust := CPUParticles3D.new()
	dust.one_shot = true
	dust.explosiveness = 0.9
	dust.amount = 18
	dust.lifetime = 2.4
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = 1.4
	dust.direction = Vector3.UP
	dust.spread = 70.0
	dust.initial_velocity_min = 0.4
	dust.initial_velocity_max = 1.6
	dust.gravity = Vector3(0, -0.3, 0)
	dust.scale_amount_min = 1.0
	dust.scale_amount_max = 2.6
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.4))
	grow.add_point(Vector2(1, 1.0))
	dust.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(0.42, 0.37, 0.3, 0.35))
	fade.set_color(1, Color(0.42, 0.37, 0.3, 0.0))
	dust.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	m.albedo_texture = gt
	quad.material = m
	dust.mesh = quad
	_one_shot(dust, at)
	if leaves:
		var lv := CPUParticles3D.new()
		lv.one_shot = true
		lv.explosiveness = 0.85
		lv.amount = 24
		lv.lifetime = 2.6
		lv.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		lv.emission_sphere_radius = 2.0
		lv.direction = Vector3.UP
		lv.spread = 80.0
		lv.initial_velocity_min = 1.0
		lv.initial_velocity_max = 3.0
		lv.gravity = Vector3(0, -1.2, 0)
		lv.angular_velocity_min = -300.0
		lv.angular_velocity_max = 300.0
		lv.mesh = Graybox.box(Vector3(0.05, 0.005, 0.03))
		lv.material_override = Graybox.mat(Color(0.25, 0.33, 0.16) if species != &"alder" else Color(0.35, 0.42, 0.18))
		_one_shot(lv, at)


func _one_shot(p: CPUParticles3D, at: Vector3) -> void:
	var world := _world()
	var parent: Node = world if world else self
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)


func _world() -> ForestWorld:
	var n := get_parent()
	while n != null and not n is ForestWorld:
		n = n.get_parent()
	return n as ForestWorld


# ---------------------------------------------------------------- persistence

func is_modified() -> bool:
	return stage != Stage.STANDING or chop > 0


func save_state() -> Dictionary:
	return {"stage": int(stage), "chop": chop, "dir": [fall_dir.x, fall_dir.z], "r": remaining,
		"g": regrow_left, "angle": final_angle, "cut": cut_h, "limb": limb}


func load_state(d: Dictionary) -> void:
	var st := int(d.get("stage", 0))
	chop = int(d.get("chop", 0))
	var dir: Array = d.get("dir", [0, 1])
	fall_dir = Vector3(float(dir[0]), 0, float(dir[1])).normalized()
	final_angle = float(d.get("angle", deg_to_rad(86.0)))
	cut_h = float(d.get("cut", DEFAULT_CUT))
	_apply_cut_height()
	remaining = clampi(int(d.get("r", capacity)), 0, capacity)
	# older saves had no crown on felled trunks
	limb = int(d.get("limb", LIMB_HITS if st == Stage.FALLEN else 0))
	regrow_left = float(d.get("g", 0.0))
	_stem = []
	stage = Stage.FALLEN if st == Stage.FALLING else st as Stage
	_refresh()
