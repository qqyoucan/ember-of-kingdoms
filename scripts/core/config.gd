class_name EOKConfig
extends RefCounted
## Data-driven configuration loaded from resources/config.json.

static var data: Dictionary = {}

static func load_config() -> Dictionary:
	if not data.is_empty():
		return data
	var f = FileAccess.open("res://resources/config.json", FileAccess.READ)
	if f == null:
		push_error("config.json missing")
		data = {}
		return data
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	data = parsed if parsed is Dictionary else {}
	return data

static func unit_type(type_id: String) -> Dictionary:
	var types: Dictionary = load_config().get("unit_types", {})
	return types.get(type_id, {})
