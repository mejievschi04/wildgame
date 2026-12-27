extends Node
## Versioned JSON save slots in user://saves/. Gameplay code builds/consumes the dictionaries.

## 3: the Stone Bowl (new land, new story): saves from the worlds before it can't be loaded into it.
const SAVE_VERSION := 3
## Overridden by the test runner so tests never touch real player saves.
var save_dir := "user://saves"
const SLOTS := ["autosave", "slot1", "slot2", "slot3"]


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(save_dir)


func slot_path(slot: String) -> String:
	return "%s/%s.json" % [save_dir, slot]


func save_game(slot: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(save_dir)
	data["version"] = SAVE_VERSION
	data["saved_at"] = Time.get_unix_time_from_system()
	var dir := DirAccess.open(save_dir)
	if dir == null:
		push_error("SaveManager: cannot open %s" % save_dir)
		return false
	# Write to a temp file first so a crash mid-write never corrupts the slot.
	var json := slot + ".json"
	var tmp := json + ".tmp"
	var bak := json + ".bak"
	if not _write_checked(slot_path(slot) + ".tmp", JSON.stringify(data, "\t")):
		push_error("SaveManager: cannot write %s" % tmp)
		dir.remove(tmp)
		return false
	# The old save stays on disk as .bak; a corrupt one must not replace a good backup.
	if dir.file_exists(json):
		var err: Error
		if dir.file_exists(bak) and _read_file(slot_path(slot)) == null:
			err = dir.remove(json)
		else:
			err = dir.rename(json, bak)
		if err != OK:
			push_error("SaveManager: backup failed for %s" % slot)
			dir.remove(tmp)
			return false
	if dir.rename(tmp, json) != OK:
		push_error("SaveManager: rename failed for %s" % slot)
		if dir.file_exists(bak):
			dir.rename(bak, json)
		dir.remove(tmp)
		return false
	Events.game_saved.emit(slot)
	return true


func load_game(slot: String) -> Dictionary:
	var parsed: Variant = _read_slot(slot)
	if parsed == null:
		return {}
	return _migrate(parsed)


func has_save(slot: String) -> bool:
	return _read_slot(slot) != null


func has_any_save() -> bool:
	return latest_slot() != ""


## Slot with the newest saved_at, or "".
func latest_slot() -> String:
	var best := ""
	var best_t := -1.0
	for info: Dictionary in list_slots():
		if info.exists and float(info.saved_at) > best_t:
			best_t = float(info.saved_at)
			best = info.slot
	return best


func list_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot: String in SLOTS:
		var info := {"slot": slot, "exists": false, "saved_at": 0.0, "day": 0}
		var d := load_game(slot)
		if not d.is_empty():
			info.exists = true
			info.saved_at = float(d.get("saved_at", 0.0))
			info.day = int(d.get("world", {}).get("day", 1))
		out.append(info)
	return out


func delete_slot(slot: String) -> void:
	# .json goes last, so an interrupted delete can't bring back an older save.
	for suffix: String in [".tmp", ".bak", ""]:
		var path := slot_path(slot) + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


## The slot's dictionary, or its .bak when the .json is missing or corrupt; null if neither is readable.
func _read_slot(slot: String) -> Variant:
	var path := slot_path(slot)
	for p: String in [path, path + ".bak"]:
		if not FileAccess.file_exists(p):
			continue
		var parsed: Variant = _read_file(p)
		if parsed != null:
			return parsed
		push_error("SaveManager: corrupt save %s" % p)
	return null


## The file parsed as a Dictionary, or null.
func _read_file(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK or not json.data is Dictionary:
		return null
	return json.data


func _write_checked(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var ok := f.store_string(text)
	f.flush()
	ok = ok and f.get_error() == OK
	f.close()
	if not ok:
		return false
	# Buffered writes can fail silently on a full disk, so check what reached the file.
	f = FileAccess.open(path, FileAccess.READ)
	return f != null and f.get_length() == text.to_utf8_buffer().size()


func _migrate(d: Dictionary) -> Dictionary:
	var v := int(d.get("version", 0))
	if v > SAVE_VERSION:
		push_error("SaveManager: save version %d is newer than supported %d" % [v, SAVE_VERSION])
		return {}
	if v < 3:
		push_warning("SaveManager: this save was made on the old world map and can't be loaded")
		return {}
	# future migrations go here step by step.
	d["version"] = SAVE_VERSION
	return d
