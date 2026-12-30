class_name Ship
extends RefCounted

var id: int = 0
var name: String = ""
var design_id: int = 0
var current_hull: float = 100.0
var veterancy_xp: int = 0
var fuel: int = 0


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_design_id: int = 0,
	p_current_hull: float = 100.0,
	p_veterancy_xp: int = 0
) -> void:
	id = p_id
	name = p_name
	design_id = p_design_id
	current_hull = p_current_hull
	veterancy_xp = p_veterancy_xp


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"design_id": design_id,
		"current_hull": current_hull,
		"veterancy_xp": veterancy_xp,
		"fuel": fuel,
	}
