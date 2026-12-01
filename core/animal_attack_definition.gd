@tool
class_name AnimalAttackDefinition
extends Resource
## One attack move of a species (part of an AnimalSpeciesProfile). Where the blow lands and which part leads it are
## not written here: they are measured from the clip on the rig (Animal.STRIKES). A value of -1 (or empty) means
## "not used by this move" — the code's own default applies.

## The clip it plays ("x/…" clips come from the species' AN_*_attacks.tres library).
@export var clip := "attack"
## Seconds from the start of the clip to the instant the blow lands (its live window starts here).
@export var windup := 0.5
## × the species' damage.
@export var damage := 1.0
## Metres it can strike from (used before the clip's own measured reach is known).
@export var reach := 2.0
## Facing cone the foe must be in (dot product; negative = behind its line, e.g. a hamstring or a trunk sweep).
@export_range(-1.0, 1.0, 0.05) var arc := 0.4
## How much it likes this move (bent by the situation, see `when`).
@export var weight := 1.0
## When it prefers this move: "any" time, "down" on a foe that is down, "flank" from the side or rear, "far" from range.
@export_enum("any", "down", "flank", "far") var when := "any"
## What it goes for: "neck" (throat and nape: cats, the killing bite), "haunch" (a running wolf), "legs" (hamstrings),
## "any" (whatever it touches first).
@export_enum("any", "neck", "haunch", "legs") var target := "any"
## A leap that lands it on the back of a big enough animal, jaws on the nape (cats), instead of at its side.
@export var mount := false

@export_group("Timing")
## × the species' attack_cooldown after this move.
@export var cooldown := -1.0
## Seconds before it may break off after the blow.
@export var hold := -1.0
## Fraction of the clip after which the blow is over (stops its forward slide).
@export var stop := -1.0
## [start s, end s, max metres, side degrees]: the move carries it in to the body.
@export var lunge := PackedFloat64Array()

@export_group("Effects")
## Chance the wound bleeds.
@export var bleed := -1.0
## Seconds a foe no heavier than ~1.3× is borne to the ground.
@export var pin := -1.0
## m/s a much lighter foe is thrown up and away (horns, a trunk).
@export var toss := -1.0
## Seconds the foe limps (a bite at the legs).
@export var cripple := -1.0
## Hits every foe it passes through, not just the one aimed at.
@export var sweep := false
## Chains straight into the next blow when the species combos.
@export var combo := false
## [min s, max s] the bite holds on once it lands (Vector2.ZERO: it does not hold).
@export var grip := Vector2.ZERO


## The move as the fighting code reads it (only the keys this move uses).
func to_dict() -> Dictionary:
	var d := {"clip": clip, "windup": windup, "damage": damage, "range": reach, "arc": arc, "weight": weight}
	for k: String in ["cooldown", "hold", "stop", "bleed", "pin", "toss", "cripple"]:
		if float(get(k)) >= 0.0:
			d[k] = float(get(k))
	if when != "any" and when != "":
		d["when"] = when
	if target != "any" and target != "":
		d["target"] = target
	if mount:
		d["mount"] = true
	if not lunge.is_empty():
		d["lunge"] = Array(lunge)
	if sweep:
		d["sweep"] = true
	if combo:
		d["combo"] = true
	if grip != Vector2.ZERO:
		d["grip"] = [snappedf(grip.x, 0.001), snappedf(grip.y, 0.001)]   # (Vector2 is single precision)
	return d


static func from_dict(d: Dictionary) -> AnimalAttackDefinition:
	var a := AnimalAttackDefinition.new()
	a.clip = str(d.get("clip", "attack"))
	a.reach = float(d.get("range", 2.0))
	for k: String in ["windup", "damage", "arc", "weight", "cooldown", "hold", "stop", "bleed", "pin", "toss", "cripple"]:
		if d.has(k):
			a.set(k, float(d[k]))
	a.when = str(d.get("when", "any"))
	a.target = str(d.get("target", "any"))
	a.mount = bool(d.get("mount", false))
	if d.has("lunge"):
		a.lunge = PackedFloat64Array(d.lunge)
	a.sweep = bool(d.get("sweep", false))
	a.combo = bool(d.get("combo", false))
	if d.has("grip"):
		a.grip = Vector2(float(d.grip[0]), float(d.grip[1]))
	return a
