extends ArenaSession
## DEV — the Cave Lion Combat Arena (scenes/lion_combat_arena.tscn): the empty arena world with the lion's own match
## list and time controls (debug/lion_arena.gd). Starts on lion vs lion.


func _ready() -> void:
	var panel := LionArena.new()
	panel.name = "LionArena"
	add_child(panel)
	super()


func _open_arena() -> void:
	var arena := get_node_or_null("/root/BeastArena")
	if arena:
		arena.matches = LionArena.MATCHES
		if not arena.active:
			arena.open()
		if AutoShot._env("bench") == "":
			arena.start(0)
