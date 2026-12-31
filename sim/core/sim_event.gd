class_name SimEvent
extends RefCounted

const TYPE_FLEET_DEPARTED: String = "FleetDeparted"
const TYPE_FLEET_ARRIVED: String = "FleetArrived"
const TYPE_FLEET_PASSED_THROUGH: String = "FleetPassedThrough"
const TYPE_FLEET_REDIRECTED: String = "FleetRedirected"
const TYPE_ORDER_REJECTED: String = "OrderRejected"
const TYPE_BUILDING_PLACED: String = "BuildingPlaced"
const TYPE_BUILDING_STALLED: String = "BuildingStalled"
const TYPE_BUILDING_RESUMED: String = "BuildingResumed"
const TYPE_CONSTRUCTION_QUEUED: String = "ConstructionQueued"
const TYPE_CONSTRUCTION_COMPLETED: String = "ConstructionCompleted"
const TYPE_RECIPE_CHANGED: String = "RecipeChanged"
const TYPE_STOCK_TARGET_SET: String = "StockTargetSet"
const TYPE_REFUEL_RESERVE_SET: String = "RefuelReserveSet"
const TYPE_AUTO_HAUL_CHANGED: String = "AutoHaulChanged"
const TYPE_HAUL_ASSIGNED: String = "HaulAssigned"
const TYPE_HAUL_LOADED: String = "HaulLoaded"
const TYPE_HAUL_DELIVERED: String = "HaulDelivered"
const TYPE_HAUL_SKIPPED: String = "HaulSkipped"
const TYPE_SHIP_QUEUED: String = "ShipQueued"
const TYPE_SHIP_COMPLETED: String = "ShipCompleted"
const TYPE_SHIP_REFUELED: String = "ShipRefueled"
const TYPE_SYSTEM_DISCOVERED: String = "SystemDiscovered"
const TYPE_SYSTEM_EXPLORED: String = "SystemExplored"
const TYPE_SURVEY_STARTED: String = "SurveyStarted"
const TYPE_SYSTEM_SURVEYED: String = "SystemSurveyed"
const TYPE_PLANET_COLONIZED: String = "PlanetColonized"
const TYPE_BUILDING_PAUSED_CHANGED: String = "BuildingPausedChanged"
const TYPE_BUILDING_DEMOLISHED: String = "BuildingDemolished"
const TYPE_HAULER_STUCK: String = "HaulerStuck"
const TYPE_SHIPYARD_UPGRADED: String = "ShipyardUpgraded"
const TYPE_FLEET_TEMPLATE_SET: String = "FleetTemplateSet"
const TYPE_AUTO_REINFORCE_CHANGED: String = "AutoReinforceChanged"
const TYPE_FLEETS_MERGED: String = "FleetsMerged"
const TYPE_FLEET_OVER_TEMPLATE: String = "FleetOverTemplate"
const TYPE_REINFORCEMENT_STRANDED: String = "ReinforcementStranded"

var tick: int = 0
var event_type: String = ""
var data: Dictionary = {}


func _init(p_tick: int = 0, p_event_type: String = "", p_data: Dictionary = {}) -> void:
	tick = p_tick
	event_type = p_event_type
	data = p_data.duplicate(true)


func to_dict() -> Dictionary:
	return {
		"tick": tick,
		"event_type": event_type,
		"data": data.duplicate(true),
	}


static func from_dict(data: Dictionary) -> SimEvent:
	var payload_value: Variant = _save_normalize(data.get("data", {}))
	var payload: Dictionary = payload_value as Dictionary if payload_value is Dictionary else {}
	return SimEvent.new(
		_save_int(data, "tick"),
		_save_str(data, "event_type"),
		payload
	)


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
