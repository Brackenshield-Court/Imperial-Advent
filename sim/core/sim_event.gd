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
	var payload_value: Variant = SaveCodec.normalize(data.get("data", {}))
	var payload: Dictionary = payload_value as Dictionary if payload_value is Dictionary else {}
	return SimEvent.new(
		SaveCodec.int_of(data, "tick"),
		SaveCodec.str_of(data, "event_type"),
		payload
	)
