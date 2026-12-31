class_name MovementSystem
extends RefCounted


static func _resolve_route(
	state: WorldState,
	origin_id: int,
	destination_id: int,
	route_finder: Callable
) -> Array[Dictionary]:
	if route_finder.is_valid():
		return route_finder.call(origin_id, destination_id)
	return Pathfinder.find_route(state, origin_id, destination_id)


static func apply_command(
	state: WorldState,
	cmd: Command,
	route_finder: Callable = Callable(),
	active_fleet_ids: Dictionary = {},
	idle_fleet_ids: Dictionary = {}
) -> SimEvent:
	if cmd.command_type != Command.TYPE_MOVE_FLEET:
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Unknown command type: %s" % cmd.command_type,
				"command_type": cmd.command_type,
			}
		)

	var fleet_id: int = int(cmd.payload.get("fleet_id", -1))
	if not cmd.payload.has("destination_system_id"):
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Missing destination system",
				"fleet_id": fleet_id,
			}
		)

	var destination_system_id: int = int(cmd.payload.get("destination_system_id", -1))

	if not state.fleets.has(fleet_id):
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Fleet not found",
				"fleet_id": fleet_id,
				"destination_system_id": destination_system_id,
			}
		)

	if not state.systems.has(destination_system_id):
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Destination system not found",
				"fleet_id": fleet_id,
				"destination_system_id": destination_system_id,
			}
		)

	var fleet: Fleet = state.fleets[fleet_id]
	if not state.systems.has(fleet.system_id):
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Fleet current system not found",
				"fleet_id": fleet_id,
				"from_system_id": fleet.system_id,
				"destination_system_id": destination_system_id,
			}
		)

	if fleet.in_transit:
		var jump_end_id: int = fleet.destination_system_id
		if not state.systems.has(jump_end_id):
			return SimEvent.new(
				state.tick,
				SimEvent.TYPE_ORDER_REJECTED,
				{
					"reason": "Current jump destination system not found",
					"fleet_id": fleet_id,
					"destination_system_id": destination_system_id,
				}
			)
		if destination_system_id == jump_end_id:
			fleet.final_destination_system_id = destination_system_id
			fleet.remaining_route = []
			return SimEvent.new(
				state.tick,
				SimEvent.TYPE_FLEET_REDIRECTED,
				{
					"fleet_id": fleet.id,
					"after_system_id": jump_end_id,
					"destination_system_id": destination_system_id,
				}
			)

		var reroute: Array[Dictionary] = _resolve_route(state, jump_end_id, destination_system_id, route_finder)
		if reroute.is_empty():
			return SimEvent.new(
				state.tick,
				SimEvent.TYPE_ORDER_REJECTED,
				{
					"reason": "Destination system %d is unreachable from system %d" % [destination_system_id, jump_end_id],
					"fleet_id": fleet_id,
					"from_system_id": jump_end_id,
					"destination_system_id": destination_system_id,
				}
			)

		var fuel_error: SimEvent = _check_fuel(state, fleet, reroute.size(), destination_system_id)
		if fuel_error != null:
			return fuel_error

		fleet.final_destination_system_id = destination_system_id
		fleet.remaining_route = Pathfinder.copy_route(reroute)
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_FLEET_REDIRECTED,
			{
				"fleet_id": fleet.id,
				"after_system_id": jump_end_id,
				"destination_system_id": destination_system_id,
			}
		)

	if fleet.system_id == destination_system_id:
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Fleet is already in destination system",
				"fleet_id": fleet_id,
				"destination_system_id": destination_system_id,
			}
		)

	var route: Array[Dictionary] = _resolve_route(state, fleet.system_id, destination_system_id, route_finder)
	if route.is_empty():
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Destination system %d is unreachable from system %d" % [destination_system_id, fleet.system_id],
				"fleet_id": fleet_id,
				"from_system_id": fleet.system_id,
				"destination_system_id": destination_system_id,
			}
		)

	var fuel_error: SimEvent = _check_fuel(state, fleet, route.size(), destination_system_id)
	if fuel_error != null:
		return fuel_error

	var route_copy: Array[Dictionary] = Pathfinder.copy_route(route)
	_start_next_hop(state, fleet, route_copy)
	fleet.final_destination_system_id = destination_system_id
	fleet.remaining_route = route_copy
	active_fleet_ids[fleet.id] = true
	idle_fleet_ids.erase(fleet.id)

	return SimEvent.new(
		state.tick,
		SimEvent.TYPE_FLEET_DEPARTED,
		{
			"fleet_id": fleet.id,
			"from_system_id": fleet.system_id,
			"to_system_id": fleet.destination_system_id,
			"lane_id": fleet.lane_id,
			"arrival_tick": fleet.arrival_tick,
		}
	)


static func step(
	state: WorldState,
	active_fleet_ids: Dictionary = {},
	idle_fleet_ids: Dictionary = {}
) -> Array[SimEvent]:
	var events: Array[SimEvent] = []
	var fleet_keys: Array = active_fleet_ids.keys()
	fleet_keys.sort()

	for fleet_key: Variant in fleet_keys:
		var fleet_id: int = int(fleet_key)
		if not state.fleets.has(fleet_id):
			active_fleet_ids.erase(fleet_id)
			continue
		var fleet: Fleet = state.fleets[fleet_id]
		if not fleet.in_transit:
			active_fleet_ids.erase(fleet_id)
			idle_fleet_ids[fleet_id] = true
			continue
		if fleet.arrival_tick == state.tick:
			var from_system_id: int = fleet.system_id
			fleet.system_id = fleet.destination_system_id
			if fleet.remaining_route.is_empty():
				fleet.clear_route()
				active_fleet_ids.erase(fleet_id)
				idle_fleet_ids[fleet_id] = true
				events.append(
					SimEvent.new(
						state.tick,
						SimEvent.TYPE_FLEET_ARRIVED,
						{
							"fleet_id": fleet.id,
							"from_system_id": from_system_id,
							"system_id": fleet.system_id,
						}
					)
				)
			else:
				_start_next_hop(state, fleet, fleet.remaining_route)
				events.append(
					SimEvent.new(
						state.tick,
						SimEvent.TYPE_FLEET_PASSED_THROUGH,
						{
							"fleet_id": fleet.id,
							"system_id": fleet.system_id,
							"next_system_id": fleet.destination_system_id,
							"lane_id": fleet.lane_id,
							"arrival_tick": fleet.arrival_tick,
						}
					)
				)

	return events


static func _start_next_hop(state: WorldState, fleet: Fleet, route: Array[Dictionary]) -> void:
	var hop: Dictionary = route.pop_front()
	fleet.in_transit = true
	fleet.destination_system_id = int(hop["to_system_id"])
	fleet.lane_id = int(hop["lane_id"])
	fleet.arrival_tick = state.tick + int(hop["travel_ticks"])
	for ship_id: int in fleet.ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id] as Ship
		if not state.ship_designs.has(ship.design_id):
			continue
		var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
		if design.fuel_burn_per_jump > 0:
			ship.fuel = maxi(0, ship.fuel - design.fuel_burn_per_jump)


static func _check_fuel(state: WorldState, fleet: Fleet, hops: int, destination_system_id: int) -> SimEvent:
	var limiting: Ship = null
	var limiting_required: int = 0
	var limiting_range: int = 0
	for ship_id: int in fleet.ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id] as Ship
		if not state.ship_designs.has(ship.design_id):
			continue
		var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
		if design.fuel_burn_per_jump <= 0:
			continue
		var required: int = hops * design.fuel_burn_per_jump
		if ship.fuel < required:
			var available_range: int = maxi(0, ship.fuel) / design.fuel_burn_per_jump
			if limiting == null or available_range < limiting_range:
				limiting = ship
				limiting_required = required
				limiting_range = available_range
	if limiting == null:
		return null
	return SimEvent.new(state.tick, SimEvent.TYPE_ORDER_REJECTED, {
		"reason": "Insufficient fuel: %s has %d fuel, needs %d for %d jumps" % [
			limiting.name, limiting.fuel, limiting_required, hops
		],
		"command_type": Command.TYPE_MOVE_FLEET,
		"fleet_id": fleet.id,
		"ship_id": limiting.id,
		"fuel": limiting.fuel,
		"required_fuel": limiting_required,
		"hops": hops,
		"destination_system_id": destination_system_id,
	})


static func fleet_max_jumps(state: WorldState, fleet: Fleet) -> int:
	var result: int = -1
	if state == null or fleet == null:
		return result
	for ship_id: int in fleet.ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id] as Ship
		if not state.ship_designs.has(ship.design_id):
			continue
		var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
		if design.fuel_burn_per_jump <= 0:
			continue
		var jumps: int = int(maxi(0, ship.fuel) / design.fuel_burn_per_jump)
		result = jumps if result == -1 else mini(result, jumps)
	return result


static func fleet_max_jumps_when_full(state: WorldState, fleet: Fleet) -> int:
	var result: int = -1
	if state == null or fleet == null:
		return result
	for ship_id: int in fleet.ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id] as Ship
		if not state.ship_designs.has(ship.design_id):
			continue
		var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
		if design.fuel_burn_per_jump <= 0:
			continue
		var jumps: int = int(maxi(0, design.fuel_capacity) / design.fuel_burn_per_jump)
		result = jumps if result == -1 else mini(result, jumps)
	return result
