extends SceneTree
## Regression tests for Slice 1 behavior: orders, timing, ordering, seeding.

var failures: Array[String] = []


func _init() -> void:
	_test_arrival_timing()
	_test_reverse_travel()
	_test_rejections()
	_test_future_command()
	_test_sequence_order()
	_test_seeded_rolls()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


# Systems 1-2-3 in a line. Lane 1-2 takes 3 ticks, lane 2-3 takes 2.
func _engine(p_seed: int = 1) -> SimulationEngine:
	var state: WorldState = WorldState.new(p_seed)
	for id: int in [1, 2, 3]:
		state.systems[id] = StarSystem.new(id, "System %d" % id, Vector2(id * 10, 0))
	state.lanes[1] = Lane.new(1, 1, 2, 3)
	state.lanes[2] = Lane.new(2, 2, 3, 2)
	(state.systems[1] as StarSystem).lane_ids.append(1)
	(state.systems[2] as StarSystem).lane_ids.append(1)
	(state.systems[2] as StarSystem).lane_ids.append(2)
	(state.systems[3] as StarSystem).lane_ids.append(2)
	state.fleets[1] = Fleet.new(1, "Test Fleet", 1)
	return SimulationEngine.new(state)


func _types(events: Array[SimEvent]) -> Array[String]:
	var out: Array[String] = []
	for ev: SimEvent in events:
		out.append(ev.event_type)
	return out


func _test_arrival_timing() -> void:
	var engine: SimulationEngine = _engine()
	engine.enqueue_move_fleet(0, 1, 2)
	for _i: int in 3:
		engine.step()
	var fleet: Fleet = engine.state.fleets[1]
	_check(fleet.in_transit and fleet.system_id == 1, "Fleet arrived early")
	_check(_types(engine.step()) == [SimEvent.TYPE_FLEET_ARRIVED], "No arrival on the due tick")
	_check(not fleet.in_transit and fleet.system_id == 2, "Fleet not at destination")


func _test_reverse_travel() -> void:
	var engine: SimulationEngine = _engine()
	engine.state.fleets[1] = Fleet.new(1, "Test Fleet", 2)
	engine.enqueue_move_fleet(0, 1, 1)
	_check(_types(engine.step()) == [SimEvent.TYPE_FLEET_DEPARTED], "Lanes must work both ways")


func _test_rejections() -> void:
	# [label, fleet_id, destination]
	var cases: Array = [
		["unknown fleet", 99, 2],
		["unknown system", 1, 99],
		["already there", 1, 1],
		["unreachable system", 1, 4],
	]
	for c: Array in cases:
		var engine: SimulationEngine = _engine()
		engine.state.systems[4] = StarSystem.new(4, "Isolated System 4", Vector2(100, 0))
		var before: String = JSON.stringify((engine.state.fleets[1] as Fleet).to_dict())
		engine.enqueue_move_fleet(0, c[1], c[2])
		_check(_types(engine.step()) == [SimEvent.TYPE_ORDER_REJECTED], "Not rejected: %s" % c[0])
		var after: String = JSON.stringify((engine.state.fleets[1] as Fleet).to_dict())
		_check(before == after, "Rejected order changed the fleet: %s" % c[0])

	var unknown: SimulationEngine = _engine()
	unknown.enqueue_command(Command.new(0, 0, "Nonsense"))
	_check(_types(unknown.step()) == [SimEvent.TYPE_ORDER_REJECTED], "Unknown command not rejected")


func _test_future_command() -> void:
	var engine: SimulationEngine = _engine()
	engine.enqueue_move_fleet(5, 1, 2)
	for _i: int in 5:
		_check(engine.step().is_empty(), "Future command applied early")
	_check(_types(engine.step()) == [SimEvent.TYPE_FLEET_DEPARTED], "Future command never applied")


func _test_sequence_order() -> void:
	var engine: SimulationEngine = _engine()
	engine.state.lanes[3] = Lane.new(3, 1, 3, 4)
	(engine.state.systems[1] as StarSystem).lane_ids.append(3)
	(engine.state.systems[3] as StarSystem).lane_ids.append(3)
	# Queued out of order: sequence 5 must still apply before sequence 10.
	engine.enqueue_command(Command.move_fleet(0, 10, 1, 3))
	engine.enqueue_command(Command.move_fleet(0, 5, 1, 2))
	var events: Array[SimEvent] = engine.step()
	_check(_types(events) == [SimEvent.TYPE_FLEET_DEPARTED, SimEvent.TYPE_FLEET_REDIRECTED], "Wrong command order")
	var fleet: Fleet = engine.state.fleets[1]
	_check(fleet.destination_system_id == 2, "Lower sequence number did not start jump to system 2")
	_check(fleet.final_destination_system_id == 3, "Higher sequence reroute did not update final destination")
	engine.step() # tick 1
	engine.step() # tick 2
	_check(_types(engine.step()) == [SimEvent.TYPE_FLEET_PASSED_THROUGH], "Fleet did not pass through system 2 on tick 3")
	_check(fleet.system_id == 2 and fleet.destination_system_id == 3, "Fleet did not continue from 2 to 3")
	engine.step() # tick 4
	_check(_types(engine.step()) == [SimEvent.TYPE_FLEET_ARRIVED], "Fleet did not arrive at system 3 on tick 5")
	_check(fleet.system_id == 3 and not fleet.in_transit, "Fleet did not stop at system 3")


func _rolls(p_seed: int) -> Array[int]:
	var engine: SimulationEngine = _engine(p_seed)
	var out: Array[int] = []
	for _i: int in 10:
		engine.step()
		out.append(engine.state.last_heartbeat_roll)
	return out


func _test_seeded_rolls() -> void:
	_check(_rolls(4242) == _rolls(4242), "Same seed gave different rolls")
	# Compares rolls only: comparing whole state would pass just because 'seed' differs.
	_check(_rolls(4242) != _rolls(9999), "Different seeds gave identical rolls")
