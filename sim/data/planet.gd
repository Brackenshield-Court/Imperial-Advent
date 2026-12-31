class_name Planet
extends RefCounted

var id: int = 0
var name: String = ""
var system_id: int = 0
var orbit_index: int = 0
# Generation may convert a planet's type after construction; default slots follow it.
var planet_type: String = "":
	set(value):
		planet_type = value
		_sync_default_slots()
var size: int = 1
var deposits: Dictionary = {}

var owner_id: int = 0
## Settlement tier: "" (unclaimed or legacy fixture), "outpost", or "colony".
var settlement_type: String = ""
var planetary_slots: int = 0
var orbital_slots: int = 0
var stockpile: Dictionary = {}
var stock_targets: Dictionary = {}
var stock_keep: Dictionary = {}
var refuel_reserve: int = 0
var stock_priorities: Dictionary = {}
## resource_id -> max hops from a supply source (0 = unlimited).
var stock_max_jumps: Dictionary = {}
var buildings: Array[BuildingInstance] = []
var construction_queue: Array[ConstructionItem] = []
var ship_queue: Array[ShipConstructionItem] = []
var energy_produced: int = 0
var energy_consumed: int = 0

var custom_planetary_slots: bool = false
var custom_orbital_slots: bool = false


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_system_id: int = 0,
	p_orbit_index: int = 0,
	p_planet_type: String = "",
	p_size: int = 1,
	p_deposits: Dictionary = {},
	p_planetary_slots: int = -1,
	p_orbital_slots: int = -1
) -> void:
	id = p_id
	name = p_name
	system_id = p_system_id
	orbit_index = p_orbit_index
	size = p_size
	planet_type = p_planet_type
	deposits = p_deposits.duplicate()
	custom_planetary_slots = p_planetary_slots >= 0
	custom_orbital_slots = p_orbital_slots >= 0
	if custom_planetary_slots:
		planetary_slots = p_planetary_slots
	if custom_orbital_slots:
		orbital_slots = p_orbital_slots
	_sync_default_slots()


func _sync_default_slots() -> void:
	if not custom_planetary_slots:
		if planet_type == "terran":
			planetary_slots = size + 3
		else:
			planetary_slots = size + 2 if planet_type == "rocky" or planet_type == "icy" else 0
	if not custom_orbital_slots:
		orbital_slots = size + 1


func is_surface() -> bool:
	return planet_type == "terran" or planet_type == "rocky" or planet_type == "icy"


func used_slots(slot_type: String) -> int:
	var count: int = 0
	for building: BuildingInstance in buildings:
		if building.slot_type == slot_type:
			count += 1
	for item: ConstructionItem in construction_queue:
		if item.slot_type == slot_type:
			count += 1
	return count


func add_stockpile(resource_id: String, amount: int) -> void:
	if resource_id.is_empty() or amount < 0:
		return
	stockpile[resource_id] = get_stockpile(resource_id) + amount


func consume_stockpile(resource_id: String, amount: int) -> bool:
	if amount < 0:
		return false
	var available: int = get_stockpile(resource_id)
	if available < amount:
		return false
	if stockpile.has(resource_id) or amount > 0:
		stockpile[resource_id] = available - amount
	return true


func get_stockpile(resource_id: String) -> int:
	return int(stockpile.get(resource_id, 0))


func get_stock_keep(resource_id: String) -> int:
	if stock_keep.has(resource_id):
		return int(stock_keep[resource_id])
	return int(stock_targets.get(resource_id, 0))


func get_commerce_floor(resource_id: String) -> int:
	if resource_id == "fuel":
		return maxi(get_stock_keep(resource_id), refuel_reserve)
	return get_stock_keep(resource_id)


func has_stock_policy(resource_id: String) -> bool:
	return stock_targets.has(resource_id) or stock_keep.has(resource_id)


func to_dict() -> Dictionary:
	var sorted_deposits: Dictionary = {}
	var res_keys: Array = deposits.keys()
	res_keys.sort()
	for key: Variant in res_keys:
		sorted_deposits[str(key)] = int(deposits[key])

	var sorted_stockpile: Dictionary = {}
	var stock_keys: Array = stockpile.keys()
	stock_keys.sort()
	for key: Variant in stock_keys:
		sorted_stockpile[str(key)] = int(stockpile[key])

	var serialized_buildings: Array[Dictionary] = []
	for building: BuildingInstance in buildings:
		serialized_buildings.append(building.to_dict())

	var serialized_construction: Array[Dictionary] = []
	for item: ConstructionItem in construction_queue:
		serialized_construction.append(item.to_dict())

	var serialized_ships: Array[Dictionary] = []
	for ship_item: ShipConstructionItem in ship_queue:
		serialized_ships.append(ship_item.to_dict())

	var sorted_targets: Dictionary = {}
	var target_keys: Array = stock_targets.keys()
	target_keys.sort()
	for key: Variant in target_keys:
		sorted_targets[str(key)] = int(stock_targets[key])

	var sorted_keep: Dictionary = {}
	var keep_keys: Array = stock_keep.keys()
	keep_keys.sort()
	for key: Variant in keep_keys:
		sorted_keep[str(key)] = int(stock_keep[key])

	var sorted_max_jumps: Dictionary = {}
	var max_jump_keys: Array = stock_max_jumps.keys()
	max_jump_keys.sort()
	for key: Variant in max_jump_keys:
		sorted_max_jumps[str(key)] = int(stock_max_jumps[key])

	var sorted_priorities: Dictionary = {}
	var priority_keys: Array = stock_priorities.keys()
	priority_keys.sort()
	for key: Variant in priority_keys:
		sorted_priorities[str(key)] = int(stock_priorities[key])

	return {
		"id": id,
		"name": name,
		"system_id": system_id,
		"orbit_index": orbit_index,
		"planet_type": planet_type,
		"size": size,
		"deposits": sorted_deposits,
		"owner_id": owner_id,
		"settlement_type": settlement_type,
		"planetary_slots": planetary_slots,
		"orbital_slots": orbital_slots,
		"stockpile": sorted_stockpile,
		"stock_targets": sorted_targets,
		"stock_keep": sorted_keep,
		"refuel_reserve": refuel_reserve,
		"stock_priorities": sorted_priorities,
		"stock_max_jumps": sorted_max_jumps,
		"buildings": serialized_buildings,
		"construction_queue": serialized_construction,
		"ship_queue": serialized_ships,
		"energy_produced": energy_produced,
		"energy_consumed": energy_consumed,
		"custom_planetary_slots": custom_planetary_slots,
		"custom_orbital_slots": custom_orbital_slots,
	}


static func from_dict(data: Dictionary) -> Planet:
	var planet: Planet = Planet.new()
	planet.id = _save_int(data, "id")
	planet.name = _save_str(data, "name")
	planet.system_id = _save_int(data, "system_id")
	planet.orbit_index = _save_int(data, "orbit_index")
	planet.size = _save_int(data, "size", 1)
	# The planet_type setter refreshes default slots, so restore slot data afterwards.
	planet.planet_type = _save_str(data, "planet_type")
	planet.custom_planetary_slots = _save_bool(data, "custom_planetary_slots")
	planet.custom_orbital_slots = _save_bool(data, "custom_orbital_slots")
	planet.planetary_slots = _save_int(data, "planetary_slots")
	planet.orbital_slots = _save_int(data, "orbital_slots")
	planet.deposits = _save_int_values(data.get("deposits", {}))
	planet.owner_id = _save_int(data, "owner_id")
	planet.settlement_type = _save_str(data, "settlement_type")
	planet.stockpile = _save_int_values(data.get("stockpile", {}))
	planet.stock_targets = _save_int_values(data.get("stock_targets", {}))
	planet.stock_keep = _save_int_values(data.get("stock_keep", {}))
	planet.refuel_reserve = _save_int(data, "refuel_reserve")
	planet.stock_priorities = _save_int_values(data.get("stock_priorities", {}))
	planet.stock_max_jumps = _save_int_values(data.get("stock_max_jumps", {}))
	var buildings_value: Variant = data.get("buildings", [])
	if buildings_value is Array:
		for item: Variant in buildings_value:
			if item is Dictionary:
				planet.buildings.append(BuildingInstance.from_dict(item as Dictionary))
	var construction_value: Variant = data.get("construction_queue", [])
	if construction_value is Array:
		for item: Variant in construction_value:
			if item is Dictionary:
				planet.construction_queue.append(ConstructionItem.from_dict(item as Dictionary))
	var ships_value: Variant = data.get("ship_queue", [])
	if ships_value is Array:
		for item: Variant in ships_value:
			if item is Dictionary:
				planet.ship_queue.append(ShipConstructionItem.from_dict(item as Dictionary))
	planet.energy_produced = _save_int(data, "energy_produced")
	planet.energy_consumed = _save_int(data, "energy_consumed")
	return planet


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
