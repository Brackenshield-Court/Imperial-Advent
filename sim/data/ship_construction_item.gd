class_name ShipConstructionItem
extends RefCounted

var id: int = 0
var ship_class_id: String = ""
var ticks_remaining: int = 0
var total_ticks: int = 0


func _init(p_id: int = 0, p_ship_class_id: String = "", p_total_ticks: int = 0) -> void:
	id = p_id
	ship_class_id = p_ship_class_id
	ticks_remaining = p_total_ticks
	total_ticks = p_total_ticks


func to_dict() -> Dictionary:
	return {
		"id": id,
		"ship_class_id": ship_class_id,
		"ticks_remaining": ticks_remaining,
		"total_ticks": total_ticks,
	}
