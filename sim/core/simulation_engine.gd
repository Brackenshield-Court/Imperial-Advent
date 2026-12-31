class_name SimulationEngine
extends RefCounted

var state: WorldState
var _route_cache: Dictionary = {}
var _active_fleet_ids: Dictionary = {}
var _idle_fleet_ids: Dictionary = {}
var _active_planet_ids: Dictionary = {}
var _economy: EconomySystem = EconomySystem.new()
var _owned_planet_ids: Dictionary = {}
var _auto_hauler_fleet_ids: Dictionary = {}
var _hauling: HaulingSystem = HaulingSystem.new()
var _surveying_fleet_ids: Dictionary = {}
var _exploration: ExplorationSystem = ExplorationSystem.new()
var _auto_reinforce_fleet_ids: Dictionary = {}
var _reinforcing_fleet_ids: Dictionary = {}
var _reinforcement: ReinforcementSystem = ReinforcementSystem.new()


func _init(p_state: WorldState) -> void:
	set_state(p_state)


func set_state(p_state: WorldState) -> void:
	state = p_state
	if state != null:
		state.sync_ship_ids()
		var planet_ids: Array = state.planets.keys()
		planet_ids.sort()
		for key: Variant in planet_ids:
			state.sync_planet_ship_construction_ids(state.planets[key] as Planet)
	clear_route_cache()
	_rebuild_active_fleets()
	_rebuild_active_planets()
	_rebuild_hauling_indexes()
	_rebuild_surveying_fleets()
	_rebuild_reinforcement_indexes()


func _rebuild_surveying_fleets() -> void:
	_surveying_fleet_ids.clear()
	if state == null:
		return
	var fleet_ids: Array = state.fleets.keys()
	fleet_ids.sort()
	for key: Variant in fleet_ids:
		var fleet: Fleet = state.fleets[key] as Fleet
		if fleet.survey_ticks_remaining > 0 and not fleet.in_transit:
			_surveying_fleet_ids[fleet.id] = true


func _rebuild_reinforcement_indexes() -> void:
	_auto_reinforce_fleet_ids.clear()
	_reinforcing_fleet_ids.clear()
	if state == null:
		return
	var fleet_ids: Array = state.fleets.keys()
	fleet_ids.sort()
	for key: Variant in fleet_ids:
		var fleet: Fleet = state.fleets[key] as Fleet
		if fleet.auto_reinforce:
			_auto_reinforce_fleet_ids[fleet.id] = true
		if fleet.reinforce_target_fleet_id > 0:
			_reinforcing_fleet_ids[fleet.id] = true


func clear_route_cache() -> void:
	_route_cache.clear()


func _rebuild_active_fleets() -> void:
	_active_fleet_ids.clear()
	_idle_fleet_ids.clear()
	if state == null:
		return
	for fleet_key: Variant in state.fleets.keys():
		var fleet: Fleet = state.fleets[fleet_key]
		if fleet.in_transit:
			_active_fleet_ids[fleet.id] = true
		else:
			_idle_fleet_ids[fleet.id] = true


func _rebuild_active_planets() -> void:
	_active_planet_ids.clear()
	if state == null:
		return
	var planet_ids: Array = state.planets.keys()
	planet_ids.sort()
	for key: Variant in planet_ids:
		var planet: Planet = state.planets[key]
		if not planet.buildings.is_empty() or not planet.construction_queue.is_empty() or not planet.ship_queue.is_empty():
			_active_planet_ids[planet.id] = true


func refresh_planet_tracking(planet_id: int) -> void:
	if state.planets.has(planet_id) and (state.planets[planet_id] as Planet).owner_id == 1:
		_owned_planet_ids[planet_id] = true
	else:
		_owned_planet_ids.erase(planet_id)


func refresh_hauler_tracking(fleet_id: int) -> void:
	if state.fleets.has(fleet_id) and (state.fleets[fleet_id] as Fleet).auto_haul:
		_auto_hauler_fleet_ids[fleet_id] = true
	else:
		_auto_hauler_fleet_ids.erase(fleet_id)


func _rebuild_hauling_indexes() -> void:
	_owned_planet_ids.clear()
	_auto_hauler_fleet_ids.clear()
	if state == null:
		return
	var planet_ids: Array = state.planets.keys()
	planet_ids.sort()
	for key: Variant in planet_ids:
		var planet: Planet = state.planets[key]
		if planet.owner_id == 1:
			_owned_planet_ids[planet.id] = true
	var fleet_ids: Array = state.fleets.keys()
	fleet_ids.sort()
	for key: Variant in fleet_ids:
		var fleet: Fleet = state.fleets[key]
		if fleet.auto_haul:
			_auto_hauler_fleet_ids[fleet.id] = true


func find_route(
	origin_id: int,
	destination_id: int,
	exclude: Callable = Callable()
) -> Array[Dictionary]:
	if exclude.is_valid():
		return Pathfinder.find_route(state, origin_id, destination_id, exclude)
	var key: Vector2i = Vector2i(origin_id, destination_id)
	if _route_cache.has(key):
		return Pathfinder.copy_route(_route_cache[key])
	var route: Array[Dictionary] = Pathfinder.find_route(state, origin_id, destination_id)
	_route_cache[key] = Pathfinder.copy_route(route)
	return Pathfinder.copy_route(route)


func enqueue_move_fleet(p_target_tick: int, p_fleet_id: int, p_destination_system_id: int) -> Command:
	var seq: int = state.next_sequence_number
	state.next_sequence_number += 1
	var cmd: Command = Command.move_fleet(p_target_tick, seq, p_fleet_id, p_destination_system_id)
	state.command_queue.append(cmd)
	return cmd


func enqueue_place_building(p_target_tick: int, p_planet_id: int, p_building_id: String) -> Command:
	var seq: int = state.next_sequence_number
	state.next_sequence_number += 1
	var cmd: Command = Command.place_building(p_target_tick, seq, p_planet_id, p_building_id)
	state.command_queue.append(cmd)
	return cmd


func enqueue_queue_building(p_target_tick: int, p_planet_id: int, p_building_id: String) -> Command:
	var seq: int = state.next_sequence_number
	state.next_sequence_number += 1
	var cmd: Command = Command.queue_building(p_target_tick, seq, p_planet_id, p_building_id)
	state.command_queue.append(cmd)
	return cmd


func enqueue_set_building_recipe(
	p_target_tick: int,
	p_planet_id: int,
	p_building_instance_id: int,
	p_recipe_id: String
) -> Command:
	var seq: int = state.next_sequence_number
	state.next_sequence_number += 1
	var cmd: Command = Command.set_building_recipe(
		p_target_tick, seq, p_planet_id, p_building_instance_id, p_recipe_id
	)
	state.command_queue.append(cmd)
	return cmd


func enqueue_queue_ship(p_target_tick: int, p_planet_id: int, p_ship_class_id: String) -> Command:
	var seq: int = state.next_sequence_number
	state.next_sequence_number += 1
	var cmd: Command = Command.queue_ship(p_target_tick, seq, p_planet_id, p_ship_class_id)
	state.command_queue.append(cmd)
	return cmd


func enqueue_survey_system(p_target_tick: int, p_fleet_id: int) -> Command:
	var seq: int = state.next_sequence_number
	state.next_sequence_number += 1
	var cmd: Command = Command.survey_system(p_target_tick, seq, p_fleet_id)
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

	var route_finder: Callable = Callable(self, "find_route")
	for cmd: Command in due_commands:
		var cmd_event: SimEvent
		if cmd.command_type == Command.TYPE_PLACE_BUILDING:
			cmd_event = _economy.apply_place_building(state, cmd, _active_planet_ids)
		elif cmd.command_type == Command.TYPE_QUEUE_BUILDING:
			cmd_event = _economy.apply_queue_building(state, cmd, _active_planet_ids)
		elif cmd.command_type == Command.TYPE_SET_BUILDING_RECIPE:
			cmd_event = _economy.apply_set_building_recipe(state, cmd)
		elif cmd.command_type == Command.TYPE_QUEUE_SHIP:
			cmd_event = _economy.apply_queue_ship(state, cmd, _active_planet_ids)
		elif cmd.command_type == Command.TYPE_SET_BUILDING_PAUSED:
			cmd_event = _economy.apply_set_building_paused(state, cmd)
		elif cmd.command_type == Command.TYPE_UPGRADE_SHIPYARD:
			cmd_event = _economy.apply_upgrade_shipyard(state, cmd)
		elif ReinforcementSystem.is_reinforcement_command(cmd.command_type):
			var tracking: Array[Dictionary] = [
				_active_fleet_ids, _idle_fleet_ids, _auto_hauler_fleet_ids, _surveying_fleet_ids,
			]
			cmd_event = _reinforcement.apply_command(
				state, cmd, _auto_reinforce_fleet_ids, _reinforcing_fleet_ids, tracking
			)
		elif cmd.command_type == Command.TYPE_DEMOLISH_BUILDING:
			cmd_event = _economy.apply_demolish_building(state, cmd, _active_planet_ids)
		elif cmd.command_type == Command.TYPE_COLONIZE_PLANET:
			cmd_event = _economy.apply_colonize_planet(
				state, cmd, _active_planet_ids, _owned_planet_ids,
				_active_fleet_ids, _idle_fleet_ids, _auto_hauler_fleet_ids, _surveying_fleet_ids
			)
			var colonize_fleet: Variant = cmd.payload.get("fleet_id", null)
			if (colonize_fleet is int or colonize_fleet is float) and not state.fleets.has(int(colonize_fleet)):
				_auto_reinforce_fleet_ids.erase(int(colonize_fleet))
				_reinforcing_fleet_ids.erase(int(colonize_fleet))
		elif cmd.command_type == Command.TYPE_SURVEY_SYSTEM:
			cmd_event = ExplorationSystem.apply_survey_system(state, cmd, _surveying_fleet_ids)
		elif HaulingSystem.is_hauling_command(cmd.command_type):
			cmd_event = _hauling.apply_command(state, cmd, route_finder, _auto_hauler_fleet_ids)
		else:
			cmd_event = MovementSystem.apply_command(state, cmd, route_finder, _active_fleet_ids, _idle_fleet_ids)
			if cmd.command_type == Command.TYPE_MOVE_FLEET and cmd_event.event_type != SimEvent.TYPE_ORDER_REJECTED:
				var moved_id: int = int(cmd.payload.get("fleet_id", -1))
				if state.fleets.has(moved_id):
					var moved: Fleet = state.fleets[moved_id] as Fleet
					if moved.survey_ticks_remaining > 0:
						ExplorationSystem.cancel_survey(moved, _surveying_fleet_ids)
		tick_events.append(cmd_event)
		if cmd_event != null and cmd_event.event_type == SimEvent.TYPE_FLEETS_MERGED:
			var merged: Fleet = state.fleets.get(int(cmd_event.data.get("target_fleet_id", -1))) as Fleet
			if merged != null:
				var note: SimEvent = ReinforcementSystem.over_template_note(state, merged)
				if note != null:
					tick_events.append(note)

	# Phase 2: Movement resolution (visits only active moving fleets)
	var movement_events: Array[SimEvent] = MovementSystem.step(state, _active_fleet_ids, _idle_fleet_ids)
	for ev: SimEvent in movement_events:
		tick_events.append(ev)
		if ev.event_type == SimEvent.TYPE_FLEET_ARRIVED:
			var arrival_events: Array[SimEvent] = []
			ExplorationSystem.on_fleet_arrived(
				state, int(ev.data.get("system_id", -1)), arrival_events, int(ev.data.get("fleet_id", -1))
			)
			tick_events.append_array(arrival_events)

	# Exploration phase: advances only fleets currently surveying.
	var exploration_events: Array[SimEvent] = _exploration.step(state, _surveying_fleet_ids)
	tick_events.append_array(exploration_events)

	# Phase 3: Planetary economy (visits only active planet IDs)
	var economy_events: Array[SimEvent] = _economy.step(
		state, _active_planet_ids, _auto_hauler_fleet_ids, _idle_fleet_ids
	)
	for ev: SimEvent in economy_events:
		tick_events.append(ev)
		if ev.event_type == SimEvent.TYPE_SHIP_COMPLETED and int(ev.data.get("reinforce_fleet_id", -1)) > 0:
			_reinforcing_fleet_ids[int(ev.data.get("fleet_id", -1))] = true

	var refuel_events: Array[SimEvent] = _economy.step_refuelling(state, _idle_fleet_ids, true)
	for ev: SimEvent in refuel_events:
		tick_events.append(ev)

	# Hauling: plan next-tick commands for automatic haulers only.
	var hauling_events: Array[SimEvent] = _hauling.step(
		state, route_finder, _owned_planet_ids, _auto_hauler_fleet_ids
	)
	for ev: SimEvent in hauling_events:
		tick_events.append(ev)

	# Reinforcement: queue missing template ships and guide replacements home.
	var reinforcement_events: Array[SimEvent] = _reinforcement.step(
		state, route_finder, _owned_planet_ids, _auto_reinforce_fleet_ids, _reinforcing_fleet_ids
	)
	tick_events.append_array(reinforcement_events)

	# Phase 4: Heartbeat RNG draw
	HeartbeatSystem.step(state)

	# Phase 5: Record events and advance tick
	for ev: SimEvent in tick_events:
		state.event_log.append(ev)

	state.tick += 1
	return tick_events
