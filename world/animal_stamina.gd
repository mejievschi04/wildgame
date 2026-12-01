class_name AnimalStamina
extends RefCounted
## How much an Animal has left in it (Animal.stamina), 0..max. Running, striking, springing aside and hanging on
## in a grip spend it; walking and standing win it back (standing faster). Each species has its own pool and rates
## (AnimalSpeciesProfile "Stamina": a wolf runs for a long time on little, a cat sprints and is spent, a mammoth is
## slow to recover).
##
## Running low it slows (`speed_factor`): a deer outruns a wolf for a dozen seconds, then the wolves, built for
## endurance, close in. A wounded animal spends faster. Stage 5 adds rarer attacks, retreat and exhaustion.

const WINDED := 0.25       # below this share of the pool it is winded
const STAND_REGEN := 1.6   # × regen while standing still
const DODGE := 1.2         # a spring aside costs this × a strike
const GRIP := 0.5          # hanging on costs this × a strike per second
const TIRED := 0.4         # below this share of the pool its top speed falls…
const SPENT_SPEED := 0.6   # …to this share of it when the pool is empty
const WOUNDED := 1.5       # × running cost below 60 % health

var a: Animal
var value := 100.0
var max_value := 100.0
var regen := 10.0          # per second, walking
var run_cost := 8.0        # per second, running
var strike_cost := 10.0    # per blow


func _init(owner: Animal) -> void:
	a = owner


## Reads the species' pool and rates (after Animal.setup).
func setup(def: Dictionary) -> void:
	max_value = float(def.get("stamina", 100.0))
	regen = float(def.get("stamina_regen", 10.0))
	run_cost = float(def.get("run_cost", 8.0))
	strike_cost = float(def.get("strike_cost", 10.0))
	value = max_value


func fraction() -> float:
	return value / maxf(max_value, 1.0)


func winded() -> bool:
	return fraction() < WINDED


## Its top speed now, as a share of the fresh one.
func speed_factor() -> float:
	return lerpf(SPENT_SPEED, 1.0, clampf(fraction() / TIRED, 0.0, 1.0))


func spend(amount: float) -> void:
	value = maxf(value - amount, 0.0)


## Each physics frame: what moving at its current speed costs or gives back.
func tick(delta: float) -> void:
	if a.is_dead():
		return
	var spd := absf(a._speed)
	if a.grip.on != null:
		spend(strike_cost * GRIP * delta)
	elif spd > float(a.def.get("walk", 1.5)) * 1.6:
		var hurt := WOUNDED if a.health < a.max_health * 0.6 else 1.0
		spend(run_cost * hurt * clampf(spd / maxf(float(a.def.get("run", 6.0)), 0.1), 0.5, 1.3) * delta)
	else:
		var rate := regen * (STAND_REGEN if spd < 0.3 else 1.0)
		value = minf(value + rate * delta, max_value)


## A blow: `weight` is the move's damage multiplier (a leap or a slam costs more than a snap).
func on_strike(weight: float) -> void:
	spend(strike_cost * clampf(weight, 0.5, 2.0))


func on_dodge() -> void:
	spend(strike_cost * DODGE)
