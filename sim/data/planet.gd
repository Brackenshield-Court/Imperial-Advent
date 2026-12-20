class_name Planet
extends RefCounted

var id: int = 0
var name: String = ""
var system_id: int = 0
var orbit_index: int = 0


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_system_id: int = 0,
	p_orbit_index: int = 0
) -> void:
	id = p_id
	name = p_name
	system_id = p_system_id
	orbit_index = p_orbit_index


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"system_id": system_id,
		"orbit_index": orbit_index,
	}
