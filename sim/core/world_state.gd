class_name WorldState
extends RefCounted

var tick: int = 0
var seed: int = 0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var last_heartbeat_roll: int = 0
var home_system_id: int = 0

var systems: Dictionary = {}
var lanes: Dictionary = {}
var planets: Dictionary = {}
var ship_designs: Dictionary = {}
var ships: Dictionary = {}
var fleets: Dictionary = {}

var command_queue: Array[Command] = []
var next_sequence_number: int = 1
var next_building_id: int = 1
var next_construction_id: int = 1
var event_log: Array[SimEvent] = []


func _init(p_seed: int = 1) -> void:
	seed = p_seed
	rng.seed = p_seed


func _serialize_registry(registry: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var keys: Array = registry.keys()
	keys.sort()
	for key: Variant in keys:
		var item: Variant = registry[key]
		result[str(key)] = item.to_dict()
	return result


func to_dict() -> Dictionary:
	var serialized_commands: Array[Dictionary] = []
	for cmd: Command in command_queue:
		serialized_commands.append(cmd.to_dict())

	var serialized_events: Array[Dictionary] = []
	for ev: SimEvent in event_log:
		serialized_events.append(ev.to_dict())

	return {
		"tick": tick,
		"seed": seed,
		"rng_state": rng.state,
		"last_heartbeat_roll": last_heartbeat_roll,
		"home_system_id": home_system_id,
		"systems": _serialize_registry(systems),
		"lanes": _serialize_registry(lanes),
		"planets": _serialize_registry(planets),
		"ship_designs": _serialize_registry(ship_designs),
		"ships": _serialize_registry(ships),
		"fleets": _serialize_registry(fleets),
		"command_queue": serialized_commands,
		"next_sequence_number": next_sequence_number,
		"next_building_id": next_building_id,
		"next_construction_id": next_construction_id,
		"event_log": serialized_events,
	}
