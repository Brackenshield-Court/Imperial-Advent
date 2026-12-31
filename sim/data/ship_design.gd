class_name ShipDesign
extends RefCounted

var id: int = 0
var name: String = ""
var max_hull: float = 100.0
var speed: float = 1.0
var weapons: Array[String] = []
var cargo_capacity: int = 0
var class_id: String = ""
var role: String = ""
var fuel_capacity: int = 0
var fuel_burn_per_jump: int = 0
var build_cost: Dictionary = {}
var build_ticks: int = 0
var unlocked_by: String = ""
## Hull scale tier: 1 Small, 2 Medium, 3 Large, 4 Capital.
var hull_scale: int = 1


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_max_hull: float = 100.0,
	p_speed: float = 1.0,
	p_weapons: Array[String] = [],
	p_cargo_capacity: int = 0
) -> void:
	id = p_id
	name = p_name
	max_hull = p_max_hull
	speed = p_speed
	weapons = p_weapons.duplicate()
	cargo_capacity = p_cargo_capacity


static func from_class_def(p_id: int, def: Dictionary) -> ShipDesign:
	var weapons_empty: Array[String] = []
	var cargo: int = int(def["cargo_capacity"])
	var design: ShipDesign = ShipDesign.new(
		p_id,
		str(def["name"]),
		float(def["max_hull"]),
		float(def["speed"]),
		weapons_empty,
		cargo
	)
	design.class_id = str(def["id"])
	design.role = str(def["role"])
	design.fuel_capacity = int(def["fuel_capacity"])
	design.fuel_burn_per_jump = int(def["fuel_burn_per_jump"])
	var costs: Dictionary = def["build_cost"]
	for key: Variant in costs:
		design.build_cost[str(key)] = int(costs[key])
	design.build_ticks = int(def["build_ticks"])
	design.unlocked_by = str(def["unlocked_by"])
	design.hull_scale = int(def.get("hull_scale", 1))
	return design


func max_jumps() -> int:
	return int(fuel_capacity / fuel_burn_per_jump) if fuel_burn_per_jump > 0 else 0


func to_dict() -> Dictionary:
	var cost_keys: Array = build_cost.keys()
	cost_keys.sort()
	var sorted_cost: Dictionary = {}
	for key: Variant in cost_keys:
		sorted_cost[key] = int(build_cost[key])
	return {
		"id": id,
		"name": name,
		"max_hull": max_hull,
		"speed": speed,
		"weapons": weapons.duplicate(),
		"cargo_capacity": cargo_capacity,
		"class_id": class_id,
		"role": role,
		"fuel_capacity": fuel_capacity,
		"fuel_burn_per_jump": fuel_burn_per_jump,
		"build_cost": sorted_cost,
		"build_ticks": build_ticks,
		"unlocked_by": unlocked_by,
		"hull_scale": hull_scale,
	}


static func from_dict(data: Dictionary) -> ShipDesign:
	var design: ShipDesign = ShipDesign.new()
	design.id = _save_int(data, "id")
	design.name = _save_str(data, "name")
	design.max_hull = _save_float(data, "max_hull", 100.0)
	design.speed = _save_float(data, "speed", 1.0)
	design.weapons = _save_string_array(data.get("weapons", []))
	design.cargo_capacity = _save_int(data, "cargo_capacity")
	design.class_id = _save_str(data, "class_id")
	design.role = _save_str(data, "role")
	design.fuel_capacity = _save_int(data, "fuel_capacity")
	design.fuel_burn_per_jump = _save_int(data, "fuel_burn_per_jump")
	design.build_cost = _save_int_values(data.get("build_cost", {}))
	design.build_ticks = _save_int(data, "build_ticks")
	design.unlocked_by = _save_str(data, "unlocked_by")
	design.hull_scale = _save_int(data, "hull_scale", 1)
	return design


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
