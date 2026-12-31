class_name Lane
extends RefCounted

var id: int = 0
var system_a_id: int = 0
var system_b_id: int = 0
var travel_ticks: int = 1
var distance: int = 0


func _init(
	p_id: int = 0,
	p_system_a_id: int = 0,
	p_system_b_id: int = 0,
	p_travel_ticks: int = 1,
	p_distance: int = 0
) -> void:
	id = p_id
	system_a_id = p_system_a_id
	system_b_id = p_system_b_id
	travel_ticks = maxi(1, p_travel_ticks)
	distance = maxi(0, p_distance)


func connects(p_from_system_id: int, p_to_system_id: int) -> bool:
	return (
		(system_a_id == p_from_system_id and system_b_id == p_to_system_id)
		or (system_b_id == p_from_system_id and system_a_id == p_to_system_id)
	)


func other_system(p_from_system_id: int) -> int:
	if system_a_id == p_from_system_id:
		return system_b_id
	if system_b_id == p_from_system_id:
		return system_a_id
	return -1


func to_dict() -> Dictionary:
	return {
		"id": id,
		"system_a_id": system_a_id,
		"system_b_id": system_b_id,
		"travel_ticks": travel_ticks,
		"distance": distance,
	}


static func from_dict(data: Dictionary) -> Lane:
	var lane: Lane = Lane.new()
	lane.id = _save_int(data, "id")
	lane.system_a_id = _save_int(data, "system_a_id")
	lane.system_b_id = _save_int(data, "system_b_id")
	lane.travel_ticks = _save_int(data, "travel_ticks", 1)
	lane.distance = _save_int(data, "distance")
	return lane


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
