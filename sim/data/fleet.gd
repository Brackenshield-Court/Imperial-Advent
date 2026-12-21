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


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"system_id": system_id,
		"ship_ids": ship_ids.duplicate(),
		"in_transit": in_transit,
		"destination_system_id": destination_system_id,
		"lane_id": lane_id,
		"arrival_tick": arrival_tick,
	}
