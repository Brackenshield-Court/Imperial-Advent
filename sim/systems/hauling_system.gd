class_name HaulingSystem
extends RefCounted
## Deterministic, reservation-aware hauling between owned planets.

const PHASE_PICKUP: String = "to_pickup"
const PHASE_DROPOFF: String = "to_dropoff"
const SKIP_TRANSIT: String = "Skipped: in transit"
const SKIP_CAPACITY: String = "Skipped: zero cargo capacity"
const SKIP_DEMAND: String = "Skipped: no unmet stock targets"
const SKIP_SURPLUS: String = "Skipped: no surplus offers"
const SKIP_ROUTE: String = "Skipped: no reachable route"
const SKIP_REFUELING: String = "Skipped: waiting to refuel"
const SKIP_FUEL: String = "Skipped: insufficient fuel for route"
const STUCK_THRESHOLD_TICKS: int = 12


static func is_hauling_command(command_type: String) -> bool:
	return command_type in [
		Command.TYPE_SET_STOCK_TARGET,
		Command.TYPE_SET_REFUEL_RESERVE,
		Command.TYPE_SET_AUTO_HAUL,
		Command.TYPE_HAUL_ASSIGN,
		Command.TYPE_HAUL_LOAD,
		Command.TYPE_HAUL_UNLOAD,
	]


func step(
	state: WorldState,
	route_finder: Callable,
	owned_planet_ids: Dictionary,
	auto_hauler_fleet_ids: Dictionary
) -> Array[SimEvent]:
	var events: Array[SimEvent] = []
	if auto_hauler_fleet_ids.is_empty():
		return events
	var reservations: Dictionary = _reservations(state, auto_hauler_fleet_ids, -1)
	var pending: Dictionary = {}
	for cmd: Command in state.command_queue:
		if _is_int(cmd.payload.get("fleet_id", null)):
			pending[int(cmd.payload["fleet_id"])] = true

	var planets: Array[Planet] = []
	var planets_loaded: bool = false
	var fleet_ids: Array = auto_hauler_fleet_ids.keys()
	fleet_ids.sort()
	for key: Variant in fleet_ids:
		var fleet_id: int = int(key)
		if not state.fleets.has(fleet_id):
			continue
		var fleet: Fleet = state.fleets[fleet_id]
		if not fleet.auto_haul:
			continue
		if fleet.in_transit:
			_mark_busy(fleet)
			_skip(state, fleet, SKIP_TRANSIT, events)
			continue
		if pending.has(fleet.id):
			_mark_busy(fleet)
			continue
		var queue_before: int = state.command_queue.size()
		if not fleet.haul_job.is_empty():
			_continue_job(state, fleet, route_finder, reservations, events)
			_update_idle(state, fleet, state.command_queue.size() > queue_before, events)
			continue
		if not planets_loaded:
			var ids: Array = owned_planet_ids.keys()
			ids.sort()
			for planet_key: Variant in ids:
				var planet_id: int = int(planet_key)
				if state.planets.has(planet_id):
					var planet: Planet = state.planets[planet_id]
					if planet.owner_id == 1:
						planets.append(planet)
			planets_loaded = true
		_match_job(state, fleet, route_finder, planets, reservations, events)
		_update_idle(state, fleet, state.command_queue.size() > queue_before, events)
	return events


static func _mark_busy(fleet: Fleet) -> void:
	fleet.idle_ticks = 0
	fleet.stuck_reason = ""


static func _update_idle(state: WorldState, fleet: Fleet, acted: bool, events: Array[SimEvent]) -> void:
	if acted or fleet.in_transit:
		_mark_busy(fleet)
		return
	fleet.idle_ticks += 1
	if fleet.idle_ticks < STUCK_THRESHOLD_TICKS:
		return
	if fleet.last_haul_decision.is_empty() or fleet.last_haul_decision == SKIP_DEMAND:
		return
	if fleet.stuck_reason == fleet.last_haul_decision:
		return
	fleet.stuck_reason = fleet.last_haul_decision
	events.append(SimEvent.new(state.tick, SimEvent.TYPE_HAULER_STUCK, {
		"fleet_id": fleet.id,
		"system_id": fleet.system_id,
		"idle_ticks": fleet.idle_ticks,
		"reason": fleet.stuck_reason,
	}))


func _continue_job(
	state: WorldState,
	fleet: Fleet,
	route_finder: Callable,
	reservations: Dictionary,
	events: Array[SimEvent]
) -> void:
	var job: Dictionary = fleet.haul_job
	var pickup: bool = str(job["phase"]) == PHASE_PICKUP
	var planet_id: int = int(job["source_planet_id"] if pickup else job["dest_planet_id"])
	var resource_id: String = str(job["resource_id"])
	var amount: int = int(job["amount"])
	if not state.planets.has(planet_id):
		_skip(state, fleet, "Skipped: haul planet is unavailable", events)
		return
	var planet: Planet = state.planets[planet_id]
	if planet.owner_id != 1:
		_skip(state, fleet, "Skipped: haul planet is unavailable", events)
		return
	if fleet.system_id == planet.system_id:
		if pickup:
			var own_reservation: int = amount
			if planet.has_stock_policy(resource_id):
				var others: int = _reserved(reservations, "in_transit_out", planet.id, resource_id) - own_reservation
				var available: int = planet.get_stockpile(resource_id) - planet.get_commerce_floor(resource_id) - maxi(0, others)
				var free: int = fleet.get_cargo_capacity(state) - fleet.get_cargo_used()
				amount = mini(amount, mini(available, free))
			else:
				amount = 0
			if amount <= 0:
				_skip(state, fleet, SKIP_SURPLUS, events)
				return
			_enqueue(state, Command.haul_load(state.tick + 1, 0, fleet.id, planet.id, resource_id, amount))
		else:
			_enqueue(state, Command.haul_unload(state.tick + 1, 0, fleet.id, planet.id, resource_id, amount))
	else:
		var hops: int = _hops(state, fleet.system_id, planet.system_id, route_finder)
		if hops < 0:
			_skip(state, fleet, SKIP_ROUTE, events)
			return
		var jumps_now: int = MovementSystem.fleet_max_jumps(state, fleet)
		if jumps_now == -1 or jumps_now >= hops:
			_enqueue(state, Command.move_fleet(state.tick + 1, 0, fleet.id, planet.system_id))
		elif MovementSystem.fleet_max_jumps_when_full(state, fleet) >= hops and _system_has_refuel_fuel(state, fleet.system_id):
			_skip(state, fleet, SKIP_REFUELING, events)
		else:
			_skip(state, fleet, SKIP_FUEL, events)


func _match_job(
	state: WorldState,
	fleet: Fleet,
	route_finder: Callable,
	planets: Array[Planet],
	reservations: Dictionary,
	events: Array[SimEvent]
) -> void:
	var free: int = fleet.get_cargo_capacity(state) - fleet.get_cargo_used()
	if free <= 0:
		_skip(state, fleet, SKIP_CAPACITY, events)
		return
	if not fleet.cargo.is_empty():
		_skip(state, fleet, "Skipped: cargo already aboard", events)
		return

	var requests: Array[Dictionary] = []
	var offers: Dictionary = {}
	for planet: Planet in planets:
		var resources: Array = planet.stock_targets.keys()
		for keep_key: Variant in planet.stock_keep:
			if not planet.stock_targets.has(keep_key):
				resources.append(keep_key)
		resources.sort()
		for raw: Variant in resources:
			var resource_id: String = str(raw)
			var stock: int = planet.get_stockpile(resource_id)
			var target: int = int(planet.stock_targets.get(resource_id, 0))
			var deficit: int = target - stock - _reserved(reservations, "in_transit_in", planet.id, resource_id)
			var surplus: int = stock - planet.get_commerce_floor(resource_id) - _reserved(reservations, "in_transit_out", planet.id, resource_id)
			if deficit > 0:
				requests.append({
					"planet": planet,
					"planet_id": planet.id,
					"resource_id": resource_id,
					"priority": int(planet.stock_priorities.get(resource_id, 1)),
					"deficit": deficit,
					"raw_deficit": target - stock,
				})
			elif surplus > 0:
				if not offers.has(resource_id):
					var new_list: Array[Dictionary] = []
					offers[resource_id] = new_list
				var list: Array[Dictionary] = offers[resource_id]
				list.append({"planet": planet, "planet_id": planet.id, "surplus": surplus})

	if requests.is_empty():
		_skip(state, fleet, SKIP_DEMAND, events)
		return
	requests.sort_custom(_request_before)

	var offered: bool = false
	var waiting_for_fuel: bool = false
	var insufficient_fuel: bool = false
	var sorted_resources: Dictionary = {}
	for request: Dictionary in requests:
		var resource_id: String = str(request["resource_id"])
		if not offers.has(resource_id):
			continue
		var list: Array[Dictionary] = offers[resource_id]
		if list.is_empty():
			continue
		offered = true
		if not sorted_resources.has(resource_id):
			list.sort_custom(_offer_before)
			sorted_resources[resource_id] = true
		var dest: Planet = request["planet"]
		for offer: Dictionary in list:
			var source: Planet = offer["planet"]
			if source.id == dest.id:
				continue
			var leg1: int = _hops(state, fleet.system_id, source.system_id, route_finder)
			if leg1 < 0:
				continue
			var leg2: int = _hops(state, source.system_id, dest.system_id, route_finder)
			if leg2 < 0:
				continue
			if _beyond_jump_limit(dest, resource_id, leg2):
				continue
			var amount: int = mini(free, mini(int(offer["surplus"]), int(request["deficit"])))
			if amount <= 0:
				continue
			var fuel_status: String = _job_fuel_status(state, fleet, source, leg1, leg2)
			if fuel_status == SKIP_REFUELING:
				waiting_for_fuel = true
				continue
			if fuel_status == SKIP_FUEL:
				insufficient_fuel = true
				continue
			var reason: String = "Took job: %d %s from %s -> %s (priority %d, deficit %d)" % [
				amount, resource_id, source.name, dest.name,
				int(request["priority"]), int(request["raw_deficit"]),
			]
			var cmd: Command = Command.haul_assign(
				state.tick + 1, 0, fleet.id, source.id, dest.id, resource_id, amount, reason
			)
			_enqueue(state, cmd)
			_add_reservation(reservations, cmd.payload, true)
			return
	if offered and (waiting_for_fuel or insufficient_fuel):
		if not _system_has_refuel_fuel(state, fleet.system_id) and _return_for_fuel(state, fleet, route_finder, planets):
			return
		_skip(state, fleet, SKIP_REFUELING if waiting_for_fuel else SKIP_FUEL, events)
		return
	_skip(state, fleet, SKIP_ROUTE if offered else SKIP_SURPLUS, events)


static func _system_has_refuel_fuel(state: WorldState, system_id: int) -> bool:
	if not state.systems.has(system_id):
		return false
	var system: StarSystem = state.systems[system_id] as StarSystem
	for planet_id: int in system.planet_ids:
		if state.planets.has(planet_id):
			var planet: Planet = state.planets[planet_id] as Planet
			if planet.owner_id == 1 and planet.system_id == system_id and planet.get_stockpile("fuel") > 0:
				return true
	return false


static func _job_fuel_status(state: WorldState, fleet: Fleet, source: Planet, leg1: int, leg2: int) -> String:
	var jumps_full: int = MovementSystem.fleet_max_jumps_when_full(state, fleet)
	if jumps_full == -1:
		return ""
	if leg1 > jumps_full or leg2 > jumps_full:
		return SKIP_FUEL
	var jumps_now: int = MovementSystem.fleet_max_jumps(state, fleet)
	var local_fuel: bool = _system_has_refuel_fuel(state, fleet.system_id)
	if jumps_now < leg1:
		return SKIP_REFUELING if local_fuel else SKIP_FUEL
	if _system_has_refuel_fuel(state, source.system_id):
		return ""
	if jumps_now >= leg1 + leg2:
		return ""
	if local_fuel and jumps_full >= leg1 + leg2:
		return SKIP_REFUELING
	return SKIP_FUEL


# planets contains only the engine's tracked owned planets.
static func _return_for_fuel(state: WorldState, fleet: Fleet, route_finder: Callable, planets: Array[Planet]) -> bool:
	var jumps_now: int = MovementSystem.fleet_max_jumps(state, fleet)
	if jumps_now <= 0:
		return false
	var best_system: int = -1
	var best_hops: int = jumps_now + 1
	var checked: Dictionary = {}
	for planet: Planet in planets:
		var system_id: int = planet.system_id
		if planet.owner_id != 1 or planet.get_stockpile("fuel") <= 0 or system_id == fleet.system_id:
			continue
		if checked.has(system_id):
			continue
		checked[system_id] = true
		var hops: int = _hops(state, fleet.system_id, system_id, route_finder)
		if hops <= 0 or hops > jumps_now:
			continue
		if hops < best_hops or (hops == best_hops and (best_system == -1 or system_id < best_system)):
			best_system = system_id
			best_hops = hops
	if best_system == -1:
		return false
	_enqueue(state, Command.move_fleet(state.tick + 1, 0, fleet.id, best_system))
	var system: StarSystem = state.systems[best_system] as StarSystem
	fleet.last_haul_decision = "Refueling: moving to %s for fuel" % system.name
	return true


func apply_command(
	state: WorldState,
	cmd: Command,
	route_finder: Callable,
	auto_hauler_fleet_ids: Dictionary
) -> SimEvent:
	if cmd.command_type == Command.TYPE_SET_STOCK_TARGET:
		return _apply_stock_target(state, cmd)
	if cmd.command_type == Command.TYPE_SET_REFUEL_RESERVE:
		return _apply_refuel_reserve(state, cmd)

	if not _is_int(cmd.payload.get("fleet_id", null)):
		return _reject(state, cmd, "Missing or invalid fleet id")
	var fleet_id: int = int(cmd.payload["fleet_id"])
	if not state.fleets.has(fleet_id):
		return _reject(state, cmd, "Fleet not found: %d" % fleet_id)
	var fleet: Fleet = state.fleets[fleet_id]

	if cmd.command_type == Command.TYPE_SET_AUTO_HAUL:
		var enabled_value: Variant = cmd.payload.get("enabled", null)
		if not (enabled_value is bool):
			return _reject(state, cmd, "Missing or invalid auto-haul setting")
		var enabled: bool = enabled_value
		if not enabled:
			fleet.haul_job = {}
			fleet.auto_haul = false
			fleet.last_haul_decision = "Manual control"
			auto_hauler_fleet_ids.erase(fleet.id)
		else:
			fleet.auto_haul = true
			auto_hauler_fleet_ids[fleet.id] = true
		return SimEvent.new(state.tick, SimEvent.TYPE_AUTO_HAUL_CHANGED, {
			"fleet_id": fleet.id, "enabled": enabled,
		})

	if not _is_int(cmd.payload.get("amount", null)) or not _is_resource(cmd.payload.get("resource_id", null)):
		return _reject(state, cmd, "Missing or invalid resource or amount")
	var amount: int = int(cmd.payload["amount"])
	var resource_id: String = str(cmd.payload["resource_id"])
	if amount <= 0:
		return _reject(state, cmd, "Haul amount must be positive")
	if not fleet.auto_haul:
		if cmd.command_type == Command.TYPE_HAUL_LOAD or cmd.command_type == Command.TYPE_HAUL_UNLOAD:
			return _apply_manual_transfer(state, cmd, fleet, resource_id, amount)
		return _reject(state, cmd, "Fleet is not enabled for auto-haul")

	if cmd.command_type == Command.TYPE_HAUL_ASSIGN:
		return _apply_assign(state, cmd, fleet, resource_id, amount, route_finder, auto_hauler_fleet_ids)
	return _apply_transfer(state, cmd, fleet, resource_id, amount, auto_hauler_fleet_ids)


func _apply_stock_target(state: WorldState, cmd: Command) -> SimEvent:
	if not _is_int(cmd.payload.get("planet_id", null)):
		return _reject(state, cmd, "Missing or invalid planet id")
	var planet: Planet = _owned(state, int(cmd.payload["planet_id"]))
	if planet == null:
		return _reject(state, cmd, "Planet is missing or not owned by the player")
	if not _is_resource(cmd.payload.get("resource_id", null)):
		return _reject(state, cmd, "Missing or invalid resource id")
	var resource_id: String = str(cmd.payload["resource_id"])
	if not _is_int(cmd.payload.get("target", null)):
		return _reject(state, cmd, "Missing or invalid stock target")
	var target: int = int(cmd.payload["target"])
	if target < 0:
		return _reject(state, cmd, "Stock target cannot be negative")
	if not _is_int(cmd.payload.get("priority", 1)):
		return _reject(state, cmd, "Invalid stock priority")
	var priority: int = int(cmd.payload.get("priority", 1))
	if priority < 0:
		return _reject(state, cmd, "Stock priority cannot be negative")
	var max_jumps_value: Variant = cmd.payload.get("max_jumps", -1)
	if not _is_int(max_jumps_value):
		return _reject(state, cmd, "Invalid max jump limit")
	var max_jumps: int = int(max_jumps_value)
	if max_jumps < 0:
		max_jumps = int(planet.stock_max_jumps.get(resource_id, 0))
	var keep_value: Variant = cmd.payload.get("keep", -1)
	if not _is_int(keep_value):
		return _reject(state, cmd, "Invalid keep level")
	var keep: int = int(keep_value)
	if keep < 0:
		keep = target
	if keep < target:
		return _reject(state, cmd, "Keep level cannot be lower than stock target")
	planet.stock_targets[resource_id] = target
	planet.stock_keep[resource_id] = keep
	planet.stock_priorities[resource_id] = priority
	planet.stock_max_jumps[resource_id] = max_jumps
	return SimEvent.new(state.tick, SimEvent.TYPE_STOCK_TARGET_SET, {
		"planet_id": planet.id,
		"resource_id": resource_id,
		"target": target,
		"keep": keep,
		"priority": priority,
		"max_jumps": max_jumps,
	})


func _apply_refuel_reserve(state: WorldState, cmd: Command) -> SimEvent:
	if not _is_int(cmd.payload.get("planet_id", null)):
		return _reject(state, cmd, "Missing or invalid planet id")
	var planet: Planet = _owned(state, int(cmd.payload["planet_id"]))
	if planet == null:
		return _reject(state, cmd, "Planet is missing or not owned by the player")
	if not _is_int(cmd.payload.get("amount", null)):
		return _reject(state, cmd, "Missing or invalid refuel reserve")
	var amount: int = int(cmd.payload["amount"])
	if amount < 0:
		return _reject(state, cmd, "Refuel reserve cannot be negative")
	planet.refuel_reserve = amount
	return SimEvent.new(state.tick, SimEvent.TYPE_REFUEL_RESERVE_SET, {
		"planet_id": planet.id,
		"amount": amount,
	})


func _apply_manual_transfer(state: WorldState, cmd: Command, fleet: Fleet, resource_id: String, amount: int) -> SimEvent:
	if not _is_int(cmd.payload.get("planet_id", null)):
		return _reject(state, cmd, "Missing or invalid planet id")
	var planet: Planet = _owned(state, int(cmd.payload["planet_id"]))
	if planet == null:
		return _reject(state, cmd, "Planet is missing or not owned by the player")
	if fleet.in_transit or fleet.system_id != planet.system_id:
		return _reject(state, cmd, "Fleet is not at %s" % planet.name)
	if cmd.command_type == Command.TYPE_HAUL_LOAD:
		if amount > fleet.get_cargo_capacity(state) - fleet.get_cargo_used():
			return _reject(state, cmd, "Load exceeds fleet cargo capacity")
		if planet.get_stockpile(resource_id) < amount or not planet.consume_stockpile(resource_id, amount):
			return _reject(state, cmd, "Insufficient %s at %s" % [resource_id, planet.name])
		fleet.cargo[resource_id] = int(fleet.cargo.get(resource_id, 0)) + amount
		fleet.last_haul_decision = "Manual load: %d %s at %s" % [amount, resource_id, planet.name]
		return SimEvent.new(state.tick, SimEvent.TYPE_HAUL_LOADED, {
			"fleet_id": fleet.id,
			"planet_id": planet.id,
			"resource_id": resource_id,
			"amount": amount,
		})
	var carried: int = int(fleet.cargo.get(resource_id, 0))
	if carried < amount:
		return _reject(state, cmd, "Fleet does not carry %d %s" % [amount, resource_id])
	planet.add_stockpile(resource_id, amount)
	var remaining: int = carried - amount
	if remaining > 0:
		fleet.cargo[resource_id] = remaining
	else:
		fleet.cargo.erase(resource_id)
	fleet.last_haul_decision = "Manual unload: %d %s to %s" % [amount, resource_id, planet.name]
	return SimEvent.new(state.tick, SimEvent.TYPE_HAUL_DELIVERED, {
		"fleet_id": fleet.id,
		"planet_id": planet.id,
		"source_planet_id": -1,
		"resource_id": resource_id,
		"amount": amount,
	})


func _apply_assign(
	state: WorldState,
	cmd: Command,
	fleet: Fleet,
	resource_id: String,
	amount: int,
	route_finder: Callable,
	auto_hauler_fleet_ids: Dictionary
) -> SimEvent:
	if not fleet.haul_job.is_empty() or fleet.get_cargo_used() > 0:
		return _reject(state, cmd, "Fleet already has a haul job or cargo")
	if fleet.in_transit:
		return _reject(state, cmd, "Fleet is in transit")
	if not _is_int(cmd.payload.get("source_planet_id", null)) or not _is_int(cmd.payload.get("dest_planet_id", null)):
		return _reject(state, cmd, "Missing or invalid source or destination planet")
	var source: Planet = _owned(state, int(cmd.payload["source_planet_id"]))
	var dest: Planet = _owned(state, int(cmd.payload["dest_planet_id"]))
	if source == null or dest == null:
		return _reject(state, cmd, "Source and destination must be owned planets")
	if source.id == dest.id:
		return _reject(state, cmd, "Source and destination must be different planets")
	if amount > fleet.get_cargo_capacity(state) - fleet.get_cargo_used():
		return _reject(state, cmd, "Haul amount exceeds fleet cargo capacity")
	if not source.has_stock_policy(resource_id) or not dest.has_stock_policy(resource_id):
		return _reject(state, cmd, "Source and destination need stock targets for %s" % resource_id)

	var reservations: Dictionary = _reservations(state, auto_hauler_fleet_ids, fleet.id)
	var surplus: int = source.get_stockpile(resource_id) - source.get_commerce_floor(resource_id)
	surplus -= _reserved(reservations, "in_transit_out", source.id, resource_id)
	var deficit: int = int(dest.stock_targets.get(resource_id, 0)) - dest.get_stockpile(resource_id)
	deficit -= _reserved(reservations, "in_transit_in", dest.id, resource_id)
	if amount > surplus:
		return _reject(state, cmd, "Insufficient unreserved surplus at %s" % source.name)
	if amount > deficit:
		return _reject(state, cmd, "Haul amount exceeds unmet demand at %s" % dest.name)
	var limit_hops: int = _hops(state, source.system_id, dest.system_id, route_finder)
	if limit_hops >= 0 and _beyond_jump_limit(dest, resource_id, limit_hops):
		return _reject(state, cmd, "Supply route of %d hops exceeds the %d-hop limit at %s" % [
			limit_hops, int(dest.stock_max_jumps.get(resource_id, 0)), dest.name,
		])
	if (
		not _reachable(state, fleet.system_id, source.system_id, route_finder)
		or not _reachable(state, source.system_id, dest.system_id, route_finder)
	):
		return _reject(state, cmd, "No reachable route for haul job")
	var fuel_status: String = _job_fuel_status(
		state,
		fleet,
		source,
		_hops(state, fleet.system_id, source.system_id, route_finder),
		_hops(state, source.system_id, dest.system_id, route_finder)
	)
	if not fuel_status.is_empty():
		return _reject(state, cmd, fuel_status)

	var reason: String = str(cmd.payload.get("reason", ""))
	if reason.is_empty():
		reason = "Took job: %d %s from %s -> %s (priority %d, deficit %d)" % [
			amount, resource_id, source.name, dest.name,
			int(dest.stock_priorities.get(resource_id, 1)),
			int(dest.stock_targets[resource_id]) - dest.get_stockpile(resource_id),
		]
	fleet.haul_job = {
		"resource_id": resource_id,
		"amount": amount,
		"source_planet_id": source.id,
		"dest_planet_id": dest.id,
		"phase": PHASE_PICKUP,
	}
	fleet.last_haul_decision = reason
	return SimEvent.new(state.tick, SimEvent.TYPE_HAUL_ASSIGNED, {
		"fleet_id": fleet.id,
		"source_planet_id": source.id,
		"dest_planet_id": dest.id,
		"resource_id": resource_id,
		"amount": amount,
		"reason": reason,
	})


func _apply_transfer(
	state: WorldState,
	cmd: Command,
	fleet: Fleet,
	resource_id: String,
	amount: int,
	auto_hauler_fleet_ids: Dictionary
) -> SimEvent:
	var loading: bool = cmd.command_type == Command.TYPE_HAUL_LOAD
	if not _is_int(cmd.payload.get("planet_id", null)):
		return _reject(state, cmd, "Missing or invalid planet id")
	var planet: Planet = _owned(state, int(cmd.payload["planet_id"]))
	if planet == null:
		return _reject(state, cmd, "Planet is missing or not owned by the player")
	if fleet.haul_job.is_empty():
		return _reject(state, cmd, "Fleet has no haul job")
	var job: Dictionary = fleet.haul_job
	var expected_phase: String = PHASE_PICKUP if loading else PHASE_DROPOFF
	var expected_planet: int = int(job["source_planet_id"] if loading else job["dest_planet_id"])
	if str(job["phase"]) != expected_phase or expected_planet != planet.id or str(job["resource_id"]) != resource_id:
		return _reject(state, cmd, "Transfer does not match the active haul job")
	if fleet.in_transit or fleet.system_id != planet.system_id:
		return _reject(state, cmd, "Fleet is not at %s" % planet.name)

	if loading:
		if amount > int(job["amount"]):
			return _reject(state, cmd, "Load exceeds assigned haul amount")
		if amount > fleet.get_cargo_capacity(state) - fleet.get_cargo_used():
			return _reject(state, cmd, "Load exceeds fleet cargo capacity")
		if not planet.has_stock_policy(resource_id):
			return _reject(state, cmd, "Source has no stock target for %s" % resource_id)
		var reservations: Dictionary = _reservations(state, auto_hauler_fleet_ids, fleet.id)
		var available: int = planet.get_stockpile(resource_id) - planet.get_commerce_floor(resource_id)
		available -= _reserved(reservations, "in_transit_out", planet.id, resource_id)
		if available < amount or not planet.consume_stockpile(resource_id, amount):
			return _reject(state, cmd, "Insufficient unreserved surplus at %s" % planet.name)
		fleet.cargo[resource_id] = int(fleet.cargo.get(resource_id, 0)) + amount
		fleet.haul_job["amount"] = amount
		fleet.haul_job["phase"] = PHASE_DROPOFF
		var dest_name: String = "planet %d" % int(job["dest_planet_id"])
		if state.planets.has(int(job["dest_planet_id"])):
			dest_name = (state.planets[int(job["dest_planet_id"])] as Planet).name
		fleet.last_haul_decision = "Loaded: %d %s at %s for delivery to %s" % [
			amount, resource_id, planet.name, dest_name,
		]
		return SimEvent.new(state.tick, SimEvent.TYPE_HAUL_LOADED, {
			"fleet_id": fleet.id,
			"planet_id": planet.id,
			"resource_id": resource_id,
			"amount": amount,
		})

	if amount != int(job["amount"]) or int(fleet.cargo.get(resource_id, 0)) < amount:
		return _reject(state, cmd, "Unload must deliver the full cargo assigned to this job")
	planet.add_stockpile(resource_id, amount)
	var remaining: int = int(fleet.cargo[resource_id]) - amount
	if remaining > 0:
		fleet.cargo[resource_id] = remaining
	else:
		fleet.cargo.erase(resource_id)
	var source_id: int = int(job["source_planet_id"])
	fleet.haul_job = {}
	fleet.last_haul_decision = "Delivered: %d %s to %s" % [amount, resource_id, planet.name]
	return SimEvent.new(state.tick, SimEvent.TYPE_HAUL_DELIVERED, {
		"fleet_id": fleet.id,
		"planet_id": planet.id,
		"source_planet_id": source_id,
		"resource_id": resource_id,
		"amount": amount,
	})


static func _reservations(state: WorldState, auto_hauler_fleet_ids: Dictionary, exclude_fleet: int) -> Dictionary:
	var reservations: Dictionary = {"in_transit_in": {}, "in_transit_out": {}}
	var ids: Array = auto_hauler_fleet_ids.keys()
	ids.sort()
	for key: Variant in ids:
		var id: int = int(key)
		if id == exclude_fleet or not state.fleets.has(id):
			continue
		var fleet: Fleet = state.fleets[id]
		if not fleet.haul_job.is_empty():
			_add_reservation(reservations, fleet.haul_job, str(fleet.haul_job["phase"]) == PHASE_PICKUP)
	# Queued assignments reserve goods before the next command phase applies them.
	for cmd: Command in state.command_queue:
		if cmd.command_type != Command.TYPE_HAUL_ASSIGN:
			continue
		if not _valid_assignment_payload(cmd.payload):
			continue
		var id: int = int(cmd.payload["fleet_id"])
		if id == exclude_fleet or not state.fleets.has(id):
			continue
		var fleet: Fleet = state.fleets[id]
		if fleet.auto_haul and fleet.haul_job.is_empty():
			_add_reservation(reservations, cmd.payload, true)
	return reservations


static func _valid_assignment_payload(payload: Dictionary) -> bool:
	for key: String in ["fleet_id", "source_planet_id", "dest_planet_id", "amount"]:
		if not _is_int(payload.get(key, null)):
			return false
	return _is_resource(payload.get("resource_id", null)) and int(payload["amount"]) > 0


static func _add_reservation(reservations: Dictionary, job: Dictionary, reserve_source: bool) -> void:
	var resource_id: String = str(job["resource_id"])
	var amount: int = int(job["amount"])
	_increment(reservations["in_transit_in"] as Dictionary, int(job["dest_planet_id"]), resource_id, amount)
	if reserve_source:
		_increment(reservations["in_transit_out"] as Dictionary, int(job["source_planet_id"]), resource_id, amount)


static func _increment(index: Dictionary, planet_id: int, resource_id: String, amount: int) -> void:
	if not index.has(planet_id):
		index[planet_id] = {}
	var resources: Dictionary = index[planet_id]
	resources[resource_id] = int(resources.get(resource_id, 0)) + amount


static func _reserved(reservations: Dictionary, direction: String, planet_id: int, resource_id: String) -> int:
	var index: Dictionary = reservations[direction]
	if not index.has(planet_id):
		return 0
	var resources: Dictionary = index[planet_id]
	return int(resources.get(resource_id, 0))


static func _request_before(a: Dictionary, b: Dictionary) -> bool:
	if int(a["priority"]) != int(b["priority"]):
		return int(a["priority"]) > int(b["priority"])
	if int(a["deficit"]) != int(b["deficit"]):
		return int(a["deficit"]) > int(b["deficit"])
	if int(a["planet_id"]) != int(b["planet_id"]):
		return int(a["planet_id"]) < int(b["planet_id"])
	return str(a["resource_id"]) < str(b["resource_id"])


static func _offer_before(a: Dictionary, b: Dictionary) -> bool:
	if int(a["surplus"]) != int(b["surplus"]):
		return int(a["surplus"]) > int(b["surplus"])
	return int(a["planet_id"]) < int(b["planet_id"])


static func _reachable(state: WorldState, origin: int, destination: int, route_finder: Callable) -> bool:
	return _hops(state, origin, destination, route_finder) >= 0


static func _beyond_jump_limit(dest: Planet, resource_id: String, leg2_hops: int) -> bool:
	var limit: int = int(dest.stock_max_jumps.get(resource_id, 0))
	return limit > 0 and leg2_hops > limit


## Read-only logistics overview: shortages with a starvation reason, active
## assignments, and auto-hauler health. Never mutates state.
func build_status_board(
	state: WorldState,
	route_finder: Callable,
	owned_planet_ids: Dictionary,
	auto_hauler_fleet_ids: Dictionary
) -> Dictionary:
	var shortages: Array[Dictionary] = []
	var assignments: Array[Dictionary] = []
	var haulers: Array[Dictionary] = []
	var board: Dictionary = {"shortages": shortages, "assignments": assignments, "haulers": haulers}
	if state == null:
		return board

	var planets: Array[Planet] = []
	var owned_ids: Array = owned_planet_ids.keys()
	owned_ids.sort()
	for key: Variant in owned_ids:
		if state.planets.has(int(key)) and (state.planets[int(key)] as Planet).owner_id == 1:
			planets.append(state.planets[int(key)] as Planet)

	var reservations: Dictionary = _reservations(state, auto_hauler_fleet_ids, -1)
	var offers: Dictionary = {}
	for planet: Planet in planets:
		var resources: Array = planet.stock_targets.keys()
		for keep_key: Variant in planet.stock_keep:
			if not planet.stock_targets.has(keep_key):
				resources.append(keep_key)
		resources.sort()
		for raw: Variant in resources:
			var resource_id: String = str(raw)
			var surplus: int = planet.get_stockpile(resource_id) - planet.get_commerce_floor(resource_id)
			surplus -= _reserved(reservations, "in_transit_out", planet.id, resource_id)
			if surplus > 0:
				if not offers.has(resource_id):
					var fresh: Array[Planet] = []
					offers[resource_id] = fresh
				var list: Array[Planet] = offers[resource_id]
				list.append(planet)

	var hauler_fleets: Array[Fleet] = []
	var hauler_ids: Array = auto_hauler_fleet_ids.keys()
	hauler_ids.sort()
	for key: Variant in hauler_ids:
		if state.fleets.has(int(key)) and (state.fleets[int(key)] as Fleet).auto_haul:
			hauler_fleets.append(state.fleets[int(key)] as Fleet)

	for dest: Planet in planets:
		var targets: Array = dest.stock_targets.keys()
		targets.sort()
		for raw: Variant in targets:
			var resource_id: String = str(raw)
			var stock: int = dest.get_stockpile(resource_id)
			var target: int = int(dest.stock_targets[resource_id])
			if stock >= target:
				continue
			var inbound: int = _reserved(reservations, "in_transit_in", dest.id, resource_id)
			var unmet: int = target - stock - inbound
			var max_jumps: int = int(dest.stock_max_jumps.get(resource_id, 0))
			var reason: String = _starvation_reason(
				state, route_finder, dest, resource_id, unmet, max_jumps, offers, hauler_fleets
			)
			shortages.append({
				"planet_id": dest.id,
				"planet_name": dest.name,
				"system_id": dest.system_id,
				"resource_id": resource_id,
				"stock": stock,
				"target": target,
				"priority": int(dest.stock_priorities.get(resource_id, 1)),
				"max_jumps": max_jumps,
				"in_transit_in": inbound,
				"unmet_deficit": unmet,
				"starvation_reason": reason,
			})

	var fleet_ids: Array = state.fleets.keys()
	fleet_ids.sort()
	for key: Variant in fleet_ids:
		var fleet: Fleet = state.fleets[key] as Fleet
		if fleet.haul_job.is_empty():
			continue
		assignments.append({
			"fleet_id": fleet.id,
			"fleet_name": fleet.name,
			"resource_id": str(fleet.haul_job.get("resource_id", "")),
			"amount": int(fleet.haul_job.get("amount", 0)),
			"source_planet_id": int(fleet.haul_job.get("source_planet_id", -1)),
			"dest_planet_id": int(fleet.haul_job.get("dest_planet_id", -1)),
			"phase": str(fleet.haul_job.get("phase", "")),
		})

	for fleet: Fleet in hauler_fleets:
		var status: String = "idle"
		if not fleet.stuck_reason.is_empty():
			status = "stuck"
		elif fleet.in_transit or not fleet.haul_job.is_empty():
			status = "active"
		haulers.append({
			"fleet_id": fleet.id,
			"fleet_name": fleet.name,
			"system_id": fleet.system_id,
			"status": status,
			"idle_ticks": fleet.idle_ticks,
			"last_decision": fleet.last_haul_decision,
			"stuck_reason": fleet.stuck_reason,
		})
	return board


static func _starvation_reason(
	state: WorldState,
	route_finder: Callable,
	dest: Planet,
	resource_id: String,
	unmet: int,
	max_jumps: int,
	offers: Dictionary,
	hauler_fleets: Array[Fleet]
) -> String:
	if unmet <= 0:
		return "Covered by in-transit haulers"
	var sources: Array[Planet] = []
	if offers.has(resource_id):
		for source: Planet in offers[resource_id]:
			if source.id != dest.id:
				sources.append(source)
	if sources.is_empty():
		return "No surplus offered anywhere"
	var within_limit: Array[Planet] = []
	for source: Planet in sources:
		var leg2: int = _hops(state, source.system_id, dest.system_id, route_finder)
		if max_jumps > 0 and leg2 > max_jumps:
			continue
		within_limit.append(source)
	if within_limit.is_empty():
		return "Surplus exceeds max jump limit (%d hops)" % max_jumps
	var reachable: Array[Planet] = []
	for source: Planet in within_limit:
		if _hops(state, source.system_id, dest.system_id, route_finder) >= 0:
			reachable.append(source)
	if reachable.is_empty():
		return "No reachable route from surplus planets"
	if hauler_fleets.is_empty():
		return "No auto-haulers available"
	for fleet: Fleet in hauler_fleets:
		var full_range: int = MovementSystem.fleet_max_jumps_when_full(state, fleet)
		for source: Planet in reachable:
			var leg2: int = _hops(state, source.system_id, dest.system_id, route_finder)
			var leg1: int = _hops(state, fleet.system_id, source.system_id, route_finder)
			if leg1 < 0:
				continue
			# Use the same fuel check the hauler uses when it picks a job, so one
			# condition gets one label.
			if _job_fuel_status(state, fleet, source, leg1, leg2) != SKIP_FUEL:
				return "Waiting for auto-haulers (busy or refuelling)"
	return "Auto-haulers lack fuel range"


static func _hops(state: WorldState, origin: int, destination: int, route_finder: Callable) -> int:
	if not state.systems.has(origin) or not state.systems.has(destination):
		return -1
	if origin == destination:
		return 0
	var route: Array[Dictionary] = []
	if route_finder.is_valid():
		route = route_finder.call(origin, destination)
	else:
		route = Pathfinder.find_route(state, origin, destination)
	if route.is_empty():
		return -1
	return route.size()


static func _enqueue(state: WorldState, cmd: Command) -> void:
	cmd.sequence_number = state.next_sequence_number
	state.next_sequence_number += 1
	state.command_queue.append(cmd)


static func _skip(state: WorldState, fleet: Fleet, reason: String, events: Array[SimEvent]) -> void:
	if fleet.last_haul_decision == reason:
		return
	fleet.last_haul_decision = reason
	events.append(SimEvent.new(state.tick, SimEvent.TYPE_HAUL_SKIPPED, {
		"fleet_id": fleet.id,
		"reason": reason,
	}))


static func _owned(state: WorldState, planet_id: int) -> Planet:
	if not state.planets.has(planet_id):
		return null
	var planet: Planet = state.planets[planet_id]
	return planet if planet.owner_id == 1 else null


static func _is_int(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var number: float = value
		return is_finite(number) and number == floor(number)
	return false


static func _is_resource(value: Variant) -> bool:
	if value is String or value is StringName:
		return not str(value).is_empty()
	return false


static func _reject(state: WorldState, cmd: Command, reason: String) -> SimEvent:
	var data: Dictionary = {"reason": reason, "command_type": cmd.command_type}
	if _is_int(cmd.payload.get("fleet_id", null)):
		data["fleet_id"] = int(cmd.payload["fleet_id"])
	return SimEvent.new(state.tick, SimEvent.TYPE_ORDER_REJECTED, data)


func to_dict() -> Dictionary:
	# Reservations are derived from fleet jobs and the command queue.
	return {}
