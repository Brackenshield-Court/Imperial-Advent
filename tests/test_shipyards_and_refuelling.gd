extends SceneTree
## Slice 7b acceptance tests: shipyards, ship fuel, refuelling, and UI.

const ITEM_PATH: String = "res://sim/data/ship_construction_item.gd"
const CLASSES: Array[String] = ["TEST-scout", "TEST-hauler", "TEST-outpost", "TEST-colony"]

var failures: Array[String] = []


func _init() -> void:
	if _prerequisites():
		_test_building_definition()
		_test_serialization()
		_test_default_game()
		_test_queue_validation()
		_test_build_all_classes()
		_test_brownout_and_fifo()
		_test_id_collisions()
		_test_movement_fuel()
		_test_rerouting()
		_test_refuelling()
		_test_refuel_order()
		_test_determinism()
		_test_ui()
		_test_scale()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _has(obj: Object, property: String) -> bool:
	if obj == null:
		return false
	for p: Dictionary in obj.get_property_list():
		if str(p["name"]) == property:
			return true
	return false


func _prerequisites() -> bool:
	_check(ContentLoader.load_buildings().has("shipyard"), "shipyard building definition is missing")
	_check(FileAccess.file_exists(ITEM_PATH), "ShipConstructionItem script is missing")
	var state: WorldState = WorldState.new()
	var engine: SimulationEngine = SimulationEngine.new(state)
	_check(_has(Ship.new(), "fuel"), "Ship.fuel is missing")
	_check(_has(Planet.new(), "ship_queue"), "Planet.ship_queue is missing")
	for key: String in ["next_ship_id", "next_fleet_id", "next_ship_construction_id"]:
		_check(_has(state, key), "WorldState.%s is missing" % key)
	_check(engine.has_method("enqueue_queue_ship"), "SimulationEngine.enqueue_queue_ship is missing")
	return failures.is_empty()


func _fuel(ship: Ship) -> int:
	return int(ship.get("fuel"))


func _set_fuel(ship: Ship, amount: int) -> void:
	ship.set("fuel", amount)


func _queue(planet: Planet) -> Array:
	return planet.get("ship_queue") as Array


func _events(events: Array[SimEvent], event_type: String) -> Array[SimEvent]:
	var result: Array[SimEvent] = []
	for ev: SimEvent in events:
		if ev.event_type == event_type:
			result.append(ev)
	return result


func _ticks(engine: SimulationEngine, count: int) -> Array[SimEvent]:
	var result: Array[SimEvent] = []
	for _i: int in count:
		result.append_array(engine.step())
	return result


func _add_planet(state: WorldState, id: int, system_id: int, owner: int = 1) -> Planet:
	var planet: Planet = Planet.new(id, "Planet %d" % id, system_id, 0, "rocky", 1, {}, 10, 10)
	planet.owner_id = owner
	state.planets[id] = planet
	(state.systems[system_id] as StarSystem).planet_ids.append(id)
	return planet


func _add_building(state: WorldState, planet: Planet, building_id: String) -> BuildingInstance:
	var defs: Dictionary = ContentLoader.load_buildings()
	return EconomySystem.create_building(state, planet, defs[building_id] as Dictionary)


func _world(p_seed: int = 1, system_count: int = 11, travel: int = 2, registered: bool = true) -> WorldState:
	var state: WorldState = WorldState.new(p_seed)
	for id: int in system_count:
		state.systems[id] = StarSystem.new(id, "System %d" % id, Vector2(id * 10, 0))
	for id: int in system_count - 1:
		var lane_id: int = id + 1
		state.lanes[lane_id] = Lane.new(lane_id, id, id + 1, travel)
		(state.systems[id] as StarSystem).lane_ids.append(lane_id)
		(state.systems[id + 1] as StarSystem).lane_ids.append(lane_id)
	if registered:
		NewGameSetup.register_test_ship_classes(state)
	var home: Planet = _add_planet(state, 1, 0)
	home.stockpile = {"titanium": 1000, "tungsten": 1000, "hull_parts": 100}
	_add_building(state, home, "fission_reactor")
	_add_building(state, home, "shipyard")
	home.stockpile["uranium"] = 100
	return state


func _design(state: WorldState, class_id: String) -> ShipDesign:
	for key: Variant in state.ship_designs:
		var design: ShipDesign = state.ship_designs[key] as ShipDesign
		if design.class_id == class_id:
			return design
	return null


func _add_fleet(state: WorldState, fleet_id: int, classes: Array[String], system_id: int = 0) -> Fleet:
	var ids: Array[int] = []
	for index: int in classes.size():
		var design: ShipDesign = _design(state, classes[index])
		var ship_id: int = fleet_id * 10 + index
		var ship: Ship = Ship.new(ship_id, "Ship %d" % ship_id, design.id, design.max_hull)
		_set_fuel(ship, design.fuel_capacity)
		state.ships[ship_id] = ship
		ids.append(ship_id)
	var fleet: Fleet = Fleet.new(fleet_id, "Fleet %d" % fleet_id, system_id, ids)
	state.fleets[fleet_id] = fleet
	return fleet


func _enqueue(engine: SimulationEngine, planet_id: int, class_id: String) -> Command:
	return engine.call("enqueue_queue_ship", engine.state.tick, planet_id, class_id) as Command


func _move(engine: SimulationEngine, fleet_id: int, destination: int) -> Array[SimEvent]:
	engine.enqueue_move_fleet(engine.state.tick, fleet_id, destination)
	return engine.step()


func _raw(engine: SimulationEngine, payload: Dictionary) -> Array[SimEvent]:
	engine.enqueue_command(Command.new(engine.state.tick, 0, "QueueShip", payload))
	return engine.step()


func _range(state: WorldState, fleet: Fleet) -> int:
	var script: Script = load("res://sim/systems/movement_system.gd") as Script
	return int(script.call("fleet_max_jumps", state, fleet))


func _test_building_definition() -> void:
	var def: Dictionary = ContentLoader.load_buildings().get("shipyard", {})
	var expected: Dictionary = {
		"id": "shipyard", "name": "Orbital Shipyard", "slot_type": "orbital",
		"allowed_planet_types": ["rocky", "icy", "gas_giant", "asteroid_belt"],
		"extracts_resource": "", "base_output_per_tick": 0, "energy_output": 0,
		"energy_use": 4, "upkeep": {},
		"build_cost": {"titanium": 50, "tungsten": 20, "hull_parts": 2},
		"build_ticks": 20, "default_recipe_id": "", "unlocked_by": "",
	}
	for key: String in expected:
		if key == "allowed_planet_types":
			var allowed: Array = def.get(key, [])
			_check(Array(allowed) == expected[key], "Shipyard must support every planet type")
		else:
			_check(def.get(key) == expected[key], "Shipyard %s: expected %s, got %s" % [key, str(expected[key]), str(def.get(key))])

	var state: WorldState = _world()
	var planet: Planet = _add_planet(state, 2, 0)
	planet.stockpile = {"titanium": 100, "tungsten": 100, "hull_parts": 5}
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.enqueue_queue_building(0, 2, "shipyard")
	var events: Array[SimEvent] = _ticks(engine, 20)
	_check(planet.buildings.size() == 1 and planet.buildings[0].building_id == "shipyard", "Paid shipyard construction must finish after 20 ticks")
	_check(planet.get_stockpile("titanium") == 50 and planet.get_stockpile("tungsten") == 80 and planet.get_stockpile("hull_parts") == 3, "Shipyard construction must charge its cost")
	_check(_events(events, "ConstructionCompleted").size() == 1, "Shipyard construction must emit completion")


func _test_serialization() -> void:
	var empty: WorldState = WorldState.new()
	for key: String in ["next_ship_id", "next_fleet_id", "next_ship_construction_id"]:
		_check(empty.to_dict().get(key) == 1, "%s must start at 1" % key)
	_check(Ship.new().to_dict().get("fuel") == 0, "New ship fuel defaults to zero")
	_check(Planet.new().to_dict().get("ship_queue") == [], "Empty ship queue must serialize")

	var item_script: Script = load(ITEM_PATH) as Script
	_check(item_script.get_instance_base_type() == &"RefCounted", "ShipConstructionItem must extend RefCounted")
	var item: Object = item_script.new(7, "TEST-colony", 24)
	var expected_item: Dictionary = {"id": 7, "ship_class_id": "TEST-colony", "ticks_remaining": 24, "total_ticks": 24}
	_check(item.call("to_dict") == expected_item, "ShipConstructionItem serialization mismatch")

	var state: WorldState = _world()
	var home: Planet = state.planets[1] as Planet
	home.buildings = home.buildings.filter(func(b: BuildingInstance) -> bool: return b.building_id != "fission_reactor")
	var engine: SimulationEngine = SimulationEngine.new(state)
	var cmd: Command = _enqueue(engine, 1, "TEST-scout")
	_check(cmd.command_type == "QueueShip" and cmd.payload == {"planet_id": 1, "ship_class_id": "TEST-scout"}, "QueueShip command payload mismatch")
	engine.step()
	_enqueue(engine, 1, "TEST-hauler")
	engine.step()
	var planet_dict: Dictionary = home.to_dict()
	var serialized: Array = planet_dict.get("ship_queue", [])
	_check(serialized.size() == 2, "Planet must serialize both queued ships")
	if serialized.size() == 2:
		_check(serialized[0] == {"id": 1, "ship_class_id": "TEST-scout", "ticks_remaining": 10, "total_ticks": 10}, "First queued ship serialization mismatch: %s" % str(serialized[0]))
		_check(int((serialized[1] as Dictionary)["id"]) == 2, "Ship construction ids must increase")
		(serialized[0] as Dictionary)["id"] = 999
		_check(int(_queue(home)[0].get("id")) == 1, "Serializing a queue must copy its items")
	_check(state.to_dict().get("next_ship_construction_id") == 3, "World must serialize next ship construction id")

	home.buildings.clear()
	engine.set_state(state)
	var active: Dictionary = engine.get("_active_planet_ids") as Dictionary
	_check(active.has(home.id), "A planet with a non-empty ship queue must remain active")

	var ship: Ship = Ship.new(3, "Fuel ship", 1, 50.0)
	_set_fuel(ship, 12)
	_check(ship.to_dict().get("fuel") == 12, "Ship must serialize its fuel")


func _home(state: WorldState) -> Planet:
	var ids: Array = state.planets.keys()
	ids.sort()
	for key: Variant in ids:
		var planet: Planet = state.planets[key] as Planet
		if planet.owner_id == 1:
			return planet
	return null


func _test_default_game() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 10)
	var starter: Ship = state.ships[1] as Ship
	var home: Planet = _home(state)
	_check(home != null, "Default game needs a home planet")
	_check(_fuel(starter) == 40, "Default starter scout must have 40 fuel")
	if home != null:
		_check(home.get_stockpile("fuel") == 40, "Default home planet must have 40 fuel")
	_check(state.tick == 0 and state.event_log.is_empty(), "Starter fuel must exist before play")
	var engine: SimulationEngine = SimulationEngine.new(state)
	_check(state.to_dict().get("next_ship_id") == 2 and state.to_dict().get("next_fleet_id") == 2, "set_state must advance counters past starter ids")
	var events: Array[SimEvent] = engine.step()
	_check(_events(events, "ShipRefueled").is_empty(), "Full starter scout must not consume stockpiled fuel")

	var sandbox: WorldState = NewGameSetup.create_sandbox(1, 10)
	_check(_fuel(sandbox.ships[1] as Ship) == 0, "Legacy sandbox scout keeps default fuel")
	_check(_home(sandbox).get_stockpile("fuel") == 80, "Legacy sandbox keeps its original fuel stockpile")


func _expect_rejected(engine: SimulationEngine, planet_id: int, class_id: String, label: String, raw_payload: Variant = null) -> void:
	var state: WorldState = engine.state
	var before: Dictionary = state.to_dict()
	var events: Array[SimEvent] = []
	if raw_payload is Dictionary:
		events = _raw(engine, raw_payload as Dictionary)
	else:
		_enqueue(engine, planet_id, class_id)
		events = engine.step()
	_check(_events(events, "OrderRejected").size() == 1 and _events(events, "ShipQueued").is_empty(), "%s must be rejected" % label)
	var after: Dictionary = state.to_dict()
	for key: String in ["next_ship_id", "next_fleet_id", "next_ship_construction_id"]:
		_check(before[key] == after[key], "%s must not consume %s" % [label, key])
	var before_planets: Dictionary = before["planets"]
	var after_planets: Dictionary = after["planets"]
	for key: Variant in before_planets:
		var a: Dictionary = before_planets[key]
		var b: Dictionary = after_planets[key]
		for field: String in ["stockpile", "ship_queue"]:
			# Existing queued items may advance, but a rejected order must not change inventory.
			if field == "stockpile":
				var stock_a: Dictionary = (a[field] as Dictionary).duplicate()
				var stock_b: Dictionary = (b[field] as Dictionary).duplicate()
				_check(stock_a == stock_b, "%s changed planet %s stockpile" % [label, str(key)])
			else:
				_check((a.get(field, []) as Array).size() == (b.get(field, []) as Array).size(), "%s changed a ship queue" % label)


func _test_queue_validation() -> void:
	var state: WorldState = _world()
	var unowned: Planet = _add_planet(state, 2, 0, 0)
	unowned.stockpile = {"titanium": 1000, "tungsten": 1000, "hull_parts": 100}
	_add_building(state, unowned, "shipyard")
	var bare: Planet = _add_planet(state, 3, 0)
	bare.stockpile = {"titanium": 1000, "tungsten": 1000, "hull_parts": 100}
	bare.construction_queue.append(ConstructionItem.new(1, "shipyard", "orbital", 100))
	state.next_construction_id = 2
	var poor: Planet = _add_planet(state, 4, 0)
	poor.stockpile = {"titanium": 1000, "tungsten": 1000}
	_add_building(state, poor, "shipyard")
	_add_building(state, poor, "solar_array")
	var engine: SimulationEngine = SimulationEngine.new(state)

	_expect_rejected(engine, 999, "TEST-scout", "Missing planet")
	_expect_rejected(engine, 2, "TEST-scout", "Unowned planet")
	_expect_rejected(engine, 3, "TEST-scout", "Unfinished shipyard")
	_expect_rejected(engine, 1, "unknown-class", "Unknown ship class")
	_expect_rejected(engine, 4, "TEST-scout", "Missing local resource")
	_expect_rejected(engine, 1, "", "Malformed ship class", {"planet_id": 1, "ship_class_id": 5})
	_expect_rejected(engine, 1, "", "Malformed planet", {"planet_id": "bad", "ship_class_id": "TEST-scout"})
	var active: Dictionary = engine.get("_active_planet_ids") as Dictionary
	_check(not active.has(999), "Rejected order activated a missing planet")

	# Two orders competing for the same stock: only the first succeeds.
	var home: Planet = state.planets[1] as Planet
	home.stockpile = {"titanium": 20, "tungsten": 8, "hull_parts": 1, "uranium": 100}
	_enqueue(engine, 1, "TEST-scout")
	_enqueue(engine, 1, "TEST-scout")
	var events: Array[SimEvent] = engine.step()
	_check(_events(events, "ShipQueued").size() == 1 and _events(events, "OrderRejected").size() == 1, "Only one of two competing orders can be paid for")
	_check(home.get_stockpile("titanium") == 0 and home.get_stockpile("tungsten") == 0 and home.get_stockpile("hull_parts") == 0, "Accepted order must deduct exact cost")


func _test_build_all_classes() -> void:
	for registered: bool in [true, false]:
		var state: WorldState = _world(1, 3, 2, registered)
		var home: Planet = state.planets[1] as Planet
		# Spawn in a non-home system to verify the planet's system is used.
		home.system_id = 1
		(state.systems[0] as StarSystem).planet_ids.erase(1)
		(state.systems[1] as StarSystem).planet_ids.append(1)
		var engine: SimulationEngine = SimulationEngine.new(state)
		engine.get("_active_planet_ids").erase(1)
		var definitions: Dictionary = ContentLoader.load_ship_classes()
		for index: int in CLASSES.size():
			var class_id: String = CLASSES[index]
			var def: Dictionary = definitions[class_id]
			var before: Dictionary = home.stockpile.duplicate()
			var future: int = state.tick + 1
			engine.call("enqueue_queue_ship", future, 1, class_id)
			var waiting: Array[SimEvent] = engine.step()
			_check(_events(waiting, "ShipQueued").is_empty() and home.stockpile == before, "Future QueueShip must wait until due")
			var events: Array[SimEvent] = engine.step()
			var queued: Array[SimEvent] = _events(events, "ShipQueued")
			_check(queued.size() == 1, "%s must emit ShipQueued" % class_id)
			if queued.size() == 1:
				_check(str(queued[0].data.get("ship_class_id", "")) == class_id and int(queued[0].data.get("planet_id", -1)) == 1, "ShipQueued data mismatch")
			var costs: Dictionary = def["build_cost"]
			for resource: String in ["titanium", "tungsten", "hull_parts"]:
				_check(home.get_stockpile(resource) == int(before.get(resource, 0)) - int(costs.get(resource, 0)), "%s must deduct %s" % [class_id, resource])
			_check((engine.get("_active_planet_ids") as Dictionary).has(1), "QueueShip must mark planet active")
			var duration: int = int(def["build_ticks"])
			events = _ticks(engine, duration - 2)
			_check(_events(events, "ShipCompleted").is_empty() and state.ships.size() == index, "%s must not finish early" % class_id)
			events = engine.step()
			var completed: Array[SimEvent] = _events(events, "ShipCompleted")
			_check(completed.size() == 1, "%s must complete after %d powered ticks" % [class_id, duration])
			_check(_queue(home).is_empty(), "%s must leave the queue" % class_id)
			var id: int = index + 1
			if not state.ships.has(id) or not state.fleets.has(id):
				_check(false, "%s must spawn ship and fleet %d" % [class_id, id])
				continue
			var ship: Ship = state.ships[id] as Ship
			var fleet: Fleet = state.fleets[id] as Fleet
			var design: ShipDesign = state.ship_designs.get(ship.design_id) as ShipDesign
			_check(ship.name == "%s #%d" % [class_id, id], "Spawned ship name mismatch: %s" % ship.name)
			_check(design != null and design.class_id == class_id, "Spawned ship must use matching design")
			_check(_fuel(ship) == int(def["fuel_capacity"]) and ship.to_dict().get("fuel") == int(def["fuel_capacity"]), "Spawned ship must have full serialized fuel")
			_check(is_equal_approx(ship.current_hull, float(def["max_hull"])), "Spawned ship must have full hull")
			_check(fleet.name == "Fleet #%d" % id and fleet.system_id == 1 and fleet.ship_ids == [id], "Spawned fleet mismatch")
			_check(fleet.auto_haul == (class_id == "TEST-hauler"), "Only new haulers enable automatic hauling")
			_check((engine.get("_auto_hauler_fleet_ids") as Dictionary).has(id) == (class_id == "TEST-hauler"), "New hauler tracking mismatch")
			if completed.size() == 1:
				_check(int(completed[0].data.get("ship_id", -1)) == id and int(completed[0].data.get("fleet_id", -1)) == id, "ShipCompleted data mismatch")
		_check(state.ship_designs.size() == 4 or registered, "Each unregistered class must create one design")
		var world: Dictionary = state.to_dict()
		_check(world.get("next_ship_id") == 5 and world.get("next_fleet_id") == 5 and world.get("next_ship_construction_id") == 5, "Counters must advance after spawning")


func _test_brownout_and_fifo() -> void:
	var state: WorldState = _world()
	var home: Planet = state.planets[1] as Planet
	var reactor: BuildingInstance = home.buildings[0]
	var yard: BuildingInstance = home.buildings[1]
	_add_building(state, home, "shipyard")
	var engine: SimulationEngine = SimulationEngine.new(state)
	_enqueue(engine, 1, "TEST-scout")
	_enqueue(engine, 1, "TEST-hauler")
	_ticks(engine, 3)
	if _queue(home).size() != 2:
		_check(false, "Two ships must be queued")
		return
	var first: Object = _queue(home)[0]
	var second: Object = _queue(home)[1]
	_check(int(first.get("ticks_remaining")) == 7 and int(second.get("ticks_remaining")) == 14, "Only the front ship advances, even with multiple shipyards")

	home.buildings.erase(reactor)
	var outage: Array[SimEvent] = _ticks(engine, 4)
	_check(int(first.get("ticks_remaining")) == 7 and _events(outage, "ShipCompleted").is_empty(), "Brownout must pause ship construction without losing progress")
	_check(not yard.active and yard.stalled_reason == "insufficient_energy", "Shipyard must report a brownout")
	home.buildings.append(reactor)
	engine.step()
	_check(int(first.get("ticks_remaining")) == 6, "Construction must resume when power returns")

	# A solar array supplies exactly what one shipyard needs only if the other is stalled.
	home.buildings.erase(reactor)
	var other: BuildingInstance = home.buildings[1]
	other.stalled_reason = "missing_upkeep"
	other.active = false
	yard.stalled_reason = "missing_upkeep"
	yard.active = false
	var solar: BuildingInstance = _add_building(state, home, "solar_array")
	engine.step()
	_check(int(first.get("ticks_remaining")) == 6, "Stalled shipyards must not build ships")
	other.stalled_reason = ""
	other.active = true
	yard.stalled_reason = ""
	yard.active = true
	engine.step()
	_check(int(first.get("ticks_remaining")) == 6, "Two shipyards exceed one solar array")
	other.stalled_reason = ""
	home.buildings.erase(other)
	engine.step()
	_check(int(first.get("ticks_remaining")) == 5, "One powered shipyard must resume construction")
	home.buildings.erase(solar)
	home.buildings.append(reactor)

	var events: Array[SimEvent] = _ticks(engine, 5)
	_check(state.ships.size() == 1 and (state.ships[1] as Ship).name == "TEST-scout #1", "Front ship must finish first")
	_check(_events(events, "ShipCompleted").size() == 1 and int(second.get("ticks_remaining")) == 14, "Next ship waits until the following tick")
	engine.step()
	_check(int(second.get("ticks_remaining")) == 13, "Next ship starts on the following tick")


func _test_id_collisions() -> void:
	var state: WorldState = _world()
	var home: Planet = state.planets[1] as Planet
	_add_fleet(state, 5, ["TEST-scout"])
	var engine: SimulationEngine = SimulationEngine.new(state)
	_check(state.to_dict().get("next_ship_id") == 51 and state.to_dict().get("next_fleet_id") == 6, "set_state must synchronize counters with existing ids")
	var item_script: Script = load(ITEM_PATH) as Script
	var item: RefCounted = item_script.new(9, "TEST-scout", 0) as RefCounted
	_queue(home).append(item)
	engine.set_state(state)
	_check(state.to_dict().get("next_ship_construction_id") == 10, "set_state must synchronize construction ids")

	# Entities added after set_state must also be respected at allocation time.
	_add_fleet(state, 8, ["TEST-scout"])
	var second: RefCounted = item_script.new(12, "TEST-scout", 3) as RefCounted
	_queue(home).clear()
	_queue(home).append(second)
	_enqueue(engine, 1, "TEST-hauler")
	engine.step()
	_check(_queue(home).size() == 2 and int((_queue(home)[1] as Object).get("id")) == 13, "QueueShip must avoid existing construction ids")
	_ticks(engine, 2)
	_check(state.ships.has(81) and state.fleets.has(9), "Spawning must avoid ids created after set_state")
	_check((state.ships[80] as Ship).name == "Ship 80" and (state.fleets[8] as Fleet).name == "Fleet 8", "Existing ships and fleets must not be overwritten")

	state.set("next_ship_id", 200)
	state.set("next_fleet_id", 300)
	state.set("next_ship_construction_id", 400)
	engine.set_state(state)
	_check(state.to_dict().get("next_ship_id") == 200 and state.to_dict().get("next_fleet_id") == 300 and state.to_dict().get("next_ship_construction_id") == 400, "Counters must never move backwards")


func _test_movement_fuel() -> void:
	var state: WorldState = _world()
	var fleet: Fleet = _add_fleet(state, 1, ["TEST-scout", "TEST-colony"])
	var scout: Ship = state.ships[fleet.ship_ids[0]] as Ship
	var colony: Ship = state.ships[fleet.ship_ids[1]] as Ship
	var legacy_design: ShipDesign = ShipDesign.new(99, "Legacy")
	state.ship_designs[99] = legacy_design
	var legacy: Ship = Ship.new(99, "Legacy ship", 99)
	state.ships[99] = legacy
	var legacy_ids: Array[int] = [99]
	var legacy_fleet: Fleet = Fleet.new(99, "Legacy fleet", 0, legacy_ids)
	state.fleets[99] = legacy_fleet
	fleet.ship_ids.append(99)
	var engine: SimulationEngine = SimulationEngine.new(state)

	_check(_range(state, fleet) == 3, "Fleet range must be the weakest ship's range")
	_check(_range(state, legacy_fleet) == -1, "Fleet without fuel-using ships must return -1")
	_check(_range(state, Fleet.new(100, "Empty", 0)) == -1, "Empty fleet must return -1")

	var before: String = JSON.stringify(fleet.to_dict())
	var events: Array[SimEvent] = _move(engine, fleet.id, 4)
	var rejected: Array[SimEvent] = _events(events, "OrderRejected")
	_check(rejected.size() == 1, "Four hops must be rejected for a fleet containing a three-jump colony ship")
	if rejected.size() == 1:
		var reason: String = str(rejected[0].data.get("reason", ""))
		_check(reason.to_lower().contains("insufficient fuel") and reason.contains(colony.name), "Rejection must cite insufficient fuel and the limiting ship: %s" % reason)
		_check(int(rejected[0].data.get("ship_id", -1)) == colony.id, "Rejection must identify the limiting ship")
	_check(JSON.stringify(fleet.to_dict()) == before, "Rejected move must preserve fleet state")
	_check(_fuel(scout) == 40 and _fuel(colony) == 45, "Rejected move must not burn fuel")

	fleet.ship_ids.erase(99)
	events = _move(engine, fleet.id, 3)
	_check(_events(events, "FleetDeparted").size() == 1, "Exact fuel for the route must allow departure")
	_check(_fuel(scout) == 35 and _fuel(colony) == 30, "First hop departure must burn fuel")
	engine.step()
	_check(_fuel(scout) == 35 and _fuel(colony) == 30, "Fuel must not burn between departures")
	events = engine.step()
	_check(_events(events, "FleetPassedThrough").size() == 1 and _fuel(scout) == 30 and _fuel(colony) == 15, "Second hop must burn fuel on departure")
	_ticks(engine, 4)
	_check(not fleet.in_transit and fleet.system_id == 3, "Fleet must reach destination")
	_check(_fuel(scout) == 25 and _fuel(colony) == 0, "Each completed hop must consume one hop of fuel")
	_check(_range(state, fleet) == 0, "Empty colony ship leaves zero fleet range")

	events = _move(engine, legacy_fleet.id, 10)
	_check(_events(events, "OrderRejected").is_empty(), "Legacy zero-burn fleet must travel without fuel")
	_ticks(engine, 20)
	_check(legacy_fleet.system_id == 10 and not legacy_fleet.in_transit and _fuel(legacy) == 0, "Legacy fleet must arrive with unchanged fuel")

	var mixed: Fleet = _add_fleet(state, 2, ["TEST-scout", "TEST-scout"], 10)
	var weak: Ship = state.ships[mixed.ship_ids[1]] as Ship
	_set_fuel(weak, 5)
	_set_fuel(legacy, 3)
	mixed.ship_ids.insert(0, 99)
	legacy_fleet.ship_ids = []
	engine.set_state(state)
	events = _move(engine, mixed.id, 8)
	_check(_events(events, "OrderRejected").size() == 1, "A later ship in the fleet can limit the route")
	events = _move(engine, mixed.id, 9)
	_check(_events(events, "FleetDeparted").size() == 1 and _fuel(legacy) == 3 and _fuel(weak) == 0, "Mixed fleet legacy ships burn no fuel")


func _test_rerouting() -> void:
	var state: WorldState = _world(1, 11, 3)
	var fleet: Fleet = _add_fleet(state, 1, ["TEST-scout"])
	var scout: Ship = state.ships[fleet.ship_ids[0]] as Ship
	_set_fuel(scout, 15)
	var engine: SimulationEngine = SimulationEngine.new(state)
	_move(engine, 1, 2)
	_check(_fuel(scout) == 10 and fleet.in_transit, "Initial departure consumes 5 fuel")

	var before: String = JSON.stringify(fleet.to_dict())
	var events: Array[SimEvent] = _move(engine, 1, 4)
	_check(_events(events, "OrderRejected").size() == 1, "Reroute needing three more hops must fail with two hops of fuel")
	_check(JSON.stringify(fleet.to_dict()) == before and _fuel(scout) == 10, "Rejected reroute must preserve route and fuel")

	events = _move(engine, 1, 3)
	_check(_events(events, "FleetRedirected").size() == 1, "Reroute must count only hops after the current jump")
	_check(_fuel(scout) == 10, "Rerouting must not charge the current hop again")
	_ticks(engine, 8)
	_check(not fleet.in_transit and fleet.system_id == 3 and _fuel(scout) == 0, "Rerouted fleet must arrive with no fuel remaining")

	_set_fuel(scout, 10)
	_move(engine, 1, 5)
	_check(fleet.in_transit and _fuel(scout) == 5, "Return trip starts")
	_set_fuel(scout, 0)
	events = _move(engine, 1, 4)
	_check(_events(events, "FleetRedirected").size() == 1, "Stopping at the current jump's end needs no additional fuel")
	_ticks(engine, 4)
	_check(not fleet.in_transit and fleet.system_id == 4, "Fleet must stop at the end of its current jump")


func _test_refuelling() -> void:
	var economy: Script = load("res://sim/systems/economy_system.gd") as Script
	_check(int(economy.get_script_constant_map().get("REFUEL_PER_TICK", -1)) == 20, "REFUEL_PER_TICK must be 20")
	var state: WorldState = _world()
	var home: Planet = state.planets[1] as Planet
	home.stockpile["fuel"] = 40
	var fleet: Fleet = _add_fleet(state, 1, ["TEST-scout"])
	var scout: Ship = state.ships[fleet.ship_ids[0]] as Ship
	var remote: Planet = _add_planet(state, 2, 4, 0)
	remote.stockpile["fuel"] = 100
	var engine: SimulationEngine = SimulationEngine.new(state)

	_move(engine, 1, 4)
	var events: Array[SimEvent] = _ticks(engine, 7)
	_check(fleet.system_id == 4 and not fleet.in_transit and _fuel(scout) == 20, "Scout uses 20 fuel flying four hops")
	events = _ticks(engine, 2)
	_check(_fuel(scout) == 20 and remote.get_stockpile("fuel") == 100 and _events(events, "ShipRefueled").is_empty(), "Unowned planets must not refuel ships")

	events = _move(engine, 1, 8)
	_check(_events(events, "OrderRejected").is_empty(), "Scout can continue four more hops")
	# Return instead, using the same validated movement path.
	fleet.clear_route()
	fleet.system_id = 4
	_set_fuel(scout, 15)
	engine.set_state(state)
	events = _move(engine, 1, 8)
	_check(_events(events, "OrderRejected").size() == 1, "Low-fuel scout cannot make a four-hop trip")

	_set_fuel(scout, 20)
	events = _move(engine, 1, 0)
	events.append_array(_ticks(engine, 6))
	_check(fleet.in_transit and _events(events, "ShipRefueled").is_empty(), "Fleets in transit must not refuel")
	events = engine.step()
	_check(not fleet.in_transit and fleet.system_id == 0, "Scout must return home")
	var refuels: Array[SimEvent] = _events(events, "ShipRefueled")
	_check(_fuel(scout) == 20 and home.get_stockpile("fuel") == 20, "Returning empty scout refuels 20 units on its arrival tick; fuel=%d stock=%d" % [_fuel(scout), home.get_stockpile("fuel")])
	_check(refuels.size() == 1 and int(refuels[0].data.get("amount", 0)) == 20, "Refuelling must emit ShipRefueled with the amount")
	events = engine.step()
	_check(_fuel(scout) == 40 and home.get_stockpile("fuel") == 0, "Second tick fills the tank and deducts exact stock")
	_check(_events(events, "ShipRefueled").size() == 1, "Second transfer emits ShipRefueled")
	home.stockpile["fuel"] = 7
	events = engine.step()
	_check(_events(events, "ShipRefueled").is_empty() and home.get_stockpile("fuel") == 7, "Full ships do not take fuel")
	_set_fuel(scout, 30)
	engine.step()
	_check(_fuel(scout) == 37 and home.get_stockpile("fuel") == 0, "Partial stock transfers all available fuel")
	home.stockpile["fuel"] = 50
	engine.step()
	_check(_fuel(scout) == 40 and home.get_stockpile("fuel") == 47, "Refuelling must not exceed tank capacity")


func _test_refuel_order() -> void:
	var state: WorldState = _world(1, 3, 3)
	var home: Planet = state.planets[1] as Planet
	home.stockpile["fuel"] = 0
	var second: Fleet = _add_fleet(state, 2, ["TEST-scout"])
	var first: Fleet = _add_fleet(state, 1, ["TEST-scout", "TEST-hauler"])
	for key: Variant in state.ships:
		_set_fuel(state.ships[key] as Ship, 0)

	var high: Planet = _add_planet(state, 9, 0)
	high.stockpile["fuel"] = 100
	var low: Planet = _add_planet(state, 3, 0)
	low.stockpile["fuel"] = 25
	var unowned: Planet = _add_planet(state, 0, 0, 0)
	unowned.stockpile["fuel"] = 100
	var elsewhere: Planet = _add_planet(state, 2, 1)
	elsewhere.stockpile["fuel"] = 40

	var legacy_design: ShipDesign = ShipDesign.new(90, "Legacy")
	state.ship_designs[90] = legacy_design
	state.ships[90] = Ship.new(90, "Legacy", 90)
	var legacy_ids: Array[int] = [90]
	state.fleets[0] = Fleet.new(0, "Legacy fleet", 0, legacy_ids)

	var engine: SimulationEngine = SimulationEngine.new(state)
	var events: Array[SimEvent] = _events(engine.step(), "ShipRefueled")
	var a: Ship = state.ships[first.ship_ids[0]] as Ship
	var b: Ship = state.ships[first.ship_ids[1]] as Ship
	var c: Ship = state.ships[second.ship_ids[0]] as Ship
	_check(_fuel(a) == 20 and _fuel(b) == 20 and _fuel(c) == 20, "Each ship receives up to 20 fuel per tick")
	_check(low.get_stockpile("fuel") == 0 and high.get_stockpile("fuel") == 65, "Fuel comes from owned planets in ascending id order")
	_check(unowned.get_stockpile("fuel") == 100 and elsewhere.get_stockpile("fuel") == 40, "Other owners and other systems keep their fuel")
	_check(_fuel(state.ships[90] as Ship) == 0, "Legacy ships without tanks do not refuel")
	var order: Array[int] = []
	for ev: SimEvent in events:
		order.append(int(ev.data.get("fleet_id", -1)))
	_check(order == [1, 1, 1, 2], "Fleets refuel in ascending fleet id order: %s" % str(order))

	# A fleet departing from a fuelled system is in transit and must not refuel there.
	high.stockpile["fuel"] = 100
	_set_fuel(c, 20)
	var departure: Array[SimEvent] = _move(engine, second.id, 1)
	_check(second.in_transit and _fuel(c) == 15, "Departing fleet must not refuel in transit")
	for ev: SimEvent in _events(departure, "ShipRefueled"):
		_check(int(ev.data.get("fleet_id", -1)) != second.id, "In-transit fleet emitted a refuel event")
	events = _ticks(engine, 2)
	_check(second.system_id == 1 and _fuel(c) == 35 and elsewhere.get_stockpile("fuel") == 20, "Arriving fleet refuels at its destination")


func _deterministic_run() -> String:
	var state: WorldState = _world(42)
	var home: Planet = state.planets[1] as Planet
	home.stockpile["fuel"] = 30
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.call("enqueue_queue_ship", 0, 1, "TEST-scout")
	engine.call("enqueue_queue_ship", 0, 1, "TEST-hauler")
	engine.enqueue_move_fleet(10, 1, 2)
	engine.enqueue_move_fleet(11, 1, 10)
	engine.enqueue_move_fleet(15, 1, 0)
	_ticks(engine, 30)
	_check(state.ships.size() == 2, "Determinism run must build both ships")
	return JSON.stringify(state.to_dict())


func _test_determinism() -> void:
	_check(_deterministic_run() == _deterministic_run(), "Identical seeds and commands must produce identical states")


func _text(node: Node) -> String:
	var out: String = ""
	if node is Label:
		out += (node as Label).text + "\n"
	elif node is Button:
		out += (node as Button).text + "\n"
	for child: Node in node.get_children():
		out += _text(child)
	return out


func _test_ui() -> void:
	var state: WorldState = _world()
	var home: Planet = state.planets[1] as Planet
	var bare: Planet = _add_planet(state, 2, 0)
	var unowned: Planet = _add_planet(state, 3, 0, 0)
	_add_building(state, unowned, "shipyard")
	var fleet: Fleet = _add_fleet(state, 1, ["TEST-scout", "TEST-colony"])
	var legacy: ShipDesign = ShipDesign.new(99, "Legacy")
	state.ship_designs[99] = legacy
	state.ships[99] = Ship.new(99, "Legacy ship", 99)
	var legacy_ids: Array[int] = [99]
	state.fleets[99] = Fleet.new(99, "Legacy fleet", 0, legacy_ids)
	var engine: SimulationEngine = SimulationEngine.new(state)

	var view: PlanetView = PlanetView.new()
	view.bind_engine(engine)
	view.refresh(state, 1, true)
	var box: Control = view.find_child("ShipyardControls", true, false) as Control
	var selector: OptionButton = view.find_child("QueueShipSelector", true, false) as OptionButton
	var button: Button = view.find_child("BuildShipButton", true, false) as Button
	_check(box != null and selector != null and button != null, "PlanetView must provide shipyard controls")
	if box != null and selector != null and button != null:
		_check(box.visible and _text(box).contains("Shipyard Queue") and _text(box).contains("Queue Ship") and button.text == "Build Ship", "Owned shipyard must show queue and build controls")
		var offered: Dictionary = {}
		for index: int in selector.item_count:
			offered[str(selector.get_item_metadata(index))] = index
		_check(offered.size() == 4, "Queue Ship selector must list four classes")
		var definitions: Dictionary = ContentLoader.load_ship_classes()
		for class_id: String in CLASSES:
			_check(offered.has(class_id), "Selector missing %s" % class_id)
			if offered.has(class_id):
				var caption: String = selector.get_item_text(int(offered[class_id]))
				var def: Dictionary = definitions[class_id]
				var design: ShipDesign = _design(state, class_id)
				_check(caption.contains("%d jumps" % design.max_jumps()), "Selector must show range for %s" % class_id)
				var costs: Dictionary = def["build_cost"]
				for resource: Variant in costs:
					_check(caption.contains("%d %s" % [int(costs[resource]), str(resource)]), "Selector must show cost for %s" % class_id)
		if offered.has("TEST-hauler"):
			var selected: int = int(offered["TEST-hauler"])
			selector.select(selected)
			view.refresh(state, 1, true)
			_check(str(selector.get_item_metadata(selector.selected)) == "TEST-hauler", "Refresh must preserve selected ship class")
			button.pressed.emit()
			_check(state.command_queue.size() == 1 and state.command_queue[0].command_type == "QueueShip" and str(state.command_queue[0].payload.get("ship_class_id")) == "TEST-hauler", "Build Ship must enqueue QueueShip for the selected class")
			_check(_queue(home).is_empty() and home.get_stockpile("titanium") == 1000, "UI must only enqueue the ship order")
			engine.step()
			var before: String = JSON.stringify(state.to_dict())
			view.refresh(state, 1, false)
			_check(box.visible and _text(box).contains("TEST-hauler") and _text(box).contains("13/14"), "Shipyard queue must display progress")
			_check(JSON.stringify(state.to_dict()) == before, "Rendering shipyard controls must not mutate state")
		view.refresh(state, bare.id, true)
		_check(not box.visible, "Planet without a shipyard must hide shipyard controls")
		view.refresh(state, unowned.id, true)
		_check(not box.visible, "Unowned planet must hide shipyard controls")
		view.refresh(state, 1, true)
		view.refresh(state, 999, true)
		_check(not box.visible, "No selected planet must hide shipyard controls")
	view.free()

	var panel: FleetPanel = FleetPanel.new()
	_set_fuel(state.ships[fleet.ship_ids[0]] as Ship, 12)
	var visible: Array[int] = [0, 1, 2]
	panel.refresh(state, engine, visible, fleet.id, false)
	var text: String = _text(panel)
	_check(text.contains("Fuel 12/40") and text.contains("Fuel 45/45"), "FleetPanel must show each ship's current and maximum fuel")
	_check(text.contains("2 jumps"), "FleetPanel must show weakest-ship remaining range")
	panel.refresh(state, engine, visible, 99, false)
	_check(_text(panel).contains("No fuel required"), "FleetPanel must identify legacy fleets that need no fuel")
	panel.free()

	var log_panel: EventLogPanel = EventLogPanel.new()
	var log_state: WorldState = _world()
	var log_engine: SimulationEngine = SimulationEngine.new(log_state)
	_enqueue(log_engine, 1, "TEST-scout")
	_ticks(log_engine, 10)
	(log_state.planets[1] as Planet).stockpile["fuel"] = 10
	if log_state.ships.has(1):
		_set_fuel(log_state.ships[1] as Ship, 30)
	log_engine.step()
	log_panel.refresh(log_state)
	var entries: Array[String] = log_panel.get_displayed_entries()
	for event_type: String in ["ShipQueued", "ShipCompleted", "ShipRefueled"]:
		var found: bool = false
		for line: String in entries:
			if line.contains("] " + event_type + ":"):
				found = not line.contains("{")
		_check(found, "Event log must format %s readably" % event_type)
	var joined: String = "\n".join(entries)
	_check(joined.contains("TEST-scout") and joined.contains("10 fuel"), "Event log must describe the ship and transferred fuel")
	log_panel.free()


func _test_scale() -> void:
	var state: WorldState = NewGameSetup.create_default_game(7, 2000)
	_check(state.systems.size() == 2000, "Scale fixture must contain 2,000 systems")
	var home: Planet = _home(state)
	home.stockpile["titanium"] = 1000
	home.stockpile["tungsten"] = 1000
	home.stockpile["hull_parts"] = 100
	home.stockpile["fuel"] = 100
	_add_building(state, home, "solar_array")
	_add_building(state, home, "shipyard")

	var idle: Fleet = state.fleets[1] as Fleet
	var scout: Ship = state.ships[idle.ship_ids[0]] as Ship
	_set_fuel(scout, 0)
	var mover_design: ShipDesign = _design(state, "TEST-scout")
	var mover_ship: Ship = Ship.new(100, "Moving scout", mover_design.id, mover_design.max_hull)
	_set_fuel(mover_ship, 40)
	state.ships[100] = mover_ship
	var ids: Array[int] = [100]
	state.fleets[100] = Fleet.new(100, "Moving fleet", state.home_system_id, ids)

	var engine: SimulationEngine = SimulationEngine.new(state)
	var system: StarSystem = state.systems[state.home_system_id] as StarSystem
	var lane: Lane = state.lanes[system.lane_ids[0]] as Lane
	var neighbor: int = lane.other_system(system.id)
	lane.travel_ticks = 2000
	engine.clear_route_cache()

	var start: int = Time.get_ticks_msec()
	_enqueue(engine, home.id, "TEST-scout")
	engine.enqueue_move_fleet(0, 100, neighbor)
	for _i: int in 1000:
		engine.step()
	var elapsed: int = Time.get_ticks_msec() - start
	print("Shipyards and refuelling scale: 2,000 systems, 1,000 ticks: %d ms (budget 5000 ms)" % elapsed)
	_check(elapsed <= 5000, "Shipyards and refuelling scale check exceeded time budget")
	_check(_fuel(scout) == 40 and home.get_stockpile("fuel") == 60, "Scale run must refuel the idle scout")
	_check(state.ships.size() == 3, "Scale run must build one ship")
	var active: Dictionary = engine.get("_active_planet_ids") as Dictionary
	_check(active.size() == 1 and active.has(home.id), "Only the home planet should be active")
	var idle_ids: Variant = engine.get("_idle_fleet_ids")
	_check(idle_ids is Dictionary, "Engine must track idle fleets for refuelling")
	if idle_ids is Dictionary:
		var tracked: Dictionary = idle_ids
		_check(tracked.size() == 2 and tracked.has(1) and not tracked.has(100), "Idle tracking must exclude the moving fleet and include the new one")
	engine.set_state(WorldState.new())
	var cleared: Variant = engine.get("_idle_fleet_ids")
	_check(cleared is Dictionary and (cleared as Dictionary).is_empty(), "Switching state must clear idle fleet tracking")
