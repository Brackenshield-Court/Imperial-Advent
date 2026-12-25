class_name Planet
extends RefCounted

var id: int = 0
var name: String = ""
var system_id: int = 0
var orbit_index: int = 0
var planet_type: String = ""
var size: int = 1
var deposits: Dictionary = {}


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_system_id: int = 0,
	p_orbit_index: int = 0,
	p_planet_type: String = "",
	p_size: int = 1,
	p_deposits: Dictionary = {}
) -> void:
	id = p_id
	name = p_name
	system_id = p_system_id
	orbit_index = p_orbit_index
	planet_type = p_planet_type
	size = p_size
	deposits = p_deposits.duplicate()


func to_dict() -> Dictionary:
	var sorted_deposits: Dictionary = {}
	var res_keys: Array = deposits.keys()
	res_keys.sort()
	for key: Variant in res_keys:
		sorted_deposits[str(key)] = int(deposits[key])

	return {
		"id": id,
		"name": name,
		"system_id": system_id,
		"orbit_index": orbit_index,
		"planet_type": planet_type,
		"size": size,
		"deposits": sorted_deposits,
	}
