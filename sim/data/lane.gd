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
	lane.id = SaveCodec.int_of(data, "id")
	lane.system_a_id = SaveCodec.int_of(data, "system_a_id")
	lane.system_b_id = SaveCodec.int_of(data, "system_b_id")
	lane.travel_ticks = SaveCodec.int_of(data, "travel_ticks", 1)
	lane.distance = SaveCodec.int_of(data, "distance")
	return lane
