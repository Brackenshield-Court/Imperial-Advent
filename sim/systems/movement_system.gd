class_name MovementSystem
extends RefCounted


static func apply_command(state: WorldState, cmd: Command) -> SimEvent:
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
	if fleet.in_transit:
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "Fleet is already in transit",
				"fleet_id": fleet_id,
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

	var lane_found: Lane = null
	var lane_keys: Array = state.lanes.keys()
	lane_keys.sort()
	for lane_key: Variant in lane_keys:
		var candidate: Lane = state.lanes[lane_key]
		if candidate.connects(fleet.system_id, destination_system_id):
			lane_found = candidate
			break

	if lane_found == null:
		return SimEvent.new(
			state.tick,
			SimEvent.TYPE_ORDER_REJECTED,
			{
				"reason": "No direct lane from system %d to system %d" % [fleet.system_id, destination_system_id],
				"fleet_id": fleet_id,
				"from_system_id": fleet.system_id,
				"destination_system_id": destination_system_id,
			}
		)

	fleet.in_transit = true
	fleet.destination_system_id = destination_system_id
	fleet.lane_id = lane_found.id
	fleet.arrival_tick = state.tick + lane_found.travel_ticks

	return SimEvent.new(
		state.tick,
		SimEvent.TYPE_FLEET_DEPARTED,
		{
			"fleet_id": fleet.id,
			"from_system_id": fleet.system_id,
			"to_system_id": destination_system_id,
			"lane_id": lane_found.id,
			"arrival_tick": fleet.arrival_tick,
		}
	)


static func step(state: WorldState) -> Array[SimEvent]:
	var events: Array[SimEvent] = []
	var fleet_keys: Array = state.fleets.keys()
	fleet_keys.sort()

	for fleet_key: Variant in fleet_keys:
		var fleet: Fleet = state.fleets[fleet_key]
		if fleet.in_transit and fleet.arrival_tick == state.tick:
			var from_system_id: int = fleet.system_id
			fleet.system_id = fleet.destination_system_id
			fleet.in_transit = false
			fleet.destination_system_id = -1
			fleet.lane_id = -1
			fleet.arrival_tick = -1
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

	return events
