class_name ShipConstructionItem
extends RefCounted

var id: int = 0
var ship_class_id: String = ""
var ticks_remaining: int = 0
var total_ticks: int = 0
## Fleet this ship is built to reinforce, or -1.
var reinforce_fleet_id: int = -1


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
		"reinforce_fleet_id": reinforce_fleet_id,
	}
