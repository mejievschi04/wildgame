extends SceneTree
## DEV: compile-checks shaders headless (the dummy renderer still parses them). Args: res:// paths, or none = all.
func _init() -> void:
	var paths := OS.get_cmdline_user_args()
	if paths.is_empty():
		for d in ["res://world/shaders/", "res://world/fire/"]:
			for f in DirAccess.get_files_at(d):
				if f.ends_with(".gdshader"):
					paths.append(d + f)
	var bad := 0
	for p in paths:
		var sh: Shader = load(p)
		if sh == null or sh.get_shader_uniform_list().is_empty() and sh.code.contains("uniform "):
			print("SHADER_BAD ", p)
			bad += 1
	print("SHADERS_CHECKED %d bad=%d" % [paths.size(), bad])
	quit()
