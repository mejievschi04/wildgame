class_name Corpses
extends Node
## The dead go bad. Every human body (a fallen HumanNPC, or a BodyBundle the player set down) rots with in-game
## time; after half a day it draws flies, and anyone who stays near it may come down with an illness (the
## "illness" condition: a slow drain, a weak body; a tonic or a poultice cures it). The answer is the one from
## The Forest: take the body up on the shoulder and throw it on a fire.

const ROT_AFTER_DAYS := 0.5
const MIASMA_RADIUS := 14.0
## Chance per second, per rotting body in range, of falling ill.
const SICK_RATE := 0.004
const ILLNESS_SECONDS := 420.0
const TICK := 1.0

var world: ForestWorld
var _t := 0.0
var _warned := false
var rng := RandomNumberGenerator.new()


static func rot_seconds(day_length: float) -> float:
	return ROT_AFTER_DAYS * day_length


func _ready() -> void:
	add_to_group("time_sim")
	rng.seed = hash(ForestWorld.SEED) ^ 0xdead


func _process(delta: float) -> void:
	if world == null or world.menu_mode:
		return
	_t += delta
	if _t < TICK:
		return
	_age(_t, false)
	_t = 0.0


## Time skip (sleep): the bodies rot on, and a sleeper beside rotting ones breathes it all night.
func simulate(seconds: float) -> void:
	if world and not world.menu_mode:
		_age(seconds, true)


func _age(seconds: float, asleep: bool) -> void:
	var p := world.player as Node3D
	var day := world.day_night.day_length_sec if world.day_night else 1440.0
	var near := 0
	for c: Node in get_tree().get_nodes_in_group("corpse"):
		if not c is Node3D or c.is_queued_for_deletion() or c.get("rot") == null:
			continue
		var was := float(c.get("rot"))
		var now := was + seconds
		c.set("rot", now)
		var bad := now >= rot_seconds(day)
		if bad and was < rot_seconds(day):
			_flies(c as Node3D)
		if bad and p and (c as Node3D).global_position.distance_to(p.global_position) < MIASMA_RADIUS:
			near += 1
	if near == 0 or p == null or p.get("dead") == true:
		return
	if not _warned:
		_warned = true
		Events.toast(Loc.t("MSG_BODIES_ROT"), &"danger")
		world.add_journal("JOURNAL_BODIES")
	var stats: SurvivalStats = p.get("stats")
	if stats == null or stats.has_condition(&"illness"):
		return
	if rng.randf() < 1.0 - exp(-SICK_RATE * near * seconds):
		stats.add_condition(&"illness", ILLNESS_SECONDS)
		if not asleep:
			Events.toast(Loc.t("MSG_FELL_ILL"), &"danger")


## A cloud of flies over a body gone bad (seen from a little way off: something is lying there).
func _flies(body: Node3D) -> void:
	if body.get_node_or_null("Flies"):
		return
	var f := CPUParticles3D.new()
	f.name = "Flies"
	f.amount = 24
	f.lifetime = 2.5
	f.preprocess = 2.0
	f.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	f.emission_sphere_radius = 0.7
	f.gravity = Vector3.ZERO
	f.direction = Vector3.UP
	f.spread = 180.0
	f.initial_velocity_min = 0.2
	f.initial_velocity_max = 0.6
	f.damping_min = 0.4
	f.damping_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.03, 0.03, 0.02)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = m
	f.mesh = q
	f.position = Vector3(0, 0.6, 0)
	body.add_child(f)
