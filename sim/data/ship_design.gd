class_name ShipDesign
extends RefCounted

var id: int = 0
var name: String = ""
var max_hull: float = 100.0
var speed: float = 1.0
var weapons: Array[String] = []


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_max_hull: float = 100.0,
	p_speed: float = 1.0,
	p_weapons: Array[String] = []
) -> void:
	id = p_id
	name = p_name
	max_hull = p_max_hull
	speed = p_speed
	weapons = p_weapons.duplicate()


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"max_hull": max_hull,
		"speed": speed,
		"weapons": weapons.duplicate(),
	}
