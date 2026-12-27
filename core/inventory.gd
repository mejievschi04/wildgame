class_name Inventory
extends RefCounted
## Slot inventory + one hand (equipment) slot. The number of slots is the only limit: what is carried never slows
## anyone down. The player's bag is sewn bigger in steps (BAGS).

signal changed

const HOTBAR_SIZE := 6
## What each bigger bag holds and what it is sewn from.
const BAGS := [
	{"size": 30, "cost": {&"hide": 2, &"rope": 1}},
	{"size": 36, "cost": {&"leather": 3, &"sinew_cord": 2}},
	{"size": 42, "cost": {&"leather": 4, &"leather_strips": 3, &"sinew_cord": 3}},
]

var size: int
var slots: Array = []  # ItemStack or null
var hand: ItemStack = null
## Clothing or armour on the body (category "clothing"): softens blows, keeps the cold out.
var worn: ItemStack = null
## Perishable item id -> seconds the oldest carried piece of it has been going off (see spoil()).
var ages: Dictionary = {}
## How many times the bag was made bigger (0 = the one he started with).
var bag := 0
var _first_size := 24


func _init(p_size: int = 24) -> void:
	size = p_size
	slots.resize(size)


func get_slot(i: int) -> ItemStack:
	return slots[i] if i >= 0 and i < size else null


## Adds items, stacking first. Returns how many did NOT fit.
func add_item(id: StringName, count: int = 1, durability: int = -1) -> int:
	var data := ItemDB.get_item(id)
	if data == null:
		push_error("Inventory.add_item: unknown item '%s'" % id)
		return count
	var remaining := count
	var limit := data.stack_limit()
	if limit > 1:
		for s: ItemStack in slots:
			if remaining <= 0:
				break
			if s != null and s.id == id and s.count < limit:
				var n := mini(limit - s.count, remaining)
				s.count += n
				remaining -= n
	for i in size:
		if remaining <= 0:
			break
		if slots[i] == null:
			var n := mini(limit, remaining)
			var dur := durability
			if dur < 0 and data.has_durability():
				dur = data.max_durability
			slots[i] = ItemStack.new(id, n, dur)
			remaining -= n
	if remaining != count:
		changed.emit()
	return remaining


func add_stack(stack: ItemStack) -> int:
	return add_item(stack.id, stack.count, stack.durability)


func can_fit(id: StringName, count: int = 1) -> bool:
	var data := ItemDB.get_item(id)
	if data == null:
		return false
	var limit := data.stack_limit()
	var room := 0
	for s: ItemStack in slots:
		if s == null:
			room += limit
		elif s.id == id and limit > 1:
			room += limit - s.count
		if room >= count:
			return true
	return room >= count


## Count in bag slots (the hand slot is equipment and is never consumed by recipes).
func count_of(id: StringName) -> int:
	var n := 0
	for s: ItemStack in slots:
		if s != null and s.id == id:
			n += s.count
	return n


## All-or-nothing removal. Takes from the last slots first to keep the hotbar intact.
func remove_item(id: StringName, count: int = 1) -> bool:
	if count_of(id) < count:
		return false
	var remaining := count
	for i in range(size - 1, -1, -1):
		var s: ItemStack = slots[i]
		if s == null or s.id != id:
			continue
		var n := mini(s.count, remaining)
		s.count -= n
		remaining -= n
		if s.count <= 0:
			slots[i] = null
		if remaining <= 0:
			break
	changed.emit()
	return true


## Removes up to `count` from a slot and returns them as a new stack (or null).
func take_from_slot(i: int, count: int = -1) -> ItemStack:
	var s := get_slot(i)
	if s == null:
		return null
	var n := s.count if count < 0 else mini(count, s.count)
	var out := ItemStack.new(s.id, n, s.durability)
	s.count -= n
	if s.count <= 0:
		slots[i] = null
	changed.emit()
	return out


func first_slot_of(id: StringName) -> int:
	for i in size:
		if slots[i] != null and (slots[i] as ItemStack).id == id:
			return i
	return -1


func has_tag(tag: StringName) -> bool:
	if hand != null and hand.get_data() and hand.get_data().has_tag(tag):
		return true
	for s: ItemStack in slots:
		if s != null and s.get_data() and s.get_data().has_tag(tag):
			return true
	return false


## Returns the first bag slot index whose item matches the predicate (Callable(ItemData)->bool).
func find_slot(predicate: Callable) -> int:
	for i in size:
		var s: ItemStack = slots[i]
		if s != null and s.get_data() and predicate.call(s.get_data()):
			return i
	return -1


## The next bigger bag ({size, cost}), empty when there is none.
func next_bag() -> Dictionary:
	return BAGS[bag] if bag < BAGS.size() else {}


func can_enlarge() -> bool:
	var next := next_bag()
	return not next.is_empty() and next.cost.keys().all(func(id: StringName) -> bool: return count_of(id) >= int(next.cost[id]))


## Sews the next bag from what is in this one.
func enlarge() -> bool:
	if not can_enlarge():
		return false
	var cost: Dictionary = next_bag().cost
	for id: StringName in cost:
		remove_item(id, int(cost[id]))
	_set_bag(bag + 1)
	changed.emit()
	return true


func _set_bag(level: int) -> void:
	if level == bag:
		return
	if bag == 0:
		_first_size = size
	bag = clampi(level, 0, BAGS.size())
	size = int(BAGS[bag - 1].size) if bag > 0 else _first_size
	slots.resize(size)


func free_slots() -> int:
	var n := 0
	for s: Variant in slots:
		if s == null:
			n += 1
	return n


## Moves the stack in slot i into the hand; the previous hand item goes back to slot i.
func equip_slot(i: int) -> bool:
	var s := get_slot(i)
	if s == null or s.get_data() == null or not s.get_data().is_equippable():
		return false
	var prev := hand
	hand = s
	slots[i] = prev
	changed.emit()
	return true


func unequip() -> bool:
	if hand == null:
		return true
	for i in size:
		if slots[i] == null:
			slots[i] = hand
			hand = null
			changed.emit()
			return true
	return false


## Wears the hand item. Returns true if it broke.
func wear_hand(amount: int = 1) -> bool:
	if hand == null or hand.durability < 0:
		return false
	hand.durability -= amount
	if hand.durability <= 0:
		hand = null
		changed.emit()
		return true
	changed.emit()
	return false


## Puts on the clothing in slot i; what was worn before goes back into slot i.
func wear_slot(i: int) -> bool:
	var s := get_slot(i)
	if s == null or s.get_data() == null or not s.get_data().is_wearable():
		return false
	var prev := worn
	worn = s
	slots[i] = prev
	changed.emit()
	return true


func take_off() -> bool:
	if worn == null:
		return true
	for i in size:
		if slots[i] == null:
			slots[i] = worn
			worn = null
			changed.emit()
			return true
	return false


## The fraction of a blow the worn armour takes (0 when nothing is worn).
func armor() -> float:
	return worn.get_data().armor if worn and worn.get_data() else 0.0


## Extra °C of insulation from what is worn.
func worn_insulation() -> float:
	return worn.get_data().insulation if worn and worn.get_data() else 0.0


## A blow wears the worn armour. Returns true if it fell apart.
func wear_worn(amount: int = 1) -> bool:
	if worn == null or worn.durability < 0:
		return false
	worn.durability -= amount
	if worn.durability <= 0:
		worn = null
		changed.emit()
		return true
	changed.emit()
	return false


## Carried meat and fish go off. The oldest piece of a kind turns after its item's spoil_days; the rest follow
## one by one, ever faster (a big pack of meat is all gone in about three periods). Pieces added later
## join the same clock: the pack is as old as its oldest piece. Returns {spoiled item id: pieces turned}.
func spoil(seconds: float, day_length: float) -> Dictionary:
	var turned := {}
	for id: StringName in ages.keys():
		if count_of(id) <= 0:
			ages.erase(id)
	for i in size:
		var s: ItemStack = slots[i]
		if s == null or s.get_data() == null or s.get_data().spoil_days <= 0.0 or ages.has(s.id):
			continue
		ages[s.id] = 0.0
	for id: StringName in ages.keys():
		var d := ItemDB.get_item(id)
		var period := maxf(d.spoil_days * day_length, 1.0)
		var age: float = ages[id] + seconds
		while age >= period and count_of(id) > 0:
			var before := count_of(id)
			remove_item(id, 1)
			turned[d.spoils_to] = int(turned.get(d.spoils_to, 0)) + 1
			age -= period / float(before)
		ages[id] = age if count_of(id) > 0 else 0.0
	for id: StringName in turned.keys():
		if ItemDB.get_item(id) != null:
			add_item(id, int(turned[id]))  # no room: the rotten piece is simply thrown away
	return turned


## 1 fresh … 0 about to go off, for the oldest carried piece of a perishable kind.
func freshness(id: StringName, day_length: float) -> float:
	var d := ItemDB.get_item(id)
	if d == null or d.spoil_days <= 0.0:
		return 1.0
	return clampf(1.0 - float(ages.get(id, 0.0)) / maxf(d.spoil_days * day_length, 1.0), 0.0, 1.0)


func swap_slots(a: int, b: int) -> void:
	if a == b or a < 0 or b < 0 or a >= size or b >= size:
		return
	var sa: ItemStack = slots[a]
	var sb: ItemStack = slots[b]
	# Merge equal stackables.
	if sa != null and sb != null and sa.id == sb.id and sa.get_data().stack_limit() > 1:
		var limit := sa.get_data().stack_limit()
		var n := mini(limit - sb.count, sa.count)
		sb.count += n
		sa.count -= n
		if sa.count <= 0:
			slots[a] = null
	else:
		slots[a] = sb
		slots[b] = sa
	changed.emit()


func clear() -> void:
	slots.clear()
	slots.resize(size)
	hand = null
	worn = null
	ages.clear()
	changed.emit()


func to_dict() -> Dictionary:
	var arr: Array = []
	for s: ItemStack in slots:
		arr.append(s.to_dict() if s != null else null)
	return {"bag": bag, "slots": arr, "hand": hand.to_dict() if hand else null, "worn": worn.to_dict() if worn else null,
		"ages": ages.duplicate()}


func from_dict(d: Dictionary) -> void:
	_set_bag(int(d.get("bag", 0)))
	slots.clear()
	slots.resize(size)
	var arr: Array = d.get("slots", [])
	for i in mini(arr.size(), size):
		if arr[i] is Dictionary:
			var st := ItemStack.from_dict(arr[i])
			if ItemDB.get_item(st.id) != null:
				slots[i] = st
	hand = null
	var h: Variant = d.get("hand")
	if h is Dictionary:
		var hs := ItemStack.from_dict(h)
		if ItemDB.get_item(hs.id) != null:
			hand = hs
	ages.clear()
	var a: Dictionary = d.get("ages", {})
	for k: Variant in a.keys():
		ages[StringName(str(k))] = float(a[k])
	worn = null
	var w: Variant = d.get("worn")
	if w is Dictionary:
		var ws := ItemStack.from_dict(w)
		if ItemDB.get_item(ws.id) != null:
			worn = ws
	changed.emit()
