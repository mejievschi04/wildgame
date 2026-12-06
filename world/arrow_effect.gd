extends Node
## A short damage-over-time effect attached to the struck creature.

var kind: StringName
var source: WeakRef
var ticks_left := 0
var elapsed := 0.0


func configure(arrow_id: StringName, attacker: Node3D) -> void:
	kind = arrow_id
	source = weakref(attacker) if attacker else null
	ticks_left = 4 if kind == &"arrow_poison" else 3


func _process(delta: float) -> void:
	elapsed += delta
	while elapsed >= 2.0 and ticks_left > 0:
		elapsed -= 2.0
		ticks_left -= 1
		var victim := get_parent()
		if not is_instance_valid(victim) or not (victim is Animal or victim is HumanNPC) or victim.is_dead():
			queue_free()
			return
		var attacker: Node3D = source.get_ref() as Node3D if source else null
		victim.take_damage(4.0 if kind == &"arrow_poison" else 3.0, attacker)
	if ticks_left <= 0:
		queue_free()
