class_name Fleet
extends RefCounted

var id: int = 0
var name: String = ""
var system_id: int = 0
var ship_ids: Array[int] = []

var in_transit: bool = false
var destination_system_id: int = -1
var lane_id: int = -1
var arrival_tick: int = -1
var final_destination_system_id: int = -1
var remaining_route: Array[Dictionary] = []


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_system_id: int = 0,
	p_ship_ids: Array[int] = []
) -> void:
	id = p_id
	name = p_name
	system_id = p_system_id
	ship_ids = p_ship_ids.duplicate()


func clear_route() -> void:
	in_transit = false
	destination_system_id = -1
	lane_id = -1
	arrival_tick = -1
	final_destination_system_id = -1
	remaining_route = []


func to_dict() -> Dictionary:
	var copied_route: Array[Dictionary] = []
	for hop: Dictionary in remaining_route:
		copied_route.append(hop.duplicate(true))
	return {
		"id": id,
		"name": name,
		"system_id": system_id,
		"ship_ids": ship_ids.duplicate(),
		"in_transit": in_transit,
		"destination_system_id": destination_system_id,
		"lane_id": lane_id,
		"arrival_tick": arrival_tick,
		"final_destination_system_id": final_destination_system_id,
		"remaining_route": copied_route,
	}
