extends SceneTree
## Species profiles (data/species/*.tres, the game's source) ↔ data/animals.json (read by the Blender tools).
##   godot --headless --path . -s tools/animal_profiles.gd -- --from-json   build the .tres files from the JSON
##   godot --headless --path . -s tools/animal_profiles.gd -- --to-json     write the JSON from the .tres files
##   godot --headless --path . -s tools/animal_profiles.gd                  check that both say the same
## The check compares every key of every species and move (numbers within 1e-4) and exits 1 on a difference.

const JSON_PATH := "res://data/animals.json"
const MASS := {  # kilograms, for --from-json (HitPhysics kept these before the profiles had them)
	&"deer": 90.0, &"hare": 4.0, &"megaloceros": 500.0, &"wolf": 40.0, &"lion": 190.0, &"smilodon": 280.0, &"bear": 550.0,
	&"rhino": 2000.0, &"bison": 800.0, &"mammoth": 6000.0,
}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if "--from-json" in args:
		var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(JSON_PATH))
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(AnimalSpeciesProfile.DIR))
		for k: String in src.keys():
			var p := AnimalSpeciesProfile.from_def(StringName(k), src[k], float(MASS.get(StringName(k), 120.0)))
			var err := ResourceSaver.save(p, AnimalSpeciesProfile.DIR + k + ".tres")
			print("wrote ", k, " ", error_string(err))
	if "--to-json" in args:
		var out := {}
		for p in _profiles():
			var d := p.to_def()
			d.erase("mass")
			out[String(p.id)] = _whole(d)
		var f := FileAccess.open(JSON_PATH, FileAccess.WRITE)
		f.store_string(JSON.stringify(out, "\t", false) + "\n")
		print("wrote ", JSON_PATH)
	quit(_check())


## Whole numbers as integers (70, not 70.0), the way the file was written by hand.
func _whole(v: Variant) -> Variant:
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _whole(v[k])
		return d
	if v is Array:
		return (v as Array).map(_whole)
	if v is float and float(v) == roundf(v) and absf(v) < 1e9:
		return int(v)
	return v


func _profiles() -> Array[AnimalSpeciesProfile]:
	var out: Array[AnimalSpeciesProfile] = []
	for f in DirAccess.get_files_at(AnimalSpeciesProfile.DIR):
		if f.ends_with(".tres"):
			out.append(load(AnimalSpeciesProfile.DIR + f) as AnimalSpeciesProfile)
	return out


func _check() -> int:
	var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(JSON_PATH))
	var bad := 0
	var seen := 0
	for p in _profiles():
		seen += 1
		var d := p.to_def()
		d.erase("mass")
		var j: Dictionary = src.get(String(p.id), {})
		for diff in _diff(j, d, String(p.id)):
			print("DIFF ", diff)
			bad += 1
	if seen != src.size():
		print("DIFF profiles: %d, JSON species: %d" % [seen, src.size()])
		bad += 1
	print("animal profiles: %d species, %d differences" % [seen, bad])
	return 1 if bad > 0 else 0


func _diff(a: Variant, b: Variant, path: String) -> Array[String]:
	var out: Array[String] = []
	if a is Dictionary and b is Dictionary:
		for k in (a as Dictionary).keys():
			if not b.has(k):
				out.append("%s.%s only in json" % [path, k])
			else:
				out.append_array(_diff(a[k], b[k], "%s.%s" % [path, k]))
		for k in (b as Dictionary).keys():
			if not a.has(k):
				out.append("%s.%s only in profile" % [path, k])
		return out
	if (a is Array or a is PackedStringArray or a is PackedInt32Array or a is PackedFloat64Array) \
			and (b is Array or b is PackedStringArray or b is PackedInt32Array or b is PackedFloat64Array):
		if a.size() != b.size():
			return ["%s size %d vs %d" % [path, a.size(), b.size()]]
		for i in a.size():
			out.append_array(_diff(a[i], b[i], "%s[%d]" % [path, i]))
		return out
	if (a is float or a is int) and (b is float or b is int):
		return [] if absf(float(a) - float(b)) < 1e-4 else ["%s %s vs %s" % [path, a, b]]
	return [] if str(a) == str(b) else ["%s %s vs %s" % [path, a, b]]
