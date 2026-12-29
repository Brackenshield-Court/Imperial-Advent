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
	active_fleet_ids: Dictionary = {}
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

	var route_copy: Array[Dictionary] = Pathfinder.copy_route(route)
	var first_hop: Dictionary = route_copy.pop_front()
	fleet.in_transit = true
	fleet.destination_system_id = int(first_hop["to_system_id"])
	fleet.lane_id = int(first_hop["lane_id"])
	fleet.arrival_tick = state.tick + int(first_hop["travel_ticks"])
	fleet.final_destination_system_id = destination_system_id
	fleet.remaining_route = route_copy
	active_fleet_ids[fleet.id] = true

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


static func step(state: WorldState, active_fleet_ids: Dictionary = {}) -> Array[SimEvent]:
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
			continue
		if fleet.arrival_tick == state.tick:
			var from_system_id: int = fleet.system_id
			fleet.system_id = fleet.destination_system_id
			if fleet.remaining_route.is_empty():
				fleet.clear_route()
				active_fleet_ids.erase(fleet_id)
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
				var next_hop: Dictionary = fleet.remaining_route.pop_front()
				fleet.destination_system_id = int(next_hop["to_system_id"])
				fleet.lane_id = int(next_hop["lane_id"])
				fleet.arrival_tick = state.tick + int(next_hop["travel_ticks"])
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
