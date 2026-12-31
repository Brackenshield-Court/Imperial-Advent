class_name Command
extends RefCounted

const TYPE_MOVE_FLEET: String = "MoveFleet"
const TYPE_PLACE_BUILDING: String = "PlaceBuilding"
const TYPE_QUEUE_BUILDING: String = "QueueBuilding"
const TYPE_SET_BUILDING_RECIPE: String = "SetBuildingRecipe"
const TYPE_SET_STOCK_TARGET: String = "SetStockTarget"
const TYPE_SET_REFUEL_RESERVE: String = "SetRefuelReserve"
const TYPE_SET_AUTO_HAUL: String = "SetAutoHaul"
const TYPE_HAUL_ASSIGN: String = "HaulAssign"
const TYPE_HAUL_LOAD: String = "HaulLoad"
const TYPE_HAUL_UNLOAD: String = "HaulUnload"
const TYPE_QUEUE_SHIP: String = "QueueShip"
const TYPE_SURVEY_SYSTEM: String = "SurveySystem"
const TYPE_COLONIZE_PLANET: String = "ColonizePlanet"
const TYPE_SET_BUILDING_PAUSED: String = "SetBuildingPaused"
const TYPE_DEMOLISH_BUILDING: String = "DemolishBuilding"

var target_tick: int = 0
var sequence_number: int = 0
var command_type: String = ""
var payload: Dictionary = {}


func _init(
	p_target_tick: int = 0,
	p_sequence_number: int = 0,
	p_command_type: String = "",
	p_payload: Dictionary = {}
) -> void:
	target_tick = p_target_tick
	sequence_number = p_sequence_number
	command_type = p_command_type
	payload = p_payload.duplicate(true)


static func move_fleet(
	p_target_tick: int,
	p_sequence_number: int,
	p_fleet_id: int,
	p_destination_system_id: int
) -> Command:
	return Command.new(
		p_target_tick,
		p_sequence_number,
		TYPE_MOVE_FLEET,
		{
			"fleet_id": p_fleet_id,
			"destination_system_id": p_destination_system_id,
		}
	)


static func place_building(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_building_id: String
) -> Command:
	return Command.new(
		p_target_tick,
		p_sequence_number,
		TYPE_PLACE_BUILDING,
		{
			"planet_id": p_planet_id,
			"building_id": p_building_id,
		}
	)


static func queue_building(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_building_id: String
) -> Command:
	return Command.new(
		p_target_tick,
		p_sequence_number,
		TYPE_QUEUE_BUILDING,
		{
			"planet_id": p_planet_id,
			"building_id": p_building_id,
		}
	)


static func set_building_recipe(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_building_instance_id: int,
	p_recipe_id: String
) -> Command:
	return Command.new(
		p_target_tick,
		p_sequence_number,
		TYPE_SET_BUILDING_RECIPE,
		{
			"planet_id": p_planet_id,
			"building_instance_id": p_building_instance_id,
			"recipe_id": p_recipe_id,
		}
	)


static func set_stock_target(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_resource_id: String,
	p_target: int,
	p_priority: int = 1,
	p_keep: int = -1
) -> Command:
	var data: Dictionary = {
		"planet_id": p_planet_id,
		"resource_id": p_resource_id,
		"target": p_target,
		"priority": p_priority,
	}
	if p_keep >= 0:
		data["keep"] = p_keep
	return Command.new(p_target_tick, p_sequence_number, TYPE_SET_STOCK_TARGET, data)


static func set_refuel_reserve(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_amount: int
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_SET_REFUEL_RESERVE, {
		"planet_id": p_planet_id,
		"amount": p_amount,
	})


static func set_auto_haul(
	p_target_tick: int,
	p_sequence_number: int,
	p_fleet_id: int,
	p_enabled: bool
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_SET_AUTO_HAUL, {
		"fleet_id": p_fleet_id,
		"enabled": p_enabled,
	})


static func haul_assign(
	p_target_tick: int,
	p_sequence_number: int,
	p_fleet_id: int,
	p_source_planet_id: int,
	p_dest_planet_id: int,
	p_resource_id: String,
	p_amount: int,
	p_reason: String = ""
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_HAUL_ASSIGN, {
		"fleet_id": p_fleet_id,
		"source_planet_id": p_source_planet_id,
		"dest_planet_id": p_dest_planet_id,
		"resource_id": p_resource_id,
		"amount": p_amount,
		"reason": p_reason,
	})


static func haul_load(
	p_target_tick: int,
	p_sequence_number: int,
	p_fleet_id: int,
	p_planet_id: int,
	p_resource_id: String,
	p_amount: int
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_HAUL_LOAD, {
		"fleet_id": p_fleet_id,
		"planet_id": p_planet_id,
		"resource_id": p_resource_id,
		"amount": p_amount,
	})


static func haul_unload(
	p_target_tick: int,
	p_sequence_number: int,
	p_fleet_id: int,
	p_planet_id: int,
	p_resource_id: String,
	p_amount: int
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_HAUL_UNLOAD, {
		"fleet_id": p_fleet_id,
		"planet_id": p_planet_id,
		"resource_id": p_resource_id,
		"amount": p_amount,
	})


static func queue_ship(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_ship_class_id: String
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_QUEUE_SHIP, {
		"planet_id": p_planet_id,
		"ship_class_id": p_ship_class_id,
	})


static func survey_system(
	p_target_tick: int,
	p_sequence_number: int,
	p_fleet_id: int
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_SURVEY_SYSTEM, {
		"fleet_id": p_fleet_id,
	})


static func colonize_planet(
	p_target_tick: int,
	p_sequence_number: int,
	p_fleet_id: int,
	p_planet_id: int,
	p_mode: String = "auto"
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_COLONIZE_PLANET, {
		"fleet_id": p_fleet_id,
		"planet_id": p_planet_id,
		"mode": p_mode,
	})


static func set_building_paused(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_building_instance_id: int,
	p_paused: bool
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_SET_BUILDING_PAUSED, {
		"planet_id": p_planet_id,
		"building_instance_id": p_building_instance_id,
		"paused": p_paused,
	})


static func demolish_building(
	p_target_tick: int,
	p_sequence_number: int,
	p_planet_id: int,
	p_building_instance_id: int
) -> Command:
	return Command.new(p_target_tick, p_sequence_number, TYPE_DEMOLISH_BUILDING, {
		"planet_id": p_planet_id,
		"building_instance_id": p_building_instance_id,
	})


func to_dict() -> Dictionary:
	return {
		"target_tick": target_tick,
		"sequence_number": sequence_number,
		"command_type": command_type,
		"payload": payload.duplicate(true),
	}
