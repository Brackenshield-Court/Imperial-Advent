class_name ShipDesign
extends RefCounted

var id: int = 0
var name: String = ""
var max_hull: float = 100.0
var speed: float = 1.0
var weapons: Array[String] = []
var cargo_capacity: int = 0
var class_id: String = ""
var role: String = ""
var fuel_capacity: int = 0
var fuel_burn_per_jump: int = 0
var build_cost: Dictionary = {}
var build_ticks: int = 0
var unlocked_by: String = ""
## Hull scale tier: 1 Small, 2 Medium, 3 Large, 4 Capital.
var hull_scale: int = 1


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


static func from_class_def(p_id: int, def: Dictionary) -> ShipDesign:
	var weapons_empty: Array[String] = []
	var cargo: int = int(def["cargo_capacity"])
	var design: ShipDesign = ShipDesign.new(
		p_id,
		str(def["name"]),
		float(def["max_hull"]),
		float(def["speed"]),
		weapons_empty,
		cargo
	)
	design.class_id = str(def["id"])
	design.role = str(def["role"])
	design.fuel_capacity = int(def["fuel_capacity"])
	design.fuel_burn_per_jump = int(def["fuel_burn_per_jump"])
	var costs: Dictionary = def["build_cost"]
	for key: Variant in costs:
		design.build_cost[str(key)] = int(costs[key])
	design.build_ticks = int(def["build_ticks"])
	design.unlocked_by = str(def["unlocked_by"])
	design.hull_scale = int(def.get("hull_scale", 1))
	return design


func max_jumps() -> int:
	return int(fuel_capacity / fuel_burn_per_jump) if fuel_burn_per_jump > 0 else 0


func to_dict() -> Dictionary:
	var cost_keys: Array = build_cost.keys()
	cost_keys.sort()
	var sorted_cost: Dictionary = {}
	for key: Variant in cost_keys:
		sorted_cost[key] = int(build_cost[key])
	return {
		"id": id,
		"name": name,
		"max_hull": max_hull,
		"speed": speed,
		"weapons": weapons.duplicate(),
		"cargo_capacity": cargo_capacity,
		"class_id": class_id,
		"role": role,
		"fuel_capacity": fuel_capacity,
		"fuel_burn_per_jump": fuel_burn_per_jump,
		"build_cost": sorted_cost,
		"build_ticks": build_ticks,
		"unlocked_by": unlocked_by,
		"hull_scale": hull_scale,
	}


static func from_dict(data: Dictionary) -> ShipDesign:
	var design: ShipDesign = ShipDesign.new()
	design.id = SaveCodec.int_of(data, "id")
	design.name = SaveCodec.str_of(data, "name")
	design.max_hull = SaveCodec.float_of(data, "max_hull", 100.0)
	design.speed = SaveCodec.float_of(data, "speed", 1.0)
	design.weapons = SaveCodec.string_array(data.get("weapons", []))
	design.cargo_capacity = SaveCodec.int_of(data, "cargo_capacity")
	design.class_id = SaveCodec.str_of(data, "class_id")
	design.role = SaveCodec.str_of(data, "role")
	design.fuel_capacity = SaveCodec.int_of(data, "fuel_capacity")
	design.fuel_burn_per_jump = SaveCodec.int_of(data, "fuel_burn_per_jump")
	design.build_cost = SaveCodec.int_values(data.get("build_cost", {}))
	design.build_ticks = SaveCodec.int_of(data, "build_ticks")
	design.unlocked_by = SaveCodec.str_of(data, "unlocked_by")
	design.hull_scale = SaveCodec.int_of(data, "hull_scale", 1)
	return design
