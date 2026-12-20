extends Node
## Headless survey of the loaded height field, before local gameplay edits.

func _ready() -> void:
	ForestWorld._load_bake()
	var peak := Vector3(0, -INF, 0)
	var steep := 0
	var samples := 0
	for x in range(-3992, 4000, 16):
		for z in range(-3992, 4000, 16):
			var h := ForestWorld.bake_height(x, z)
			if h > peak.y:
				peak = Vector3(x, h, z)
			var dx := ForestWorld.bake_height(x+4, z) - ForestWorld.bake_height(x-4, z)
			var dz := ForestWorld.bake_height(x, z+4) - ForestWorld.bake_height(x, z-4)
			if Vector2(dx, dz).length() > 8.0:
				steep += 1
			samples += 1
	print("RELIEF peak XYZ=", peak, " slope>45deg: ", steep, "/", samples)
	for river: Dictionary in ForestWorld.Layout.data.rivers:
		_survey_river(river)
		if ForestWorld.bends.has(river.name):
			_survey_bend(river)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ForestWorld.STREAMS_JSON))
	for stream: Dictionary in data.streams:
		_survey_stream(stream)
	get_tree().quit()


func _survey_bend(river: Dictionary) -> void:
	var world := ForestWorld.new()
	var bend: ForestWorld.RiverBend = ForestWorld.bends[river.name]
	for z: float in [bend.middle - bend.span, bend.middle, bend.middle + bend.span]:
		var x := ForestWorld.Layout.river_x(river, z)
		var profile := PackedFloat32Array()
		for offset in [-14, -7, 0, 4, 10, 16]:
			profile.append(ForestWorld.bake_height(x + offset, z))
		print("RELIEF bend z=", z, " heights(-14,-7,0,4,10,16)=", profile,
			" river speed(-7,4)=", Vector2(world.water_current(x-7, z).length(),
			world.water_current(x+4, z).length()))
	world.free()


func _survey_river(river: Dictionary) -> void:
	var widths: Array[float] = []
	var buried := 0
	var open := 0
	var outside := 0
	var flat := 0
	var longest := 0
	var end_z := 0
	var depths: Array[float] = []
	for z in range(ceili(river.points[0][0]), floori(river.points[-1][0]), 5):
		var x := ForestWorld.Layout.river_x(river, z)
		var depth := ForestWorld.WATER_LEVEL - ForestWorld.bake_height(x, z)
		depths.append(depth)
		flat = flat + 1 if absf(depth - 1.65) < 0.01 else 0
		if flat > longest:
			longest = flat
			end_z = z
		if depth <= 0:
			buried += 1
			continue
		var dx := ForestWorld.Layout.river_x(river, z+1) - ForestWorld.Layout.river_x(river, z-1)
		var side := Vector2(2, -dx).normalized()
		var width := 0.0
		var banks := 0
		for sign_x: float in [-1.0, 1.0]:
			for i in range(1, floori((float(river.width) + 8.0) * 4.0) + 1):
				var p := Vector2(x, z) + side * sign_x * i * 0.25
				if ForestWorld.bake_height(p.x, p.y) >= ForestWorld.WATER_LEVEL:
					width += (i - 0.5) * 0.25
					banks += 1
					break
		if banks == 2:
			widths.append(width)
		else:
			open += 1
			if not _inside_lake(x, z):
				if outside < 3:
					print("RELIEF inspect XZ ", Vector2(x, z))
				outside += 1
	print("RELIEF ", river.name, " open outside lake ellipses=", outside,
		" longest 1.65m run Z=", end_z - maxi(0, longest - 1) * 5, "..", end_z)
	print("RELIEF ", river.name, " n=", depths.size(), " buried=", buried, " open=", open,
		" width(m) P10/50/90=", _stats(widths), " depth(m) P10/50/90=", _stats(depths))


func _inside_lake(x: float, z: float) -> bool:
	for lake: Vector4 in ForestWorld.LAKES:
		if Vector2((x-lake.x)/lake.z, (z-lake.y)/lake.w).length_squared() <= 1.0:
			return true
	return false


func _stats(values: Array[float]) -> String:
	if values.is_empty():
		return "n/a"
	values.sort()
	var n := values.size() - 1
	return "%.2f/%.2f/%.2f" % [values[roundi(n*0.1)], values[roundi(n*0.5)], values[roundi(n*0.9)]]


func _survey_stream(stream: Dictionary) -> void:
	var buried := 0
	var worst := Vector3(0, -INF, 0)
	var uphill := 0
	var prev := INF
	for p: Array in stream.points:
		if p[2] > prev + 0.001:
			uphill += 1
		prev = p[2]
		var gap := ForestWorld.bake_height(p[0], p[1]) - float(p[2])
		if gap >= 0:
			buried += 1
		if gap > worst.y:
			worst = Vector3(p[0], gap, p[1])
	print("RELIEF ", stream.id, " buried=", buried, "/", stream.points.size(),
		" uphill=", uphill, " worst (x, terrain-water, z)=", worst)
