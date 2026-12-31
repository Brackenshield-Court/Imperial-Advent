extends SceneTree
## Slice 11 acceptance tests: logistics at scale, status board, upgradable shipyards,
## and fleet templates with auto-reinforcement and fleet merging.

var failures: Array[String] = []

const CMD: String = "res://sim/core/command.gd"


func _init() -> void:
	if _check_prerequisites():
		_test_serialization_defaults()
		_test_distance_limits()
		_test_stuck_detection()
		_test_status_board_ladder()
		_test_ship_classes_and_hull_scale()
		_test_shipyard_upgrades()
		_test_parallel_slipways()
		_test_templates_and_merge_commands()
		_test_auto_reinforcement()
		_test_reinforcement_fuel_fallback()
		_test_reinforcement_multi_leg()
		_test_reinforcement_stranded()
		_test_merge_guards()
		_test_review_ui()
		_test_multi_seed()
		_test_scale()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _has_method(path: String, method: String) -> bool:
	var script: Script = load(path) as Script
	if script == null:
		return false
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


func _constants(path: String) -> Dictionary:
	var script: Script = load(path) as Script
	return script.get_script_constant_map() if script != null else {}


func _check_prerequisites() -> bool:
	_check(Planet.new().to_dict().has("stock_max_jumps"), "Planet.to_dict() is missing stock_max_jumps")
	var fleet_data: Dictionary = Fleet.new().to_dict()
	for key: String in ["idle_ticks", "stuck_reason", "target_composition", "auto_reinforce", "reinforce_target_fleet_id"]:
		_check(fleet_data.has(key), "Fleet.to_dict() is missing %s" % key)
	var building_data: Dictionary = BuildingInstance.new().to_dict()
	_check(building_data.has("slipways") and building_data.has("max_hull_scale"), "BuildingInstance.to_dict() is missing shipyard upgrade fields")
	_check(ShipConstructionItem.new().to_dict().has("reinforce_fleet_id"), "ShipConstructionItem.to_dict() is missing reinforce_fleet_id")
	_check(ShipDesign.new().to_dict().has("hull_scale"), "ShipDesign.to_dict() is missing hull_scale")
	for method: String in ["upgrade_shipyard", "set_fleet_template", "set_auto_reinforce", "merge_fleets"]:
		_check(_has_method(CMD, method), "Command.%s is missing" % method)
	_check(_has_method("res://sim/systems/hauling_system.gd", "build_status_board"), "HaulingSystem.build_status_board is missing")
	_check(FileAccess.file_exists("res://sim/systems/reinforcement_system.gd"), "sim/systems/reinforcement_system.gd is missing")
	_check(FileAccess.file_exists("res://ui/views/logistics_board_view.gd"), "ui/views/logistics_board_view.gd is missing")
	var events: Dictionary = _constants("res://sim/core/sim_event.gd")
	for key: String in ["TYPE_HAULER_STUCK", "TYPE_SHIPYARD_UPGRADED", "TYPE_FLEET_TEMPLATE_SET", "TYPE_AUTO_REINFORCE_CHANGED", "TYPE_FLEETS_MERGED"]:
		_check(events.has(key), "SimEvent.%s is missing" % key)
	_check(int(_constants("res://sim/systems/hauling_system.gd").get("STUCK_THRESHOLD_TICKS", -1)) == 12, "STUCK_THRESHOLD_TICKS must be 12")
	return failures.is_empty()


# ---------------------------------------------------------------- fixtures

# Systems 1..6 form a chain; system 7 is disconnected.
func _world() -> WorldState:
	var state: WorldState = WorldState.new(5)
	state.home_system_id = 1
	for id: int in range(1, 8):
		state.systems[id] = StarSystem.new(id, "System %d" % id)
	for id: int in range(1, 6):
		state.lanes[id] = Lane.new(id, id, id + 1, 2, 20)
		(state.systems[id] as StarSystem).lane_ids.append(id)
		(state.systems[id + 1] as StarSystem).lane_ids.append(id)
	NewGameSetup.register_test_ship_classes(state)
	return state


func _design_for(state: WorldState, class_id: String) -> int:
	var ids: Array = state.ship_designs.keys()
	ids.sort()
	for key: Variant in ids:
		if (state.ship_designs[key] as ShipDesign).class_id == class_id:
			return int(key)
	return -1


func _planet(state: WorldState, id: int, system_id: int, stock: Dictionary = {}, owner: int = 1) -> Planet:
	var p: Planet = Planet.new(id, "Planet %d" % id, system_id, id, "rocky", 4)
	p.owner_id = owner
	p.settlement_type = "colony" if owner == 1 else ""
	p.stockpile = stock.duplicate()
	state.planets[id] = p
	(state.systems[system_id] as StarSystem).planet_ids.append(id)
	return p


func _shipyard(state: WorldState, planet: Planet) -> BuildingInstance:
	var defs: Dictionary = ContentLoader.load_buildings()
	var b: BuildingInstance = EconomySystem.create_building(state, planet, defs["shipyard"] as Dictionary)
	EconomySystem.create_building(state, planet, defs["solar_array"] as Dictionary)
	EconomySystem.create_building(state, planet, defs["solar_array"] as Dictionary)
	EconomySystem.update_energy(planet, defs)
	return b


func _fleet(state: WorldState, id: int, system_id: int, class_id: String = "TEST-hauler", fuel: int = -1, automatic: bool = true) -> Fleet:
	var design_id: int = _design_for(state, class_id)
	var ship: Ship = Ship.new(id, "Ship %d" % id, design_id)
	var design: ShipDesign = state.ship_designs[design_id] as ShipDesign
	ship.fuel = design.fuel_capacity if fuel < 0 else fuel
	state.ships[id] = ship
	var ids: Array[int] = [id]
	var f: Fleet = Fleet.new(id, "Fleet %d" % id, system_id, ids)
	f.auto_haul = automatic and design.role == "hauler"
	state.fleets[id] = f
	return f


func _cmd(e: SimulationEngine, method: String, args: Array) -> void:
	var script: Script = load(CMD) as Script
	var full: Array = [e.state.tick, 0]
	full.append_array(args)
	e.enqueue_command(script.callv(method, full) as Command)


func _target(e: SimulationEngine, planet: int, resource: String, target: int, keep: int = -1, max_jumps: int = 0, priority: int = 1) -> void:
	_cmd(e, "set_stock_target", [planet, resource, target, priority, keep, max_jumps])


func _events(events: Array[SimEvent], kind: String) -> Array[SimEvent]:
	var result: Array[SimEvent] = []
	for ev: SimEvent in events:
		if ev.event_type == kind:
			result.append(ev)
	return result


func _run(e: SimulationEngine, ticks: int) -> void:
	for _i: int in ticks:
		e.step()


func _rejections(state: WorldState) -> Array[String]:
	var reasons: Array[String] = []
	for ev: SimEvent in _events(state.event_log, "OrderRejected"):
		reasons.append(str(ev.data.get("reason", "")))
	return reasons


func _board(e: SimulationEngine) -> Dictionary:
	var script: Script = load("res://sim/systems/hauling_system.gd") as Script
	var hauling: RefCounted = script.new() as RefCounted
	var owned: Dictionary = e.get("_owned_planet_ids") as Dictionary
	var haulers: Dictionary = e.get("_auto_hauler_fleet_ids") as Dictionary
	return hauling.call("build_status_board", e.state, Callable(e, "find_route"), owned, haulers) as Dictionary


func _shortage(board: Dictionary, planet_id: int, resource: String) -> Dictionary:
	for entry: Variant in board.get("shortages", []):
		var d: Dictionary = entry
		if int(d.get("planet_id", -1)) == planet_id and str(d.get("resource_id", "")) == resource:
			return d
	return {}


func _hauler_entry(board: Dictionary, fleet_id: int) -> Dictionary:
	for entry: Variant in board.get("haulers", []):
		var d: Dictionary = entry
		if int(d.get("fleet_id", -1)) == fleet_id:
			return d
	return {}


# ---------------------------------------------------------------- tests

func _test_serialization_defaults() -> void:
	var p: Planet = Planet.new(1, "P", 1, 0, "rocky")
	_check((p.to_dict()["stock_max_jumps"] as Dictionary).is_empty(), "stock_max_jumps defaults to empty (unlimited)")
	p.stock_max_jumps = {"tungsten": 2, "fuel": 1}
	var keys: Array = (p.to_dict()["stock_max_jumps"] as Dictionary).keys()
	_check(keys == ["fuel", "tungsten"], "stock_max_jumps serializes in sorted key order")
	var b: BuildingInstance = BuildingInstance.new(1, "shipyard", "orbital")
	_check(b.slipways == 1 and b.max_hull_scale == 2, "Fresh shipyards default to 1 slipway and hull scale 2")
	var f: Fleet = Fleet.new()
	_check(f.idle_ticks == 0 and f.stuck_reason == "" and not f.auto_reinforce and f.reinforce_target_fleet_id == -1, "Fleet reinforcement defaults")
	f.target_composition = {"TEST-scout": 2, "TEST-hauler": 1}
	_check((f.to_dict()["target_composition"] as Dictionary).keys() == ["TEST-hauler", "TEST-scout"], "target_composition serializes sorted")
	_check(ShipConstructionItem.new().reinforce_fleet_id == -1, "reinforce_fleet_id defaults to -1")
	_check(ShipDesign.new().hull_scale == 1, "ShipDesign.hull_scale defaults to 1")

	# Deterministic snapshots across two identical runs.
	var snapshots: Array[String] = []
	for _i: int in 2:
		var w: Dictionary = _reinforcement_world()
		var e: SimulationEngine = w["engine"]
		_run(e, 60)
		snapshots.append(JSON.stringify(e.state.to_dict()))
	_check(snapshots[0] == snapshots[1], "Slice 11 runs must be deterministic")
	_check(snapshots[0].contains("\"stock_max_jumps\"") and snapshots[0].contains("\"target_composition\"") and snapshots[0].contains("\"slipways\""), "World snapshot includes new Slice 11 fields")


func _distance_world(max_jumps: int) -> Dictionary:
	var state: WorldState = _world()
	var source: Planet = _planet(state, 1, 1, {"titanium": 100, "fuel": 100})
	var dest: Planet = _planet(state, 2, 3, {"fuel": 50})
	source.stock_targets = {"titanium": 0}
	source.stock_keep = {"titanium": 0}
	var e: SimulationEngine = SimulationEngine.new(state)
	_target(e, dest.id, "titanium", 20, 20, max_jumps)
	_fleet(state, 1, 1)
	e.set_state(state)
	return {"state": state, "engine": e, "source": source, "dest": dest}


func _test_distance_limits() -> void:
	var w: Dictionary = _distance_world(1)
	var e: SimulationEngine = w["engine"]
	var state: WorldState = w["state"]
	var dest: Planet = w["dest"]
	e.step()
	_check(int(dest.stock_max_jumps.get("titanium", -1)) == 1, "SetStockTarget stores max_jumps")
	var set_events: Array[SimEvent] = _events(state.event_log, "StockTargetSet")
	_check(set_events.size() == 1 and int(set_events[0].data.get("max_jumps", -1)) == 1, "StockTargetSet reports max_jumps")
	_run(e, 40)
	_check(dest.get_stockpile("titanium") == 0, "max_jumps = 1 ignores surplus 2 hops away")
	_check(_events(state.event_log, "HaulAssigned").is_empty(), "No haul job is assigned beyond the jump limit")
	var board: Dictionary = _board(e)
	var shortage: Dictionary = _shortage(board, dest.id, "titanium")
	_check(str(shortage.get("starvation_reason", "")) == "Surplus exceeds max jump limit (1 hops)", "Board explains the jump limit, got '%s'" % str(shortage.get("starvation_reason", "")))
	_check(int(shortage.get("max_jumps", -1)) == 1, "Board reports max_jumps")

	_target(e, dest.id, "titanium", 20, 20, 2)
	_run(e, 40)
	_check(dest.get_stockpile("titanium") >= 20, "Raising max_jumps to 2 delivers the cargo")

	var w2: Dictionary = _distance_world(0)
	_run(w2["engine"], 40)
	_check((w2["dest"] as Planet).get_stockpile("titanium") >= 20, "max_jumps = 0 is unlimited")

	var w3: Dictionary = _distance_world(0)
	var e3: SimulationEngine = w3["engine"]
	_target(e3, 2, "titanium", 20, 20, -3)
	e3.step()
	_check(_rejections(e3.state).is_empty(), "Negative max_jumps preserves the stored limit without rejecting the order")
	_check(int((w3["dest"] as Planet).stock_max_jumps.get("titanium", -1)) == 0, "Negative max_jumps leaves the limit unchanged")

	var w5: Dictionary = _distance_world(2)
	var e5: SimulationEngine = w5["engine"]
	var d5: Planet = w5["dest"]
	e5.step()
	_check(int(d5.stock_max_jumps.get("titanium", -1)) == 2, "Initial limit of 2 is stored")
	var omitted: Command = Command.set_stock_target(e5.state.tick, 0, 2, "titanium", 25, 1, 25)
	_check(not omitted.payload.has("max_jumps"), "Omitted max_jumps is not included in the command payload")
	e5.enqueue_command(omitted)
	e5.step()
	_check(int(d5.stock_max_jumps.get("titanium", -1)) == 2 and int(d5.stock_targets.get("titanium", -1)) == 25, "Later SetStockTarget without max_jumps keeps the earlier limit of 2")
	var last: Array[SimEvent] = _events(e5.state.event_log, "StockTargetSet")
	_check(int(last[last.size() - 1].data.get("max_jumps", -1)) == 2, "StockTargetSet reports the retained limit")
	e5.enqueue_command(Command.new(e5.state.tick, 0, Command.TYPE_SET_STOCK_TARGET, {
		"planet_id": 2, "resource_id": "titanium", "target": 25, "priority": 1, "keep": 25, "max_jumps": -1,
	}))
	e5.step()
	_check(int(d5.stock_max_jumps.get("titanium", -1)) == 2, "Negative max_jumps keeps the earlier limit of 2")
	_target(e5, 2, "titanium", 25, 25, 0)
	e5.step()
	_check(int(d5.stock_max_jumps.get("titanium", -1)) == 0, "Explicit max_jumps of 0 restores unlimited delivery")

	# Legacy callers that omit max_jumps keep unlimited delivery.
	var w4: Dictionary = _distance_world(0)
	var e4: SimulationEngine = w4["engine"]
	e4.state.command_queue.clear()
	e4.enqueue_command(Command.set_stock_target(0, 0, 2, "titanium", 20, 1, 20))
	_run(e4, 40)
	_check((w4["dest"] as Planet).get_stockpile("titanium") >= 20, "Legacy SetStockTarget without max_jumps stays unlimited")


func _test_stuck_detection() -> void:
	var state: WorldState = _world()
	var home: Planet = _planet(state, 1, 1, {"fuel": 50})
	var dest: Planet = _planet(state, 2, 2, {})
	home.stock_targets = {"titanium": 0}
	home.stock_keep = {"titanium": 0}
	dest.stock_targets = {"titanium": 10}
	var hauler: Fleet = _fleet(state, 1, 1)
	var e: SimulationEngine = SimulationEngine.new(state)
	e.set_state(state)
	_run(e, 11)
	_check(_events(state.event_log, "HaulerStuck").is_empty(), "No HaulerStuck before 12 blocked ticks")
	_run(e, 1)
	var stuck: Array[SimEvent] = _events(state.event_log, "HaulerStuck")
	_check(stuck.size() == 1, "HaulerStuck is emitted after 12 blocked ticks, got %d" % stuck.size())
	if stuck.size() == 1:
		_check(int(stuck[0].data.get("fleet_id", -1)) == 1 and int(stuck[0].data.get("idle_ticks", -1)) >= 12, "HaulerStuck carries fleet and idle ticks")
		_check(str(stuck[0].data.get("reason", "")) == "Skipped: no surplus offers", "HaulerStuck reports the blocking decision")
	_check(hauler.stuck_reason == "Skipped: no surplus offers" and hauler.idle_ticks >= 12, "Fleet records stuck_reason and idle_ticks")
	_run(e, 20)
	_check(_events(state.event_log, "HaulerStuck").size() == 1, "HaulerStuck is emitted once per blocking reason")
	var entry: Dictionary = _hauler_entry(_board(e), 1)
	_check(str(entry.get("status", "")) == "stuck", "Status board shows the hauler as stuck, got '%s'" % str(entry.get("status", "")))

	# Supply appears: the hauler works again and clears its stuck state.
	home.stockpile["titanium"] = 50
	_run(e, 30)
	_check(dest.get_stockpile("titanium") >= 10, "Unblocked hauler delivers")
	_check(hauler.stuck_reason == "", "Stuck reason clears once the hauler works again")

	# A hauler with no demand is idle, not stuck.
	var s2: WorldState = _world()
	_planet(s2, 1, 1, {"fuel": 50})
	var idle: Fleet = _fleet(s2, 1, 1)
	var e2: SimulationEngine = SimulationEngine.new(s2)
	e2.set_state(s2)
	_run(e2, 30)
	_check(_events(s2.event_log, "HaulerStuck").is_empty() and idle.stuck_reason == "", "Haulers with no unmet demand are not flagged stuck")
	_check(idle.idle_ticks >= 12, "Idle haulers still count idle ticks")
	_check(str(_hauler_entry(_board(e2), 1).get("status", "")) == "idle", "Status board shows an idle hauler")


func _ladder_world() -> Dictionary:
	var state: WorldState = _world()
	var dest: Planet = _planet(state, 1, 3, {})
	var e: SimulationEngine = SimulationEngine.new(state)
	return {"state": state, "engine": e, "dest": dest}


func _reason(e: SimulationEngine, planet_id: int, resource: String) -> String:
	return str(_shortage(_board(e), planet_id, resource).get("starvation_reason", "<none>"))


func _test_status_board_ladder() -> void:
	# 2. No surplus offered anywhere.
	var w: Dictionary = _ladder_world()
	var e: SimulationEngine = w["engine"]
	var state: WorldState = w["state"]
	var dest: Planet = w["dest"]
	dest.stock_targets = {"titanium": 10}
	_fleet(state, 1, 3)
	e.set_state(state)
	e.step()
	_check(_reason(e, 1, "titanium") == "No surplus offered anywhere", "Ladder: no surplus, got '%s'" % _reason(e, 1, "titanium"))

	# 3. Surplus beyond the jump limit.
	var source: Planet = _planet(state, 2, 1, {"titanium": 50})
	source.stock_targets = {"titanium": 0}
	source.stock_keep = {"titanium": 0}
	dest.stock_max_jumps = {"titanium": 1}
	e.refresh_planet_tracking(source.id)
	_check(_reason(e, 1, "titanium") == "Surplus exceeds max jump limit (1 hops)", "Ladder: jump limit, got '%s'" % _reason(e, 1, "titanium"))

	# 4. Surplus on a disconnected system.
	dest.stock_max_jumps = {}
	e.refresh_planet_tracking(source.id)
	source.system_id = 7
	(state.systems[1] as StarSystem).planet_ids.erase(2)
	(state.systems[7] as StarSystem).planet_ids.append(2)
	_check(_reason(e, 1, "titanium") == "No reachable route from surplus planets", "Ladder: unreachable, got '%s'" % _reason(e, 1, "titanium"))

	# 6. Haulers lack fuel range (checked before restoring reachability for 5).
	source.system_id = 1
	(state.systems[7] as StarSystem).planet_ids.erase(2)
	(state.systems[1] as StarSystem).planet_ids.append(2)
	var hauler: Fleet = state.fleets[1] as Fleet
	var design: ShipDesign = state.ship_designs[(state.ships[1] as Ship).design_id] as ShipDesign
	var saved_capacity: int = design.fuel_capacity
	design.fuel_capacity = design.fuel_burn_per_jump
	_check(_reason(e, 1, "titanium") == "Auto-haulers lack fuel range", "Ladder: fuel range, got '%s'" % _reason(e, 1, "titanium"))
	design.fuel_capacity = saved_capacity

	# 5. No auto-haulers.
	hauler.auto_haul = false
	e.refresh_hauler_tracking(1)
	_check(_reason(e, 1, "titanium") == "No auto-haulers available", "Ladder: no haulers, got '%s'" % _reason(e, 1, "titanium"))
	hauler.auto_haul = true
	e.refresh_hauler_tracking(1)

	# 7. Waiting.
	_check(_reason(e, 1, "titanium") == "Waiting for auto-haulers (busy or refuelling)", "Ladder: waiting, got '%s'" % _reason(e, 1, "titanium"))

	# 1. Covered by in-transit haulers.
	hauler.haul_job = {"resource_id": "titanium", "amount": 10, "source_planet_id": 2, "dest_planet_id": 1, "phase": "to_pickup"}
	var shortage: Dictionary = _shortage(_board(e), 1, "titanium")
	_check(str(shortage.get("starvation_reason", "")) == "Covered by in-transit haulers", "Ladder: covered, got '%s'" % str(shortage.get("starvation_reason", "")))
	_check(int(shortage.get("in_transit_in", -1)) == 10 and int(shortage.get("unmet_deficit", -1)) == 0, "Board reports in-transit amounts and unmet deficit")
	var board: Dictionary = _board(e)
	var assignments: Array = board.get("assignments", [])
	_check(assignments.size() == 1 and str((assignments[0] as Dictionary).get("phase", "")) == "to_pickup", "Board lists active assignments")
	var before: String = JSON.stringify(state.to_dict())
	_board(e)
	_check(JSON.stringify(state.to_dict()) == before, "build_status_board is read-only")
	for key: String in ["planet_id", "planet_name", "system_id", "resource_id", "stock", "target", "priority", "max_jumps", "in_transit_in", "unmet_deficit", "starvation_reason"]:
		_check(shortage.has(key), "Shortage entry is missing %s" % key)


func _test_ship_classes_and_hull_scale() -> void:
	var classes: Dictionary = ContentLoader.load_ship_classes()
	_check(classes.size() == 5 and classes.has("TEST-freighter"), "Five ship classes including TEST-freighter")
	if classes.has("TEST-freighter"):
		var f: Dictionary = classes["TEST-freighter"]
		_check(int(f.get("hull_scale", -1)) == 3 and str(f.get("role", "")) == "hauler", "TEST-freighter is a tier-3 hauler")
		_check(int(f.get("cargo_capacity", -1)) == 120 and int(f.get("build_ticks", -1)) == 30 and int(f.get("fuel_capacity", -1)) == 72, "TEST-freighter stats match the spec")
		_check(f.get("build_cost", {}) == {"hull_parts": 8, "titanium": 80, "tungsten": 35}, "TEST-freighter build cost")
	for pair: Array in [["TEST-scout", 1], ["TEST-hauler", 1], ["TEST-outpost", 2], ["TEST-colony", 2]]:
		if classes.has(pair[0]):
			_check(int((classes[pair[0]] as Dictionary).get("hull_scale", -1)) == int(pair[1]), "%s hull_scale is %d" % [pair[0], int(pair[1])])
	var state: WorldState = _world()
	var freighter: int = _design_for(state, "TEST-freighter")
	_check(freighter >= 0 and (state.ship_designs[freighter] as ShipDesign).hull_scale == 3, "Registered designs carry hull_scale")


func _shipyard_world() -> Dictionary:
	var state: WorldState = _world()
	var home: Planet = _planet(state, 1, 1, {"titanium": 1000, "tungsten": 1000, "hull_parts": 200, "fuel": 100})
	var yard: BuildingInstance = _shipyard(state, home)
	var e: SimulationEngine = SimulationEngine.new(state)
	return {"state": state, "engine": e, "home": home, "yard": yard}


func _test_shipyard_upgrades() -> void:
	var w: Dictionary = _shipyard_world()
	var e: SimulationEngine = w["engine"]
	var state: WorldState = w["state"]
	var home: Planet = w["home"]
	var yard: BuildingInstance = w["yard"]
	_check(yard.slipways == 1 and yard.max_hull_scale == 2, "Fresh shipyard starts at slipways 1, scale 2")
	e.enqueue_command(Command.queue_ship(0, 0, home.id, "TEST-freighter"))
	e.step()
	_check(home.ship_queue.is_empty() and _rejections(state).size() == 1, "Fresh shipyard rejects TEST-freighter (hull scale 3)")

	var titanium_before: int = home.get_stockpile("titanium")
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "hull_scale"])
	e.step()
	_check(yard.max_hull_scale == 3, "Hull scale upgrade raises max_hull_scale to 3")
	_check(home.get_stockpile("titanium") == titanium_before - 120 and home.get_stockpile("tungsten") == 1000 - 50 and home.get_stockpile("hull_parts") == 200 - 8, "Hull scale upgrade costs 60/25/4 times the current tier")
	_check(_events(state.event_log, "ShipyardUpgraded").size() == 1, "ShipyardUpgraded is emitted")
	e.enqueue_command(Command.queue_ship(state.tick, 0, home.id, "TEST-freighter"))
	e.step()
	_check(home.ship_queue.size() == 1, "Upgraded shipyard queues TEST-freighter")

	titanium_before = home.get_stockpile("titanium")
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "slipway"])
	e.step()
	_check(yard.slipways == 2, "Slipway upgrade adds a slipway")
	_check(home.get_stockpile("titanium") == titanium_before - 40, "First slipway upgrade costs 40 titanium")

	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "slipway"])
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "slipway"])
	_run(e, 2)
	_check(yard.slipways == 4, "Slipways reach 4")
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "slipway"])
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "hull_scale"])
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "hull_scale"])
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "warp"])
	_run(e, 3)
	_check(yard.slipways == 4 and yard.max_hull_scale == 4, "Slipways and hull scale cap at 4")
	_check(_rejections(state).size() == 4, "Capped upgrades and unknown upgrade types are rejected, got %s" % str(_rejections(state)))

	yard.paused = true
	yard.slipways = 1
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "slipway"])
	e.step()
	_check(yard.slipways == 1, "Paused shipyards cannot be upgraded")
	yard.paused = false
	var poor: int = home.get_stockpile("titanium")
	home.stockpile["titanium"] = 0
	_cmd(e, "upgrade_shipyard", [home.id, yard.id, "slipway"])
	e.step()
	_check(yard.slipways == 1 and home.get_stockpile("titanium") == 0, "Unfunded upgrades are rejected without partial deduction")
	home.stockpile["titanium"] = poor


func _build_two(slipways: int) -> int:
	var w: Dictionary = _shipyard_world()
	var e: SimulationEngine = w["engine"]
	var state: WorldState = w["state"]
	var home: Planet = w["home"]
	(w["yard"] as BuildingInstance).slipways = slipways
	e.enqueue_command(Command.queue_ship(0, 0, home.id, "TEST-scout"))
	e.enqueue_command(Command.queue_ship(0, 1, home.id, "TEST-scout"))
	var ticks: int = 0
	while ticks < 60 and _events(state.event_log, "ShipCompleted").size() < 2:
		e.step()
		ticks += 1
	return ticks


func _test_parallel_slipways() -> void:
	var single: int = _build_two(1)
	var dual: int = _build_two(2)
	_check(single < 60 and dual < 60, "Both shipyards finish two scouts")
	_check(dual * 2 <= single + 2 and dual < single, "Two slipways finish two queued ships in about half the ticks (%d vs %d)" % [dual, single])

	# A large ship the yard cannot build does not block smaller ships behind it.
	var w: Dictionary = _shipyard_world()
	var e: SimulationEngine = w["engine"]
	var home: Planet = w["home"]
	var big: ShipConstructionItem = ShipConstructionItem.new(e.state.next_ship_construction_id, "TEST-freighter", 30)
	e.state.next_ship_construction_id += 1
	var small: ShipConstructionItem = ShipConstructionItem.new(e.state.next_ship_construction_id, "TEST-scout", 10)
	e.state.next_ship_construction_id += 1
	home.ship_queue.append(big)
	home.ship_queue.append(small)
	_run(e, 12)
	_check(_events(e.state.event_log, "ShipCompleted").size() == 1 and big.ticks_remaining == 30, "Slipways skip queued ships above their hull scale")


func _test_templates_and_merge_commands() -> void:
	var state: WorldState = _world()
	_planet(state, 1, 1, {})
	var a: Fleet = _fleet(state, 1, 1, "TEST-scout", -1, false)
	var b: Fleet = _fleet(state, 2, 1, "TEST-scout", -1, false)
	var c: Fleet = _fleet(state, 3, 2, "TEST-scout", -1, false)
	b.cargo = {"titanium": 5}
	var e: SimulationEngine = SimulationEngine.new(state)
	_cmd(e, "set_fleet_template", [a.id, "TEST-scout", 3])
	_cmd(e, "set_auto_reinforce", [a.id, true])
	_run(e, 1)
	_check(int(a.target_composition.get("TEST-scout", 0)) == 3 and a.auto_reinforce, "Template and auto-reinforce are stored")
	_check(_events(state.event_log, "FleetTemplateSet").size() == 1 and _events(state.event_log, "AutoReinforceChanged").size() == 1, "Template events are emitted")
	_check((e.get("_auto_reinforce_fleet_ids") as Dictionary).has(a.id), "Auto-reinforce fleets are tracked")
	_cmd(e, "set_fleet_template", [a.id, "TEST-scout", 0])
	_cmd(e, "set_fleet_template", [a.id, "TEST-hauler", -1])
	_run(e, 2)
	_check(not a.target_composition.has("TEST-scout"), "Target count 0 erases the template entry")
	_check(_rejections(state).size() == 1, "Negative target counts are rejected")

	_cmd(e, "merge_fleets", [b.id, c.id])
	_cmd(e, "merge_fleets", [a.id, a.id])
	_run(e, 2)
	_check(state.fleets.has(b.id) and _rejections(state).size() == 3, "Merging fleets in different systems or a fleet with itself is rejected")
	_cmd(e, "merge_fleets", [b.id, a.id])
	e.step()
	_check(not state.fleets.has(b.id) and a.ship_ids.size() == 2 and int(a.cargo.get("titanium", 0)) == 5, "Merge moves ships and cargo into the target fleet")
	_check(_events(state.event_log, "FleetsMerged").size() == 1, "FleetsMerged is emitted")
	_check(not (e.get("_idle_fleet_ids") as Dictionary).has(b.id), "Merged source leaves engine tracking")


func _reinforcement_world() -> Dictionary:
	var state: WorldState = _world()
	var home: Planet = _planet(state, 1, 1, {"titanium": 500, "tungsten": 300, "hull_parts": 50, "fuel": 200})
	_shipyard(state, home)
	var parent: Fleet = _fleet(state, 1, 2, "TEST-scout", -1, false)
	var e: SimulationEngine = SimulationEngine.new(state)
	_cmd(e, "set_fleet_template", [parent.id, "TEST-scout", 2])
	_cmd(e, "set_auto_reinforce", [parent.id, true])
	return {"state": state, "engine": e, "home": home, "parent": parent}


func _test_auto_reinforcement() -> void:
	var w: Dictionary = _reinforcement_world()
	var e: SimulationEngine = w["engine"]
	var state: WorldState = w["state"]
	var parent: Fleet = w["parent"]
	var queued_tick: int = -1
	for _i: int in 120:
		e.step()
		if queued_tick < 0 and not _events(state.event_log, "ShipQueued").is_empty():
			queued_tick = state.tick
		if parent.ship_ids.size() >= 2:
			break
	_check(parent.ship_ids.size() == 2, "Auto-reinforcement builds and merges a replacement scout, parent has %d ships" % parent.ship_ids.size())
	var queued: Array[SimEvent] = _events(state.event_log, "ShipQueued")
	_check(queued.size() == 1, "Exactly one replacement is queued, got %d" % queued.size())
	_check(_events(state.event_log, "FleetsMerged").size() == 1, "Replacement merges into the parent fleet")
	_check(_rejections(state).is_empty(), "Reinforcement issues no rejected orders: %s" % str(_rejections(state)))
	_check(state.fleets.size() == 1, "Replacement fleet is removed after merging")
	_check((e.get("_reinforcing_fleet_ids") as Dictionary).is_empty(), "Merged replacements leave reinforcement tracking")
	_run(e, 20)
	_check(_events(state.event_log, "ShipQueued").size() == 1, "A fleet at its template queues nothing more")

	# Turning auto-reinforce off stops new orders.
	var w2: Dictionary = _reinforcement_world()
	var e2: SimulationEngine = w2["engine"]
	_cmd(e2, "set_auto_reinforce", [1, false])
	_run(e2, 20)
	_check(_events(e2.state.event_log, "ShipQueued").is_empty(), "Disabled auto-reinforce queues nothing")
	_check(not (e2.get("_auto_reinforce_fleet_ids") as Dictionary).has(1), "Disabled fleets leave auto-reinforce tracking")


func _test_reinforcement_fuel_fallback() -> void:
	var w: Dictionary = _reinforcement_world()
	var e: SimulationEngine = w["engine"]
	var state: WorldState = w["state"]
	var home: Planet = w["home"]
	var parent: Fleet = w["parent"]
	parent.system_id = 6
	home.stockpile["fuel"] = 0
	var scout_design: ShipDesign = state.ship_designs[_design_for(state, "TEST-scout")] as ShipDesign
	var scout_capacity: int = scout_design.fuel_capacity
	scout_design.fuel_capacity = 0
	var replacement_id: int = -1
	for _i: int in 60:
		e.step()
		for key: Variant in state.fleets:
			var f: Fleet = state.fleets[key]
			if f.reinforce_target_fleet_id == parent.id:
				replacement_id = f.id
		if replacement_id >= 0:
			break
	scout_design.fuel_capacity = scout_capacity
	_check(replacement_id >= 0, "Replacement fleet spawns with reinforce_target_fleet_id")
	if replacement_id < 0:
		return
	var replacement: Fleet = state.fleets[replacement_id] as Fleet
	_check(not replacement.auto_haul, "Replacement fleets are not auto-haulers")
	# Isolate this replacement: a stranded ship otherwise causes another order.
	parent.auto_reinforce = false
	for ship_id: int in replacement.ship_ids:
		(state.ships[ship_id] as Ship).fuel = 0
	_run(e, 30)
	_check(replacement.system_id == 1 and not replacement.in_transit, "Fuel-starved replacement waits at the shipyard")
	_check(_rejections(state).is_empty(), "Fuel-starved replacement does not spam rejected orders: %s" % str(_rejections(state)))
	home.stockpile["fuel"] = 200
	for _i: int in 150:
		e.step()
		if parent.ship_ids.size() >= 2:
			break
	_check(parent.ship_ids.size() == 2, "Replacement refuels, flies to the distant parent, and merges")
	_check(_rejections(state).is_empty(), "Long reinforcement trip issues no rejected orders: %s" % str(_rejections(state)))


# Extends the fixture with a long chain. Returns the systems in chain order.
func _long_chain(state: WorldState) -> Array[int]:
	var chain: Array[int] = [1, 2, 3, 4, 5, 6]
	for id: int in range(8, 22):
		state.systems[id] = StarSystem.new(id, "System %d" % id)
		var previous: int = chain[chain.size() - 1]
		state.lanes[id] = Lane.new(id, previous, id, 2, 20)
		(state.systems[previous] as StarSystem).lane_ids.append(id)
		(state.systems[id] as StarSystem).lane_ids.append(id)
		chain.append(id)
	return chain


func _long_world() -> Dictionary:
	var state: WorldState = _world()
	var chain: Array[int] = _long_chain(state)
	var home: Planet = _planet(state, 1, 1, {"titanium": 500, "tungsten": 300, "hull_parts": 50})
	_shipyard(state, home)
	var parent: Fleet = _fleet(state, 1, chain[2], "TEST-scout", -1, false)
	return {"state": state, "chain": chain, "home": home, "parent": parent}


func _test_reinforcement_multi_leg() -> void:
	var w: Dictionary = _long_world()
	var state: WorldState = w["state"]
	var chain: Array[int] = w["chain"]
	var parent: Fleet = w["parent"]
	parent.system_id = chain[19]
	_planet(state, 2, chain[3], {"fuel": 200})
	_planet(state, 3, chain[7], {"fuel": 200})
	_planet(state, 4, chain[8], {"fuel": 200}, 0)
	_planet(state, 5, chain[14], {"fuel": 200})
	parent.target_composition = {"TEST-scout": 2}
	parent.auto_reinforce = true
	var e: SimulationEngine = SimulationEngine.new(state)
	var start: int = state.event_log.size()
	for _i: int in 250:
		e.step()
		if parent.ship_ids.size() >= 2:
			break
	_check(parent.ship_ids.size() == 2, "Multi-leg replacement reaches and merges into its parent")
	var departures: Array[int] = []
	for ev: SimEvent in state.event_log.slice(start):
		if ev.event_type == "FleetArrived" and int(ev.data.get("fleet_id", -1)) != parent.id:
			departures.append(int(ev.data.get("system_id", -1)))
	_check(departures == [chain[7], chain[14], chain[19]], "Replacement stops at the farthest owned fuel system in range on each leg, got %s" % str(departures))
	_check(_events(state.event_log, "ReinforcementStranded").is_empty(), "Multi-leg replacement is not stranded")
	_no_rejections_slice11(state, "Multi-leg reinforcement")

	# A partially fueled replacement waits at a system that is supplying fuel.
	var w2: Dictionary = _long_world()
	var s2: WorldState = w2["state"]
	var c2: Array[int] = w2["chain"]
	var p2: Fleet = w2["parent"]
	p2.system_id = c2[10]
	_planet(s2, 2, c2[6], {"fuel": 200})
	var r2: Fleet = _fleet(s2, 2, 1, "TEST-scout", 0, false)
	(w2["home"] as Planet).stockpile["fuel"] = 200
	r2.reinforce_target_fleet_id = p2.id
	var e2: SimulationEngine = SimulationEngine.new(s2)
	e2.step()
	_check(not r2.in_transit and s2.command_queue.is_empty(), "Refuelling replacement waits for a fuller tank")
	_check(r2.reinforce_status == "Skipped: waiting to refuel", "Refuelling replacement records that it is waiting, got '%s'" % r2.reinforce_status)
	for _i: int in 150:
		e2.step()
		if p2.ship_ids.size() >= 2:
			break
	_check(p2.ship_ids.size() == 2, "Refuelled replacement completes its trip")
	_no_rejections_slice11(s2, "Refuelling reinforcement")


func _no_rejections_slice11(state: WorldState, label: String) -> void:
	_check(_rejections(state).is_empty(), "%s: unexpected rejected orders %s" % [label, str(_rejections(state))])


func _test_reinforcement_stranded() -> void:
	var w: Dictionary = _long_world()
	var state: WorldState = w["state"]
	var chain: Array[int] = w["chain"]
	var parent: Fleet = w["parent"]
	var alternate: Planet = _planet(state, 2, chain[18], {"titanium": 500, "tungsten": 300, "hull_parts": 50})
	var alternate_yard: BuildingInstance = _shipyard(state, alternate)
	alternate_yard.paused = true
	parent.target_composition = {"TEST-scout": 2}
	parent.auto_reinforce = true
	var e: SimulationEngine = SimulationEngine.new(state)
	for _i: int in 5:
		e.step()
		if not _events(state.event_log, "ShipQueued").is_empty():
			break
	_check(not _events(state.event_log, "ShipQueued").is_empty(), "Initial replacement is queued")
	# The parent moves beyond the range of the ship now under construction.
	parent.system_id = chain[19]
	var stranded: Fleet = null
	for _i: int in 30:
		e.step()
		for key: Variant in state.fleets:
			var f: Fleet = state.fleets[key] as Fleet
			if f.reinforce_target_fleet_id == parent.id:
				stranded = f
		if stranded != null:
			break
	_check(stranded != null, "Replacement spawns before becoming stranded")
	if stranded == null:
		return
	_run(e, 15)
	_check(stranded.system_id == 1 and not stranded.in_transit, "Stranded replacement stays where it is")
	_check(stranded.reinforce_status == "Stranded: route exceeds fuel range", "Stranded replacement records the reason")
	_check(str(stranded.to_dict().get("reinforce_status", "")) == "Stranded: route exceeds fuel range", "Stranded status is serialized")
	var evs: Array[SimEvent] = _events(state.event_log, "ReinforcementStranded")
	_check(evs.size() == 1, "ReinforcementStranded is emitted once, got %d" % evs.size())
	if evs.size() == 1:
		_check(int(evs[0].data.get("fleet_id", -1)) == stranded.id and str(evs[0].data.get("reason", "")) == "Stranded: route exceeds fuel range", "ReinforcementStranded reports fleet and reason")
	_check(_events(state.event_log, "ShipQueued").size() == 1, "No replacement is ordered from yards that cannot reach the parent")

	alternate_yard.paused = false
	e.step()
	var ordered: bool = false
	for cmd: Command in state.command_queue:
		if cmd.command_type == Command.TYPE_QUEUE_SHIP and int(cmd.payload.get("planet_id", -1)) == alternate.id and int(cmd.payload.get("reinforce_fleet_id", -1)) == parent.id:
			ordered = true
	_check(ordered, "Stranded ship no longer counts, so a reachable yard orders a replacement")
	_run(e, 120)
	_check(parent.ship_ids.size() == 2, "Replacement from the reachable yard merges into the parent")
	_check(_events(state.event_log, "ShipQueued").size() == 2, "Only one additional replacement is ordered")
	_check(_events(state.event_log, "ReinforcementStranded").size() == 1, "Stranded event does not repeat")
	_no_rejections_slice11(state, "Stranded reinforcement")

	var visible: Array[int] = []
	var panel: FleetPanel = FleetPanel.new()
	panel.refresh(state, e, visible, stranded.id, true, true)
	_check(_node_text(panel).contains("Stranded: route exceeds fuel range"), "FleetPanel shows the stranded status")
	panel.free()


func _test_merge_guards() -> void:
	# Each case: [busy fleet index (0 source, 1 target), uses haul job].
	for busy_index: int in [0, 1]:
		for hauling: bool in [true, false]:
			var state: WorldState = _world()
			var target: Fleet = _fleet(state, 1, 1, "TEST-hauler")
			var source: Fleet = _fleet(state, 2, 1, "TEST-hauler")
			var busy: Fleet = source if busy_index == 0 else target
			if hauling:
				busy.haul_job = {"resource_id": "titanium", "amount": 1, "source_planet_id": 1, "dest_planet_id": 2, "phase": "to_pickup"}
			else:
				busy.survey_ticks_remaining = 3
			var e: SimulationEngine = SimulationEngine.new(state)
			_cmd(e, "merge_fleets", [source.id, target.id])
			var evs: Array[SimEvent] = _events(e.step(), "OrderRejected")
			var expected: String = "active haul job" if hauling else "surveying"
			_check(evs.size() == 1 and str(evs[0].data.get("reason", "")).contains(expected), "Merge is rejected with a clear message when a fleet has %s" % expected)
			_check(state.fleets.has(source.id) and target.ship_ids.size() == 1 and source.ship_ids.size() == 1, "Rejected merge leaves both fleets unchanged")

	for target_auto: bool in [true, false]:
		var state: WorldState = _world()
		var target: Fleet = _fleet(state, 1, 1, "TEST-hauler", -1, target_auto)
		var source: Fleet = _fleet(state, 2, 1, "TEST-hauler", -1, not target_auto)
		var following: Fleet = _fleet(state, 3, 5, "TEST-scout", -1, false)
		following.reinforce_target_fleet_id = source.id
		var e: SimulationEngine = SimulationEngine.new(state)
		_cmd(e, "merge_fleets", [source.id, target.id])
		var evs: Array[SimEvent] = e.step()
		_check(_events(evs, "FleetsMerged").size() == 1, "Idle fleets can merge")
		_check(target.auto_haul == target_auto, "Merged fleet keeps the target's auto_haul setting")
		_check((e.get("_auto_hauler_fleet_ids") as Dictionary).has(target.id) == target_auto, "Merged fleet hauler tracking matches the target")
		_check(not (e.get("_auto_hauler_fleet_ids") as Dictionary).has(source.id), "Merged source leaves hauler tracking")
		_check(following.reinforce_target_fleet_id == target.id, "Replacement aimed at the merged source is redirected to the target")


func _test_review_ui() -> void:
	var w: Dictionary = _shipyard_world()
	var e: SimulationEngine = w["engine"]
	var state: WorldState = w["state"]
	var home: Planet = w["home"]
	var yard: BuildingInstance = w["yard"]
	e.enqueue_command(Command.set_building_paused(state.tick, 0, home.id, yard.id, true))
	e.step()
	_check(yard.paused, "Shipyard is paused")
	var view: PlanetView = PlanetView.new()
	view.bind_engine(e)
	view.refresh(state, home.id, true)
	_check(_node_text(view).contains("Max Scale Tier: 2 (paused)"), "PlanetView marks a paused shipyard's scale tier as paused")
	var build: Button = view.find_child("BuildShipButton", true, false) as Button
	_check(build != null and not build.disabled, "Paused shipyard still offers ship construction orders")
	e.enqueue_command(Command.queue_ship(state.tick, 0, home.id, "TEST-scout"))
	e.step()
	_check(home.ship_queue.size() == 1 and _rejections(state).is_empty(), "Paused shipyard continues to accept ship orders")
	view.free()


func _node_text(node: Node) -> String:
	var text: String = ""
	if node is Label:
		text += (node as Label).text + "\n"
	for child: Node in node.get_children():
		text += _node_text(child)
	return text


func _test_multi_seed() -> void:
	for seed_value: int in range(1, 6):
		var state: WorldState = NewGameSetup.create_default_game(seed_value, 30)
		var e: SimulationEngine = SimulationEngine.new(state)
		var home: Planet = null
		var ids: Array = state.planets.keys()
		ids.sort()
		for key: Variant in ids:
			if (state.planets[key] as Planet).owner_id == 1:
				home = state.planets[key]
		var parent_id: int = -1
		var fleet_ids: Array = state.fleets.keys()
		fleet_ids.sort()
		for key: Variant in fleet_ids:
			var f: Fleet = state.fleets[key]
			var design: ShipDesign = state.ship_designs[(state.ships[f.ship_ids[0]] as Ship).design_id] as ShipDesign
			if design.role == "scout" and f.system_id == home.system_id:
				parent_id = f.id
		var yard: BuildingInstance = null
		for b: BuildingInstance in home.buildings:
			if b.building_id == "shipyard":
				yard = b
		if yard == null:
			yard = _shipyard(state, home)
		home.stockpile["titanium"] = 500
		home.stockpile["tungsten"] = 300
		home.stockpile["hull_parts"] = 50
		home.stockpile["fuel"] = 300
		_check(parent_id >= 0, "Seed %d: default game has a scout at home" % seed_value)
		if parent_id < 0:
			continue
		var parent: Fleet = state.fleets[parent_id] as Fleet
		var neighbour: int = -1
		var system: StarSystem = state.systems[home.system_id] as StarSystem
		for lane_id: int in system.lane_ids:
			var lane: Lane = state.lanes[lane_id] as Lane
			neighbour = lane.system_b_id if lane.system_a_id == home.system_id else lane.system_a_id
			break
		parent.system_id = neighbour
		var before: int = parent.ship_ids.size()
		_cmd(e, "set_fleet_template", [parent_id, "TEST-scout", before + 1])
		_cmd(e, "set_auto_reinforce", [parent_id, true])
		for _i: int in 150:
			e.step()
			if parent.ship_ids.size() >= before + 1:
				break
		_check(parent.ship_ids.size() == before + 1, "Seed %d: auto-reinforcement reaches the template" % seed_value)
		_check(_rejections(state).is_empty(), "Seed %d: no rejected orders %s" % [seed_value, str(_rejections(state))])
		var board: Dictionary = _board(e)
		_check(board.has("shortages") and board.has("assignments") and board.has("haulers"), "Seed %d: status board has all sections" % seed_value)


func _test_scale() -> void:
	var state: WorldState = NewGameSetup.create_default_game(7, 2000)
	_check(state.systems.size() == 2000, "Scale fixture must contain 2,000 systems")
	var home: Planet = null
	var ids: Array = state.planets.keys()
	ids.sort()
	for key: Variant in ids:
		if (state.planets[key] as Planet).owner_id == 1:
			home = state.planets[key]
			break
	var owned: Array[Planet] = [home]
	var candidates: Array[Planet] = []
	var hops_by_id: Dictionary = {}
	# Breadth-first hop counts from the home system, limited to 5 hops.
	var hops_by_system: Dictionary = {home.system_id: 0}
	var frontier: Array[int] = [home.system_id]
	var depth: int = 0
	while not frontier.is_empty() and depth < 5:
		depth += 1
		var next_frontier: Array[int] = []
		for system_id: int in frontier:
			var system: StarSystem = state.systems[system_id] as StarSystem
			for lane_id: int in system.lane_ids:
				var lane: Lane = state.lanes[lane_id] as Lane
				var other: int = lane.system_b_id if lane.system_a_id == system_id else lane.system_a_id
				if not hops_by_system.has(other):
					hops_by_system[other] = depth
					next_frontier.append(other)
		frontier = next_frontier
	for key: Variant in ids:
		var p: Planet = state.planets[key]
		if p.owner_id != 0 or p.system_id == home.system_id:
			continue
		if not hops_by_system.has(p.system_id):
			continue
		hops_by_id[p.id] = int(hops_by_system[p.system_id])
		candidates.append(p)
	candidates.sort_custom(func(a: Planet, b: Planet) -> bool:
		if int(hops_by_id[a.id]) != int(hops_by_id[b.id]):
			return int(hops_by_id[a.id]) < int(hops_by_id[b.id])
		return a.id < b.id
	)
	for p: Planet in candidates:
		if owned.size() >= 20:
			break
		p.owner_id = 1
		p.settlement_type = "colony"
		owned.append(p)
	_check(owned.size() == 20, "Scale fixture owns 20 planets")
	for i: int in owned.size():
		var p: Planet = owned[i]
		p.stockpile["fuel"] = 500
		if i == 0:
			p.stockpile["titanium"] = 2000
			p.stock_targets["titanium"] = 0
			p.stock_keep["titanium"] = 100
		else:
			p.stock_targets["titanium"] = 20
			p.stock_max_jumps["titanium"] = 0 if i % 4 != 0 else 3
	var next_id: int = 1000
	for _i: int in 15:
		var ship: Ship = Ship.new(next_id, "Hauler %d" % next_id, _design_for(state, "TEST-hauler"))
		ship.fuel = 48
		state.ships[ship.id] = ship
		var ship_ids: Array[int] = [ship.id]
		var f: Fleet = Fleet.new(next_id, "Hauler fleet %d" % next_id, home.system_id, ship_ids)
		f.auto_haul = true
		state.fleets[f.id] = f
		next_id += 1
	var e: SimulationEngine = SimulationEngine.new(state)
	_check((e.get("_owned_planet_ids") as Dictionary).size() == 20 and (e.get("_auto_hauler_fleet_ids") as Dictionary).size() == 15, "Scale tracking holds 20 owned planets and 15 haulers")
	var start: int = Time.get_ticks_msec()
	_run(e, 500)
	var elapsed: int = Time.get_ticks_msec() - start
	print("Slice 11 logistics scale: 2,000 systems, 20 owned planets, 15 auto-haulers, 500 ticks: %d ms (budget 5000 ms)" % elapsed)
	_check(elapsed <= 5000, "Slice 11 logistics scale check exceeded time budget")
	var supplied: int = 0
	for i: int in range(1, owned.size()):
		if owned[i].get_stockpile("titanium") > 0:
			supplied += 1
	_check(supplied > 0, "Scale haulers deliver titanium to colonies")
	var board_start: int = Time.get_ticks_msec()
	var board: Dictionary = _board(e)
	print("Slice 11 status board build: %d ms" % (Time.get_ticks_msec() - board_start))
	_check((board.get("haulers", []) as Array).size() == 15, "Status board lists all 15 haulers")
	_check(_rejections(state).is_empty(), "Scale run issues no rejected orders: %s" % str(_rejections(state)))
