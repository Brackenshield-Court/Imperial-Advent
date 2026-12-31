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
var next_ship_id: int = 1
var next_fleet_id: int = 1
var next_ship_construction_id: int = 1

## Empire knowledge: system_id (int) -> "unknown" | "known" | "explored" | "surveyed".
var system_knowledge: Dictionary = {}
var event_log: Array[SimEvent] = []


func _init(p_seed: int = 1) -> void:
	seed = p_seed
	rng.seed = p_seed


func sync_ship_ids() -> void:
	for key: Variant in ships:
		next_ship_id = maxi(next_ship_id, int(key) + 1)
		var ship: Ship = ships[key] as Ship
		if ship != null:
			next_ship_id = maxi(next_ship_id, ship.id + 1)
	for key: Variant in fleets:
		next_fleet_id = maxi(next_fleet_id, int(key) + 1)
		var fleet: Fleet = fleets[key] as Fleet
		if fleet != null:
			next_fleet_id = maxi(next_fleet_id, fleet.id + 1)
			for ship_id: int in fleet.ship_ids:
				next_ship_id = maxi(next_ship_id, ship_id + 1)


func sync_planet_ship_construction_ids(planet: Planet) -> void:
	for item: ShipConstructionItem in planet.ship_queue:
		next_ship_construction_id = maxi(next_ship_construction_id, item.id + 1)


func get_system_knowledge(system_id: int) -> String:
	return str(system_knowledge.get(system_id, "unknown"))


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
		"next_ship_id": next_ship_id,
		"next_fleet_id": next_fleet_id,
		"next_ship_construction_id": next_ship_construction_id,
		"event_log": serialized_events,
		"system_knowledge": _serialize_knowledge(),
	}


func _serialize_knowledge() -> Dictionary:
	var result: Dictionary = {}
	var keys: Array = system_knowledge.keys()
	keys.sort()
	for key: Variant in keys:
		result[str(key)] = str(system_knowledge[key])
	return result


static func from_dict(data: Dictionary) -> WorldState:
	var state: WorldState = WorldState.new()
	state.tick = SaveCodec.int_of(data, "tick")
	state.seed = SaveCodec.int_of(data, "seed", 1)
	# Assigning the seed resets the generator, so restore rng.state afterwards.
	state.rng.seed = state.seed
	state.rng.state = SaveCodec.int_of(data, "rng_state")
	state.last_heartbeat_roll = SaveCodec.int_of(data, "last_heartbeat_roll")
	state.home_system_id = SaveCodec.int_of(data, "home_system_id")
	state.systems = _load_registry(data.get("systems", {}), "system")
	state.lanes = _load_registry(data.get("lanes", {}), "lane")
	state.planets = _load_registry(data.get("planets", {}), "planet")
	state.ship_designs = _load_registry(data.get("ship_designs", {}), "design")
	state.ships = _load_registry(data.get("ships", {}), "ship")
	state.fleets = _load_registry(data.get("fleets", {}), "fleet")
	var commands: Array[Command] = []
	var command_value: Variant = data.get("command_queue", [])
	if command_value is Array:
		for item: Variant in command_value:
			if item is Dictionary:
				commands.append(Command.from_dict(item as Dictionary))
	state.command_queue = commands
	state.next_sequence_number = SaveCodec.int_of(data, "next_sequence_number", 1)
	state.next_building_id = SaveCodec.int_of(data, "next_building_id", 1)
	state.next_construction_id = SaveCodec.int_of(data, "next_construction_id", 1)
	state.next_ship_id = SaveCodec.int_of(data, "next_ship_id", 1)
	state.next_fleet_id = SaveCodec.int_of(data, "next_fleet_id", 1)
	state.next_ship_construction_id = SaveCodec.int_of(data, "next_ship_construction_id", 1)
	var events: Array[SimEvent] = []
	var event_value: Variant = data.get("event_log", [])
	if event_value is Array:
		for item: Variant in event_value:
			if item is Dictionary:
				events.append(SimEvent.from_dict(item as Dictionary))
	state.event_log = events
	var knowledge: Dictionary = {}
	var knowledge_value: Variant = data.get("system_knowledge", {})
	if knowledge_value is Dictionary:
		var src: Dictionary = knowledge_value
		for key: Variant in src.keys():
			knowledge[int(str(key))] = str(src[key])
	state.system_knowledge = knowledge
	return state


static func _load_registry(value: Variant, kind: String) -> Dictionary:
	var out: Dictionary = {}
	if not (value is Dictionary):
		return out
	var src: Dictionary = value
	for key: Variant in src.keys():
		var item: Variant = src[key]
		if not (item is Dictionary):
			continue
		var entry: Dictionary = item
		var id: int = int(str(key))
		match kind:
			"system":
				out[id] = StarSystem.from_dict(entry)
			"lane":
				out[id] = Lane.from_dict(entry)
			"planet":
				out[id] = Planet.from_dict(entry)
			"design":
				out[id] = ShipDesign.from_dict(entry)
			"ship":
				out[id] = Ship.from_dict(entry)
			"fleet":
				out[id] = Fleet.from_dict(entry)
	return out
