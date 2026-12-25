extends SceneTree


func _build_test_engine(p_seed: int) -> SimulationEngine:
	var state: WorldState = WorldState.new(p_seed)

	# 3 star systems
	var sys_sol: StarSystem = StarSystem.new(1, "Sol", Vector2(0.0, 0.0), [1], [1])
	var sys_alpha: StarSystem = StarSystem.new(2, "Alpha Centauri", Vector2(100.0, 40.0), [], [1, 2])
	var sys_sirius: StarSystem = StarSystem.new(3, "Sirius", Vector2(220.0, -30.0), [], [2])
	state.systems[1] = sys_sol
	state.systems[2] = sys_alpha
	state.systems[3] = sys_sirius

	# 2 lanes
	var lane_1: Lane = Lane.new(1, 1, 2, 4)
	var lane_2: Lane = Lane.new(2, 2, 3, 5)
	state.lanes[1] = lane_1
	state.lanes[2] = lane_2

	# 1 planet
	var planet_terra: Planet = Planet.new(1, "Terra", 1, 3)
	state.planets[1] = planet_terra

	# 2 ship designs
	var design_frigate: ShipDesign = ShipDesign.new(1, "Vanguard Frigate", 120.0, 12.0, ["Light Autocannon", "PD Laser"])
	var design_destroyer: ShipDesign = ShipDesign.new(2, "Aegis Destroyer", 260.0, 8.5, ["Medium Railgun", "Torpedo Tube"])
	state.ship_designs[1] = design_frigate
	state.ship_designs[2] = design_destroyer

	# 1 fleet of 5 named ships
	var ship_names: Array[String] = [
		"ISS Audacious",
		"ISS Reliant",
		"ISS Valiant",
		"ISS Horizon",
		"ISS Sentinel",
	]
	var fleet_ship_ids: Array[int] = []
	for i: int in range(ship_names.size()):
		var ship_id: int = i + 1
		var design_id: int = 1 if i < 3 else 2
		var design: ShipDesign = state.ship_designs[design_id]
		var ship: Ship = Ship.new(ship_id, ship_names[i], design_id, design.max_hull, 0)
		state.ships[ship_id] = ship
		fleet_ship_ids.append(ship_id)

	var fleet: Fleet = Fleet.new(1, "1st Expeditionary Fleet", 1, fleet_ship_ids)
	state.fleets[1] = fleet

	return SimulationEngine.new(state)


func _run_scenario(p_seed: int) -> Dictionary:
	var engine: SimulationEngine = _build_test_engine(p_seed)

	# Valid move: Sol (1) -> Alpha Centauri (2) via Lane 1 (4 ticks)
	engine.enqueue_move_fleet(0, 1, 2)
	# Invalid move: Fleet 1 -> Sirius (3) while in transit / no direct lane
	engine.enqueue_move_fleet(1, 1, 3)

	for _t: int in range(10):
		engine.step()

	return engine.state.to_dict()


func _init() -> void:
	var failures: Array[String] = []

	var run_a: Dictionary = _run_scenario(4242)
	var run_b: Dictionary = _run_scenario(4242)
	var run_diff: Dictionary = _run_scenario(9999)

	var json_a: String = JSON.stringify(run_a)
	var json_b: String = JSON.stringify(run_b)

	# Check tick count
	if int(run_a.get("tick", -1)) != 10:
		failures.append("Expected final tick 10, got %s" % str(run_a.get("tick", -1)))

	# Check test data counts
	if (run_a["systems"] as Dictionary).size() != 3:
		failures.append("Expected 3 systems")
	if (run_a["lanes"] as Dictionary).size() != 2:
		failures.append("Expected 2 lanes")
	if (run_a["planets"] as Dictionary).size() != 1:
		failures.append("Expected 1 planet")
	if (run_a["ship_designs"] as Dictionary).size() != 2:
		failures.append("Expected 2 ship designs")
	if (run_a["ships"] as Dictionary).size() != 5:
		failures.append("Expected 5 ships")
	if (run_a["fleets"] as Dictionary).size() != 1:
		failures.append("Expected 1 fleet")

	# Check fleet arrival
	var fleet_dict: Dictionary = (run_a["fleets"] as Dictionary).get("1", {})
	if int(fleet_dict.get("system_id", -1)) != 2:
		failures.append("Expected fleet 1 at system 2, got %s" % str(fleet_dict.get("system_id", -1)))
	if bool(fleet_dict.get("in_transit", true)) != false:
		failures.append("Expected fleet 1 to have completed transit")

	# Check events
	var events: Array = run_a.get("event_log", [])
	var saw_departed: bool = false
	var saw_rejected: bool = false
	var saw_arrived: bool = false
	for ev_var: Variant in events:
		var ev: Dictionary = ev_var as Dictionary
		var ev_type: String = str(ev.get("event_type", ""))
		if ev_type == SimEvent.TYPE_FLEET_DEPARTED:
			saw_departed = true
		elif ev_type == SimEvent.TYPE_ORDER_REJECTED:
			saw_rejected = true
		elif ev_type == SimEvent.TYPE_FLEET_ARRIVED:
			saw_arrived = true

	if not saw_departed:
		failures.append("Missing FleetDeparted event")
	if not saw_rejected:
		failures.append("Missing OrderRejected event")
	if not saw_arrived:
		failures.append("Missing FleetArrived event")

	var roll_a: int = int(run_a.get("last_heartbeat_roll", -1))
	var roll_diff: int = int(run_diff.get("last_heartbeat_roll", -1))

	# Check determinism
	if json_a != json_b:
		failures.append("Determinism check failed: same seed produced different state/events")
	if roll_a == roll_diff:
		failures.append("Seed sensitivity check failed: different seed produced identical last_heartbeat_roll (%d)" % roll_a)

	print("=== RTS Sim Headless Verification (Slice 1) ===")
	print("Final tick: %d" % int(run_a["tick"]))
	print("Fleet 1 location: system %d (in_transit=%s)" % [int(fleet_dict["system_id"]), str(fleet_dict["in_transit"])])
	print("Events recorded: %d" % events.size())
	for ev_var: Variant in events:
		var ev: Dictionary = ev_var as Dictionary
		print("  [tick %d] %s -> %s" % [int(ev["tick"]), str(ev["event_type"]), JSON.stringify(ev["data"])])
	print("Heartbeat roll (seed 4242): %s" % str(roll_a))
	print("Heartbeat roll (seed 9999): %s" % str(roll_diff))
	print("Determinism match (seed 4242 == 4242): %s" % str(json_a == json_b))
	print("Seed divergence (seed 4242 != 9999): %s" % str(roll_a != roll_diff))

	if failures.is_empty():
		print("PASS")
		quit(0)
	else:
		for f: String in failures:
			printerr("FAILURE: %s" % f)
		print("FAIL")
		quit(1)
