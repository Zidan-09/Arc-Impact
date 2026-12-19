class_name ScoreProgressStore
extends RefCounted

const STORE_PATH := "user://score_progress.json"
const STORE_VERSION := 1

static func load_all(path: String = STORE_PATH) -> Dictionary:
	var data := _read(path)
	return Dictionary(data.get("levels", {})).duplicate() if not data.is_empty() else {}

static func best_for(level: int, path: String = STORE_PATH) -> Dictionary:
	return Dictionary(load_all(path).get(str(level), {"best_score": 0, "best_stars": 0})).duplicate()

static func record_best(level: int, score: int, stars: int, path: String = STORE_PATH) -> Dictionary:
	var levels := load_all(path)
	var prior := Dictionary(levels.get(str(level), {"best_score": 0, "best_stars": 0}))
	var next := {"best_score": maxi(int(prior.get("best_score", 0)), score), "best_stars": maxi(int(prior.get("best_stars", 0)), stars)}
	levels[str(level)] = next
	_write(path, levels)
	return {"previous": prior, "current": next}

static func reset(path: String = STORE_PATH) -> bool:
	return _write(path, {})

static func _read(path: String) -> Dictionary:
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var file := FileAccess.open(candidate, FileAccess.READ)
		if file == null:
			continue
		var parsed = JSON.parse_string(file.get_as_text())
		file.close()
		if parsed is Dictionary:
			var data: Dictionary = parsed
			if data.has("levels") and data["levels"] is Dictionary:
				return data
	return {}

static func _write(path: String, levels: Dictionary) -> bool:
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"version": STORE_VERSION, "levels": levels}))
	file.flush()
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path + ".bak")
		DirAccess.copy_absolute(path, path + ".bak")
		DirAccess.remove_absolute(path)
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		push_warning("ScoreProgressStore: rename falhou (%s)." % error_string(err))
	return err == OK
