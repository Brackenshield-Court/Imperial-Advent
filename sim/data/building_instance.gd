class_name BuildingInstance
extends RefCounted

var id: int = 0
var building_id: String = ""
var slot_type: String = ""
var active: bool = true
var stalled_reason: String = ""
var recipe_id: String = ""
var production_progress: int = 0
var inputs_reserved: bool = false
var paused: bool = false
## Tick on which the current cycle reserved its inputs, or -1 when none are reserved.
var recipe_started_tick: int = -1
## Shipyard slipways (parallel ship builds), 1..4.
var slipways: int = 1
## Largest hull scale a shipyard can build, 2..4.
var max_hull_scale: int = 2


func _init(p_id: int = 0, p_building_id: String = "", p_slot_type: String = "") -> void:
	id = p_id
	building_id = p_building_id
	slot_type = p_slot_type


func to_dict() -> Dictionary:
	return {
		"id": id,
		"building_id": building_id,
		"slot_type": slot_type,
		"active": active,
		"stalled_reason": stalled_reason,
		"recipe_id": recipe_id,
		"production_progress": production_progress,
		"inputs_reserved": inputs_reserved,
		"paused": paused,
		"recipe_started_tick": recipe_started_tick,
		"slipways": slipways,
		"max_hull_scale": max_hull_scale,
	}


static func from_dict(data: Dictionary) -> BuildingInstance:
	var building: BuildingInstance = BuildingInstance.new()
	building.id = _save_int(data, "id")
	building.building_id = _save_str(data, "building_id")
	building.slot_type = _save_str(data, "slot_type")
	building.active = _save_bool(data, "active", true)
	building.stalled_reason = _save_str(data, "stalled_reason")
	building.recipe_id = _save_str(data, "recipe_id")
	building.production_progress = _save_int(data, "production_progress")
	building.inputs_reserved = _save_bool(data, "inputs_reserved")
	building.paused = _save_bool(data, "paused")
	building.recipe_started_tick = _save_int(data, "recipe_started_tick", -1)
	building.slipways = _save_int(data, "slipways", 1)
	building.max_hull_scale = _save_int(data, "max_hull_scale", 2)
	return building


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
