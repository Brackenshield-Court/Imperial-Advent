class_name StarSystem
extends RefCounted

var id: int = 0
var name: String = ""
var position: Vector2 = Vector2.ZERO
var planet_ids: Array[int] = []
var lane_ids: Array[int] = []


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_position: Vector2 = Vector2.ZERO,
	p_planet_ids: Array[int] = [],
	p_lane_ids: Array[int] = []
) -> void:
	id = p_id
	name = p_name
	position = p_position
	planet_ids = p_planet_ids.duplicate()
	lane_ids = p_lane_ids.duplicate()


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"position": {"x": position.x, "y": position.y},
		"planet_ids": planet_ids.duplicate(),
		"lane_ids": lane_ids.duplicate(),
	}


static func from_dict(data: Dictionary) -> StarSystem:
	var system: StarSystem = StarSystem.new()
	system.id = SaveCodec.int_of(data, "id")
	system.name = SaveCodec.str_of(data, "name")
	var pos: Variant = data.get("position", {})
	if pos is Dictionary:
		var pd: Dictionary = pos
		system.position = Vector2(SaveCodec.float_of(pd, "x"), SaveCodec.float_of(pd, "y"))
	system.planet_ids = SaveCodec.int_array(data.get("planet_ids", []))
	system.lane_ids = SaveCodec.int_array(data.get("lane_ids", []))
	return system
