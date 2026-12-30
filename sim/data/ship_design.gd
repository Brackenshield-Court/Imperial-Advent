class_name ShipDesign
extends RefCounted

var id: int = 0
var name: String = ""
var max_hull: float = 100.0
var speed: float = 1.0
var weapons: Array[String] = []
var cargo_capacity: int = 0


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_max_hull: float = 100.0,
	p_speed: float = 1.0,
	p_weapons: Array[String] = [],
	p_cargo_capacity: int = 0
) -> void:
	id = p_id
	name = p_name
	max_hull = p_max_hull
	speed = p_speed
	weapons = p_weapons.duplicate()
	cargo_capacity = p_cargo_capacity


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"max_hull": max_hull,
		"speed": speed,
		"weapons": weapons.duplicate(),
		"cargo_capacity": cargo_capacity,
	}
