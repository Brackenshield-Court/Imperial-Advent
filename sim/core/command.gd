class_name Command
extends RefCounted

const TYPE_MOVE_FLEET: String = "MoveFleet"
const TYPE_PLACE_BUILDING: String = "PlaceBuilding"
const TYPE_QUEUE_BUILDING: String = "QueueBuilding"
const TYPE_SET_BUILDING_RECIPE: String = "SetBuildingRecipe"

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


func to_dict() -> Dictionary:
	return {
		"target_tick": target_tick,
		"sequence_number": sequence_number,
		"command_type": command_type,
		"payload": payload.duplicate(true),
	}
