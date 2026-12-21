class_name SimulationEngine
extends RefCounted

var state: WorldState


func _init(p_state: WorldState) -> void:
	state = p_state


func enqueue_move_fleet(p_target_tick: int, p_fleet_id: int, p_destination_system_id: int) -> Command:
	var seq: int = state.next_sequence_number
	state.next_sequence_number += 1
	var cmd: Command = Command.move_fleet(p_target_tick, seq, p_fleet_id, p_destination_system_id)
	state.command_queue.append(cmd)
	return cmd


func enqueue_command(p_command: Command) -> void:
	if p_command.sequence_number <= 0:
		p_command.sequence_number = state.next_sequence_number
		state.next_sequence_number += 1
	state.command_queue.append(p_command)


func step() -> Array[SimEvent]:
	var tick_events: Array[SimEvent] = []

	# Phase 1: Command application in (target_tick, sequence_number) order
	var due_commands: Array[Command] = []
	var remaining_commands: Array[Command] = []
	for cmd: Command in state.command_queue:
		if cmd.target_tick <= state.tick:
			due_commands.append(cmd)
		else:
			remaining_commands.append(cmd)
	state.command_queue = remaining_commands

	due_commands.sort_custom(
		func(a: Command, b: Command) -> bool:
			if a.target_tick != b.target_tick:
				return a.target_tick < b.target_tick
			return a.sequence_number < b.sequence_number
	)

	for cmd: Command in due_commands:
		var cmd_event: SimEvent = MovementSystem.apply_command(state, cmd)
		tick_events.append(cmd_event)

	# Phase 2: Movement resolution
	var movement_events: Array[SimEvent] = MovementSystem.step(state)
	for ev: SimEvent in movement_events:
		tick_events.append(ev)

	# Phase 3: Heartbeat RNG draw
	HeartbeatSystem.step(state)

	# Phase 4: Record events and advance tick
	for ev: SimEvent in tick_events:
		state.event_log.append(ev)

	state.tick += 1
	return tick_events
