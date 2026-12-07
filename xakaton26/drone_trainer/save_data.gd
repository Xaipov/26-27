class_name SaveData
extends RefCounted
## Сохранение прогресса в user://progress.json
## Структура: { "раздел": { "ключ": значение } }

const PATH := "user://progress.json"


static func _read() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


static func get_value(section: String, key: String, default: Variant = null) -> Variant:
	var d := _read()
	var sec = d.get(section, {})
	if sec is Dictionary:
		return sec.get(key, default)
	return default


static func set_value(section: String, key: String, value: Variant) -> void:
	var d := _read()
	if not (d.get(section) is Dictionary):
		d[section] = {}
	d[section][key] = value
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "\t"))
