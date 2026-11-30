class_name CustomLevelStore extends RefCounted
## CRUD das fases personalizadas em `user://custom_levels.json`.
## Mesmo protocolo do SaveManager: escrita atômica (tmp+rename, com .bak
## da última gravação boa), leitura tolerante, sanitização, só grava em
## mudança real. Nunca toca em save.json/settings.json.

const STORE_PATH := "user://custom_levels.json"
const STORE_VERSION := 1


static func list_levels(path: String = STORE_PATH) -> Array:
	return _read_all(path)


static func get_level(level_id: String, path: String = STORE_PATH) -> CustomLevel:
	for lv in _read_all(path):
		if (lv as CustomLevel).id == level_id:
			return lv
	return null


static func save_level(lv: CustomLevel, path: String = STORE_PATH) -> bool:
	var levels := _read_all(path)
	var found := false
	for i in levels.size():
		if (levels[i] as CustomLevel).id == lv.id:
			lv.touch()
			levels[i] = lv
			found = true
			break
	if not found:
		if levels.size() >= CustomLevel.MAX_LEVELS:
			push_warning("CustomLevelStore: limite de %d fases atingido." % CustomLevel.MAX_LEVELS)
			return false
		lv.touch()
		levels.append(lv)
	return _write_all(path, levels)


static func delete_level(level_id: String, path: String = STORE_PATH) -> bool:
	var levels := _read_all(path)
	var kept: Array = []
	for lv in levels:
		if (lv as CustomLevel).id != level_id:
			kept.append(lv)
	if kept.size() == levels.size():
		return false # nada removido
	return _write_all(path, kept)


static func duplicate_level(level_id: String, path: String = STORE_PATH) -> CustomLevel:
	var src := get_level(level_id, path)
	if src == null:
		return null
	var copy := CustomLevel.from_dict(src.to_dict())
	copy.id = CustomLevel.make_id()
	copy.name = (src.name + " (cópia)").left(CustomLevel.MAX_NAME_LEN)
	var now := int(Time.get_unix_time_from_system())
	copy.created_at = now
	copy.updated_at = now
	copy.seed_cache = ""
	if save_level(copy, path):
		return copy
	return null


static func _read_all(path: String) -> Array:
	var out: Array = []
	var raw := _read_file(path)
	if raw.is_empty():
		return out
	for item in Array(raw.get("levels", [])):
		if not (item is Dictionary):
			continue
		var lv := CustomLevel.from_dict(item)
		if lv.id.is_empty():
			continue
		# Deduplica por id (primeiro vence), preservando o válido.
		var dup := false
		for kept in out:
			if (kept as CustomLevel).id == lv.id:
				dup = true
				break
		if not dup:
			out.append(lv)
	return out


static func _write_all(path: String, levels: Array) -> bool:
	var dicts: Array = []
	for lv in levels:
		dicts.append((lv as CustomLevel).to_dict())
	var payload := {"version": STORE_VERSION, "levels": dicts}
	return _write_dict(path, payload)


static func _backup_path(path: String) -> String:
	return path + ".bak"


static func _tmp_path(path: String) -> String:
	return path + ".tmp"


## Lê e valida o arquivo. Corrompido ⇒ {} (lista vazia, nunca crash).
## Tenta o .bak antes de desistir (mesmo padrão do SaveManager).
static func _read_file(path: String) -> Dictionary:
	var data := _parse_file(path)
	if data.is_empty():
		data = _parse_file(_backup_path(path))
	return data


static func _parse_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("CustomLevelStore: não foi possível abrir '%s'." % path)
		return {}
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return {}
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("CustomLevelStore: JSON inválido em '%s'." % path)
		return {}
	var data: Dictionary = parsed
	if not (data.get("levels") is Array):
		push_warning("CustomLevelStore: formato inválido em '%s'." % path)
		return {}
	return data


static func _write_dict(path: String, data: Dictionary) -> bool:
	var tmp := _tmp_path(path)
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_warning("CustomLevelStore: não foi possível escrever '%s'." % tmp)
		return false
	file.store_string(JSON.stringify(data))
	file.flush()
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(_backup_path(path))
		var copy_err := DirAccess.copy_absolute(path, _backup_path(path))
		if copy_err != OK:
			push_warning("CustomLevelStore: backup falhou (%s)." % error_string(copy_err))
	if FileAccess.file_exists(path):
		# No Windows o rename por cima do destino pode falhar.
		DirAccess.remove_absolute(path)
	var rename_err := DirAccess.rename_absolute(tmp, path)
	if rename_err != OK:
		push_warning("CustomLevelStore: rename falhou (%s)." % error_string(rename_err))
		return false
	return true
