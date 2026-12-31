extends SceneTree
## Slice 9 acceptance tests: autonomous logistics, two-tier fuel reserves, and manual cargo.

var failures: Array[String] = []


func _init() -> void:
	if _check_prerequisites():
		_test_stock_levels_and_serialization()
		_test_separate_levels()
		_test_changed_floors()
		_test_two_tier_fuel()
		_test_range_helpers()
		_test_fuel_aware_matching()
		_test_active_job_fuel()
		_test_return_for_fuel()
		_test_switching_and_manual_cargo()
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
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


func _check_prerequisites() -> bool:
	var data: Dictionary = Planet.new().to_dict()
	_check(data.has("stock_keep"), "Planet.to_dict() is missing stock_keep")
	_check(data.has("refuel_reserve"), "Planet.to_dict() is missing refuel_reserve")
	_check(_has_method("res://sim/core/command.gd", "set_refuel_reserve"), "Command.set_refuel_reserve is missing")
	_check(_has_method("res://sim/systems/movement_system.gd", "fleet_max_jumps_when_full"), "MovementSystem.fleet_max_jumps_when_full is missing")
	var events: Dictionary = (load("res://sim/core/sim_event.gd") as Script).get_script_constant_map()
	_check(events.has("TYPE_REFUEL_RESERVE_SET"), "SimEvent.TYPE_REFUEL_RESERVE_SET is missing")
	return failures.is_empty()


# Systems 1 through 9 form a chain; system 10 is disconnected.
func _world(capacity: int = 40, burn: int = 10) -> WorldState:
	var state: WorldState = WorldState.new(3)
	state.home_system_id = 1
	for id: int in range(1, 11):
		state.systems[id] = StarSystem.new(id, "System %d" % id)
	for id: int in range(1, 9):
		state.lanes[id] = Lane.new(id, id, id + 1, 2, 20)
		(state.systems[id] as StarSystem).lane_ids.append(id)
		(state.systems[id + 1] as StarSystem).lane_ids.append(id)
	var weapons: Array[String] = []
	var design: ShipDesign = ShipDesign.new(1, "TEST-hauler", 100.0, 1.0, weapons, 50)
	design.fuel_capacity = capacity
	design.fuel_burn_per_jump = burn
	state.ship_designs[1] = design
	return state


func _planet(state: WorldState, id: int, system_id: int, stock: Dictionary = {}, owner: int = 1) -> Planet:
	var p: Planet = Planet.new(id, "Planet %d" % id, system_id, id, "rocky")
	p.owner_id = owner
	p.stockpile = stock.duplicate()
	state.planets[id] = p
	(state.systems[system_id] as StarSystem).planet_ids.append(id)
	return p


func _policy(p: Planet, resource: String, target: int, keep: int = -1, priority: int = 1) -> void:
	p.stock_targets[resource] = target
	p.stock_priorities[resource] = priority
	if keep >= 0:
		var keeps: Dictionary = p.get("stock_keep") as Dictionary
		keeps[resource] = keep


func _fleet(state: WorldState, id: int, system_id: int, fuel: int = 40, automatic: bool = true) -> Fleet:
	var ship: Ship = Ship.new(id, "Ship %d" % id, 1)
	ship.fuel = fuel
	state.ships[id] = ship
	var ids: Array[int] = [id]
	var f: Fleet = Fleet.new(id, "Hauler %d" % id, system_id, ids)
	f.auto_haul = automatic
	state.fleets[id] = f
	return f


func _set_fuel(state: WorldState, fleet_id: int, fuel: int) -> void:
	(state.ships[fleet_id] as Ship).fuel = fuel


func _fuel(state: WorldState, fleet_id: int) -> int:
	return (state.ships[fleet_id] as Ship).fuel


func _target(e: SimulationEngine, planet: int, resource: String, target: int, keep: int = -1, priority: int = 1) -> void:
	var script: Script = load("res://sim/core/command.gd") as Script
	if keep == -1:
		e.enqueue_command(script.call("set_stock_target", e.state.tick, 0, planet, resource, target, priority) as Command)
	else:
		e.enqueue_command(script.call("set_stock_target", e.state.tick, 0, planet, resource, target, priority, keep) as Command)


func _reserve(e: SimulationEngine, planet: int, amount: int) -> void:
	var script: Script = load("res://sim/core/command.gd") as Script
	e.enqueue_command(script.call("set_refuel_reserve", e.state.tick, 0, planet, amount) as Command)


func _cmd(e: SimulationEngine, kind: String, payload: Dictionary) -> void:
	e.enqueue_command(Command.new(e.state.tick, 0, kind, payload))


func _events(events: Array[SimEvent], kind: String, fleet_id: int = -1) -> Array[SimEvent]:
	var result: Array[SimEvent] = []
	for ev: SimEvent in events:
		if ev.event_type == kind and (fleet_id == -1 or int(ev.data.get("fleet_id", -1)) == fleet_id):
			result.append(ev)
	return result


func _run(e: SimulationEngine, ticks: int) -> void:
	for _i: int in ticks:
		e.step()


func _no_rejections(state: WorldState, label: String) -> void:
	var rejected: Array[SimEvent] = _events(state.event_log, "OrderRejected")
	var reasons: Array[String] = []
	for ev: SimEvent in rejected:
		reasons.append(str(ev.data))
	_check(rejected.is_empty(), "%s: unexpected rejected orders %s" % [label, str(reasons)])


func _queued(state: WorldState, kind: String, fleet_id: int = 1) -> Dictionary:
	for cmd: Command in state.command_queue:
		if cmd.command_type == kind and int(cmd.payload.get("fleet_id", -1)) == fleet_id:
			return cmd.payload
	return {}


func _loaded(state: WorldState, planet: int, resource: String) -> int:
	var total: int = 0
	for ev: SimEvent in _events(state.event_log, "HaulLoaded"):
		if int(ev.data["planet_id"]) == planet and str(ev.data["resource_id"]) == resource:
			total += int(ev.data["amount"])
	return total


func _delivered(state: WorldState, planet: int, resource: String) -> int:
	var total: int = 0
	for ev: SimEvent in _events(state.event_log, "HaulDelivered"):
		if int(ev.data["planet_id"]) == planet and str(ev.data["resource_id"]) == resource:
			total += int(ev.data["amount"])
	return total


func _refuelled(state: WorldState, planet: int) -> int:
	var total: int = 0
	for ev: SimEvent in _events(state.event_log, "ShipRefueled"):
		if int(ev.data["planet_id"]) == planet:
			total += int(ev.data["amount"])
	return total


func _assign(fleet: int, source: int, dest: int, resource: String, amount: int) -> Dictionary:
	return {"fleet_id": fleet, "source_planet_id": source, "dest_planet_id": dest, "resource_id": resource, "amount": amount}


func _transfer(planet: int, resource: String, amount: int, fleet: int = 1) -> Dictionary:
	return {"fleet_id": fleet, "planet_id": planet, "resource_id": resource, "amount": amount}


func _expect_rejection(e: SimulationEngine, kind: String, payload: Dictionary, label: String) -> SimEvent:
	var before: Dictionary = {}
	for key: Variant in e.state.planets:
		before[key] = (e.state.planets[key] as Planet).stockpile.duplicate(true)
	_cmd(e, kind, payload)
	var events: Array[SimEvent] = e.step()
	var rejected: Array[SimEvent] = _events(events, "OrderRejected")
	_check(rejected.size() == 1, "%s: expected one rejection, got %d" % [label, rejected.size()])
	for key: Variant in e.state.planets:
		_check((e.state.planets[key] as Planet).stockpile == before[key], "%s: changed stockpile" % label)
	return rejected[0] if not rejected.is_empty() else null


func _test_stock_levels_and_serialization() -> void:
	var s: WorldState = _world(0, 0)
	var p: Planet = _planet(s, 1, 1)
	var foreign: Planet = _planet(s, 2, 1, {}, 0)
	var e: SimulationEngine = SimulationEngine.new(s)
	_check(int(p.to_dict()["refuel_reserve"]) == 0 and (p.to_dict()["stock_keep"] as Dictionary).is_empty(), "New planet defaults")

	p.stock_targets["titanium_ore"] = 7
	_check(int(p.call("get_stock_keep", "titanium_ore")) == 7, "Legacy target must also be the keep level")
	_check(int(p.call("get_stock_keep", "unknown")) == 0, "Unconfigured resource keep level")

	_target(e, 1, "tungsten", 12)
	var events: Array[SimEvent] = e.step()
	var set_events: Array[SimEvent] = _events(events, "StockTargetSet")
	_check(set_events.size() == 1 and int(set_events[0].data.get("keep", -1)) == 12, "Omitted keep must emit keep equal to target")
	var keeps: Dictionary = p.get("stock_keep") as Dictionary
	_check(int(keeps.get("tungsten", -1)) == 12, "Omitted keep must default to target")

	_target(e, 1, "fuel", 10, 30, 2)
	_target(e, 1, "tungsten", 15)
	e.step()
	keeps = p.get("stock_keep") as Dictionary
	_check(int(keeps.get("fuel", -1)) == 30 and int(p.stock_priorities["fuel"]) == 2, "Explicit keep and priority")
	_check(int(keeps.get("tungsten", -1)) == 15, "Replacing without keep must reset keep to the new target")
	_cmd(e, "SetStockTarget", {"planet_id": 1, "resource_id": "uranium", "target": 3, "keep": -1})
	e.step()
	_check(int(p.call("get_stock_keep", "uranium")) == 3, "Negative keep sentinel must default to target")

	var before: Dictionary = p.to_dict()
	var rejected: SimEvent = _expect_rejection(e, "SetStockTarget", {"planet_id": 1, "resource_id": "fuel", "target": 20, "keep": 19, "priority": 1}, "Keep below target")
	if rejected != null:
		_check(str(rejected.data["reason"]) == "Keep level cannot be lower than stock target", "Keep rejection message")
	_expect_rejection(e, "SetStockTarget", {"planet_id": 1, "resource_id": "fuel", "target": 20, "keep": "bad"}, "Non-integer keep")
	_check(p.to_dict() == before, "Rejected stock target must leave planet unchanged")

	_reserve(e, 1, 80)
	events = e.step()
	var reserve_events: Array[SimEvent] = _events(events, "RefuelReserveSet")
	_check(reserve_events.size() == 1 and reserve_events[0].data == {"planet_id": 1, "amount": 80}, "RefuelReserveSet event")
	_check(int(p.get("refuel_reserve")) == 80, "Refuel reserve stored")
	_check(int(p.call("get_commerce_floor", "fuel")) == 80, "Fuel floor uses larger refuel reserve")
	_check(int(p.call("get_commerce_floor", "tungsten")) == 15, "Other resources ignore refuel reserve")

	_expect_rejection(e, "SetRefuelReserve", {"planet_id": 1, "amount": -1}, "Negative reserve")
	_expect_rejection(e, "SetRefuelReserve", {"planet_id": 1, "amount": 1.5}, "Fractional reserve")
	_expect_rejection(e, "SetRefuelReserve", {"planet_id": 1, "amount": "4"}, "Text reserve")
	_expect_rejection(e, "SetRefuelReserve", {"planet_id": 1}, "Missing reserve")
	_expect_rejection(e, "SetRefuelReserve", {"planet_id": 2, "amount": 4}, "Unowned reserve")
	_expect_rejection(e, "SetRefuelReserve", {"planet_id": 99, "amount": 4}, "Missing reserve planet")
	_check(int(p.get("refuel_reserve")) == 80 and int(foreign.get("refuel_reserve")) == 0, "Rejected reserves must not change planets")

	_target(e, 1, "fuel", 10, 90)
	e.step()
	_check(int(p.call("get_commerce_floor", "fuel")) == 90, "Fuel floor uses larger keep level")
	_reserve(e, 1, 0)
	e.step()
	_check(int(p.get("refuel_reserve")) == 0, "Reserve may be cleared to zero")

	var q: Planet = Planet.new()
	q.set("stock_keep", {"uranium": 3, "fuel": 90, "tungsten": 15})
	q.set("refuel_reserve", 0)
	var d: Dictionary = p.to_dict()
	_check((d["stock_keep"] as Dictionary).keys() == ["fuel", "tungsten", "uranium"], "Keep keys must serialize in sorted order")
	_check(JSON.stringify(d["stock_keep"]) == JSON.stringify(q.to_dict()["stock_keep"]), "Keep serialization must not depend on insertion order")
	(d["stock_keep"] as Dictionary)["fuel"] = 999
	_check(int((p.get("stock_keep") as Dictionary)["fuel"]) == 90, "Serialization must copy keep levels")


func _test_separate_levels() -> void:
	var s: WorldState = _world(0, 0)
	var a: Planet = _planet(s, 1, 1, {"titanium_ore": 60})
	var b: Planet = _planet(s, 2, 2, {"titanium_ore": 0})
	_fleet(s, 1, 1, 0)
	_fleet(s, 2, 1, 0)
	var e: SimulationEngine = SimulationEngine.new(s)
	_target(e, 1, "titanium_ore", 0, 20)
	_target(e, 2, "titanium_ore", 40, 60)
	for _i: int in 40:
		e.step()
		_check(a.get_stockpile("titanium_ore") >= 20, "Exporter crossed keep level")
	_check(a.get_stockpile("titanium_ore") == 20 and b.get_stockpile("titanium_ore") == 40, "A must export 40 above keep and B must reach target 40")
	var assignments: int = _events(s.event_log, "HaulAssigned").size()
	_run(e, 30)
	_check(_events(s.event_log, "HaulAssigned").size() == assignments, "Separate target and keep levels must not oscillate")
	_check(_loaded(s, 2, "titanium_ore") == 0, "Importing planet below keep must not export")
	_no_rejections(s, "Separate levels")

	# Import-only policy: target 10, keep 1000, stock 500.
	var t: WorldState = _world(0, 0)
	var importer: Planet = _planet(t, 1, 1, {"titanium_ore": 500})
	_policy(importer, "titanium_ore", 10, 1000)
	var consumer: Planet = _planet(t, 2, 1)
	_policy(consumer, "titanium_ore", 10)
	var f: Fleet = _fleet(t, 1, 1, 0)
	var te: SimulationEngine = SimulationEngine.new(t)
	_run(te, 5)
	_check(f.last_haul_decision == "Skipped: no surplus offers" and consumer.get_stockpile("titanium_ore") == 0, "Import-only planet must not offer stock")

	# A resource configured only through stock_keep exports above that level.
	var u: WorldState = _world(0, 0)
	var exporter: Planet = _planet(u, 1, 1, {"tungsten": 30})
	exporter.set("stock_keep", {"tungsten": 10})
	var sink: Planet = _planet(u, 2, 1)
	_policy(sink, "tungsten", 20)
	var unmanaged: Planet = _planet(u, 3, 1, {"tungsten": 100})
	_fleet(u, 1, 1, 0)
	_run(SimulationEngine.new(u), 10)
	_check(exporter.get_stockpile("tungsten") == 10 and sink.get_stockpile("tungsten") == 20, "Keep-only resource must participate in hauling")
	_check(unmanaged.get_stockpile("tungsten") == 100, "Unconfigured resources must not be exported")
	_no_rejections(u, "Keep-only resource")


func _test_changed_floors() -> void:
	for use_reserve: bool in [false, true]:
		var s: WorldState = _world(0, 0)
		var a: Planet = _planet(s, 1, 1, {"fuel": 100})
		var b: Planet = _planet(s, 2, 2)
		_policy(a, "fuel", 0, 20)
		_policy(b, "fuel", 40)
		var f: Fleet = _fleet(s, 1, 1, 0)
		var e: SimulationEngine = SimulationEngine.new(s)

		# Raise the floor before applying a queued assignment.
		e.step()
		_check(int(_queued(s, "HaulAssign").get("amount", 0)) == 40, "Initial fuel assignment")
		if use_reserve:
			# Apply the policy change first by putting it ahead in the queue.
			s.command_queue = []
			_reserve(e, 1, 90)
		else:
			s.command_queue = []
			_target(e, 1, "fuel", 0, 90)
		_cmd(e, "HaulAssign", _assign(1, 1, 2, "fuel", 40))
		var events: Array[SimEvent] = e.step()
		_check(_events(events, "OrderRejected").size() == 1 and f.haul_job.is_empty(), "Assignment must recheck changed fuel floor")

		# Restore, assign, then raise the floor before loading.
		s.command_queue = []
		_reserve(e, 1, 0)
		_target(e, 1, "fuel", 0, 20)
		_cmd(e, "HaulAssign", _assign(1, 1, 2, "fuel", 40))
		s.command_queue.back().sequence_number = 1000
		e.step()
		_check(str(f.haul_job.get("phase", "")) == "to_pickup", "Assignment after restoring floor")
		s.command_queue = []
		if use_reserve:
			_reserve(e, 1, 85)
		else:
			_target(e, 1, "fuel", 0, 85)
		_cmd(e, "HaulLoad", _transfer(1, "fuel", 40))
		events = e.step()
		_check(_events(events, "OrderRejected").size() == 1, "Loading must recheck changed fuel floor")
		_check(a.get_stockpile("fuel") == 100 and f.cargo.is_empty(), "Rejected load must preserve fuel")
		_run(e, 30)
		_check(a.get_stockpile("fuel") == 85 and b.get_stockpile("fuel") == 15, "Automatic pickup must reduce to amount above changed floor")

	# Outbound reservations are subtracted from the fuel commerce floor.
	var r: WorldState = _world(0, 0)
	var src: Planet = _planet(r, 1, 1, {"fuel": 100})
	_policy(src, "fuel", 0, 10)
	src.set("refuel_reserve", 70)
	var d1: Planet = _planet(r, 2, 2)
	var d2: Planet = _planet(r, 3, 3)
	_policy(d1, "fuel", 40, -1, 2)
	_policy(d2, "fuel", 40)
	_fleet(r, 1, 1, 0)
	_fleet(r, 2, 1, 0)
	var re: SimulationEngine = SimulationEngine.new(r)
	re.step()
	_check(int(_queued(r, "HaulAssign", 1).get("amount", 0)) == 30, "First hauler limited to 30 fuel")
	_check(_queued(r, "HaulAssign", 2).is_empty(), "Reserved fuel must not be offered to another hauler")
	_cmd(re, "HaulAssign", _assign(2, 1, 3, "fuel", 1))
	var first_tick: Array[SimEvent] = re.step()
	_check(_events(first_tick, "HaulAssigned", 2).is_empty() and _events(first_tick, "OrderRejected", 2).size() == 1, "Competing assignment must not take reserved fuel")
	_run(re, 30)
	_check(src.get_stockpile("fuel") == 70 and _loaded(r, 1, "fuel") == 30, "Multiple haulers must respect fuel reserve")


func _test_two_tier_fuel() -> void:
	var s: WorldState = _world(40, 10)
	var a: Planet = _planet(s, 1, 1, {"fuel": 100})
	var b: Planet = _planet(s, 2, 2, {"fuel": 0})
	var f: Fleet = _fleet(s, 1, 1, 40)
	var e: SimulationEngine = SimulationEngine.new(s)
	_target(e, 1, "fuel", 20, 40)
	_target(e, 2, "fuel", 40)
	_reserve(e, 1, 80)
	e.step()
	_check(int(_queued(s, "HaulAssign").get("amount", 0)) == 20, "Fuel 100 with reserve 80 offers at most 20")
	for _i: int in 30:
		e.step()
		_check(a.get_stockpile("fuel") >= 80, "Commercial hauling crossed refuel reserve")
	_check(a.get_stockpile("fuel") == 80 and _delivered(s, b.id, "fuel") == 20, "Fuel delivery must stop at refuel reserve")
	_no_rejections(s, "Reserved fuel")

	# Commercial keep can be higher than the refuel reserve.
	var k: WorldState = _world(40, 10)
	var ka: Planet = _planet(k, 1, 1, {"fuel": 100})
	var kb: Planet = _planet(k, 2, 2)
	_policy(ka, "fuel", 20, 90)
	ka.set("refuel_reserve", 30)
	_policy(kb, "fuel", 40)
	_fleet(k, 1, 1, 40)
	_run(SimulationEngine.new(k), 30)
	_check(ka.get_stockpile("fuel") == 90 and _delivered(k, kb.id, "fuel") == 10, "Higher commercial keep limits fuel exports")

	# A ship refuels from the reserve, down to zero if necessary.
	f.system_id = 1
	_set_fuel(s, 1, 0)
	e.step()
	_check(_fuel(s, 1) == 20 and a.get_stockpile("fuel") == 60, "Idle ship must refuel from the refuel reserve")
	var z: WorldState = _world(40, 10)
	var za: Planet = _planet(z, 1, 1, {"fuel": 15})
	za.set("refuel_reserve", 15)
	_fleet(z, 1, 1, 0, false)
	var idle: Dictionary = {1: true}
	EconomySystem.new().step_refuelling(z, idle, true)
	_check(_fuel(z, 1) == 15 and za.get_stockpile("fuel") == 0, "Refuelling may drain the reserve to zero")

	# A full-sized fuel request is supplied from a surplus planet.
	var n: WorldState = _world(40, 10)
	var na: Planet = _planet(n, 1, 1, {"fuel": 200})
	var nb: Planet = _planet(n, 2, 2, {"fuel": 0})
	_fleet(n, 1, 1, 40)
	var ne: SimulationEngine = SimulationEngine.new(n)
	_target(ne, 1, "fuel", 0, 50)
	_target(ne, 2, "fuel", 40)
	_reserve(ne, 1, 80)
	for _i: int in 30:
		ne.step()
		if _delivered(n, nb.id, "fuel") > 0:
			break
	var nb_refuelled: int = _refuelled(n, nb.id)
	_check(_delivered(n, nb.id, "fuel") == 40 and nb.get_stockpile("fuel") + nb_refuelled == 40, "Fuel-starved planet must receive fuel autonomously")
	_check(na.get_stockpile("fuel") == 160, "Fuel delivery removes 40 from source")
	_no_rejections(n, "Fuel delivery")


func _test_range_helpers() -> void:
	var s: WorldState = _world(48, 8)
	var f: Fleet = _fleet(s, 1, 1, 17)
	var movement: Script = load("res://sim/systems/movement_system.gd") as Script
	_check(MovementSystem.fleet_max_jumps(s, f) == 2, "Current range")
	_check(int(movement.call("fleet_max_jumps_when_full", s, f)) == 6, "Full range")
	var weapons: Array[String] = []
	var small: ShipDesign = ShipDesign.new(2, "Small", 100.0, 1.0, weapons, 10)
	small.fuel_capacity = 30
	small.fuel_burn_per_jump = 10
	s.ship_designs[2] = small
	var ship: Ship = Ship.new(2, "Ship 2", 2)
	ship.fuel = 30
	s.ships[2] = ship
	f.ship_ids.append(2)
	_check(int(movement.call("fleet_max_jumps_when_full", s, f)) == 3, "Full range uses the weakest ship")
	var legacy: ShipDesign = ShipDesign.new(3, "Legacy")
	s.ship_designs[3] = legacy
	s.ships[3] = Ship.new(3, "Legacy ship", 3)
	var ids: Array[int] = [3]
	var unlimited: Fleet = Fleet.new(3, "Legacy fleet", 1, ids)
	_check(int(movement.call("fleet_max_jumps_when_full", s, unlimited)) == -1, "Fleet without fuel burn has unlimited range")


func _ore_pair(s: WorldState, source_system: int, dest_system: int, source_fuel: int = 0) -> void:
	var a: Planet = _planet(s, 1, source_system, {"titanium_ore": 30, "fuel": source_fuel})
	var b: Planet = _planet(s, 2, dest_system)
	_policy(a, "titanium_ore", 0)
	_policy(b, "titanium_ore", 30)


func _test_fuel_aware_matching() -> void:
	# The fleet waits at a local fuel depot until it can reach the pickup.
	var s: WorldState = _world(60, 10)
	_planet(s, 3, 1, {"fuel": 200})
	_ore_pair(s, 4, 5)
	var f: Fleet = _fleet(s, 1, 1, 0)
	var e: SimulationEngine = SimulationEngine.new(s)
	e.step()
	_check(f.haul_job.is_empty() and s.command_queue.is_empty(), "Hauler must not depart while short of fuel")
	_check(f.last_haul_decision == "Skipped: waiting to refuel", "Waiting hauler decision, got " + f.last_haul_decision)
	_run(e, 40)
	_check((s.planets[2] as Planet).get_stockpile("titanium_ore") == 30, "Hauler must take the job after refuelling")
	_check(_events(s.event_log, "HaulSkipped").filter(func(ev: SimEvent) -> bool: return str(ev.data["reason"]) == "Skipped: waiting to refuel").size() == 1, "Waiting skip emitted once")
	_no_rejections(s, "Waiting to refuel")

	# Combined legs exceed current fuel; the current system can refuel the fleet.
	var c: WorldState = _world(80, 20)
	_planet(c, 3, 1, {"fuel": 200})
	_ore_pair(c, 2, 5)
	var cf: Fleet = _fleet(c, 1, 1, 0)
	var ce: SimulationEngine = SimulationEngine.new(c)
	ce.step()
	_check(cf.last_haul_decision == "Skipped: waiting to refuel" and c.command_queue.is_empty(), "Combined legs must wait for local refuelling")
	_run(ce, 50)
	_check((c.planets[2] as Planet).get_stockpile("titanium_ore") == 30, "Combined trip completes after refuelling")
	_no_rejections(c, "Combined legs")

	# Source refuelling makes a two-leg trip feasible.
	var r: WorldState = _world(40, 10)
	_ore_pair(r, 2, 4, 100)
	var rf: Fleet = _fleet(r, 1, 1, 10)
	var re: SimulationEngine = SimulationEngine.new(r)
	re.step()
	_check(not _queued(r, "HaulAssign").is_empty(), "Source with fuel must allow a job beyond combined current range")
	_run(re, 40)
	_check((r.planets[2] as Planet).get_stockpile("titanium_ore") == 30, "Hauler refuels at source and delivers")
	_no_rejections(r, "Source refuelling")
	_check(rf.system_id == 4, "Source-refuelled hauler reaches destination")

	# Without source fuel, the same trip is not flyable.
	var n: WorldState = _world(40, 10)
	_ore_pair(n, 2, 4, 0)
	_planet(n, 3, 2, {"fuel": 100}, 0)
	var nf: Fleet = _fleet(n, 1, 1, 10)
	var ne: SimulationEngine = SimulationEngine.new(n)
	_run(ne, 5)
	_check(nf.last_haul_decision == "Skipped: insufficient fuel for route", "Source without owned fuel requires fuel for both legs")
	_check(_events(n.event_log, "HaulAssigned").is_empty() and not nf.in_transit, "Unflyable combined trip must not start")
	_no_rejections(n, "No source fuel")

	# Tank capacity limits each leg separately.
	for pickup_leg: bool in [true, false]:
		var o: WorldState = _world(20, 10)
		var source_system: int = 5 if pickup_leg else 1
		var dest_system: int = 5 if pickup_leg else 4
		_ore_pair(o, source_system, dest_system, 100)
		_planet(o, 3, 1, {"fuel": 100})
		var of: Fleet = _fleet(o, 1, 1, 20)
		var oe: SimulationEngine = SimulationEngine.new(o)
		_run(oe, 5)
		_check(of.last_haul_decision == "Skipped: insufficient fuel for route", "Out-of-range leg must skip with fuel reason, got " + of.last_haul_decision)
		_check(_events(o.event_log, "HaulAssigned").is_empty() and of.system_id == 1, "Out-of-range job must not be assigned")
		_no_rejections(o, "Out of range")

	# Applying an assignment rechecks fuel.
	var x: WorldState = _world(20, 10)
	_ore_pair(x, 4, 5, 100)
	var xa: Fleet = _fleet(x, 1, 1, 20, false)
	var xe: SimulationEngine = SimulationEngine.new(x)
	_cmd(xe, "SetAutoHaul", {"fleet_id": 1, "enabled": true})
	_cmd(xe, "HaulAssign", _assign(1, 1, 2, "titanium_ore", 30))
	var events: Array[SimEvent] = xe.step()
	_check(_events(events, "OrderRejected").size() == 1 and xa.haul_job.is_empty(), "Explicit assignment must reject out-of-range fuel route")

	# A fuel-infeasible higher-priority job falls back to a feasible one.
	var m: WorldState = _world(20, 10)
	_ore_pair(m, 6, 6, 100)
	(m.planets[2] as Planet).stock_priorities["titanium_ore"] = 9
	var near_source: Planet = _planet(m, 3, 1, {"tungsten": 10})
	var near_dest: Planet = _planet(m, 4, 2)
	_policy(near_source, "tungsten", 0)
	_policy(near_dest, "tungsten", 10)
	_fleet(m, 1, 1, 20)
	var me: SimulationEngine = SimulationEngine.new(m)
	me.step()
	_check(int(_queued(m, "HaulAssign").get("source_planet_id", -1)) == 3, "Infeasible fuel route falls back to feasible job")


func _test_active_job_fuel() -> void:
	var s: WorldState = _world(40, 10)
	_ore_pair(s, 1, 4, 100)
	var f: Fleet = _fleet(s, 1, 1, 40)
	var e: SimulationEngine = SimulationEngine.new(s)
	_cmd(e, "HaulAssign", _assign(1, 1, 2, "titanium_ore", 30))
	e.step()
	e.step()
	_check(str(f.haul_job.get("phase", "")) == "to_dropoff", "Active job loaded")

	# Change conditions before the next movement decision.
	s.command_queue = []
	_set_fuel(s, 1, 0)
	e.step()
	_check(f.last_haul_decision == "Skipped: waiting to refuel" and _queued(s, "MoveFleet").is_empty(), "Active job waits while refuelling")
	_run(e, 30)
	_check((s.planets[2] as Planet).get_stockpile("titanium_ore") == 30, "Active job resumes after refuelling")
	_no_rejections(s, "Active job refuelling")

	for remaining: int in [0, 10]:
		var t: WorldState = _world(40, 10)
		_ore_pair(t, 2, 3)
		var tf: Fleet = _fleet(t, 1, 1, 40)
		var te: SimulationEngine = SimulationEngine.new(t)
		_cmd(te, "HaulAssign", _assign(1, 1, 2, "titanium_ore", 30))
		te.step()
		_check(not tf.haul_job.is_empty(), "Pickup assignment")
		t.command_queue = []
		_set_fuel(t, 1, 0)
		if remaining == 10:
			(t.ship_designs[1] as ShipDesign).fuel_capacity = 0
			_planet(t, 3, 1, {"fuel": 0})
		_run(te, 5)
		_check(tf.last_haul_decision == "Skipped: insufficient fuel for route", "Active job without reachable fuel must report insufficient fuel")
		_check(not tf.haul_job.is_empty() and not tf.in_transit, "Stranded active job is retained without moving")
		_no_rejections(t, "Stranded active job")


func _test_return_for_fuel() -> void:
	var s: WorldState = _world(60, 10)
	_planet(s, 3, 4, {"fuel": 0})
	var left: Planet = _planet(s, 4, 3, {"fuel": 200})
	var right: Planet = _planet(s, 5, 5, {"fuel": 200})
	_planet(s, 6, 4, {"fuel": 200}, 0)
	_ore_pair(s, 8, 9)
	var f: Fleet = _fleet(s, 1, 4, 20)
	var e: SimulationEngine = SimulationEngine.new(s)
	e.step()
	_check(int(_queued(s, "MoveFleet").get("destination_system_id", -1)) == 3, "Idle low-fuel hauler chooses nearest fuel system, lowest ID on ties")
	_check(f.last_haul_decision == "Refueling: moving to System 3 for fuel", "Refuelling movement decision")
	for _i: int in 10:
		e.step()
		if not f.in_transit and f.system_id == 3 and _fuel(s, 1) == 60:
			break
	_check(f.system_id == 3 and _fuel(s, 1) == 60 and left.get_stockpile("fuel") < 200, "Returned hauler refuels")
	_check(right.get_stockpile("fuel") == 200, "Other fuel planet untouched")
	_no_rejections(s, "Return for fuel")

	# The nearest reachable station wins over a lower-ID distant station.
	var n: WorldState = _world(60, 10)
	_planet(n, 3, 2, {"fuel": 100})
	_planet(n, 4, 5, {"fuel": 100})
	_ore_pair(n, 8, 9)
	_fleet(n, 1, 4, 20)
	var ne: SimulationEngine = SimulationEngine.new(n)
	ne.step()
	_check(int(_queued(n, "MoveFleet").get("destination_system_id", -1)) == 5, "Nearest fuel system takes priority over lower system ID")

	# Unreachable or zero-fuel cases enqueue nothing.
	for fuel: int in [0, 20]:
		var z: WorldState = _world(60, 10)
		_planet(z, 3, 10, {"fuel": 100})
		_planet(z, 4, 7, {"fuel": 100})
		_ore_pair(z, 5, 9)
		var zf: Fleet = _fleet(z, 1, 1, fuel)
		var ze: SimulationEngine = SimulationEngine.new(z)
		_run(ze, 4)
		_check(zf.system_id == 1 and not zf.in_transit and z.command_queue.is_empty(), "No reachable fuel station means stay")
		_check(zf.last_haul_decision == "Skipped: insufficient fuel for route", "No reachable fuel station decision")
		_no_rejections(z, "No reachable fuel")


func _test_switching_and_manual_cargo() -> void:
	var s: WorldState = _world(0, 0)
	var a: Planet = _planet(s, 1, 1, {"titanium_ore": 100, "fuel": 50})
	var b: Planet = _planet(s, 2, 2)
	_policy(a, "titanium_ore", 0, 20)
	_policy(b, "titanium_ore", 40)
	var f: Fleet = _fleet(s, 1, 1, 0)
	var e: SimulationEngine = SimulationEngine.new(s)
	e.step()
	e.step()
	e.step()
	_check(str(f.haul_job.get("phase", "")) == "to_dropoff", "Fleet is carrying a delivery")
	s.command_queue = []
	_cmd(e, "SetAutoHaul", {"fleet_id": 1, "enabled": false})
	var events: Array[SimEvent] = e.step()
	_check(_events(events, "AutoHaulChanged", 1).size() == 1, "Disabling mid-dropoff succeeds")
	_check(not f.auto_haul and f.haul_job.is_empty(), "Disabling clears haul job")
	_check(f.cargo == {"titanium_ore": 40}, "Disabling preserves cargo")
	_check(f.last_haul_decision == "Manual control", "Manual control decision")
	_check(not (e.get("_auto_hauler_fleet_ids") as Dictionary).has(1), "Manual fleet is untracked")

	var second: Fleet = _fleet(s, 2, 1, 0)
	e.refresh_hauler_tracking(2)
	e.step()
	_check(int(_queued(s, "HaulAssign", 2).get("amount", 0)) == 40, "Released destination reservation lets another hauler take the demand")
	s.command_queue = []
	second.auto_haul = false
	e.refresh_hauler_tracking(2)

	# Manual unload at the original system, including partial unloading.
	_cmd(e, "HaulUnload", _transfer(1, "titanium_ore", 15))
	events = e.step()
	var delivered: Array[SimEvent] = _events(events, "HaulDelivered", 1)
	_check(delivered.size() == 1 and int(delivered[0].data.get("source_planet_id", 0)) == -1, "Manual unload emits HaulDelivered with source -1")
	_check(f.cargo == {"titanium_ore": 25} and a.get_stockpile("titanium_ore") == 75, "Partial manual unload")

	_cmd(e, "SetAutoHaul", {"fleet_id": 1, "enabled": true})
	e.step()
	e.step()
	_check(f.auto_haul and f.last_haul_decision == "Skipped: cargo already aboard", "Re-enabled fleet with cargo waits")
	_expect_rejection(e, "HaulLoad", _transfer(1, "fuel", 5), "Automatic fleet cannot manually load")
	_cmd(e, "SetAutoHaul", {"fleet_id": 1, "enabled": false})
	e.step()
	_cmd(e, "HaulUnload", _transfer(1, "titanium_ore", 25))
	e.step()
	_check(f.cargo.is_empty() and a.get_stockpile("titanium_ore") == 100, "Full manual unload removes cargo key")

	# Manual loading bypasses keep and refuel reserve at any local owned planet.
	var local: Planet = _planet(s, 3, 1, {"fuel": 20})
	_cmd(e, "SetRefuelReserve", {"planet_id": 1, "amount": 50})
	e.step()
	_cmd(e, "HaulLoad", _transfer(1, "fuel", 30))
	_cmd(e, "HaulLoad", _transfer(3, "fuel", 20))
	events = e.step()
	_check(_events(events, "HaulLoaded", 1).size() == 2, "Manual loading works without a haul job")
	_check(f.cargo == {"fuel": 50} and a.get_stockpile("fuel") == 20 and local.get_stockpile("fuel") == 0, "Manual loading bypasses reserves and accepts any local owned planet")

	var remote: Planet = _planet(s, 4, 2, {"fuel": 20})
	_planet(s, 5, 1, {"fuel": 20}, 0)
	for kind: String in ["HaulLoad", "HaulUnload"]:
		_expect_rejection(e, kind, _transfer(remote.id, "fuel", 1), kind + " remote")
		_expect_rejection(e, kind, _transfer(5, "fuel", 1), kind + " unowned")
		_expect_rejection(e, kind, _transfer(99, "fuel", 1), kind + " missing")
		_expect_rejection(e, kind, _transfer(1, "fuel", 0), kind + " zero")
		_expect_rejection(e, kind, _transfer(1, "fuel", -2), kind + " negative")
	_expect_rejection(e, "HaulLoad", _transfer(1, "fuel", 1), "Manual load over capacity")
	_expect_rejection(e, "HaulUnload", _transfer(1, "titanium_ore", 1), "Manual unload missing cargo")
	_expect_rejection(e, "HaulAssign", _assign(1, 1, 2, "titanium_ore", 1), "Manual fleet cannot take automatic assignment")
	_cmd(e, "HaulUnload", _transfer(3, "fuel", 50))
	e.step()
	_expect_rejection(e, "HaulLoad", _transfer(3, "tungsten", 1), "Manual load above stock")

	e.enqueue_move_fleet(s.tick, 1, 3)
	e.step()
	_check(f.in_transit, "Manual fleet departed")
	_expect_rejection(e, "HaulLoad", _transfer(remote.id, "fuel", 1), "Load in transit")
	_expect_rejection(e, "HaulUnload", _transfer(remote.id, "fuel", 1), "Unload in transit")

	# Cancelling before pickup releases the source reservation.
	var p: WorldState = _world(0, 0)
	_ore_pair(p, 2, 3)
	var pf: Fleet = _fleet(p, 1, 1, 0)
	var pe: SimulationEngine = SimulationEngine.new(p)
	pe.step()
	pe.step()
	_check(not pf.haul_job.is_empty(), "Pickup job assigned")
	p.command_queue = []
	_cmd(pe, "SetAutoHaul", {"fleet_id": 1, "enabled": false})
	pe.step()
	var other: Fleet = _fleet(p, 2, 2, 0)
	pe.refresh_hauler_tracking(2)
	pe.step()
	_check(int(_queued(p, "HaulAssign", other.id).get("amount", 0)) == 30, "Cancelled pickup releases source surplus")
	_cmd(pe, "SetAutoHaul", {"fleet_id": 99, "enabled": false})
	var missing: Array[SimEvent] = pe.step()
	_check(_events(missing, "OrderRejected").size() == 1, "Disabling a missing fleet is rejected")


func _generated(seed_value: int, count: int) -> Dictionary:
	var state: WorldState = NewGameSetup.create_default_game(seed_value, count)
	var home: Planet = null
	var ids: Array = state.planets.keys()
	ids.sort()
	for key: Variant in ids:
		var p: Planet = state.planets[key]
		if p.owner_id == 1:
			home = p
			break
	var dest: Planet = null
	var wanted_hops: int = 1 + seed_value % 3
	for wanted: int in [wanted_hops, 1]:
		for key: Variant in ids:
			var p: Planet = state.planets[key]
			if p.owner_id != 0 or p.system_id == home.system_id:
				continue
			if Pathfinder.find_route(state, home.system_id, p.system_id).size() == wanted:
				dest = p
				break
		if dest != null:
			break
	dest.owner_id = 1
	dest.stockpile = {}
	dest.buildings.clear()
	home.buildings.clear()
	var defs: Dictionary = ContentLoader.load_buildings()
	EconomySystem.create_building(state, home, defs["solar_array"] as Dictionary)
	EconomySystem.create_building(state, home, defs["shipyard"] as Dictionary)
	EconomySystem.update_energy(home, defs)
	var ore: int = 30 + (seed_value * 7) % 21
	home.stockpile = {"titanium": 100, "tungsten": 80, "hull_parts": 10, "titanium_ore": ore + 20, "fuel": 200}
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_command(Command.queue_ship(state.tick, 0, home.id, "TEST-hauler"))
	_target(engine, home.id, "titanium_ore", 0, 20, 2)
	_target(engine, dest.id, "titanium_ore", ore, ore + 10, 2)
	_target(engine, home.id, "fuel", 0, 0, 1)
	_target(engine, dest.id, "fuel", 30, 30, 1)
	_reserve(engine, home.id, 80)
	return {"state": state, "engine": engine, "home": home, "dest": dest, "ore": ore}


func _test_multi_seed() -> void:
	var start: int = Time.get_ticks_msec()
	var completed: int = 0
	for seed_value: int in range(1, 11):
		var g: Dictionary = _generated(seed_value, 12)
		var state: WorldState = g["state"]
		var engine: SimulationEngine = g["engine"]
		var home: Planet = g["home"]
		var dest: Planet = g["dest"]
		var done: bool = false
		for _i: int in 300:
			var home_before: int = home.get_stockpile("fuel")
			var event_start: int = state.event_log.size()
			engine.step()
			# Commands apply before refuelling, so commercial loading is checked first.
			for event_index: int in range(event_start, state.event_log.size()):
				var tick_event: SimEvent = state.event_log[event_index]
				if tick_event.event_type == "HaulLoaded" and int(tick_event.data["planet_id"]) == home.id and str(tick_event.data["resource_id"]) == "fuel":
					home_before -= int(tick_event.data["amount"])
					_check(home_before >= 80, "Seed %d: commercial loading crossed fuel reserve" % seed_value)
			# The delivering ship may refuel at the destination, so count delivered fuel.
			if dest.get_stockpile("titanium_ore") == int(g["ore"]) and _delivered(state, dest.id, "fuel") >= 30:
				done = true
				break
		var built: Array[SimEvent] = _events(state.event_log, "ShipCompleted")
		_check(built.size() == 1 and str(built[0].data.get("ship_class_id", "")) == "TEST-hauler", "Seed %d: shipyard builds TEST-hauler" % seed_value)
		_check(done, "Seed %d: player-built hauler supplies both resources" % seed_value)
		if not built.is_empty():
			var built_id: int = int(built[0].data["fleet_id"])
			var deliveries: Array[SimEvent] = _events(state.event_log, "HaulDelivered")
			_check(not deliveries.is_empty(), "Seed %d: no deliveries" % seed_value)
			for ev: SimEvent in deliveries:
				_check(int(ev.data["fleet_id"]) == built_id and int(ev.data["planet_id"]) == dest.id and int(ev.data["source_planet_id"]) == home.id, "Seed %d: delivery by built hauler" % seed_value)
		_check(home.get_stockpile("titanium_ore") == 20, "Seed %d: source retains keep level" % seed_value)
		_no_rejections(state, "Seed %d" % seed_value)
		if done:
			completed += 1
		if seed_value == 1:
			var repeat: Dictionary = _generated(seed_value, 12)
			var repeated: SimulationEngine = repeat["engine"]
			while (repeat["state"] as WorldState).tick < state.tick:
				repeated.step()
			_check(JSON.stringify(state.to_dict()) == JSON.stringify((repeat["state"] as WorldState).to_dict()), "Identical seeds must produce identical snapshots")
	print("Autonomous logistics multi-seed: %d/10 seeds supplied in %d ms" % [completed, Time.get_ticks_msec() - start])


func _test_scale() -> void:
	var g: Dictionary = _generated(7, 2000)
	var state: WorldState = g["state"]
	var engine: SimulationEngine = g["engine"]
	var dest: Planet = g["dest"]
	_check(state.systems.size() == 2000, "Scale fixture must contain 2,000 systems")
	for key: Variant in state.planets:
		var p: Planet = state.planets[key]
		if p.owner_id == 0:
			p.stockpile["fuel"] = 1000
			break
	var start: int = Time.get_ticks_msec()
	var ticks: int = 500
	_run(engine, ticks)
	var elapsed: int = Time.get_ticks_msec() - start
	print("Autonomous logistics scale: 2,000 systems, %d ticks: %d ms (budget 5000 ms)" % [ticks, elapsed])
	_check(elapsed <= 5000, "Autonomous logistics scale check exceeded time budget")
	_check(dest.get_stockpile("titanium_ore") == int(g["ore"]) and _delivered(state, dest.id, "fuel") >= 30, "Scale fixture must deliver ore and fuel")
	_check((engine.get("_owned_planet_ids") as Dictionary).size() == 2 and (engine.get("_auto_hauler_fleet_ids") as Dictionary).size() == 1, "Scale tracking includes only active owned entities")

	# A low-fuel idle hauler far from home searches tracked owned planets for fuel.
	var fleet_id: int = -1
	for key: Variant in state.fleets:
		if (state.fleets[key] as Fleet).auto_haul:
			fleet_id = int(key)
	_check(fleet_id >= 0, "Scale fixture built a hauler")
	if fleet_id >= 0:
		var f: Fleet = state.fleets[fleet_id]
		var home: Planet = g["home"]
		dest.stockpile["fuel"] = 0
		dest.stock_targets = {"tungsten": 10}
		dest.stock_keep = {}
		home.stock_targets = {"tungsten": 0}
		home.stock_keep = {}
		home.stockpile["tungsten"] = 10
		f.system_id = dest.system_id
		var route: Array[Dictionary] = Pathfinder.find_route(state, dest.system_id, home.system_id)
		for ship_id: int in f.ship_ids:
			(state.ships[ship_id] as Ship).fuel = 8 * route.size()
		start = Time.get_ticks_msec()
		_run(engine, 100)
		print("Autonomous logistics scale after low fuel: 100 ticks: %d ms" % (Time.get_ticks_msec() - start))
		_check(dest.get_stockpile("tungsten") == 10, "Scale hauler returns home for fuel and completes the next delivery")
	_no_rejections(state, "Scale")
