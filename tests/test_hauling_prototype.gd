extends SceneTree
## Slice 6b acceptance tests: automatic hauling, reservations, commands, and scale.

var failures: Array[String] = []


func _init() -> void:
	if _check_prerequisites():
		_test_serialization()
		_test_commands()
		_test_reservations()
		_test_priority_and_ties()
		_test_skip_transitions()
		_test_end_to_end()
		_test_scale()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _check_prerequisites() -> bool:
	var models: Dictionary = {
		"res://sim/data/ship_design.gd": ["cargo_capacity"],
		"res://sim/data/planet.gd": ["stock_targets", "stock_priorities"],
		"res://sim/data/fleet.gd": ["auto_haul", "cargo", "haul_job", "last_haul_decision"],
	}
	for path: String in models:
		var script: Script = load(path) as Script
		var instance: Object = script.new()
		var data: Dictionary = instance.call("to_dict") as Dictionary
		for field: String in models[path]:
			_check(data.has(field), "%s is missing %s" % [path, field])
	_check(FileAccess.file_exists("res://sim/systems/hauling_system.gd"), "HaulingSystem is missing")
	var commands: Dictionary = (load("res://sim/core/command.gd") as Script).get_script_constant_map()
	for key: String in ["TYPE_SET_STOCK_TARGET", "TYPE_HAUL_ASSIGN", "TYPE_HAUL_LOAD", "TYPE_HAUL_UNLOAD", "TYPE_SET_AUTO_HAUL"]:
		_check(commands.has(key), "Command.%s is missing" % key)
	var setup: Script = load("res://sim/generation/new_game_setup.gd") as Script
	var found: bool = false
	for m: Dictionary in setup.get_script_method_list():
		if str(m["name"]) == "create_hauling_prototype":
			found = true
	_check(found, "NewGameSetup.create_hauling_prototype is missing")
	return failures.is_empty()


func _prototype(p_seed: int = 1, count: int = 30) -> WorldState:
	var setup: Script = load("res://sim/generation/new_game_setup.gd") as Script
	return setup.call("create_hauling_prototype", p_seed, count) as WorldState


func _planet(state: WorldState, planet_name: String) -> Planet:
	for key: Variant in state.planets:
		var p: Planet = state.planets[key]
		if p.name == planet_name:
			return p
	_check(false, "Missing planet %s" % planet_name)
	return null


func _cmd(engine: SimulationEngine, kind: String, payload: Dictionary) -> void:
	engine.enqueue_command(Command.new(engine.state.tick, 0, kind, payload))


func _events(events: Array[SimEvent], kind: String, fleet_id: int = -1) -> Array[SimEvent]:
	var result: Array[SimEvent] = []
	for ev: SimEvent in events:
		if ev.event_type == kind and (fleet_id == -1 or int(ev.data.get("fleet_id", -1)) == fleet_id):
			result.append(ev)
	return result


func _world(lanes: bool = true) -> WorldState:
	var state: WorldState = WorldState.new(3)
	state.home_system_id = 1
	for id: int in [1, 2, 3, 4]:
		state.systems[id] = StarSystem.new(id, "System %d" % id)
	if lanes:
		var pairs: Array[Vector2i] = [Vector2i(1, 2), Vector2i(2, 3), Vector2i(1, 3)]
		var lane_id: int = 1
		for pair: Vector2i in pairs:
			state.lanes[lane_id] = Lane.new(lane_id, pair.x, pair.y, 3, 30)
			(state.systems[pair.x] as StarSystem).lane_ids.append(lane_id)
			(state.systems[pair.y] as StarSystem).lane_ids.append(lane_id)
			lane_id += 1
	var weapons: Array[String] = []
	var design: Object = (load("res://sim/data/ship_design.gd") as Script).new(1, "TEST-hauler", 100.0, 1.0, weapons, 50)
	state.ship_designs[1] = design
	return state


func _add_planet(state: WorldState, id: int, system_id: int, stock: int, target: int, priority: int = 1, owner: int = 1) -> Planet:
	var p: Planet = Planet.new(id, "Planet %d" % id, system_id, id, "rocky")
	p.owner_id = owner
	p.stockpile = {"titanium_ore": stock}
	p.set("stock_targets", {"titanium_ore": target})
	p.set("stock_priorities", {"titanium_ore": priority})
	state.planets[id] = p
	return p


func _add_hauler(state: WorldState, id: int, system_id: int = 1, automatic: bool = true) -> Fleet:
	state.ships[id] = Ship.new(id, "Ship %d" % id, 1)
	var fleet: Fleet = Fleet.new(id, "Hauler %d" % id, system_id, [id])
	fleet.set("auto_haul", automatic)
	state.fleets[id] = fleet
	return fleet


func _job(f: Fleet) -> Dictionary:
	return f.get("haul_job") as Dictionary


func _cargo(f: Fleet) -> Dictionary:
	return f.get("cargo") as Dictionary


func _decision(f: Fleet) -> String:
	return str(f.get("last_haul_decision"))


func _assign_payload(fleet_id: int, source: int, dest: int, amount: int) -> Dictionary:
	return {
		"fleet_id": fleet_id,
		"source_planet_id": source,
		"dest_planet_id": dest,
		"resource_id": "titanium_ore",
		"amount": amount,
		"reason": "Took job: test assignment",
	}


func _transfer(fleet_id: int, planet_id: int, amount: int) -> Dictionary:
	return {"fleet_id": fleet_id, "planet_id": planet_id, "resource_id": "titanium_ore", "amount": amount}


func _rejected(engine: SimulationEngine, kind: String, payload: Dictionary, label: String) -> void:
	var f: Fleet = engine.state.fleets[1]
	var before: Dictionary = f.to_dict()
	var stocks: Dictionary = {}
	for key: Variant in engine.state.planets:
		stocks[key] = (engine.state.planets[key] as Planet).stockpile.duplicate(true)
	_cmd(engine, kind, payload)
	var events: Array[SimEvent] = engine.step()
	_check(_events(events, SimEvent.TYPE_ORDER_REJECTED).size() == 1, label + ": expected rejection")
	_check(f.get("cargo") == before["cargo"] and f.get("haul_job") == before["haul_job"], label + ": changed fleet cargo or job")
	for key: Variant in engine.state.planets:
		_check((engine.state.planets[key] as Planet).stockpile == stocks[key], label + ": changed stockpile")


func _test_serialization() -> void:
	var design: ShipDesign = ShipDesign.new(9, "Scout")
	_check(int(design.to_dict()["cargo_capacity"]) == 0, "Default cargo capacity must be zero")
	var state: WorldState = _world()
	var p: Planet = _add_planet(state, 1, 1, 0, 0)
	p.set("stock_targets", {"tungsten": 4, "fuel": 8, "titanium_ore": 2})
	p.set("stock_priorities", {"tungsten": 2, "fuel": 1, "titanium_ore": 3})
	var pd: Dictionary = p.to_dict()
	_check((pd["stock_targets"] as Dictionary).keys() == ["fuel", "titanium_ore", "tungsten"], "Stock target keys must be sorted")
	_check((pd["stock_priorities"] as Dictionary).keys() == ["fuel", "titanium_ore", "tungsten"], "Stock priority keys must be sorted")

	var f: Fleet = _add_hauler(state, 1)
	var empty: Dictionary = f.to_dict()
	var fresh: Dictionary = Fleet.new().to_dict()
	_check(fresh["auto_haul"] == false and fresh["cargo"] == {} and fresh["haul_job"] == {} and fresh["last_haul_decision"] == "", "Fleet hauling defaults are wrong")
	_check(empty["auto_haul"] == true, "Auto-haul flag must serialize")
	var weapons: Array[String] = []
	var second: Object = (load("res://sim/data/ship_design.gd") as Script).new(2, "Second", 100.0, 1.0, weapons, 20)
	state.ship_designs[2] = second
	state.ships[8] = Ship.new(8, "Second ship", 2)
	f.ship_ids.append(8)
	_check(int(state.ship_designs[1].to_dict()["cargo_capacity"]) == 50, "Constructor cargo capacity must serialize")
	_check(int(f.call("get_cargo_capacity", state)) == 70, "Fleet capacity must sum all ships")
	f.set("cargo", {"tungsten": 3, "fuel": 5})
	f.set("haul_job", {"resource_id": "fuel", "amount": 5, "source_planet_id": 1, "dest_planet_id": 2, "phase": "to_dropoff"})
	f.set("last_haul_decision", "Took job: test")
	_check(int(f.call("get_cargo_used")) == 8, "Cargo used must sum cargo")
	var fd: Dictionary = f.to_dict()
	_check((fd["cargo"] as Dictionary).keys() == ["fuel", "tungsten"], "Cargo keys must be sorted")
	_check(fd["haul_job"] == f.get("haul_job") and fd["last_haul_decision"] == "Took job: test", "Fleet job and decision must serialize")
	(fd["cargo"] as Dictionary)["fuel"] = 99
	(fd["haul_job"] as Dictionary)["amount"] = 99
	_check(int(_cargo(f)["fuel"]) == 5 and int(_job(f)["amount"]) == 5, "Serialization must copy fleet data")


func _test_commands() -> void:
	var state: WorldState = _world()
	var src: Planet = _add_planet(state, 1, 1, 100, 20)
	var dst: Planet = _add_planet(state, 2, 2, 0, 60, 2)
	var foreign: Planet = _add_planet(state, 3, 1, 100, 0, 1, 0)
	var f: Fleet = _add_hauler(state, 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	# Keep this fleet tracked only after enabling it through a command.
	f.set("auto_haul", false)
	engine.set_state(state)

	_cmd(engine, "SetStockTarget", {"planet_id": 2, "resource_id": "titanium_ore", "target": 70, "priority": 3})
	var events: Array[SimEvent] = engine.step()
	_check(_events(events, "StockTargetSet").size() == 1, "SetStockTarget must emit StockTargetSet")
	_check(int((dst.get("stock_targets") as Dictionary)["titanium_ore"]) == 70, "Stock target not applied")
	_check(int((dst.get("stock_priorities") as Dictionary)["titanium_ore"]) == 3, "Stock priority not applied")
	_cmd(engine, "SetStockTarget", {"planet_id": 2, "resource_id": "fuel", "target": 5})
	engine.step()
	_check(int((dst.get("stock_priorities") as Dictionary).get("fuel", 0)) == 1, "Omitted priority must default to 1")
	_rejected(engine, "SetStockTarget", {"planet_id": 2, "resource_id": "fuel", "target": -1}, "Negative target")
	_rejected(engine, "SetStockTarget", {"planet_id": 3, "resource_id": "fuel", "target": 1}, "Unowned target")

	_cmd(engine, "SetAutoHaul", {"fleet_id": 1, "enabled": true})
	engine.step()
	_check((engine.get("_auto_hauler_fleet_ids") as Dictionary).has(1), "Enabling auto-haul must track fleet")
	# Clear the automatic pending assignment by disabling; then cancel it.
	_cmd(engine, "SetAutoHaul", {"fleet_id": 1, "enabled": false})
	engine.step()
	_check(not (engine.get("_auto_hauler_fleet_ids") as Dictionary).has(1), "Disabling auto-haul must untrack fleet")
	_check(_job(f).is_empty(), "Disabling before pickup must release the job")

	# Enable and queue an explicit assignment in the same command phase.
	_cmd(engine, "SetAutoHaul", {"fleet_id": 1, "enabled": true})
	_cmd(engine, "HaulAssign", _assign_payload(1, 1, 2, 30))
	engine.step()
	_check(not _job(f).is_empty() and str(_job(f).get("phase", "")) == "to_pickup", "Explicit assignment must create a pickup job")
	_check(int(_job(f).get("amount", 0)) == 30, "Explicit assignment amount")
	_check(src.get_stockpile("titanium_ore") == 100 and _cargo(f).is_empty(), "Assignment must not transfer goods")

	# Drive the automatically queued load on the next tick.
	events = engine.step()
	_check(_events(events, "HaulLoaded", 1).size() == 1, "Queued load must emit HaulLoaded")
	_check(src.get_stockpile("titanium_ore") == 70 and int(_cargo(f).get("titanium_ore", 0)) == 30, "Load must transfer goods to cargo")
	_check(str(_job(f).get("phase", "")) == "to_dropoff", "Load must change phase to dropoff")
	# Slice 9: disabling auto-haul while carrying cargo succeeds and preserves the cargo.
	_cmd(engine, "SetAutoHaul", {"fleet_id": 1, "enabled": false})
	events = engine.step()
	_check(_events(events, "AutoHaulChanged", 1).size() == 1 and not bool(f.get("auto_haul")), "Can disable auto-haul while carrying cargo")
	_check(_job(f).is_empty() and int(_cargo(f).get("titanium_ore", 0)) == 30, "Disabling releases the job and preserves cargo")
	_check(not (engine.get("_auto_hauler_fleet_ids") as Dictionary).has(1), "Disabling with cargo must untrack fleet")
	# Deliver the preserved cargo manually, then return to automatic control.
	if not f.in_transit and f.system_id != dst.system_id:
		engine.enqueue_move_fleet(state.tick, 1, dst.system_id)
	for _i: int in 20:
		if not f.in_transit and f.system_id == dst.system_id:
			break
		engine.step()
	_cmd(engine, "HaulUnload", _transfer(1, dst.id, 30))
	_cmd(engine, "SetAutoHaul", {"fleet_id": 1, "enabled": true})
	engine.step()

	for _i: int in 20:
		if _job(f).is_empty():
			break
		engine.step()
	_check(_events(state.event_log, "HaulDelivered", 1).size() >= 1, "Delivery must emit HaulDelivered")
	_check(dst.get_stockpile("titanium_ore") >= 30, "Unload must add goods to destination")

	# Invalid commands leave goods and jobs unchanged.
	var invalid: Array[Dictionary] = [
		{"kind": "HaulAssign", "payload": _assign_payload(1, 1, 2, 0), "label": "Zero assignment"},
		{"kind": "HaulAssign", "payload": _assign_payload(1, 1, 2, 51), "label": "Assignment above capacity"},
		{"kind": "HaulAssign", "payload": _assign_payload(1, 1, 2, 21), "label": "Assignment below keep level"},
		{"kind": "HaulAssign", "payload": _assign_payload(1, 3, 2, 5), "label": "Assignment from unowned planet"},
		{"kind": "HaulAssign", "payload": _assign_payload(1, 1, 1, 5), "label": "Assignment to same planet"},
		{"kind": "HaulAssign", "payload": {"fleet_id": "bad"}, "label": "Malformed assignment"},
		{"kind": "HaulLoad", "payload": _transfer(1, 1, 5), "label": "Load without job"},
		{"kind": "HaulUnload", "payload": _transfer(1, 2, 5), "label": "Unload without job"},
	]
	for item: Dictionary in invalid:
		var isolated: WorldState = _world()
		_add_planet(isolated, 1, 1, 40, 20)
		_add_planet(isolated, 2, 1, 0, 60)
		_add_planet(isolated, 3, 1, 100, 0, 1, 0)
		_add_hauler(isolated, 1)
		_rejected(SimulationEngine.new(isolated), str(item["kind"]), item["payload"] as Dictionary, str(item["label"]))

	# Same-system transfer completes through explicit commands in one command phase.
	var direct: WorldState = _world()
	var a: Planet = _add_planet(direct, 1, 1, 40, 20)
	var b: Planet = _add_planet(direct, 2, 1, 0, 60)
	var g: Fleet = _add_hauler(direct, 1)
	var e: SimulationEngine = SimulationEngine.new(direct)
	_cmd(e, "HaulAssign", _assign_payload(1, 1, 2, 20))
	_cmd(e, "HaulLoad", _transfer(1, 1, 20))
	_cmd(e, "HaulUnload", _transfer(1, 2, 20))
	events = e.step()
	_check(_events(events, "HaulAssigned").size() == 1, "Direct assignment event")
	_check(_events(events, "HaulLoaded").size() == 1, "Direct load event")
	_check(_events(events, "HaulDelivered").size() == 1, "Direct unload event")
	_check(a.get_stockpile("titanium_ore") == 20 and b.get_stockpile("titanium_ore") == 20, "Direct transfer must conserve goods")
	_check(_job(g).is_empty() and _cargo(g).is_empty(), "Full unload must clear cargo and job")

	# Wrong-location transfers are rejected.
	var remote: WorldState = _world()
	_add_planet(remote, 1, 2, 40, 0)
	_add_planet(remote, 2, 3, 0, 40)
	_add_hauler(remote, 1, 1)
	var re: SimulationEngine = SimulationEngine.new(remote)
	_cmd(re, "HaulAssign", _assign_payload(1, 1, 2, 20))
	_cmd(re, "HaulLoad", _transfer(1, 1, 20))
	events = re.step()
	_check(_events(events, SimEvent.TYPE_ORDER_REJECTED).size() == 1, "Loading at the wrong system must be rejected")
	_check(foreign.get_stockpile("titanium_ore") == 100, "Unowned planet stock changed")


func _test_reservations() -> void:
	var state: WorldState = _world()
	var src: Planet = _add_planet(state, 1, 1, 120, 20)
	var dst: Planet = _add_planet(state, 2, 2, 0, 60, 2)
	# Reverse insertion order must not change fleet priority.
	var c: Fleet = _add_hauler(state, 3)
	var b: Fleet = _add_hauler(state, 2)
	var a: Fleet = _add_hauler(state, 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.step()
	_check(a.get("cargo") == {} and _job(a).is_empty(), "Planner must only enqueue assignments")
	_check(state.command_queue.size() == 2, "Two assignments should cover a deficit of 60")
	if state.command_queue.size() == 2:
		_check(int(state.command_queue[0].payload["fleet_id"]) == 1 and int(state.command_queue[1].payload["fleet_id"]) == 2, "Fleets must be planned by ascending ID")
	engine.step()
	_check(int(_job(a).get("amount", 0)) == 50 and int(_job(b).get("amount", 0)) == 10, "Inbound reservations must split 60 into 50 and 10")
	_check(_job(c).is_empty(), "Third hauler must not duplicate reserved demand")
	_check(_decision(c) == "Skipped: no unmet stock targets", "Reserved demand must produce no-unmet-targets decision")

	var delivered: int = 0
	for _i: int in 30:
		engine.step()
		var total: int = src.get_stockpile("titanium_ore") + dst.get_stockpile("titanium_ore")
		for f: Fleet in [a, b, c]:
			total += int(f.call("get_cargo_used"))
		_check(total == 120, "Hauling must conserve goods")
	for ev: SimEvent in _events(state.event_log, "HaulDelivered"):
		delivered += int(ev.data["amount"])
	_check(delivered == 60 and dst.get_stockpile("titanium_ore") == 60, "Reserved deliveries must exactly fill target")
	_check(_events(state.event_log, "HaulAssigned").size() == 2, "No extra jobs after target is satisfied")

	# Outbound reservations protect the source keep level.
	var limited: WorldState = _world()
	var source: Planet = _add_planet(limited, 1, 1, 90, 20)
	_add_planet(limited, 2, 2, 0, 50, 3)
	_add_planet(limited, 3, 3, 0, 50, 2)
	_add_planet(limited, 4, 2, 0, 50, 1)
	var first: Fleet = _add_hauler(limited, 1)
	var second: Fleet = _add_hauler(limited, 2)
	var third: Fleet = _add_hauler(limited, 3)
	var le: SimulationEngine = SimulationEngine.new(limited)
	le.step()
	le.step()
	_check(int(_job(first).get("amount", 0)) == 50 and int(_job(second).get("amount", 0)) == 20, "Outbound reservations must limit jobs to 70 surplus")
	_check(_job(third).is_empty() and _decision(third) == "Skipped: no surplus offers", "Fully reserved surplus must leave third hauler idle")
	# Once loaded, goods must not be deducted twice from remaining source surplus.
	le.step()
	_check(source.get_stockpile("titanium_ore") >= 20, "Loading crossed keep level")
	for _i: int in 30:
		le.step()
	_check(source.get_stockpile("titanium_ore") == 20, "Loaded goods should leave exactly the keep level")

	# A loaded shipment no longer reserves the source stockpile.
	var loaded: WorldState = _world()
	var ls: Planet = _add_planet(loaded, 1, 1, 80, 20)
	_add_planet(loaded, 2, 2, 0, 40)
	var other_dest: Planet = _add_planet(loaded, 3, 3, 0, 0)
	var carrier: Fleet = _add_hauler(loaded, 1)
	var waiting: Fleet = _add_hauler(loaded, 2)
	var engine3: SimulationEngine = SimulationEngine.new(loaded)
	engine3.step()
	engine3.step()
	engine3.step()
	_check(str(_job(carrier).get("phase", "")) == "to_dropoff", "Carrier should be loaded")
	_cmd(engine3, "SetStockTarget", {"planet_id": other_dest.id, "resource_id": "titanium_ore", "target": 20, "priority": 1})
	engine3.step()
	_check(ls.get_stockpile("titanium_ore") == 40, "Loading 40 should leave 40")
	var found: bool = false
	for cmd: Command in loaded.command_queue:
		if cmd.command_type == "HaulAssign" and int(cmd.payload["fleet_id"]) == waiting.id:
			found = int(cmd.payload["amount"]) == 20
	_check(found, "Loaded cargo must not reserve source surplus a second time")

	# Competing explicit assignments are revalidated when applied.
	var race: WorldState = _world()
	_add_planet(race, 1, 1, 100, 0)
	_add_planet(race, 2, 2, 0, 30)
	_add_hauler(race, 1)
	_add_hauler(race, 2)
	var race_engine: SimulationEngine = SimulationEngine.new(race)
	_cmd(race_engine, "HaulAssign", _assign_payload(1, 1, 2, 30))
	_cmd(race_engine, "HaulAssign", _assign_payload(2, 1, 2, 30))
	var race_events: Array[SimEvent] = race_engine.step()
	_check(_events(race_events, "HaulAssigned").size() == 1 and _events(race_events, "OrderRejected").size() == 1, "Second competing assignment must be rejected")


func _first_assignment(engine: SimulationEngine) -> Dictionary:
	engine.step()
	for cmd: Command in engine.state.command_queue:
		if cmd.command_type == "HaulAssign":
			return cmd.payload
	return {}


func _matches(engine: SimulationEngine, source: int, dest: int, resource: String, label: String) -> void:
	var job: Dictionary = _first_assignment(engine)
	_check(
		int(job.get("source_planet_id", -1)) == source
		and int(job.get("dest_planet_id", -1)) == dest
		and str(job.get("resource_id", "")) == resource,
		"%s: unexpected assignment %s" % [label, str(job)]
	)


func _test_priority_and_ties() -> void:
	var s: WorldState = _world()
	_add_planet(s, 1, 1, 200, 0)
	_add_planet(s, 2, 2, 0, 100, 1)
	_add_planet(s, 3, 3, 0, 10, 3)
	_add_planet(s, 4, 1, 1000, 0, 1, 0)
	_add_planet(s, 5, 2, 0, 1000, 9, 0)
	_add_hauler(s, 1)
	_matches(SimulationEngine.new(s), 1, 3, "titanium_ore", "Higher priority first; ignore unowned planets")

	s = _world()
	_add_planet(s, 1, 1, 200, 0)
	_add_planet(s, 2, 2, 0, 10, 2)
	_add_planet(s, 3, 3, 0, 30, 2)
	_add_hauler(s, 1)
	_matches(SimulationEngine.new(s), 1, 3, "titanium_ore", "Larger deficit breaks priority tie")

	s = _world()
	_add_planet(s, 1, 1, 200, 0)
	_add_planet(s, 3, 3, 0, 30, 2)
	_add_planet(s, 2, 2, 0, 30, 2)
	_add_hauler(s, 1)
	_matches(SimulationEngine.new(s), 1, 2, "titanium_ore", "Lower planet ID breaks destination tie")

	s = _world()
	var source: Planet = _add_planet(s, 1, 1, 100, 0)
	source.stockpile["fuel"] = 100
	source.stockpile["tungsten"] = 100
	source.set("stock_targets", {"titanium_ore": 0, "fuel": 0, "tungsten": 0})
	var dest: Planet = _add_planet(s, 2, 2, 0, 10)
	dest.set("stock_targets", {"tungsten": 10, "titanium_ore": 10, "fuel": 10})
	dest.set("stock_priorities", {})
	_add_hauler(s, 1)
	var eng: SimulationEngine = SimulationEngine.new(s)
	var assignment: Dictionary = _first_assignment(eng)
	_check(str(assignment.get("resource_id", "")) == "fuel", "Lowest resource ID must break resource tie")
	_check(str(assignment.get("reason", "")).contains("priority 1"), "Missing priority must default to 1")

	s = _world()
	_add_planet(s, 1, 1, 30, 0)
	_add_planet(s, 4, 1, 80, 0)
	_add_planet(s, 3, 1, 80, 0)
	_add_planet(s, 2, 2, 0, 20)
	_add_hauler(s, 1)
	_matches(SimulationEngine.new(s), 3, 2, "titanium_ore", "Largest surplus, then lowest source ID")

	s = _world()
	_add_planet(s, 1, 4, 200, 0)
	_add_planet(s, 2, 1, 100, 0)
	_add_planet(s, 3, 4, 0, 50, 9)
	_add_planet(s, 4, 2, 0, 20, 1)
	_add_hauler(s, 1)
	_matches(SimulationEngine.new(s), 2, 4, "titanium_ore", "Unreachable high-priority request falls back to reachable job")


func _test_skip_transitions() -> void:
	var s: WorldState = _world()
	var src: Planet = _add_planet(s, 1, 1, 0, 0)
	var dst: Planet = _add_planet(s, 2, 4, 0, 0)
	var f: Fleet = _add_hauler(s, 1)
	var design: ShipDesign = s.ship_designs[1]
	design.set("cargo_capacity", 0)
	var engine: SimulationEngine = SimulationEngine.new(s)

	var stages: Array[String] = [
		"Skipped: zero cargo capacity",
		"Skipped: no unmet stock targets",
		"Skipped: no surplus offers",
		"Skipped: no reachable route",
	]
	for i: int in stages.size():
		if i == 1:
			design.set("cargo_capacity", 50)
		elif i == 2:
			_cmd(engine, "SetStockTarget", {"planet_id": dst.id, "resource_id": "titanium_ore", "target": 30, "priority": 2})
		elif i == 3:
			src.stockpile["titanium_ore"] = 30
		var emitted: int = 0
		for _j: int in 5:
			var events: Array[SimEvent] = engine.step()
			emitted += _events(events, "HaulSkipped", f.id).size()
			_check(_decision(f) == stages[i], "Expected '%s', got '%s'" % [stages[i], _decision(f)])
		_check(emitted == 1, "Skip reason '%s' must emit once, emitted %d" % [stages[i], emitted])
	_check(s.command_queue.is_empty() and _job(f).is_empty(), "Unreachable job must not enqueue commands")

	# Resolve the shortage on a reachable planet; the same skip after work is a new transition.
	var reachable: Planet = _add_planet(s, 3, 2, 0, 10, 3)
	engine.set_state(s)
	var assigned: bool = false
	for _i: int in 30:
		var events: Array[SimEvent] = engine.step()
		if not _events(events, "HaulAssigned", f.id).is_empty():
			assigned = true
	_check(assigned and reachable.get_stockpile("titanium_ore") == 10, "Hauler should recover by taking a reachable job")
	_check(_decision(f) == "Skipped: no reachable route", "After delivery, remaining unreachable demand must be explained")
	var unreachable_events: int = 0
	for ev: SimEvent in _events(s.event_log, "HaulSkipped", f.id):
		if str(ev.data.get("reason", "")) == "Skipped: no reachable route":
			unreachable_events += 1
	_check(unreachable_events == 2, "Returning to a skip reason after a job must emit a new event")


func _fleet_haul_state(f: Fleet) -> Array:
	return [
		_cargo(f).duplicate(true),
		_job(f).duplicate(true),
		f.system_id,
		f.in_transit,
		f.final_destination_system_id,
	]


func _run_logged(state: WorldState, ticks: int, log_output: bool) -> void:
	var engine: SimulationEngine = SimulationEngine.new(state)
	var haulers: Array[int] = []
	for key: Variant in state.fleets:
		var fleet: Fleet = state.fleets[key]
		if bool(fleet.get("auto_haul")):
			haulers.append(fleet.id)
	haulers.sort()
	var previous: Dictionary = {}
	for id: int in haulers:
		previous[id] = ""

	for _i: int in ticks:
		var due: Dictionary = {}
		for cmd: Command in state.command_queue:
			if cmd.target_tick <= state.tick and cmd.payload.has("fleet_id"):
				var fid: int = int(cmd.payload["fleet_id"])
				if not due.has(fid):
					due[fid] = []
				(due[fid] as Array).append(cmd.command_type)
		var before: Dictionary = {}
		for id: int in haulers:
			before[id] = _fleet_haul_state(state.fleets[id] as Fleet)
		var was_transit: Dictionary = {}
		for id: int in haulers:
			was_transit[id] = (state.fleets[id] as Fleet).in_transit

		var tick: int = state.tick
		var events: Array[SimEvent] = engine.step()
		for id: int in haulers:
			var f: Fleet = state.fleets[id]
			var old: Array = before[id]
			var now: Array = _fleet_haul_state(f)
			var kinds: Array = due.get(id, [])
			if old[0] != now[0]:
				_check(kinds.has("HaulLoad") or kinds.has("HaulUnload"), "Cargo changed without a transfer command")
			if old[1] != now[1]:
				_check(kinds.has("HaulAssign") or kinds.has("HaulLoad") or kinds.has("HaulUnload"), "Haul job changed without a command")
			if not bool(was_transit[id]) and f.in_transit:
				_check(kinds.has("MoveFleet"), "Fleet started moving without MoveFleet")
			var queued: int = 0
			for cmd: Command in state.command_queue:
				if int(cmd.payload.get("fleet_id", -1)) == id:
					queued += 1
			_check(queued <= 1, "Automatic hauler queued duplicate commands")
			var decision: String = _decision(f)
			if decision != str(previous[id]):
				if log_output:
					print("[Tick %d] %s: %s" % [tick, f.name, decision])
				previous[id] = decision
		for ev: SimEvent in events:
			_check(ev.event_type != SimEvent.TYPE_ORDER_REJECTED, "Automatic prototype rejected a command: %s" % str(ev.data))
			if log_output and ev.event_type in ["HaulLoaded", "HaulDelivered"]:
				print("[Tick %d] %s: %s" % [ev.tick, ev.event_type, str(ev.data)])


func _test_end_to_end() -> void:
	var state: WorldState = _prototype()
	var repeat: WorldState = _prototype()
	_check(JSON.stringify(state.to_dict()) == JSON.stringify(repeat.to_dict()), "Prototype generation must be deterministic")
	var src: Planet = _planet(state, "Extractor World")
	var dst: Planet = _planet(state, "Refinery World")
	if src == null or dst == null:
		return
	_check(src.owner_id == 1 and dst.owner_id == 1, "Both prototype planets must be owned")
	_check(src.system_id == state.home_system_id and dst.system_id != src.system_id, "Prototype planets must occupy home and neighboring systems")
	_check(Pathfinder.find_direct_lane(state, src.system_id, dst.system_id) != null, "Prototype systems must share a lane")
	_check(dst.planet_type == "rocky" or dst.planet_type == "icy", "Refinery should use a rocky or icy planet")
	_check(src.get_stockpile("titanium_ore") == 120 and dst.get_stockpile("titanium_ore") == 0, "Prototype initial ore is wrong")
	_check(src.get("stock_targets") == {"titanium_ore": 20} and dst.get("stock_targets") == {"titanium_ore": 60}, "Prototype stock targets are wrong")
	_check(src.get("stock_priorities") == {"titanium_ore": 1} and dst.get("stock_priorities") == {"titanium_ore": 2}, "Prototype priorities are wrong")
	var buildings: Array[String] = []
	for b: BuildingInstance in dst.buildings:
		buildings.append(b.building_id)
		if b.building_id == "ore_refinery":
			_check(b.recipe_id == "refine_titanium", "Refinery must use refine_titanium")
	_check(buildings.has("solar_array") and buildings.has("ore_refinery"), "Refinery World needs solar array and refinery")
	_check(dst.get_stockpile("titanium") == 0, "Refinery must start without refined titanium")
	_check(state.command_queue.is_empty(), "Prototype must start with no manual orders")

	var haulers: Array[Fleet] = []
	for key: Variant in state.fleets:
		var f: Fleet = state.fleets[key]
		if bool(f.get("auto_haul")):
			haulers.append(f)
			_check(f.system_id == state.home_system_id, "Hauler must start at home")
			_check(int(f.call("get_cargo_capacity", state)) == 50, "Prototype hauler capacity must be 50")
			for ship_id: int in f.ship_ids:
				var ship: Ship = state.ships[ship_id]
				_check((state.ship_designs[ship.design_id] as ShipDesign).name == "TEST-hauler", "Prototype fleet must use TEST-hauler")
	_check(haulers.size() == 2, "Prototype needs two automatic haulers")
	var scout: Fleet = state.fleets[1]
	_check(not bool(scout.get("auto_haul")), "Starter scout must remain manual")

	_run_logged(state, 250, true)
	_run_logged(repeat, 250, false)
	_check(JSON.stringify(state.to_dict()) == JSON.stringify(repeat.to_dict()), "Repeated prototype runs must be identical")
	for f: Fleet in haulers:
		var assigned: Array[SimEvent] = _events(state.event_log, "HaulAssigned", f.id)
		_check(not assigned.is_empty(), "%s took no job" % f.name)
		for ev: SimEvent in assigned:
			var reason: String = str(ev.data.get("reason", ""))
			_check(reason.begins_with("Took job:") and reason.contains("Extractor World") and reason.contains("Refinery World"), "%s assignment lacks explanation" % f.name)
			_check(reason.contains("priority") and reason.contains("deficit"), "Assignment reason must include priority and deficit")
		_check(not _events(state.event_log, "HaulLoaded", f.id).is_empty(), "%s loaded nothing" % f.name)
		_check(not _events(state.event_log, "HaulDelivered", f.id).is_empty(), "%s delivered nothing" % f.name)
		var crossed: bool = false
		for ev: SimEvent in _events(state.event_log, SimEvent.TYPE_FLEET_ARRIVED, f.id):
			if int(ev.data["system_id"]) == dst.system_id:
				crossed = true
		_check(crossed, "%s never crossed to Refinery World" % f.name)
		# Continuous extraction and refining can leave a hauler working at the final tick.
		_check(not _decision(f).is_empty(), "%s has no final decision" % f.name)
		_check(not _events(state.event_log, "HaulSkipped", f.id).is_empty(), "%s recorded no skipped decision" % f.name)

	var satisfied_skip: bool = false
	for ev: SimEvent in _events(state.event_log, "HaulSkipped"):
		if str(ev.data.get("reason", "")) == "Skipped: no unmet stock targets":
			satisfied_skip = true
	_check(satisfied_skip, "Prototype must explain when Refinery World's demand is satisfied")

	var total_delivered: int = 0
	var first_delivery: int = -1
	for ev: SimEvent in _events(state.event_log, "HaulDelivered"):
		total_delivered += int(ev.data["amount"])
		_check(int(ev.data["planet_id"]) == dst.id, "Ore delivered to wrong planet")
		if first_delivery == -1:
			first_delivery = ev.tick
	for ev: SimEvent in _events(state.event_log, "HaulLoaded"):
		_check(int(ev.data["planet_id"]) == src.id, "Ore loaded from wrong planet")
	_check(total_delivered > 0 and dst.get_stockpile("titanium") > 0, "Delivered ore must produce refined titanium")
	_check(src.get_stockpile("titanium_ore") >= 20, "Extractor keep level must be preserved")
	_check(dst.get_stockpile("titanium") * 2 <= total_delivered, "Refined titanium exceeds delivered ore")
	print("End-to-end: %d titanium_ore delivered, first delivery tick %d; Refinery World has %d titanium, %d ore; Extractor World has %d ore." % [
		total_delivered, first_delivery, dst.get_stockpile("titanium"), dst.get_stockpile("titanium_ore"), src.get_stockpile("titanium_ore")
	])

	# Stable controlled variant: no extraction or consumption, so the target stays satisfied.
	var stable: WorldState = _prototype()
	var stable_src: Planet = _planet(stable, "Extractor World")
	var stable_dst: Planet = _planet(stable, "Refinery World")
	stable_src.buildings.clear()
	stable_dst.buildings.clear()
	_run_logged(stable, 100, false)
	_check(stable_dst.get_stockpile("titanium_ore") == 60, "Controlled prototype must fill Refinery World to 60")
	var engine: SimulationEngine = SimulationEngine.new(stable)
	var later: Array[SimEvent] = []
	for _i: int in 10:
		later.append_array(engine.step())
	_check(_events(later, "HaulSkipped").is_empty(), "Unchanged skip decisions must not repeat events")
	for key: Variant in stable.fleets:
		var f: Fleet = stable.fleets[key]
		if bool(f.get("auto_haul")):
			_check(_decision(f) == "Skipped: no unmet stock targets", "%s must explain satisfied target, got %s" % [f.name, _decision(f)])
	var transitions: Dictionary = {}
	var last_skip: Dictionary = {}
	for ev: SimEvent in stable.event_log:
		if not ev.data.has("fleet_id"):
			continue
		var id: int = int(ev.data["fleet_id"])
		if ev.event_type == "HaulAssigned":
			last_skip.erase(id)
		elif ev.event_type == "HaulSkipped":
			var reason: String = str(ev.data["reason"])
			_check(str(last_skip.get(id, "")) != reason, "Repeated consecutive HaulSkipped event")
			last_skip[id] = reason
			transitions[id] = int(transitions.get(id, 0)) + 1
	_check(transitions.size() == 2, "Both controlled haulers must report a skip")


func _test_scale() -> void:
	var state: WorldState = _prototype(7, 2000)
	var engine: SimulationEngine = SimulationEngine.new(state)
	var owned: Dictionary = engine.get("_owned_planet_ids") as Dictionary
	var haulers: Dictionary = engine.get("_auto_hauler_fleet_ids") as Dictionary
	_check(state.systems.size() == 2000, "Scale fixture must contain 2,000 systems")
	_check(owned.size() == 2 and haulers.size() == 2, "Engine must track only two owned planets and two haulers")
	for key: Variant in owned:
		_check((state.planets[key] as Planet).owner_id == 1, "Tracked planet is not owned")
	for key: Variant in haulers:
		_check(bool((state.fleets[key] as Fleet).get("auto_haul")), "Tracked fleet is not an auto-hauler")

	# An unowned planet with a high-priority request must be ignored.
	var sample_unowned: Planet = null
	for key: Variant in state.planets:
		if not owned.has(key):
			sample_unowned = state.planets[key]
			break
	if sample_unowned != null:
		sample_unowned.set("stock_targets", {"titanium_ore": 1000})
		sample_unowned.set("stock_priorities", {"titanium_ore": 100})

	var start: int = Time.get_ticks_msec()
	for _i: int in 1000:
		engine.step()
	var elapsed: int = Time.get_ticks_msec() - start
	print("Hauling scale: 2,000 systems, 1,000 ticks: %d ms (budget 5000 ms)" % elapsed)
	_check(elapsed <= 5000, "Hauling scale check exceeded time budget")
	_check(not _events(state.event_log, "HaulDelivered").is_empty(), "Scale fixture must deliver goods")
	for ev: SimEvent in _events(state.event_log, "HaulAssigned"):
		_check(owned.has(int(ev.data["dest_planet_id"])) and owned.has(int(ev.data["source_planet_id"])), "Scale run matched an unowned planet")
	_check(_decision(state.fleets[1] as Fleet) == "", "Manual scout must not receive hauling decisions")

	# Switching state rebuilds both indexes.
	engine.set_state(NewGameSetup.create_sandbox(1, 3))
	_check((engine.get("_owned_planet_ids") as Dictionary).size() == 1, "set_state must rebuild owned planets")
	_check((engine.get("_auto_hauler_fleet_ids") as Dictionary).is_empty(), "set_state must rebuild auto-haulers")
