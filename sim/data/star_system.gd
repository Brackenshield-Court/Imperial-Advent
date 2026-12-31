class_name StarSystem
extends RefCounted

var id: int = 0
var name: String = ""
var position: Vector2 = Vector2.ZERO
var planet_ids: Array[int] = []
var lane_ids: Array[int] = []


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_position: Vector2 = Vector2.ZERO,
	p_planet_ids: Array[int] = [],
	p_lane_ids: Array[int] = []
) -> void:
	id = p_id
	name = p_name
	position = p_position
	planet_ids = p_planet_ids.duplicate()
	lane_ids = p_lane_ids.duplicate()


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"position": {"x": position.x, "y": position.y},
		"planet_ids": planet_ids.duplicate(),
		"lane_ids": lane_ids.duplicate(),
	}


static func from_dict(data: Dictionary) -> StarSystem:
	var system: StarSystem = StarSystem.new()
	system.id = _save_int(data, "id")
	system.name = _save_str(data, "name")
	var pos: Variant = data.get("position", {})
	if pos is Dictionary:
		var pd: Dictionary = pos
		system.position = Vector2(_save_float(pd, "x"), _save_float(pd, "y"))
	system.planet_ids = _save_int_array(data.get("planet_ids", []))
	system.lane_ids = _save_int_array(data.get("lane_ids", []))
	return system


static func _save_int(data: Dictionary, key: String, fallback: int = 0) -> int:
	var value: Variant = data.get(key, fallback)
	if value is String:
		return (value as String).to_int()
	if value is int or value is float:
		return int(value)
	return fallback


static func _save_float(data: Dictionary, key: String, fallback: float = 0.0) -> float:
	var value: Variant = data.get(key, fallback)
	if value is int or value is float:
		return float(value)
	if value is String:
		return (value as String).to_float()
	return fallback


static func _save_str(data: Dictionary, key: String, fallback: String = "") -> String:
	var value: Variant = data.get(key, fallback)
	if value == null:
		return fallback
	return str(value)


static func _save_bool(data: Dictionary, key: String, fallback: bool = false) -> bool:
	var value: Variant = data.get(key, fallback)
	if value is bool:
		return value
	return fallback


static func _save_int_array(value: Variant) -> Array[int]:
	var out: Array[int] = []
	if value is Array:
		for item: Variant in value:
			if item is String:
				out.append((item as String).to_int())
			else:
				out.append(int(item))
	return out


static func _save_string_array(value: Variant) -> Array[String]:
	var out: Array[String] = []
	if value is Array:
		for item: Variant in value:
			out.append(str(item))
	return out


static func _save_int_values(value: Variant) -> Dictionary:
	var out: Dictionary = {}
	if value is Dictionary:
		var src: Dictionary = value
		for key: Variant in src.keys():
			var item: Variant = src[key]
			if item is String:
				out[str(key)] = (item as String).to_int()
			else:
				out[str(key)] = int(item)
	return out


static func _save_normalize(value: Variant) -> Variant:
	if value is float:
		var number: float = value
		if is_finite(number) and number == floor(number) and absf(number) <= 9007199254740992.0:
			return int(number)
		return number
	if value is Array:
		var arr: Array = []
		for item: Variant in value:
			arr.append(_save_normalize(item))
		return arr
	if value is Dictionary:
		var src: Dictionary = value
		var out: Dictionary = {}
		for key: Variant in src.keys():
			out[str(key)] = _save_normalize(src[key])
		return out
	return value


static func _save_dict_array(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for item: Variant in value:
			if item is Dictionary:
				var normalized: Variant = _save_normalize(item)
				out.append(normalized as Dictionary)
	return out
