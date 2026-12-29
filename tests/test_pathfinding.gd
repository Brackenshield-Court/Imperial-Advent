extends SceneTree
## Acceptance tests for Slice 3: pathfinding, multi-hop orders, caching, and rerouting.

const PATHFINDER_PATH: String = "res://sim/systems/pathfinder.gd"
const GENERATOR_PATH: String = "res://sim/generation/galaxy_generator.gd"
const EV_DEPARTED: String = "FleetDeparted"
const EV_ARRIVED: String = "FleetArrived"
const EV_PASSED: String = "FleetPassedThrough"
const EV_REDIRECTED: String = "FleetRedirected"
const EV_REJECTED: String = "OrderRejected"

const PERF_SYSTEM_COUNT: int = 2000
const PERF_ROUTE_PAIRS: int = 20
const PERF_BUDGET_MS: int = 5000
const IDLE_FLEET_COUNT: int = 1000

var failures: Array[String] = []


func _init() -> void:
	_test_lane_density_setting()
	_test_fastest_route_more_jumps()
	_test_equal_cost_tie_break()
	_test_optional_exclusion_filter()
	_test_multi_hop_journey_timing_and_events()
	_test_single_hop_events_preserved()
	_test_invalid_and_unreachable_orders()
	_test_same_system_rejected()
	_test_mid_jump_reroute()
	_test_repeated_and_same_tick_orders()
	_test_order_to_current_jump_end()
	_test_order_back_to_previous_system()
	_test_order_on_arrival_tick()
	_test_fleet_serialization_route_fields()
	_test_route_cache_isolation_and_clearing()
	_test_idle_and_arrival_id_order()
	_test_performance_and_active_fleet_scale()

	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _types(events: Array[SimEvent]) -> Array[String]:
	var out: Array[String] = []
	for ev: SimEvent in events:
		out.append(ev.event_type)
	return out


func _add_lane(state: WorldState, lane_id: int, a: int, b: int, ticks: int) -> void:
	state.lanes[lane_id] = Lane.new(lane_id, a, b, ticks)
	(state.systems[a] as StarSystem).lane_ids.append(lane_id)
	(state.systems[b] as StarSystem).lane_ids.append(lane_id)


func _make_graph(system_ids: Array[int], lane_defs: Array, p_seed: int = 1) -> WorldState:
	var state: WorldState = WorldState.new(p_seed)
	for id: int in system_ids:
		state.systems[id] = StarSystem.new(id, "System %d" % id, Vector2(id * 10, 0))
	for def: Array in lane_defs:
		_add_lane(state, int(def[0]), int(def[1]), int(def[2]), int(def[3]))
	return state


func _has_pathfinder() -> bool:
	return ResourceLoader.exists(PATHFINDER_PATH)


func _find_route(
	state: WorldState,
	origin_id: int,
	dest_id: int,
	exclude: Callable = Callable()
) -> Array[Dictionary]:
	if not _has_pathfinder():
		return []
	var pf_script: GDScript = load(PATHFINDER_PATH) as GDScript
	if exclude.is_valid():
		return pf_script.call("find_route", state, origin_id, dest_id, exclude)
	return pf_script.call("find_route", state, origin_id, dest_id)


func _route_systems(origin_id: int, route: Array[Dictionary]) -> Array[int]:
	var out: Array[int] = [origin_id]
	for hop: Dictionary in route:
		out.append(int(hop.get("to_system_id", -1)))
	return out


func _route_ticks(route: Array[Dictionary]) -> int:
	var total: int = 0
	for hop: Dictionary in route:
		total += int(hop.get("travel_ticks", 0))
	return total


func _test_lane_density_setting() -> void:
	var cfg: Dictionary = ContentLoader.load_galaxy_config()
	_check(is_equal_approx(float(cfg.get("extra_lane_chance", -1.0)), 0.05), "extra_lane_chance should be 0.05, got %s" % str(cfg.get("extra_lane_chance", -1.0)))


func _test_fastest_route_more_jumps() -> void:
	if not _has_pathfinder():
		failures.append("Pathfinder script missing: %s" % PATHFINDER_PATH)
		return
	# Direct 1->4 costs 10 ticks; 1->2->3->4 costs 2+2+2 = 6 ticks.
	var state: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[1, 1, 4, 10], [2, 1, 2, 2], [3, 2, 3, 2], [4, 3, 4, 2]]
	)
	var route: Array[Dictionary] = _find_route(state, 1, 4)
	_check(_route_systems(1, route) == [1, 2, 3, 4], "Expected faster 3-hop route [1, 2, 3, 4], got %s" % str(_route_systems(1, route)))
	_check(_route_ticks(route) == 6, "Expected total ticks 6, got %d" % _route_ticks(route))


func _test_equal_cost_tie_break() -> void:
	if not _has_pathfinder():
		failures.append("Pathfinder script missing: %s" % PATHFINDER_PATH)
		return
	# Equal cost (6 ticks): 1->2->3->4 (3 hops) vs 1->4 (1 hop) -> prefer fewer lanes [1, 4].
	var fewer_state: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[1, 1, 2, 2], [2, 2, 3, 2], [3, 3, 4, 2], [4, 1, 4, 6]]
	)
	var fewer_route: Array[Dictionary] = _find_route(fewer_state, 1, 4)
	_check(_route_systems(1, fewer_route) == [1, 4], "Equal cost must prefer fewer lanes, got %s" % str(_route_systems(1, fewer_route)))

	# Equal cost (4 ticks) and equal hops (2): lane insertion order reversed must yield identical route.
	var state_a: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[10, 1, 3, 2], [11, 3, 4, 2], [2, 1, 2, 2], [3, 2, 4, 2]]
	)
	var state_b: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[3, 2, 4, 2], [2, 1, 2, 2], [11, 3, 4, 2], [10, 1, 3, 2]]
	)
	var route_a: Array[Dictionary] = _find_route(state_a, 1, 4)
	var route_b: Array[Dictionary] = _find_route(state_b, 1, 4)
	_check(route_a == route_b, "Tie-break must not depend on insertion order: %s vs %s" % [str(route_a), str(route_b)])
	_check(_route_systems(1, route_a) == [1, 2, 4], "Expected lexicographically smaller lane/system route [1, 2, 4], got %s" % str(_route_systems(1, route_a)))


func _test_optional_exclusion_filter() -> void:
	if not _has_pathfinder():
		failures.append("Pathfinder script missing: %s" % PATHFINDER_PATH)
		return
	var state: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[1, 1, 2, 2], [2, 2, 4, 2], [3, 1, 3, 3], [4, 3, 4, 3]]
	)
	var engine: SimulationEngine = SimulationEngine.new(state)
	# Prime cache for (1, 4) -> [1, 2, 4]
	var cached: Array[Dictionary] = engine.find_route(1, 4) if engine.has_method("find_route") else []
	_check(_route_systems(1, cached) == [1, 2, 4], "Expected unexcluded route [1, 2, 4], got %s" % str(_route_systems(1, cached)))
	# Exclude system 2 or lane 1 -> must bypass cache and take [1, 3, 4]
	var block_sys2: Callable = func(system_id: int, _lane_id: int) -> bool:
		return system_id == 2
	var bypassed: Array[Dictionary] = engine.find_route(1, 4, block_sys2) if engine.has_method("find_route") else []
	_check(_route_systems(1, bypassed) == [1, 3, 4], "Exclusion filter must bypass cache and take [1, 3, 4], got %s" % str(_route_systems(1, bypassed)))
	# Next unfiltered call must still get cached [1, 2, 4]
	var after: Array[Dictionary] = engine.find_route(1, 4) if engine.has_method("find_route") else []
	_check(_route_systems(1, after) == [1, 2, 4], "Filtered lookup must not overwrite cache")


func _test_multi_hop_journey_timing_and_events() -> void:
	# 1 -> 2 (3) -> 3 (2) -> 4 (4), total 9 ticks.
	var state: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[1, 1, 2, 3], [2, 2, 3, 2], [3, 3, 4, 4]]
	)
	state.fleets[1] = Fleet.new(1, "Voyager", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 4)

	var ev_by_tick: Dictionary = {}
	for t: int in 10:
		ev_by_tick[t] = engine.step()

	_check(_types(ev_by_tick[0]) == [EV_DEPARTED], "Tick 0 should emit FleetDeparted, got %s" % str(_types(ev_by_tick[0])))
	_check(_types(ev_by_tick[1]).is_empty() and _types(ev_by_tick[2]).is_empty(), "Unexpected events during first hop")
	_check(_types(ev_by_tick[3]) == [EV_PASSED], "Tick 3 should emit only FleetPassedThrough, got %s" % str(_types(ev_by_tick[3])))
	if (ev_by_tick[3] as Array).size() == 1:
		var p1: Dictionary = (ev_by_tick[3][0] as SimEvent).data
		_check(int(p1.get("fleet_id", -1)) == 1 and int(p1.get("system_id", -1)) == 2 and int(p1.get("next_system_id", -1)) == 3, "Bad FleetPassedThrough payload at tick 3: %s" % str(p1))

	_check(_types(ev_by_tick[4]).is_empty(), "Unexpected events during second hop")
	_check(_types(ev_by_tick[5]) == [EV_PASSED], "Tick 5 should emit only FleetPassedThrough, got %s" % str(_types(ev_by_tick[5])))
	if (ev_by_tick[5] as Array).size() == 1:
		var p2: Dictionary = (ev_by_tick[5][0] as SimEvent).data
		_check(int(p2.get("fleet_id", -1)) == 1 and int(p2.get("system_id", -1)) == 3 and int(p2.get("next_system_id", -1)) == 4, "Bad FleetPassedThrough payload at tick 5: %s" % str(p2))

	_check(_types(ev_by_tick[6]).is_empty() and _types(ev_by_tick[7]).is_empty() and _types(ev_by_tick[8]).is_empty(), "Unexpected events during third hop")
	_check(_types(ev_by_tick[9]) == [EV_ARRIVED], "Tick 9 should emit FleetArrived, got %s" % str(_types(ev_by_tick[9])))

	var fleet: Fleet = state.fleets[1]
	_check(not fleet.in_transit and fleet.system_id == 4, "Fleet did not finish at system 4")


func _test_single_hop_events_preserved() -> void:
	var state: WorldState = _make_graph([1, 2], [[1, 1, 2, 3]])
	state.fleets[1] = Fleet.new(1, "Shuttle", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 2)

	var ev0: Array[SimEvent] = engine.step()
	_check(_types(ev0) == [EV_DEPARTED], "Single hop tick 0 must emit FleetDeparted")
	if ev0.size() == 1:
		var d: Dictionary = ev0[0].data
		_check(
			int(d.get("fleet_id", -1)) == 1
			and int(d.get("from_system_id", -1)) == 1
			and int(d.get("to_system_id", -1)) == 2
			and int(d.get("lane_id", -1)) == 1
			and int(d.get("arrival_tick", -1)) == 3,
			"FleetDeparted fields changed: %s" % str(d)
		)
	engine.step()
	engine.step()
	var ev3: Array[SimEvent] = engine.step()
	_check(_types(ev3) == [EV_ARRIVED], "Single hop tick 3 must emit FleetArrived")
	if ev3.size() == 1:
		var a: Dictionary = ev3[0].data
		_check(
			int(a.get("fleet_id", -1)) == 1
			and int(a.get("from_system_id", -1)) == 1
			and int(a.get("system_id", -1)) == 2,
			"FleetArrived fields changed: %s" % str(a)
		)


func _test_invalid_and_unreachable_orders() -> void:
	var state: WorldState = _make_graph([1, 2, 3, 4], [[1, 1, 2, 3], [2, 2, 3, 2]])
	state.fleets[1] = Fleet.new(1, "Alpha", 1)
	state.fleets[2] = Fleet.new(2, "Lost", 999)
	var engine: SimulationEngine = SimulationEngine.new(state)

	var before1: String = JSON.stringify((state.fleets[1] as Fleet).to_dict())
	var before2: String = JSON.stringify((state.fleets[2] as Fleet).to_dict())

	# Unknown fleet
	engine.enqueue_move_fleet(0, 99, 2)
	_check(_types(engine.step()) == [EV_REJECTED], "Unknown fleet not rejected")
	# Missing destination key
	engine.enqueue_command(Command.new(1, 0, Command.TYPE_MOVE_FLEET, {"fleet_id": 1}))
	_check(_types(engine.step()) == [EV_REJECTED], "Missing destination not rejected")
	# Unknown destination
	engine.enqueue_move_fleet(2, 1, 99)
	_check(_types(engine.step()) == [EV_REJECTED], "Unknown destination not rejected")
	# Fleet whose current system does not exist
	engine.enqueue_move_fleet(3, 2, 1)
	_check(_types(engine.step()) == [EV_REJECTED], "Fleet at missing system not rejected")
	# Unreachable isolated system 4
	engine.enqueue_move_fleet(4, 1, 4)
	var unreach_events: Array[SimEvent] = engine.step()
	_check(_types(unreach_events) == [EV_REJECTED], "Unreachable destination not rejected")
	if unreach_events.size() == 1:
		var reason: String = str(unreach_events[0].data.get("reason", ""))
		_check(reason.to_lower().find("no direct lane") == -1, "Unreachable reason must not say 'No direct lane': %s" % reason)

	_check(JSON.stringify((state.fleets[1] as Fleet).to_dict()) == before1, "Rejected orders changed fleet 1")
	_check(JSON.stringify((state.fleets[2] as Fleet).to_dict()) == before2, "Rejected orders changed fleet 2")

	# Mid-jump rejection leaves route and timing untouched
	engine.enqueue_move_fleet(5, 1, 3)
	engine.step()
	var mid_before: String = JSON.stringify((state.fleets[1] as Fleet).to_dict())
	engine.enqueue_move_fleet(6, 1, 4)
	_check(_types(engine.step()) == [EV_REJECTED], "Mid-jump unreachable order not rejected")
	_check(JSON.stringify((state.fleets[1] as Fleet).to_dict()) == mid_before, "Mid-jump rejected order changed fleet")


func _test_same_system_rejected() -> void:
	var state: WorldState = _make_graph([1, 2], [[1, 1, 2, 3]])
	state.fleets[1] = Fleet.new(1, "Idle", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 1)
	_check(_types(engine.step()) == [EV_REJECTED], "Idle fleet ordered to current system must be rejected")


func _test_mid_jump_reroute() -> void:
	# 1 -> 2 (3) -> 3 (2) and 2 -> 4 (4)
	var state: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[1, 1, 2, 3], [2, 2, 3, 2], [3, 2, 4, 4]]
	)
	state.fleets[1] = Fleet.new(1, "Rerouter", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 3)
	var ev0: Array[SimEvent] = engine.step()
	_check(_types(ev0) == [EV_DEPARTED], "Expected FleetDeparted on tick 0")

	# Reroute mid-jump to 4 at tick 1; must finish jump to 2 at tick 3, then arrive at 4 at tick 7.
	engine.enqueue_move_fleet(1, 1, 4)
	var ev1: Array[SimEvent] = engine.step()
	_check(_types(ev1) == [EV_REDIRECTED], "Expected FleetRedirected on tick 1, got %s" % str(_types(ev1)))
	var fleet: Fleet = state.fleets[1]
	_check(fleet.destination_system_id == 2 and fleet.arrival_tick == 3, "Reroute must preserve current jump timing")

	engine.step() # tick 2
	var ev3: Array[SimEvent] = engine.step() # tick 3
	_check(_types(ev3) == [EV_PASSED], "Expected FleetPassedThrough at tick 3, got %s" % str(_types(ev3)))
	engine.step() # tick 4
	engine.step() # tick 5
	engine.step() # tick 6
	var ev7: Array[SimEvent] = engine.step() # tick 7
	_check(_types(ev7) == [EV_ARRIVED], "Expected FleetArrived at tick 7, got %s" % str(_types(ev7)))
	_check(fleet.system_id == 4 and not fleet.in_transit, "Rerouted fleet did not reach system 4")


func _test_repeated_and_same_tick_orders() -> void:
	var state: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[1, 1, 2, 3], [2, 2, 3, 2], [3, 2, 4, 4]]
	)
	state.fleets[1] = Fleet.new(1, "Multi", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	# Two commands same tick: seq 5 -> 3, seq 10 -> 4. Latest (seq 10 -> 4) wins.
	engine.enqueue_command(Command.move_fleet(0, 10, 1, 4))
	engine.enqueue_command(Command.move_fleet(0, 5, 1, 3))
	var ev0: Array[SimEvent] = engine.step()
	_check(_types(ev0) == [EV_DEPARTED, EV_REDIRECTED], "Same-tick commands should depart then redirect, got %s" % str(_types(ev0)))

	# Repeating same final destination mid-jump keeps route and timing
	var before: String = JSON.stringify((state.fleets[1] as Fleet).to_dict())
	engine.enqueue_move_fleet(1, 1, 4)
	var ev1: Array[SimEvent] = engine.step()
	_check(_types(ev1) == [EV_REDIRECTED], "Repeat destination mid-jump should emit FleetRedirected")
	_check(JSON.stringify((state.fleets[1] as Fleet).to_dict()) == before, "Repeat destination mid-jump changed route/timing")

	# Arrive at 4 at tick 7
	for _i: int in 5:
		engine.step()
	_check(_types(engine.step()) == [EV_ARRIVED], "Fleet did not arrive at system 4 at tick 7")
	_check((state.fleets[1] as Fleet).system_id == 4, "Wrong final system")


func _test_order_to_current_jump_end() -> void:
	var state: WorldState = _make_graph(
		[1, 2, 3],
		[[1, 1, 2, 3], [2, 2, 3, 2]]
	)
	state.fleets[1] = Fleet.new(1, "StopShort", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 3)
	engine.step() # tick 0
	engine.enqueue_move_fleet(1, 1, 2)
	var ev1: Array[SimEvent] = engine.step() # tick 1
	_check(_types(ev1) == [EV_REDIRECTED], "Order to current jump end should emit FleetRedirected")
	engine.step() # tick 2
	var ev3: Array[SimEvent] = engine.step() # tick 3
	_check(_types(ev3) == [EV_ARRIVED], "Fleet should emit FleetArrived and stop at system 2")
	var fleet: Fleet = state.fleets[1]
	_check(not fleet.in_transit and fleet.system_id == 2, "Fleet did not stop at system 2")


func _test_order_back_to_previous_system() -> void:
	var state: WorldState = _make_graph(
		[1, 2, 3],
		[[1, 1, 2, 3], [2, 2, 3, 2]]
	)
	state.fleets[1] = Fleet.new(1, "Boomerang", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 3)
	engine.step() # tick 0
	engine.enqueue_move_fleet(1, 1, 1)
	_check(_types(engine.step()) == [EV_REDIRECTED], "Order back to previous system should emit FleetRedirected")
	engine.step() # tick 2
	_check(_types(engine.step()) == [EV_PASSED], "Fleet should pass through system 2 at tick 3")
	engine.step() # tick 4
	engine.step() # tick 5
	_check(_types(engine.step()) == [EV_ARRIVED], "Fleet should return to system 1 at tick 6")
	_check((state.fleets[1] as Fleet).system_id == 1, "Fleet did not return to system 1")


func _test_order_on_arrival_tick() -> void:
	var state: WorldState = _make_graph(
		[1, 2, 3],
		[[1, 1, 2, 3], [2, 2, 3, 2]]
	)
	state.fleets[1] = Fleet.new(1, "Turnaround", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 2)
	engine.step() # tick 0
	engine.step() # tick 1
	engine.step() # tick 2
	# At tick 3, jump 1->2 ends; order to 3 arrives on tick 3 before movement.
	engine.enqueue_move_fleet(3, 1, 3)
	var ev3: Array[SimEvent] = engine.step()
	_check(_types(ev3) == [EV_REDIRECTED, EV_PASSED], "Arrival-tick order should redirect then pass through on tick 3, got %s" % str(_types(ev3)))
	engine.step() # tick 4
	_check(_types(engine.step()) == [EV_ARRIVED], "Turnaround fleet should arrive at 3 on tick 5")


func _test_fleet_serialization_route_fields() -> void:
	var state: WorldState = _make_graph(
		[1, 2, 3, 4],
		[[1, 1, 2, 3], [2, 2, 3, 2], [3, 2, 4, 4]]
	)
	state.fleets[1] = Fleet.new(1, "Serializer", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 1, 3)
	engine.step() # tick 0

	var d0: Dictionary = (state.fleets[1] as Fleet).to_dict()
	_check(d0.has("final_destination_system_id"), "Fleet.to_dict() missing final_destination_system_id")
	_check(d0.has("remaining_route"), "Fleet.to_dict() missing remaining_route")
	_check(int(d0.get("final_destination_system_id", -1)) == 3, "Expected final_destination_system_id 3 during travel")
	_check((d0.get("remaining_route", []) as Array).size() == 1, "Expected 1 remaining hop during travel")

	# Reroute mid-jump
	engine.enqueue_move_fleet(1, 1, 4)
	engine.step() # tick 1
	var d1: Dictionary = (state.fleets[1] as Fleet).to_dict()
	_check(int(d1.get("final_destination_system_id", -1)) == 4, "Expected final_destination_system_id 4 after reroute")
	var rem1: Array = d1.get("remaining_route", [])
	_check(rem1.size() == 1 and int((rem1[0] as Dictionary).get("to_system_id", -1)) == 4, "Expected remaining route to system 4 after reroute")

	# Finish travel -> route fields cleared
	for _i: int in 6:
		engine.step()
	var d_end: Dictionary = (state.fleets[1] as Fleet).to_dict()
	_check(int(d_end.get("final_destination_system_id", 0)) == -1, "final_destination_system_id not cleared on arrival")
	_check((d_end.get("remaining_route", [1]) as Array).is_empty(), "remaining_route not cleared on arrival")


func _test_route_cache_isolation_and_clearing() -> void:
	var state_a: WorldState = _make_graph([1, 2, 3], [[1, 1, 2, 2], [2, 2, 3, 2]])
	var state_b: WorldState = _make_graph([1, 2, 3], [[1, 1, 3, 1]])
	var engine_a: SimulationEngine = SimulationEngine.new(state_a)
	var engine_b: SimulationEngine = SimulationEngine.new(state_b)
	if not engine_a.has_method("find_route") or not engine_a.has_method("clear_route_cache"):
		failures.append("SimulationEngine missing find_route() or clear_route_cache()")
		return

	var r_a1: Array[Dictionary] = engine_a.call("find_route", 1, 3)
	var r_a2: Array[Dictionary] = engine_a.call("find_route", 1, 3)
	_check(_route_systems(1, r_a1) == [1, 2, 3], "Engine A route wrong")
	_check(r_a1 == r_a2, "Repeated cached route differs")

	# Engine B must not see Engine A's cached route
	var r_b: Array[Dictionary] = engine_b.call("find_route", 1, 3)
	_check(_route_systems(1, r_b) == [1, 3], "Engine B polluted by Engine A's cache: %s" % str(_route_systems(1, r_b)))

	# Mutating returned route must not corrupt cache
	if not r_a1.is_empty():
		r_a1.clear()
	var r_a3: Array[Dictionary] = engine_a.call("find_route", 1, 3)
	_check(_route_systems(1, r_a3) == [1, 2, 3], "Mutating returned route corrupted cache")

	# Cache must not appear in serialized world state
	var world_json: String = JSON.stringify(state_a.to_dict())
	_check(world_json.find("route_cache") == -1, "Cache must not be serialized in WorldState")

	# Clearing cache works
	engine_a.call("clear_route_cache")
	if engine_a.has_method("set_state"):
		engine_a.call("set_state", state_b)
		var r_swapped: Array[Dictionary] = engine_a.call("find_route", 1, 3)
		_check(_route_systems(1, r_swapped) == [1, 3], "Replacing world state did not clear route cache")
	else:
		failures.append("SimulationEngine missing set_state() for clearing cache on world swap")


func _test_idle_and_arrival_id_order() -> void:
	var state: WorldState = _make_graph([1, 2], [[1, 1, 2, 2]])
	state.fleets[30] = Fleet.new(30, "Fleet 30", 1)
	state.fleets[10] = Fleet.new(10, "Fleet 10", 1)
	state.fleets[20] = Fleet.new(20, "Idle Fleet", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_move_fleet(0, 30, 2)
	engine.enqueue_move_fleet(0, 10, 2)

	engine.step() # tick 0
	engine.step() # tick 1
	var ev2: Array[SimEvent] = engine.step() # tick 2
	_check(_types(ev2) == [EV_ARRIVED, EV_ARRIVED], "Expected two arrivals on tick 2")
	if ev2.size() == 2:
		_check(int(ev2[0].data.get("fleet_id", -1)) == 10 and int(ev2[1].data.get("fleet_id", -1)) == 30, "Arrivals must be processed in ascending fleet ID order")
	var idle: Fleet = state.fleets[20]
	_check(not idle.in_transit and idle.system_id == 1, "Idle fleet must stay idle")


func _test_performance_and_active_fleet_scale() -> void:
	var state: WorldState = WorldState.new(1337)
	(load(GENERATOR_PATH) as GDScript).call("generate", state, PERF_SYSTEM_COUNT)
	var engine: SimulationEngine = SimulationEngine.new(state)
	if not engine.has_method("find_route"):
		failures.append("SimulationEngine missing find_route() for performance test")
		return

	var sys_keys: Array = state.systems.keys()
	sys_keys.sort()
	var pairs: Array[Vector2i] = []
	for i: int in PERF_ROUTE_PAIRS:
		var origin: int = int(sys_keys[(i * 73) % sys_keys.size()])
		var dest: int = int(sys_keys[((i + 1) * 97 + 500) % sys_keys.size()])
		if origin == dest:
			dest = int(sys_keys[(i + 1) % sys_keys.size()])
		pairs.append(Vector2i(origin, dest))

	var t0: int = Time.get_ticks_msec()
	var first_routes: Array = []
	for pair: Vector2i in pairs:
		first_routes.append(engine.call("find_route", pair.x, pair.y))
	var uncached_ms: int = Time.get_ticks_msec() - t0

	var t1: int = Time.get_ticks_msec()
	for i: int in pairs.size():
		var pair: Vector2i = pairs[i]
		var rep: Array[Dictionary] = engine.call("find_route", pair.x, pair.y)
		if rep != first_routes[i]:
			failures.append("Cached repeat differed for %s" % str(pair))
	var cached_ms: int = Time.get_ticks_msec() - t1

	print("Pathfinding perf (2000 systems): %d uncached routes = %d ms, %d cached repeats = %d ms, total = %d ms (budget %d ms)" % [
		PERF_ROUTE_PAIRS, uncached_ms, PERF_ROUTE_PAIRS, cached_ms, uncached_ms + cached_ms, PERF_BUDGET_MS
	])
	_check(uncached_ms + cached_ms <= PERF_BUDGET_MS, "Pathfinding over 5000 ms budget: %d ms" % (uncached_ms + cached_ms))

	# 1,000 idle fleets + 1 moving fleet
	var home_id: int = state.home_system_id
	for i: int in IDLE_FLEET_COUNT:
		var fid: int = i + 1
		state.fleets[fid] = Fleet.new(fid, "Idle %d" % fid, home_id)
	var mover_id: int = IDLE_FLEET_COUNT + 1
	state.fleets[mover_id] = Fleet.new(mover_id, "Mover", home_id)

	var mover_dest: int = int(sys_keys[sys_keys.size() - 1])
	if mover_dest == home_id:
		mover_dest = int(sys_keys[0])
	var mover_route: Array[Dictionary] = engine.call("find_route", home_id, mover_dest)
	var expected_ticks: int = _route_ticks(mover_route)
	engine.enqueue_move_fleet(0, mover_id, mover_dest)

	var arrived_tick: int = -1
	for t: int in expected_ticks + 5:
		var evs: Array[SimEvent] = engine.step()
		for ev: SimEvent in evs:
			if ev.event_type == EV_ARRIVED and int(ev.data.get("fleet_id", -1)) == mover_id:
				arrived_tick = t
				break
		if arrived_tick != -1:
			break
	_check(arrived_tick == expected_ticks, "Mover with 1000 idle fleets arrived at tick %d, expected %d" % [arrived_tick, expected_ticks])
