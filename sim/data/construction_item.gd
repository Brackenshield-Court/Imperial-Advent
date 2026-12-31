class_name ConstructionItem
extends RefCounted

var id: int = 0
var building_id: String = ""
var slot_type: String = ""
var ticks_remaining: int = 0
var total_ticks: int = 0


func _init(
	p_id: int = 0,
	p_building_id: String = "",
	p_slot_type: String = "",
	p_total_ticks: int = 0
) -> void:
	id = p_id
	building_id = p_building_id
	slot_type = p_slot_type
	ticks_remaining = p_total_ticks
	total_ticks = p_total_ticks


func to_dict() -> Dictionary:
	return {
		"id": id,
		"building_id": building_id,
		"slot_type": slot_type,
		"ticks_remaining": ticks_remaining,
		"total_ticks": total_ticks,
	}


static func from_dict(data: Dictionary) -> ConstructionItem:
	var item: ConstructionItem = ConstructionItem.new()
	item.id = SaveCodec.int_of(data, "id")
	item.building_id = SaveCodec.str_of(data, "building_id")
	item.slot_type = SaveCodec.str_of(data, "slot_type")
	item.ticks_remaining = SaveCodec.int_of(data, "ticks_remaining")
	item.total_ticks = SaveCodec.int_of(data, "total_ticks")
	return item
