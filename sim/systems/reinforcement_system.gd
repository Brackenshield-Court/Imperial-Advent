class_name ReinforcementSystem
extends RefCounted
## Fleet templates, auto-reinforcement orders, and fleet merging.
## Works only on the engine's tracked fleet indexes, so per-tick cost scales
## with active reinforcement fleets rather than galaxy size.

var _classes: Dictionary = {}
var _classes_loaded: bool = false


func get_ship_class_defs() -> Dictionary:
	if not _classes_loaded:
		_classes = ContentLoader.load_ship_classes()
		_classes_loaded = true
	return _classes


static func is_reinforcement_command(command_type: String) -> bool:
	return command_type in [
		Command.TYPE_SET_FLEET_TEMPLATE,
		Command.TYPE_SET_AUTO_REINFORCE,
		Command.TYPE_MERGE_FLEETS,
	]


static func _is_int(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var number: float = value
		return is_finite(number) and number == floor(number)
	return false


static func _reject(state: WorldState, cmd: Command, reason: String) -> SimEvent:
	return SimEvent.new(state.tick, SimEvent.TYPE_ORDER_REJECTED, {
		"reason": reason,
		"command_type": cmd.command_type,
	})


func apply_command(
	state: WorldState,
	cmd: Command,
	auto_reinforce_fleet_ids: Dictionary,
	reinforcing_fleet_ids: Dictionary,
	tracking: Array[Dictionary]
) -> SimEvent:
	if cmd.command_type == Command.TYPE_MERGE_FLEETS:
		return _apply_merge(state, cmd, auto_reinforce_fleet_ids, reinforcing_fleet_ids, tracking)
	if not _is_int(cmd.payload.get("fleet_id", null)):
		return _reject(state, cmd, "Missing or invalid fleet id")
	var fleet_id: int = int(cmd.payload["fleet_id"])
	if not state.fleets.has(fleet_id):
		return _reject(state, cmd, "Fleet not found: %d" % fleet_id)
	var fleet: Fleet = state.fleets[fleet_id] as Fleet

	if cmd.command_type == Command.TYPE_SET_FLEET_TEMPLATE:
		var class_var: Variant = cmd.payload.get("class_id", "")
		if not (class_var is String) or str(class_var).is_empty():
			return _reject(state, cmd, "Missing or invalid ship class id")
		var class_id: String = class_var
		if not get_ship_class_defs().has(class_id):
			return _reject(state, cmd, "Unknown ship class: %s" % class_id)
		if not _is_int(cmd.payload.get("target_count", null)):
			return _reject(state, cmd, "Missing or invalid target count")
		var target_count: int = int(cmd.payload["target_count"])
		if target_count < 0:
			return _reject(state, cmd, "Target count cannot be negative")
		if target_count == 0:
			fleet.target_composition.erase(class_id)
		else:
			fleet.target_composition[class_id] = target_count
		return SimEvent.new(state.tick, SimEvent.TYPE_FLEET_TEMPLATE_SET, {
			"fleet_id": fleet.id,
			"class_id": class_id,
			"target_count": target_count,
		})

	var enabled_var: Variant = cmd.payload.get("enabled", null)
	if not (enabled_var is bool):
		return _reject(state, cmd, "Missing or invalid auto-reinforce setting")
	var enabled: bool = enabled_var
	fleet.auto_reinforce = enabled
	if enabled:
		auto_reinforce_fleet_ids[fleet.id] = true
	else:
		auto_reinforce_fleet_ids.erase(fleet.id)
	return SimEvent.new(state.tick, SimEvent.TYPE_AUTO_REINFORCE_CHANGED, {
		"fleet_id": fleet.id,
		"enabled": enabled,
	})


func _apply_merge(
	state: WorldState,
	cmd: Command,
	auto_reinforce_fleet_ids: Dictionary,
	reinforcing_fleet_ids: Dictionary,
	tracking: Array[Dictionary]
) -> SimEvent:
	if not _is_int(cmd.payload.get("source_fleet_id", null)) or not _is_int(cmd.payload.get("target_fleet_id", null)):
		return _reject(state, cmd, "Missing or invalid fleet id")
	var source_id: int = int(cmd.payload["source_fleet_id"])
	var target_id: int = int(cmd.payload["target_fleet_id"])
	if not state.fleets.has(source_id) or not state.fleets.has(target_id):
		return _reject(state, cmd, "Both fleets must exist to merge")
	if source_id == target_id:
		return _reject(state, cmd, "A fleet cannot merge with itself")
	var source: Fleet = state.fleets[source_id] as Fleet
	var target: Fleet = state.fleets[target_id] as Fleet
	if source.in_transit or target.in_transit:
		return _reject(state, cmd, "Both fleets must be idle to merge")
	if source.system_id != target.system_id:
		return _reject(state, cmd, "Fleets must be in the same system to merge")

	for ship_id: int in source.ship_ids:
		target.ship_ids.append(ship_id)
	var cargo_keys: Array = source.cargo.keys()
	cargo_keys.sort()
	for key: Variant in cargo_keys:
		var resource_id: String = str(key)
		target.cargo[resource_id] = int(target.cargo.get(resource_id, 0)) + int(source.cargo[key])
	var moved: int = source.ship_ids.size()
	state.fleets.erase(source_id)
	auto_reinforce_fleet_ids.erase(source_id)
	reinforcing_fleet_ids.erase(source_id)
	for index: Dictionary in tracking:
		index.erase(source_id)
	# Other replacements aimed at the removed fleet now aim at the merged fleet.
	var reinforcing_ids: Array = reinforcing_fleet_ids.keys()
	for key: Variant in reinforcing_ids:
		if state.fleets.has(int(key)):
			var other: Fleet = state.fleets[int(key)] as Fleet
			if other.reinforce_target_fleet_id == source_id:
				other.reinforce_target_fleet_id = target_id
	return SimEvent.new(state.tick, SimEvent.TYPE_FLEETS_MERGED, {
		"source_fleet_id": source_id,
		"target_fleet_id": target_id,
		"system_id": target.system_id,
		"ships_moved": moved,
		"target_ship_count": target.ship_ids.size(),
	})


static func _enqueue(state: WorldState, cmd: Command) -> void:
	cmd.sequence_number = state.next_sequence_number
	state.next_sequence_number += 1
	state.command_queue.append(cmd)


static func _hops(state: WorldState, origin: int, destination: int, route_finder: Callable) -> int:
	if origin == destination:
		return 0
	if not state.systems.has(origin) or not state.systems.has(destination):
		return -1
	var route: Array[Dictionary] = []
	if route_finder.is_valid():
		route = route_finder.call(origin, destination)
	else:
		route = Pathfinder.find_route(state, origin, destination)
	return -1 if route.is_empty() else route.size()


static func _class_of_ship(state: WorldState, ship_id: int) -> String:
	if not state.ships.has(ship_id):
		return ""
	var ship: Ship = state.ships[ship_id] as Ship
	if not state.ship_designs.has(ship.design_id):
		return ""
	return (state.ship_designs[ship.design_id] as ShipDesign).class_id


func _count_class(state: WorldState, fleet: Fleet, class_id: String) -> int:
	var count: int = 0
	for ship_id: int in fleet.ship_ids:
		if _class_of_ship(state, ship_id) == class_id:
			count += 1
	return count


static func _yard_can_build(planet: Planet, hull_scale: int) -> bool:
	for building: BuildingInstance in planet.buildings:
		if (
			building.building_id == "shipyard"
			and building.active
			and building.stalled_reason.is_empty()
			and not building.paused
			and building.max_hull_scale >= hull_scale
		):
			return true
	return false


static func _affordable(planet: Planet, cost: Dictionary, reserved: Dictionary) -> bool:
	for key: Variant in cost:
		var resource_id: String = str(key)
		var used: int = 0
		if reserved.has(planet.id):
			used = int((reserved[planet.id] as Dictionary).get(resource_id, 0))
		if planet.get_stockpile(resource_id) - used < int(cost[key]):
			return false
	return true


static func _reserve_cost(planet: Planet, cost: Dictionary, reserved: Dictionary) -> void:
	if not reserved.has(planet.id):
		reserved[planet.id] = {}
	var used: Dictionary = reserved[planet.id]
	for key: Variant in cost:
		used[str(key)] = int(used.get(str(key), 0)) + int(cost[key])


func step(
	state: WorldState,
	route_finder: Callable,
	owned_planet_ids: Dictionary,
	auto_reinforce_fleet_ids: Dictionary,
	reinforcing_fleet_ids: Dictionary
) -> Array[SimEvent]:
	var events: Array[SimEvent] = []
	if auto_reinforce_fleet_ids.is_empty() and reinforcing_fleet_ids.is_empty():
		return events

	var pending: Dictionary = {}
	for cmd: Command in state.command_queue:
		if _is_int(cmd.payload.get("fleet_id", null)):
			pending[int(cmd.payload["fleet_id"])] = true
		if cmd.command_type == Command.TYPE_MERGE_FLEETS and _is_int(cmd.payload.get("source_fleet_id", null)):
			pending[int(cmd.payload["source_fleet_id"])] = true

	if not auto_reinforce_fleet_ids.is_empty():
		_queue_missing(state, route_finder, owned_planet_ids, auto_reinforce_fleet_ids, reinforcing_fleet_ids)
	if not reinforcing_fleet_ids.is_empty():
		_catch_up(state, route_finder, reinforcing_fleet_ids, pending)
	return events


func _queue_missing(
	state: WorldState,
	route_finder: Callable,
	owned_planet_ids: Dictionary,
	auto_reinforce_fleet_ids: Dictionary,
	reinforcing_fleet_ids: Dictionary
) -> void:
	var classes: Dictionary = get_ship_class_defs()
	var reserved: Dictionary = {}
	var fleet_ids: Array = auto_reinforce_fleet_ids.keys()
	fleet_ids.sort()
	for key: Variant in fleet_ids:
		var fleet_id: int = int(key)
		if not state.fleets.has(fleet_id):
			auto_reinforce_fleet_ids.erase(fleet_id)
			continue
		var fleet: Fleet = state.fleets[fleet_id] as Fleet
		if not fleet.auto_reinforce:
			auto_reinforce_fleet_ids.erase(fleet_id)
			continue
		if fleet.target_composition.is_empty():
			continue
		var class_ids: Array = fleet.target_composition.keys()
		class_ids.sort()
		for class_key: Variant in class_ids:
			var class_id: String = str(class_key)
			if not classes.has(class_id):
				continue
			var wanted: int = int(fleet.target_composition[class_id])
			var total: int = _count_class(state, fleet, class_id)
			var planet_ids: Array = owned_planet_ids.keys()
			for planet_key: Variant in planet_ids:
				if not state.planets.has(int(planet_key)):
					continue
				var planet: Planet = state.planets[int(planet_key)] as Planet
				for item: ShipConstructionItem in planet.ship_queue:
					if item.reinforce_fleet_id == fleet.id and item.ship_class_id == class_id:
						total += 1
			for cmd: Command in state.command_queue:
				if (
					cmd.command_type == Command.TYPE_QUEUE_SHIP
					and int(cmd.payload.get("reinforce_fleet_id", -1)) == fleet.id
					and str(cmd.payload.get("ship_class_id", "")) == class_id
				):
					total += 1
			var replacement_ids: Array = reinforcing_fleet_ids.keys()
			for replacement_key: Variant in replacement_ids:
				if not state.fleets.has(int(replacement_key)):
					continue
				var replacement: Fleet = state.fleets[int(replacement_key)] as Fleet
				if replacement.reinforce_target_fleet_id == fleet.id:
					total += _count_class(state, replacement, class_id)
			var missing: int = wanted - total
			if missing <= 0:
				continue
			var def: Dictionary = classes[class_id] as Dictionary
			var hull_scale: int = int(def.get("hull_scale", 1))
			var cost: Dictionary = def["build_cost"] as Dictionary
			for _slot: int in missing:
				var yard: Planet = _nearest_yard(state, route_finder, owned_planet_ids, fleet.system_id, hull_scale, cost, reserved)
				if yard == null:
					break
				_reserve_cost(yard, cost, reserved)
				_enqueue(state, Command.queue_ship(state.tick + 1, 0, yard.id, class_id, fleet.id))


func _nearest_yard(
	state: WorldState,
	route_finder: Callable,
	owned_planet_ids: Dictionary,
	origin_system: int,
	hull_scale: int,
	cost: Dictionary,
	reserved: Dictionary
) -> Planet:
	var best: Planet = null
	var best_hops: int = -1
	var ids: Array = owned_planet_ids.keys()
	ids.sort()
	for key: Variant in ids:
		if not state.planets.has(int(key)):
			continue
		var planet: Planet = state.planets[int(key)] as Planet
		if planet.owner_id != 1:
			continue
		if not _yard_can_build(planet, hull_scale) or not _affordable(planet, cost, reserved):
			continue
		var hops: int = _hops(state, origin_system, planet.system_id, route_finder)
		if hops < 0:
			continue
		if best == null or hops < best_hops or (hops == best_hops and planet.id < best.id):
			best = planet
			best_hops = hops
	return best


func _catch_up(
	state: WorldState,
	route_finder: Callable,
	reinforcing_fleet_ids: Dictionary,
	pending: Dictionary
) -> void:
	var ids: Array = reinforcing_fleet_ids.keys()
	ids.sort()
	for key: Variant in ids:
		var fleet_id: int = int(key)
		if not state.fleets.has(fleet_id):
			reinforcing_fleet_ids.erase(fleet_id)
			continue
		var fleet: Fleet = state.fleets[fleet_id] as Fleet
		if fleet.reinforce_target_fleet_id <= 0:
			reinforcing_fleet_ids.erase(fleet_id)
			continue
		if not state.fleets.has(fleet.reinforce_target_fleet_id):
			fleet.reinforce_target_fleet_id = -1
			reinforcing_fleet_ids.erase(fleet_id)
			continue
		if fleet.in_transit or pending.has(fleet.id):
			continue
		var target: Fleet = state.fleets[fleet.reinforce_target_fleet_id] as Fleet
		if fleet.system_id == target.system_id:
			if not target.in_transit:
				_enqueue(state, Command.merge_fleets(state.tick + 1, 0, fleet.id, target.id))
			continue
		var dest: int = target.destination_system_id if target.in_transit else target.system_id
		var hops: int = _hops(state, fleet.system_id, dest, route_finder)
		if hops <= 0:
			continue
		var jumps_now: int = MovementSystem.fleet_max_jumps(state, fleet)
		if jumps_now == -1 or jumps_now >= hops:
			_enqueue(state, Command.move_fleet(state.tick + 1, 0, fleet.id, dest))


func to_dict() -> Dictionary:
	return {}
