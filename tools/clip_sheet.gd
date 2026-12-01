extends SceneTree
## DEV TOOL — renders an animal's clips as contact sheets (one PNG per clip: frames across, side view on top, front
## view below) so keyposes can be checked by eye. Needs a window (not --headless).
##
##   godot --path . -s tools/clip_sheet.gd -- --model=Lion_Textured --out=C:/tmp/sheets [--clips=x/swipe_left,idle]
##       [--frames=8]
##
## Clips from the model and its "x" library (AN_<model>_attacks.tres). A grid on the ground (0.5 m) shows feet
## sliding through it, sinking or floating.

const W := 1800
const H := 760

var _model := "Lion_Textured"
var _out := ""
var _only: PackedStringArray = []
var _frames := 6
var _far := 1.0


func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--model="):
			_model = a.substr(8)
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--clips="):
			_only = a.substr(8).split(",", false)
		elif a.begins_with("--far="):
			_far = float(a.substr(6))
		elif a.begins_with("--frames="):
			_frames = int(a.substr(9))
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	get_root().size = Vector2i(W / _frames, H / 2)
	var world := Node3D.new()
	get_root().add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.6, 0.66)
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.8)
	env.environment.ambient_light_energy = 0.7
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 12)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.38, 0.3)
	ground.material_override = gm
	world.add_child(ground)
	for i in range(-12, 13):   # a 0.5 m grid
		for along in [true, false]:
			var line := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(12, 0.004, 0.012) if along else Vector3(0.012, 0.004, 12)
			line.mesh = bm
			line.position = Vector3(0, 0.002, i * 0.5) if along else Vector3(i * 0.5, 0.002, 0)
			var lm := StandardMaterial3D.new()
			lm.albedo_color = Color(0.2, 0.18, 0.15) if i != 0 else Color(0.7, 0.1, 0.1)
			lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			line.material_override = lm
			world.add_child(line)
	var prof: Resource = load("res://data/species/%s.tres" % _species_of(_model)) if ResourceLoader.exists("res://data/species/%s.tres" % _species_of(_model)) else null
	var scale_k: float = float(prof.get("model_scale")) if prof and prof.get("model_scale") != null and float(prof.get("model_scale")) > 0.0 else 1.0
	var root: Node3D = AssetLib.instance("res://assets/models/animals/SK_%s.glb" % _model)
	root.scale *= scale_k
	world.add_child(root)
	var ap: AnimationPlayer = root.find_children("*", "AnimationPlayer", true, false)[0]
	var lib_path := "res://assets/models/animals/AN_%s_attacks.tres" % _model
	if ResourceLoader.exists(lib_path):
		ap.add_animation_library(&"x", load(lib_path))
	var cam := Camera3D.new()
	cam.fov = 30.0
	world.add_child(cam)
	cam.make_current()
	var clips: Array = []
	for c in ap.get_animation_list():
		if _only.is_empty() or c in _only:
			clips.append(c)
	var cell := Vector2i(W / _frames, H / 2)
	for clip: String in clips:
		var anim := ap.get_animation(clip)
		var sheet := Image.create(W, H, false, Image.FORMAT_RGBA8)
		for row in 2:
			for k in _frames:
				var t := anim.length * float(k) / float(_frames - 1)
				ap.play(clip, 0.0)
				ap.seek(t, true)
				ap.pause()
				if row == 0:   # from its right side
					cam.position = Vector3(4.3, 0.75, 0.15) * _far
				else:          # from the front-left, three-quarters
					cam.position = Vector3(-2.3, 1.3, -3.3) * _far
				cam.look_at(Vector3(0, 0.55, 0))
				await process_frame
				await process_frame
				await process_frame
				var img := get_root().get_texture().get_image()
				img.convert(Image.FORMAT_RGBA8)
				img.resize(cell.x, cell.y)
				sheet.blit_rect(img, Rect2i(Vector2i.ZERO, cell), Vector2i(k * cell.x, row * cell.y))
		var path := _out.path_join(clip.replace("/", "_") + ".png")
		sheet.save_png(path)
		print("SHEET ", clip, " ", snappedf(anim.length, 0.01), " s -> ", path)
	quit()


static func _species_of(model: String) -> StringName:
	return StringName(model.trim_suffix("_Textured").to_lower())
