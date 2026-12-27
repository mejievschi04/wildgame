class_name StoryPerson
extends StaticBody3D
## A named person who stands, speaks and cannot be hurt. Story says who, where and what they have to say.

signal spoke(step: int)
signal judged(verdict: String)  # "spare", "end" or "flee"

var id := ""
var name_key := ""
## HumanNPC.BODY_STYLES and HumanNPC.FACTION_LOOK: the build and the clothes.
var body := ""
var tribe: StringName = &""
## Said one per press, in order. After the last one the person repeats `idle`.
var lines: PackedStringArray = PackedStringArray()
var idle := ""
var heard := 0
## After the lines the player decides: interact lets them live, the other hand does not.
var judgment := false
## A third way: the open hand (the gesture key) lets them run.
var may_run := false
## People of the camp hand something over once a day.
var gift: StringName = &""
var gift_n := 0
var gift_ready := Callable()
var gift_taken := Callable()
## Down by the fire: the whole visit, or the night for the people of the camp.
var seated := false:
	set(v):
		if seated != v:
			seated = v
			_doing = &""
			_settle(0.8)

## What their hands do between two words (ChorePose), standing and sitting.
var chore: StringName = &""
var chore_seated: StringName = &"warm"
const HUSH := 7.0  # s they leave it after a word

var _anim: AnimationPlayer
var _chores: ChorePose
var _quiet := 0.0
var _doing: StringName = &""


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	add_to_group("interactable")
	var model := AssetLib.instance("res://assets/models/humans/SK_Human_%s.gltf" % HumanNPC.BODY_STYLES[body][0])
	add_child(model)
	HumanNPC._tune_skin(model)
	HumanNPC.style_outfit(model, body, tribe)
	var tall := 1.75
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		tall = mi.mesh.get_aabb().end.y  # a child is a child to bump into as well
	Graybox.add_shape(self, Graybox.cyl_shape(0.19 * tall, 0.94 * tall), Vector3(0, 0.485 * tall, 0))
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim = players[0]
	for clip: String in ["idle", "sit"]:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if _anim.has_animation("gesture"):
		_anim.get_animation("gesture").loop_mode = Animation.LOOP_NONE
	for s: Skeleton3D in model.find_children("*", "Skeleton3D", true, false):
		if s.find_bone("middle_01_r") >= 0:
			_chores = ChorePose.on(self, s, get_parent().get("world") as ForestWorld)
	_settle(0.0)
	_anim.seek(float(absi(hash(id)) % 100) * 0.03)


## Back to how they pass the time.
func _settle(blend: float) -> void:
	if _anim == null:
		return
	for clip: String in (["sit", "idle"] if seated else ["idle", "sit"]):
		if _anim.has_animation(clip):
			_anim.play(clip, blend)
			return


func _process(delta: float) -> void:
	_quiet = maxf(_quiet - delta, 0.0)
	if _chores == null or _anim == null:
		return
	var want := chore_seated if seated else chore
	if judgment or _quiet > 0.0:
		want = &""
	if want == _doing:
		return
	_doing = want
	if want == &"":
		_chores.stop()
		_settle(0.5)
		return
	_chores.start(want)
	var clip := ChorePose.clip(want).replace("/", "_")
	if _anim.has_animation(clip):
		_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		_anim.play(clip, 0.5)


func get_display_name() -> String:
	return Loc.t(name_key)


func has_news() -> bool:
	return heard < lines.size()


func get_interactions(_player: Node) -> Array:
	var opts: Array = []
	if judgment and not has_news():
		var ready := _quiet < HUSH - 1.5  # the key held through his words is no verdict
		opts.append({"action": &"interact", "text": Loc.t("ACT_SPARE"), "hold": 0.8, "enabled": ready})
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_END"), "hold": 0.8, "enabled": ready})
		if may_run:
			opts[0].text = Loc.t("ACT_SPARE_ASK")
			opts.append({"action": &"gesture", "text": Loc.t("ACT_LET_RUN"), "hold": 0.8, "enabled": ready})
		return opts
	if has_news() or idle != "":
		opts.append({"action": &"interact", "text": Loc.t("ACT_SPEAK"), "hold": 0.25, "enabled": true})
	if gift != &"" and gift_ready.is_valid():
		var ready: bool = gift_ready.call(id)
		var what := "%s ×%d" % [ItemDB.get_item(gift).display_name(), gift_n]
		opts.append({"action": &"alt_interact", "text": Loc.t("ACT_TAKE_GIFT", {"item": what}) if ready else Loc.t("ACT_GIFT_LATER"),
			"hold": 0.4, "enabled": ready})
	return opts


func perform_interaction(player: Node, action: StringName) -> void:
	if judgment and not has_news():
		judged.emit({&"interact": "spare", &"gesture": "flee"}.get(action, "end"))
		return
	if action == &"alt_interact":
		if gift != &"" and gift_ready.is_valid() and gift_ready.call(id):
			player.give_item(gift, gift_n)
			gift_taken.call(id)
		return
	if action != &"interact":
		return
	if player is Node3D:
		var to := (player as Node3D).global_position - global_position
		rotation.y = atan2(to.x, to.z)
	if has_news():
		_say(lines[heard])
		heard += 1
		spoke.emit(heard)
	elif idle != "":
		_say(idle)


func _say(key: String) -> void:
	Events.notify.emit("%s: %s" % [get_display_name(), Loc.t(key)], &"good")
	_quiet = HUSH
	if _chores and _doing != &"":
		_doing = &""
		_chores.stop()
		_settle(0.4)
	if _anim != null and not seated and _anim.has_animation("gesture") and _anim.has_animation("idle"):
		_anim.set_blend_time("gesture", "idle", 0.4)
		_anim.play("gesture", 0.3)
		_anim.clear_queue()
		_anim.queue("idle")
