class_name SnowDeformationManager
extends Node3D
## World-fixed 3.2 cm samples. One halo texel on either side carries stamps spanning a border.
const TILE := ForestWorld.BAKE_CELL * 4
const N := 256
const RES := N + 3
const MAX_HISTORY := 384
var world: ForestWorld
var loading := 0.0
var snowfall := 0.0
var contacts := 0
var active := {}
var history := {}
var _planes: Array[PlaneMesh] = []
var _empty: ImageTexture
var _clock := 0.0
var _pending: Array[Vector2i] = []
var _samples := {}
var _center := Vector2i.ZERO
var _effects: Node3D

func _ready() -> void:
	world = get_parent()
	for subdivisions: int in [N,64]:
		var mesh := PlaneMesh.new()
		mesh.size = Vector2.ONE * TILE
		mesh.subdivide_width = subdivisions - 1
		mesh.subdivide_depth = subdivisions - 1
		_planes.append(mesh)
	_empty = ImageTexture.create_from_image(Image.create_empty(RES,RES,false,Image.FORMAT_RG8))
	_effects = preload("res://world/snow/snow_contact_fx.gd").new()
	add_child(_effects)

func climate(at: Vector3) -> float:
	return maxf(ForestWorld.cold_at(at.x, at.z), smoothstep(230.0, 300.0, at.y))

func base_depth(at: Vector3) -> float:
	if at.y < 0.4 or GroundDig.in_hole(at.x,at.z,1.6):
		return 0.0
	var normal := world.normal_at(at.x,at.z)
	var drift := 0.5 + 0.5*sin(at.x*0.31+sin(at.z*0.18)) * cos(at.z*0.23)
	var lies := smoothstep(0.48,0.88,normal.y)
	for hill: Vector4 in world.town_hills:  # no blanket hangs on the rock steps under the houses
		var away := Vector2(at.x-hill.x,at.z-hill.y).length()
		if away < hill.z:
			lies = lerpf(smoothstep(0.82,0.94,normal.y),lies,smoothstep(hill.z-14.0,hill.z,away))
	return climate(at)*lies*(0.08+0.18*drift)

func key(at: Vector2) -> Vector2i:
	return Vector2i(((at + Vector2.ONE*ForestWorld.HALF)/TILE).floor())

func origin(k: Vector2i) -> Vector2:
	return Vector2(k)*TILE - Vector2.ONE*ForestWorld.HALF

func _process(dt: float) -> void:
	if not world.player:
		return
	var rain := world.weather.rain
	snowfall += dt * rain * (0.0009 + 0.0006*world.weather.wind)
	loading = clampf(loading + dt*(rain*0.0012 - (1.0-rain)*0.00012),0,1)
	_clock -= dt
	var focus := key(Vector2(world.player.global_position.x, world.player.global_position.z))
	if (_clock <= 0 and _pending.is_empty()) or focus != _center:
		_clock = 0.22
		RenderingServer.global_shader_parameter_set(&"snow_loading",loading)
		stream(world.player.global_position, true)
	elif not _pending.is_empty():
		var k: Vector2i = _pending.pop_front()
		_load(k)
		_update_tile(k, world.player.global_position, {})
		if _pending.is_empty():
			_samples.clear()
	for k: Vector2i in active:
		var t: Dictionary = active[k]
		if t.dirty:
			t.dirty = false
			if t.tex == null:
				t.tex = ImageTexture.create_from_image(t.img)
				t.mat.set_shader_parameter("marks",t.tex)
			else:
				t.tex.update(t.img)

func stream(at: Vector3, incremental := false) -> void:
	var center := key(Vector2(at.x,at.z))
	_center = center
	_pending.clear()
	_samples.clear()
	var sources := PackedVector4Array()
	for fire: Campfire in get_tree().get_nodes_in_group("campfire"):
		if fire.global_position.distance_squared_to(at) < 900 and fire.heat() > 0:
			var p := fire.global_position
			sources.append(Vector4(p.x,p.y,p.z,fire.heat()))
			if sources.size() == 4:
				break
	sources.resize(4)
	world._terrain_mat.set_shader_parameter("local_heat",sources)
	var snowy := climate(at) >= 0.015
	for k: Vector2i in active.keys():
		if (k-center).abs().length_squared() > 2 or not snowy:
			_unload(k)
	if not snowy:
		return
	var warmth := {}
	if not active.has(center):
		_load(center)
	for z in range(-1,2):
		for x in range(-1,2):
			var k := center + Vector2i(x,z)
			if not active.has(k):
				if incremental:
					_pending.append(k)
					continue
				_load(k)
			_update_tile(k, at, warmth)
	if _pending.is_empty():
		_samples.clear()
	else:
		var focus := Vector2(at.x, at.z) - Vector2.ONE * TILE * 0.5
		_pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return origin(a).distance_squared_to(focus) < origin(b).distance_squared_to(focus))

func _update_tile(k: Vector2i, at: Vector3, warmth: Dictionary) -> void:
	var t: Dictionary = active[k]
	var uv := (Vector2(at.x,at.z)-origin(k))/TILE
	var near := uv.distance_to(uv.clamp(Vector2.ZERO,Vector2.ONE)) < 0.99
	t.mesh.mesh = _planes[0 if near else 1]
	t.mat.set_shader_parameter("recovery",snowfall-float(t.epoch))
	t.mat.set_shader_parameter("loading",loading)
	var heat := Vector4.ZERO
	for i in 4:
		var corner := k + Vector2i(i%2,i/2)
		if not warmth.has(corner):
			var p := origin(corner)
			warmth[corner] = world.get_warmth_at(world.ground_point(p.x,p.y))*0.017
		heat[i] = warmth[corner]
	t.mat.set_shader_parameter("heat",heat)
	t.heat = heat

func _load(k: Vector2i) -> void:
	var o := origin(k)
	var ground := Image.create_empty(7,7,false,Image.FORMAT_RGF)
	var lo := INF
	var hi := -INF
	for z in 7:
		for x in 7:
			var sample_key := k*4 + Vector2i(x-1,z-1)
			if not _samples.has(sample_key):
				var p := o + Vector2(x-1,z-1)*ForestWorld.BAKE_CELL
				var at := world.ground_point(p.x,p.y)
				var depth := base_depth(at)
				if depth > 0 and not world.weather.is_exposed(at+Vector3.UP*0.05):
					depth = 0
				_samples[sample_key] = Color(at.y,depth,0,1)
			var sample: Color = _samples[sample_key]
			ground.set_pixel(x,z,sample)
			lo = minf(lo,sample.r)
			hi = maxf(hi,sample.r)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/shaders/snow_pack.gdshader")
	mat.set_shader_parameter("tile",TILE)
	mat.set_shader_parameter("ground",ImageTexture.create_from_image(ground))
	mat.set_shader_parameter("grain",world._terrain_mat.get_shader_parameter("normal_tex"))
	mat.set_shader_parameter("marks",_empty)
	mat.set_shader_parameter("anchor",o)
	mat.set_shader_parameter("cells",float(N))
	mat.set_shader_parameter("snow_albedo",world._terrain_mat.get_shader_parameter("albedo_tex"))
	var mesh := MeshInstance3D.new()
	mesh.position = Vector3(o.x+TILE/2,0,o.y+TILE/2)
	mesh.custom_aabb = AABB(Vector3(-TILE/2,lo-0.1,-TILE/2),Vector3(TILE,hi-lo+1,TILE))
	mesh.material_override = mat
	mesh.mesh = _planes[0]
	add_child(mesh)
	var t := {"mesh":mesh,"mat":mat,"img":null,"tex":null,"epoch":snowfall,"dirty":false,"important":false,"heat":Vector4.ZERO,"ground":ground}
	if history.has(k):
		var old: Dictionary = history[k]
		if snowfall-old.epoch < 1.0:
			var raw: PackedByteArray = old.bytes.decompress(RES*RES*2,FileAccess.COMPRESSION_DEFLATE)
			if raw.size() == RES*RES*2:
				t.img = Image.create_from_data(RES,RES,false,Image.FORMAT_RG8,raw)
				t.epoch = old.epoch
				t.important = old.important
				t.dirty = true
		history.erase(k)
	active[k] = t

## The ground under it was dug: the tiles there are laid again, footprints and all.
func reground(spots: Array[Vector2]) -> void:
	_samples.clear()
	for k: Vector2i in active.keys():
		var tile := Rect2(origin(k),Vector2.ONE*TILE).grow(4.5)
		if spots.any(func(at: Vector2) -> bool: return tile.has_point(at)):
			_unload(k)
			_load(k)
			_update_tile(k,world.player.global_position if world.player else Vector3.ZERO,{})

func _archive(t: Dictionary) -> Dictionary:
	return {"epoch":t.epoch,"important":t.important,"bytes":t.img.get_data().compress(FileAccess.COMPRESSION_DEFLATE)}

func _unload(k: Vector2i) -> void:
	var t: Dictionary = active[k]
	if t.img != null and snowfall-t.epoch < 1.0:
		history[k] = _archive(t)
		if history.size() > MAX_HISTORY:
			var victim: Vector2i = history.keys()[0]
			for candidate: Vector2i in history:
				if not history[candidate].important:
					victim = candidate
					break
			history.erase(victim)
	t.mesh.queue_free()
	active.erase(k)

func compression_at(at: Vector3) -> float:
	var xz := Vector2(at.x,at.z)
	var k := key(xz)
	var t: Dictionary = active.get(k,{})
	if t.is_empty() or t.img == null:
		return 0.0
	var pixel := Vector2i(((xz-origin(k))*N/TILE).round())+Vector2i.ONE
	return maxf(0,t.img.get_pixelv(pixel).r - (snowfall-t.epoch))

func depth_at(at: Vector3) -> float:
	var k := key(Vector2(at.x,at.z))
	if not active.has(k):
		return 0.0
	var uv := (Vector2(at.x,at.z)-origin(k))/TILE
	var grid := uv*4
	var ix := Vector2i(grid.floor())+Vector2i.ONE
	var f := grid-grid.floor()
	var ground: Image = active[k].ground
	var b := ground.get_pixelv(ix+Vector2i.RIGHT).g
	var c := ground.get_pixelv(ix+Vector2i.DOWN).g
	var depth: float
	if f.x+f.y <= 1:
		depth = ground.get_pixelv(ix).g*(1-f.x-f.y)+b*f.x+c*f.y
	else:
		depth = ground.get_pixelv(ix+Vector2i.ONE).g*(f.x+f.y-1)+b*(1-f.y)+c*(1-f.x)
	var heat: Vector4 = active[k].heat
	var melt := lerpf(lerpf(heat.x,heat.y,uv.x),lerpf(heat.z,heat.w,uv.x),uv.y)
	var normal := world.normal_at(at.x,at.z)
	var lee := clampf(1.0+Vector2(normal.x,normal.z).dot(world.weather.wind_dir)*world.weather.wind*0.35,0.75,1.25)
	return maxf(0,depth*(1+loading*lee)-melt)

func stamp(at: Vector3, yaw: float, profile: FootprintProfile, speed: float, important: bool, stretch := 1.0) -> bool:
	var depth := depth_at(at)
	if depth < 0.012:
		return false
	var previously := compression_at(at)
	var size := profile.size*Vector2(1,stretch)
	var radius := size.length()*0.72 + TILE/N*2
	var xz := Vector2(at.x,at.z)
	var low := key(xz-Vector2.ONE*radius)
	var high := key(xz+Vector2.ONE*radius)
	for z in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			var k := Vector2i(x,z)
			if not active.has(k):
				continue
			var t: Dictionary = active[k]
			if t.img == null:
				t.img = Image.create_empty(RES,RES,false,Image.FORMAT_RG8)
				t.epoch = snowfall
			var img: Image = t.img
			var age := snowfall-float(t.epoch)
			if age > 0.045:
				var bytes := img.get_data()
				var loss := roundi(age*255)
				for i in bytes.size():
					bytes[i] = maxi(0,bytes[i]-loss)
				img.set_data(RES,RES,false,Image.FORMAT_RG8,bytes)
				t.epoch = snowfall
				age = 0.0
			var ctr := (xz-origin(k))*N/TILE + Vector2.ONE
			var pad := Vector2.ONE*(radius*N/TILE)
			var begin := Vector2i((ctr-pad).floor()).max(Vector2i.ZERO)
			var end := Vector2i((ctr+pad).ceil()).min(Vector2i.ONE*(RES-1))
			for j in range(begin.y,end.y+1):
				for i in range(begin.x,end.x+1):
					var p := (Vector2(i,j)-ctr).rotated(yaw)*(2*TILE/N)/size
					var dist := profile.outline(p)
					if dist >= 1.4:
						continue
					var old := img.get_pixel(i,j)
					var load_factor := clampf(profile.compression + speed*0.014,0,0.98)
					var core := load_factor*(1.0-smoothstep(0.60,1.06,dist))
					var rim := smoothstep(0.65,1.0,dist)*(1-smoothstep(1.0,1.4,dist))
					img.set_pixel(i,j,Color(maxf(old.r,age+core),maxf(old.g*(1-core),age+rim),0,1))
			t.important = t.important or important
			t.dirty = true
	contacts += 1
	_effects.contact(at,profile,speed,previously,world.weather)
	return true

func save_state() -> Dictionary:
	var tiles: Array = []
	var all := history.duplicate()
	for k: Vector2i in active:
		if active[k].img != null:
			all[k] = _archive(active[k])
	for k: Vector2i in all:
		var t: Dictionary = all[k]
		if snowfall-t.epoch < 1.0:
			tiles.append([k.x,k.y,t.epoch,t.important,Marshalls.raw_to_base64(t.bytes)])
	return {"tiles":tiles,"resolution":RES,"loading":loading,"snowfall":snowfall}

func restore(state: Dictionary) -> void:
	_pending.clear()
	_samples.clear()
	_clock = 0.0
	for k: Vector2i in active.keys():
		_unload(k)
	history.clear()
	loading = clampf(float(state.get("loading",0)),0,1)
	snowfall = float(state.get("snowfall",0))
	if int(state.get("resolution",RES)) != RES:
		return
	for row: Array in state.get("tiles",[]):
		if history.size() >= MAX_HISTORY+9:
			break
		if row.size() == 5:
			history[Vector2i(row[0],row[1])] = {"epoch":row[2],"important":row[3],"bytes":Marshalls.base64_to_raw(row[4])}
