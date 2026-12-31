class_name Fleet
extends RefCounted

var id: int = 0
var name: String = ""
var system_id: int = 0
var ship_ids: Array[int] = []

var in_transit: bool = false
var destination_system_id: int = -1
var lane_id: int = -1
var arrival_tick: int = -1
var final_destination_system_id: int = -1
var remaining_route: Array[Dictionary] = []

var auto_haul: bool = false
var cargo: Dictionary = {}
var haul_job: Dictionary = {}
var last_haul_decision: String = ""

var survey_ticks_remaining: int = 0

var idle_ticks: int = 0
var stuck_reason: String = ""

## class_id -> desired ship count.
var target_composition: Dictionary = {}
var auto_reinforce: bool = false
## Parent fleet this fleet was built to reinforce, or -1.
var reinforce_target_fleet_id: int = -1
var reinforce_status: String = ""


func _init(
	p_id: int = 0,
	p_name: String = "",
	p_system_id: int = 0,
	p_ship_ids: Array[int] = []
) -> void:
	id = p_id
	name = p_name
	system_id = p_system_id
	ship_ids = p_ship_ids.duplicate()


func clear_route() -> void:
	in_transit = false
	destination_system_id = -1
	lane_id = -1
	arrival_tick = -1
	final_destination_system_id = -1
	remaining_route = []


func get_cargo_capacity(state: WorldState) -> int:
	var total: int = 0
	if state == null:
		return 0
	for ship_id: int in ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id]
		if state.ship_designs.has(ship.design_id):
			var design: ShipDesign = state.ship_designs[ship.design_id]
			total += maxi(0, design.cargo_capacity)
	return total


func get_cargo_used() -> int:
	var total: int = 0
	for key: Variant in cargo:
		total += int(cargo[key])
	return total


func to_dict() -> Dictionary:
	var copied_route: Array[Dictionary] = []
	for hop: Dictionary in remaining_route:
		copied_route.append(hop.duplicate(true))
	var sorted_cargo: Dictionary = {}
	var cargo_keys: Array = cargo.keys()
	cargo_keys.sort()
	for key: Variant in cargo_keys:
		sorted_cargo[str(key)] = int(cargo[key])
	var sorted_job: Dictionary = {}
	var job_keys: Array = haul_job.keys()
	job_keys.sort()
	for key: Variant in job_keys:
		var value: Variant = haul_job[key]
		sorted_job[str(key)] = value.duplicate(true) if value is Dictionary or value is Array else value

	var sorted_template: Dictionary = {}
	var template_keys: Array = target_composition.keys()
	template_keys.sort()
	for key: Variant in template_keys:
		sorted_template[str(key)] = int(target_composition[key])

	return {
		"id": id,
		"name": name,
		"system_id": system_id,
		"ship_ids": ship_ids.duplicate(),
		"in_transit": in_transit,
		"destination_system_id": destination_system_id,
		"lane_id": lane_id,
		"arrival_tick": arrival_tick,
		"final_destination_system_id": final_destination_system_id,
		"remaining_route": copied_route,
		"auto_haul": auto_haul,
		"cargo": sorted_cargo,
		"haul_job": sorted_job,
		"last_haul_decision": last_haul_decision,
		"survey_ticks_remaining": survey_ticks_remaining,
		"idle_ticks": idle_ticks,
		"stuck_reason": stuck_reason,
		"target_composition": sorted_template,
		"auto_reinforce": auto_reinforce,
		"reinforce_target_fleet_id": reinforce_target_fleet_id,
		"reinforce_status": reinforce_status,
	}


static func from_dict(data: Dictionary) -> Fleet:
	var fleet: Fleet = Fleet.new()
	fleet.id = _save_int(data, "id")
	fleet.name = _save_str(data, "name")
	fleet.system_id = _save_int(data, "system_id")
	fleet.ship_ids = _save_int_array(data.get("ship_ids", []))
	fleet.in_transit = _save_bool(data, "in_transit")
	fleet.destination_system_id = _save_int(data, "destination_system_id", -1)
	fleet.lane_id = _save_int(data, "lane_id", -1)
	fleet.arrival_tick = _save_int(data, "arrival_tick", -1)
	fleet.final_destination_system_id = _save_int(data, "final_destination_system_id", -1)
	fleet.remaining_route = _save_dict_array(data.get("remaining_route", []))
	fleet.auto_haul = _save_bool(data, "auto_haul")
	fleet.cargo = _save_int_values(data.get("cargo", {}))
	var job: Variant = _save_normalize(data.get("haul_job", {}))
	fleet.haul_job = job as Dictionary if job is Dictionary else {}
	fleet.last_haul_decision = _save_str(data, "last_haul_decision")
	fleet.survey_ticks_remaining = _save_int(data, "survey_ticks_remaining")
	fleet.idle_ticks = _save_int(data, "idle_ticks")
	fleet.stuck_reason = _save_str(data, "stuck_reason")
	fleet.target_composition = _save_int_values(data.get("target_composition", {}))
	fleet.auto_reinforce = _save_bool(data, "auto_reinforce")
	fleet.reinforce_target_fleet_id = _save_int(data, "reinforce_target_fleet_id", -1)
	fleet.reinforce_status = _save_str(data, "reinforce_status")
	return fleet


static func _save_int(data: Dictionary, key: String, fallback: int = 0) -> int:
	var value: Variant = data.get(key, fallback)
	if value is String:
		return (value as String).to_int()
	if value is int or value is float:
		return int(value)
	return fallback


static func _save_float(data: Dictionary, key: String, fallback: float = 0.0) -> float:
	var value: Variant = data.get(key, fallback)
	if value is int or value is float:
		return float(value)
	if value is String:
		return (value as String).to_float()
	return fallback


static func _save_str(data: Dictionary, key: String, fallback: String = "") -> String:
	var value: Variant = data.get(key, fallback)
	if value == null:
		return fallback
	return str(value)


static func _save_bool(data: Dictionary, key: String, fallback: bool = false) -> bool:
	var value: Variant = data.get(key, fallback)
	if value is bool:
		return value
	return fallback


static func _save_int_array(value: Variant) -> Array[int]:
	var out: Array[int] = []
	if value is Array:
		for item: Variant in value:
			if item is String:
				out.append((item as String).to_int())
			else:
				out.append(int(item))
	return out


static func _save_string_array(value: Variant) -> Array[String]:
	var out: Array[String] = []
	if value is Array:
		for item: Variant in value:
			out.append(str(item))
	return out


static func _save_int_values(value: Variant) -> Dictionary:
	var out: Dictionary = {}
	if value is Dictionary:
		var src: Dictionary = value
		for key: Variant in src.keys():
			var item: Variant = src[key]
			if item is String:
				out[str(key)] = (item as String).to_int()
			else:
				out[str(key)] = int(item)
	return out


static func _save_normalize(value: Variant) -> Variant:
	if value is float:
		var number: float = value
		if is_finite(number) and number == floor(number) and absf(number) <= 9007199254740992.0:
			return int(number)
		return number
	if value is Array:
		var arr: Array = []
		for item: Variant in value:
			arr.append(_save_normalize(item))
		return arr
	if value is Dictionary:
		var src: Dictionary = value
		var out: Dictionary = {}
		for key: Variant in src.keys():
			out[str(key)] = _save_normalize(src[key])
		return out
	return value


static func _save_dict_array(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for item: Variant in value:
			if item is Dictionary:
				var normalized: Variant = _save_normalize(item)
				out.append(normalized as Dictionary)
	return out
