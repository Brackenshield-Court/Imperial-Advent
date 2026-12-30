class_name BuildingInstance
extends RefCounted

var id: int = 0
var building_id: String = ""
var slot_type: String = ""
var active: bool = true
var stalled_reason: String = ""


func _init(p_id: int = 0, p_building_id: String = "", p_slot_type: String = "") -> void:
	id = p_id
	building_id = p_building_id
	slot_type = p_slot_type


func to_dict() -> Dictionary:
	return {
		"id": id,
		"building_id": building_id,
		"slot_type": slot_type,
		"active": active,
		"stalled_reason": stalled_reason,
	}
