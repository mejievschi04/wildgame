@tool
class_name AnimalSpeciesProfile
extends Resource
## Everything that makes a species what it is: body, senses, temperament, how it fights, where it lives. One file per
## species in data/species/<id>.tres, edited in the Inspector; ItemDB loads them and Animal reads `to_def()`.
## A value of -1 (or empty) means "not set": the code's own default for that kind of animal applies.
## tools/animal_profiles.gd converts to and from data/animals.json (which the Blender tools still read).

const DIR := "res://data/species/"

@export var id: StringName
## "predator" hunts and fights, "defensive" stands its ground (bulls, rhino, mammoth), "prey" runs.
@export_enum("prey", "predator", "defensive") var diet := "prey"
@export_file("*.glb", "*.gltf") var model := ""
@export var model_scale := -1.0

@export_group("Body")
@export var health := 50.0
## Kilograms: what a blow from it carries and what it takes to move it (HitPhysics).
@export var mass := 120.0
@export var radius := 0.4
@export var length := 1.2
@export var height := 1.0
@export var walk := 1.5
@export var run := 6.0
## Radians per second it can turn.
@export var turn := 3.0
## Its idle clip's speed (a slowed idle for rigs whose idle swings the head round).
@export var idle_rate := -1.0
## How hard it is to shake: a shove (m/s) is divided by this before it stumbles, staggers or goes over.
@export var stability := 1.0
## Damage that goes through its skull at once (a spear or an arrow).
@export var skull := 30.0

@export_group("Senses")
@export var sight := 30.0
@export var hearing := 30.0
@export var smell := 40.0
@export var fov := 200.0

@export_group("Temperament")
@export_range(0.0, 1.0, 0.01) var bold := 0.5
@export_range(0.0, 1.0, 0.01) var curious := 0.5
@export_range(0.0, 1.0, 0.01) var aggressive := 0.5
## Seconds it remembers who hurt it and where.
@export var memory := 600.0
## Share of its health below which it runs (-1: 0.4 for a predator, 0.25 otherwise).
@export var flee_health := -1.0
## Metres from a fire it will not come closer than.
@export var fire_fear := -1.0
## Seconds it chases before it gives up.
@export var give_up := -1.0
## Species habits for AnimalBehavior (freeze, zigzag, pack_select, crouch_stalk, ambush, mock_charges, ring …).
@export var habits := {}

@export_group("Combat")
@export var damage := -1.0
@export var attack_range := -1.0
@export var attack_windup := -1.0
@export var attack_cooldown := -1.0
@export var bleed_chance := -1.0
@export var charge_range := -1.0
@export var pounce := -1.0
## The heaviest prey (health) it takes on.
@export var max_prey_health := -1.0
## Whether it hunts at all (a bear forages and only fights).
@export var hunts := true
@export var attacks: Array[AnimalAttackDefinition] = []

@export_group("Stamina")
## Its pool (AnimalStamina).
@export var stamina := 100.0
## Won back per second walking (more standing still).
@export var stamina_regen := 10.0
## Spent per second running flat out.
@export var run_cost := 8.0
## Spent per blow (× the move's damage).
@export var strike_cost := 10.0

@export_group("Fight style")
## Seconds rivals square up before the rush.
@export var faceoff := -1.0
## How readily it springs aside from a blow it sees coming.
@export var dodge := -1.0
## Chance it chains the next blow straight after one that lands.
@export var combo := -1.0
@export var combo_len := -1.0
## Chance it wheels on a blow from beside or behind.
@export var counter := -1.0

@export_group("Ecology")
@export var habitat := PackedStringArray()
@export var jungle := false
@export var tundra := false
@export var common := false
## [min, max] in a group.
@export var group := PackedInt32Array([1, 1])
@export var max_count := 3
@export var spawn_min := 40.0
@export var spawn_max := 90.0
@export var min_wild := 100.0
@export var respawn_h := 24.0
@export var territory := -1.0
@export var track := "paw"
@export var track_scale := -1.0
## item id → [min, max]
@export var loot := {}

const _OPTIONAL := ["model_scale", "idle_rate", "flee_health", "fire_fear", "give_up", "damage", "attack_range",
	"attack_windup", "attack_cooldown", "bleed_chance", "charge_range", "pounce", "max_prey_health", "territory",
	"track_scale"]
const _ALWAYS := ["health", "radius", "length", "height", "walk", "run", "turn", "skull", "sight", "hearing", "smell",
	"fov", "spawn_min", "spawn_max", "min_wild", "respawn_h", "mass", "stability", "stamina", "stamina_regen", "run_cost",
	"strike_cost"]


## The species as the game code reads it (the same keys data/animals.json has, plus "mass").
func to_def() -> Dictionary:
	var d := {"diet": diet, "model": model, "track": track, "habitat": Array(habitat), "jungle": jungle, "tundra": tundra,
		"group": Array(group), "max": max_count, "loot": loot.duplicate(true), "behavior": habits.duplicate(true),
		"mind": {"bold": bold, "curious": curious, "aggressive": aggressive, "memory": memory}}
	for k: String in _ALWAYS:
		d[k] = float(get(k))
	for k: String in _OPTIONAL:
		if float(get(k)) >= 0.0:
			d[k] = float(get(k))
	if common:
		d["common"] = true
	if not hunts:
		d["hunts"] = false
	if not attacks.is_empty():
		var list: Array = []
		for a in attacks:
			list.append(a.to_dict())
		d["attacks"] = list
	var style := {}
	for k: String in ["faceoff", "dodge", "combo", "combo_len", "counter"]:
		if float(get(k)) >= 0.0:
			style[k] = float(get(k))
	if not style.is_empty():
		d["fight"] = style
	return d


static func from_def(sp: StringName, d: Dictionary, p_mass: float) -> AnimalSpeciesProfile:
	var p := AnimalSpeciesProfile.new()
	p.id = sp
	p.diet = str(d.get("diet", "prey"))
	p.model = str(d.get("model", ""))
	p.track = str(d.get("track", "paw"))
	p.habitat = PackedStringArray(d.get("habitat", []))
	p.jungle = bool(d.get("jungle", false))
	p.tundra = bool(d.get("tundra", false))
	p.common = bool(d.get("common", false))
	p.hunts = bool(d.get("hunts", true))
	p.group = PackedInt32Array(d.get("group", [1, 1]))
	p.max_count = int(d.get("max", 3))
	p.loot = d.get("loot", {}).duplicate(true)
	p.habits = d.get("behavior", {}).duplicate(true)
	var mind: Dictionary = d.get("mind", {})
	for k: String in ["bold", "curious", "aggressive", "memory"]:
		if mind.has(k):
			p.set(k, float(mind[k]))
	for k: String in _ALWAYS + _OPTIONAL:
		if d.has(k):
			p.set(k, float(d[k]))
	p.mass = float(d.get("mass", p_mass))
	for m: Dictionary in d.get("attacks", []):
		p.attacks.append(AnimalAttackDefinition.from_dict(m))
	var style: Dictionary = d.get("fight", {})
	for k: String in style.keys():
		p.set(k, float(style[k]))
	return p
