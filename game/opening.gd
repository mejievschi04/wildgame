class_name Opening
extends Node
## The first minute of a new game: the night the Grey People came. He lies on the ground by the burning hut, sees
## them take Nua away and cannot stop it; then one of them comes back for him. After it he wakes in the afternoon and
## the story begins (Story, quest "white"). He can look about and crawl from the first second. E goes past it.
## Nothing of the night stays in the world or in a save.

const HOUR := 3.3
const LIFE := 55.0       # what he is left with
const NUA := "res://assets/models/humans/SK_Human_Nua.gltf"

var session: GameSession
var world: ForestWorld
var player: Player
var _stage: Node3D
var _greys: Array[HumanNPC] = []
var _nua: Node3D
var _nua_anim: AnimationPlayer
var _nua_goal := Vector3.INF
var _nua_speed := 0.0
var _nua_with: HumanNPC      # who drags her along
var _veil: ColorRect
var _text: Label
var _hint: Label
var _t := 0.0
var _beat := 0
var _wait := 0.0             # the next beat comes at this second
var _over := false
var _hut := Vector3.ZERO
var _to := Vector3.ZERO      # where they came from and go back to


func _ready() -> void:
	name = "Opening"
	session = get_parent() as GameSession
	world = session.world
	player = session.player
	world.story.set_process(false)
	for p: StoryPerson in world.story._people.values():
		p.visible = false
	var night := session.get_node_or_null("FirstNight")
	if night:
		night.set_process(false)
	world.raids.enabled = false
	world.wildlife.enabled = false
	for a in world.wildlife.living():
		a.queue_free()
	world.day_night.time_hours = HOUR
	world.day_night.frozen = true
	player.floored = true
	player.stats.health = 70.0
	if player.view_root:
		player.view_root.visible = false
	_build_veil()
	_build_stage()


func _build_veil() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_veil = ColorRect.new()
	_veil.color = Color.BLACK
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_veil)
	_text = UITheme.caption("", 24, UITheme.BONE_HI, 500, 1)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_text.offset_top = -150
	_text.offset_bottom = -70
	layer.add_child(_text)
	_hint = UITheme.caption("%s  %s" % [InputSetup.label(&"interact"), Loc.t("OPEN_SKIP")], 15, Color(UITheme.BONE, 0.6), 400)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_hint.offset_left = -190
	_hint.offset_top = -44
	layer.add_child(_hint)


func _build_stage() -> void:
	_stage = Node3D.new()
	add_child(_stage)
	var story := world.story
	_hut = story.stand(ForestWorld.SPAWN + Story.WRECK)
	var at := player.global_position
	_to = world.ground_point(ForestWorld.SPAWN.x + 70.0, ForestWorld.SPAWN.y - 16.0)
	player.look_at(Vector3(_hut.x, at.y, _hut.z))
	player.rotate_y(0.1)
	for row: Array in [[Vector2(3, 0), 6.0], [Vector2(9, 1), 6.0], [Vector2(15, 0), 6.0]]:  # trodden down by many feet
		var bare := Marker3D.new()
		bare.set_meta("bare_radius", row[1])
		bare.add_to_group("grass_bare")
		_stage.add_child(bare)
		bare.global_position = _ground(row[0])
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.52, 0.22)
	glow.light_energy = 3.2
	glow.omni_range = 30.0
	glow.omni_attenuation = 1.1
	_stage.add_child(glow)
	glow.global_position = _hut + Vector3(-1.5, 4.0, -1.5)
	var near := OmniLight3D.new()  # what falls back from the ground and the smoke, or every face is black against the fire
	near.light_color = Color(1.0, 0.62, 0.36)
	near.light_energy = 0.9
	near.omni_range = 11.0
	near.shadow_enabled = false
	near.light_specular = 0.0
	_stage.add_child(near)
	near.global_position = _ground(Vector2(-1.0, 1.5)) + Vector3.UP * 2.6
	var hut := AssetLib.instance("res://assets/models/buildings/SM_Bld_Player_Hut.gltf")
	_stage.add_child(hut)
	hut.global_position = _hut
	hut.rotation.y = 0.6
	for row: Array in [[Vector3(0, 2.3, 0), 3.2], [Vector3(-1.6, 1.0, -0.6), 2.4], [Vector3(-0.6, 1.3, 1.5), 2.6],
			[Vector3(-1.9, 0.1, 0.9), 2.0], [Vector3(0.9, 1.5, -1.3), 2.4]]:
		var f := FireFX.new()
		f.preset = &"campfire"
		f.logs_shown = 0
		f.cast_shadows = false
		f.size = row[1]
		f.target_intensity = 1.2
		f.light_scale = 0.5
		_stage.add_child(f)
		f.global_position = _hut + row[0]
	for row: Array in [["M3", Vector2(7.5, -3.4), 0.7], ["F2", Vector2(7.0, 6.5), 2.2]]:
		var body := DeadBody.build({"variant": row[0], "faction": "tua", "severed": []})
		_stage.add_child(body)
		body.global_position = world.ground_point(ForestWorld.SPAWN.x + row[1].x, ForestWorld.SPAWN.y + row[1].y)
		body.rotation.y = row[2]
	var starts := [Vector2(10, -3.5), Vector2(17, -2), Vector2(9.5, 8), Vector2(9, -8.5)]
	var group := TribeGroup.new("opening", Story.GREY, _hut, _hut)
	for i in starts.size():
		var p: Vector2 = ForestWorld.SPAWN + starts[i]
		var n := HumanNPC.new()
		n.setup("opening_%d" % i, Story.GREY, ["GREY2", "GREY1", "GREY3", "GREY1"][i], world.factions, world,
			_hut, world.ground_point(p.x, p.y) + Vector3.UP * 0.1, 40 + i)
		n.armed = true
		n.weapon = &"club"
		n.raider = true
		n.group = group
		group.members.append(n)
		_stage.add_child(n)
		n.raid_order(&"stalk", n.global_position)
		if i in [0, 2]:
			n.carry_torch()
		_greys.append(n)
	_nua = Node3D.new()
	_stage.add_child(_nua)
	_nua.add_child(AssetLib.instance(NUA))
	HumanNPC._tune_skin(_nua.get_child(0))
	HumanNPC.style_outfit(_nua.get_child(0), "NUA", &"tua")
	_nua_anim = _nua.find_children("*", "AnimationPlayer", true, false)[0]
	for clip: String in ["idle", "walk", "run"]:
		_nua_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_nua.global_position = _ground(Vector2(10, 4.5))
	_nua_anim.play("idle")


func _ground(off: Vector2) -> Vector3:
	return world.ground_point(ForestWorld.SPAWN.x + off.x, ForestWorld.SPAWN.y + off.y)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and not Game.is_loading() and _t > 0.5:
		get_viewport().set_input_as_handled()
		_wake()


func _process(delta: float) -> void:
	if Game.is_loading() or _over:
		return
	_t += delta
	session.hud.suppressed = true
	if _beat < 90:
		_veil.color.a = clampf(1.0 - (_t - 1.6) / 2.2, 0.0, 1.0)
	_play()
	_walk_nua(delta)


## What happens, by the second.
func _play() -> void:
	if _t < _wait:
		return
	match _beat:
		0:
			_say("OPEN_1")
			_next(3.4)
		1:
			_shout(_greys[0], &"raid_cry")
			_say("OPEN_URA")
			_nua_goal = _ground(Vector2(2.7, 0.7))   # she runs to him
			_nua_speed = 3.2
			_next(4.2)
		2:
			_greys[1].raid_order(&"feint", _ground(Vector2(6.0, -1.0)))
			_next(6.8)
		3:
			_say("OPEN_NUA_1")
			_greys[1].raid_order(&"stalk", _ground(Vector2(3.9, 0.0)))
			_greys[0].raid_order(&"stalk", _ground(Vector2(7.0, -2.0)))
			_next(11.5)
		4:
			_shout(_greys[1], &"raid_chatter")
			_nua_with = _greys[1]      # he has her by the arm
			_greys[1].raid_order(&"approach", _to)
			_next(13.0)
		5:
			_say("OPEN_NUA_2")
			_greys[0].raid_order(&"approach", _to)
			_next(17.5)
		6:
			_shout(_greys[2], &"raid_call")
			_greys[2].raid_order(&"approach", _to)
			_say("")
			_next(20.0)
		7:
			_greys[3].raid_order(&"stalk", player.global_position + Vector3(3.8, 0, 0.2))
			_next(22.5)
		8:
			_shout(_greys[3], &"raid_cry")
			_greys[3]._engage(player)  # and the last one comes back for him
			_next(23.0)
		9:
			if player.stats.health < 69.0 or _t > 31.0:
				_beat = 90
				_wake()


func _next(at: float) -> void:
	_beat += 1
	_wait = at


func _say(key: String) -> void:
	_text.text = Loc.t(key) if key != "" else ""


func _shout(n: HumanNPC, sound: StringName) -> void:
	Sfx.play_voice(sound, n.global_position + Vector3.UP * 1.6, 90.0, 2.0, _greys.find(n))


func _walk_nua(delta: float) -> void:
	var here := _nua.global_position
	if _nua_with:
		var side := _nua_with.global_transform.basis
		_nua_goal = _nua_with.global_position - side.x * 0.55 - side.z * 0.25
		_nua_speed = maxf(Vector2(_nua_with.velocity.x, _nua_with.velocity.z).length() * 1.25, 0.6)
	if not _nua_goal.is_finite():
		return
	var to := _nua_goal - here
	to.y = 0.0
	if to.length() < 0.12:
		if not _nua_with and _nua_anim.current_animation != "idle":
			_nua_anim.play("idle", 0.3)
		return
	var step := minf(_nua_speed * delta, to.length())
	var at := here + to.normalized() * step
	_nua.global_position = world.ground_point(at.x, at.z)
	_nua.rotation.y = lerp_angle(_nua.rotation.y, atan2(to.x, to.z), 1.0 - exp(-8.0 * delta))
	var clip := "run" if _nua_speed > 2.4 else "walk"
	if _nua_anim.current_animation != clip:
		_nua_anim.play(clip, 0.2)
	_nua_anim.speed_scale = clampf(_nua_speed / (3.2 if clip == "run" else 1.1), 0.5, 1.8)


## Dark, a line, and the afternoon after it.
func _wake() -> void:
	if _over:
		return
	_over = true
	_hint.visible = false
	_veil.color.a = 1.0
	Sfx.play(&"hurt", null)
	_stage.queue_free()
	_say("OPEN_END")
	player.input_enabled = false
	player.floored = false
	player.stats.health = LIFE
	player.stats.conditions.clear()
	if player.view_root:
		player.view_root.visible = true
	player.teleport_to(world.spawn_position())
	player.rotation.y = -PI * 0.5
	player.head.rotation.x = deg_to_rad(-2.0)
	var clock := world.day_night
	clock.frozen = false
	clock.time_hours = FirstNight.START_HOUR
	for p: StoryPerson in world.story._people.values():
		p.visible = true
	world.story.set_process(true)
	world.wildlife.enabled = true
	world.raids.enabled = true
	var night := session.get_node_or_null("FirstNight")
	if night:
		night.set_process(true)
	await get_tree().create_timer(3.6, false).timeout
	session.hud.suppressed = false
	player.input_enabled = not session.is_ui_open()
	_say("")
	var tw := create_tween()
	tw.tween_property(_veil, "color:a", 0.0, 2.6)
	await tw.finished
	queue_free()
	Events.toast(world.story.line(), &"info")
