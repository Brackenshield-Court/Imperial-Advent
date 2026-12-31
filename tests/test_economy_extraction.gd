extends SceneTree
## Slice 5 acceptance tests: resources, buildings, extraction, energy, upkeep, scale, and UI.

const TEMP_CONTENT: String = "user://test_economy_extraction_content.json"
const TICK_BUDGET_MS: int = 2000

var failures: Array[String] = []
var _ui_pending: bool = false


func _initialize() -> void:
	if not _check_prerequisites():
		_finish()
		return
	_test_content()
	_test_planet_data()
	_test_placement()
	_test_extraction()
	_test_energy()
	_test_upkeep()
	_test_active_planet_order()
	_test_scale()
	_ui_pending = true


func _process(_delta: float) -> bool:
	if _ui_pending:
		_ui_pending = false
		_test_planet_view()
		_finish()
	return true


func _finish() -> void:
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _has_script_method(script: Script, method: String) -> bool:
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


func _check_prerequisites() -> bool:
	var loader: Script = load("res://sim/core/content_loader.gd") as Script
	for method: String in ["load_all_resources", "load_buildings"]:
		_check(_has_script_method(loader, method), "ContentLoader.%s is missing" % method)
	_check(ResourceLoader.exists("res://sim/systems/economy_system.gd"), "EconomySystem is missing")
	_check(ResourceLoader.exists("res://sim/data/building_instance.gd"), "BuildingInstance is missing")
	_check(FileAccess.file_exists("res://content/buildings.json"), "content/buildings.json is missing")
	return failures.is_empty()


func _write_temp(data: Dictionary) -> String:
	var file: FileAccess = FileAccess.open(TEMP_CONTENT, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	return TEMP_CONTENT


func _raw_content() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://content/resources.json")) as Dictionary


func _building_content() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://content/buildings.json")) as Dictionary


func _test_content() -> void:
	var loader: Script = load("res://sim/core/content_loader.gd") as Script
	var all: Array = loader.call("load_all_resources") as Array
	var ids: Array[String] = []
	for entry: Dictionary in all:
		ids.append(str(entry["id"]))
		_check(entry.has("name") and entry.get("unlocked_by", null) == "", "Resource must have name and empty unlocked_by")
	_check(
		ids.slice(0, 4) == ["titanium_ore", "tungsten_ore", "uranium_ore", "volatiles"],
		"Expected the four original raw resources first, got %s" % str(ids)
	)
	for refined_id: String in ["titanium", "tungsten", "uranium", "fuel"]:
		_check(ids.has(refined_id), "Missing original refined resource %s, got %s" % [refined_id, str(ids)])
	_check(ids.size() >= 8, "Expected at least eight resources, got %d" % ids.size())

	var raw: Array[Dictionary] = ContentLoader.load_resources()
	var raw_ids: Array[String] = []
	for entry: Dictionary in raw:
		raw_ids.append(str(entry["id"]))
	_check(raw_ids == ["titanium_ore", "tungsten_ore", "uranium_ore", "volatiles"], "load_resources() must return only raw deposits")

	var defs: Dictionary = loader.call("load_buildings") as Dictionary
	var expected: Dictionary = {
		"titanium_mine": ["planetary", ["rocky", "terran"], "titanium_ore", 2, 0, 1, {}, {"titanium": 20}, 12],
		"orbital_titanium_rig": ["orbital", ["asteroid_belt"], "titanium_ore", 2, 0, 1, {}, {"titanium": 25}, 14],
		"tungsten_mine": ["planetary", ["rocky", "terran"], "tungsten_ore", 2, 0, 2, {}, {"titanium": 25}, 14],
		"orbital_tungsten_rig": ["orbital", ["asteroid_belt"], "tungsten_ore", 2, 0, 2, {}, {"titanium": 30}, 16],
		"uranium_mine": ["planetary", ["rocky", "terran", "icy"], "uranium_ore", 1, 0, 2, {}, {"titanium": 30, "tungsten": 10}, 16],
		"volatiles_harvester": ["orbital", ["gas_giant", "icy"], "volatiles", 2, 0, 1, {}, {"titanium": 20}, 12],
		"solar_array": ["orbital", ["rocky", "terran", "icy", "gas_giant", "asteroid_belt"], "", 0, 6, 0, {}, {"titanium": 15}, 10],
		"fission_reactor": ["planetary", ["rocky", "terran", "icy"], "", 0, 20, 0, {"uranium": 1}, {"titanium": 30, "tungsten": 10}, 18],
	}
	_check(defs.size() >= 8, "Expected at least 8 buildings, got %d" % defs.size())
	var fields: Array[String] = [
		"slot_type", "allowed_planet_types", "extracts_resource", "base_output_per_tick",
		"energy_output", "energy_use", "upkeep", "build_cost", "build_ticks",
	]
	for id: String in expected:
		_check(defs.has(id), "Missing building definition %s" % id)
		if not defs.has(id):
			continue
		var def: Dictionary = defs[id]
		var values: Array = expected[id]
		_check(str(def.get("id", "")) == id and not str(def.get("name", "")).is_empty(), "Bad id or name for %s" % id)
		_check(def.get("unlocked_by", null) == "", "%s must have empty unlocked_by" % id)
		for i: int in fields.size():
			var field: String = fields[i]
			_check(def.has(field) and def[field] == values[i], "%s.%s expected %s, got %s" % [id, field, str(values[i]), str(def.get(field))])
			if values[i] is int:
				_check(def.get(field) is int, "%s.%s must be an integer" % [id, field])

	# Invalid content must be rejected as a whole.
	var data: Dictionary = _raw_content()
	(data["refined_resources"] as Array).append({"id": "titanium_ore", "name": "Duplicate", "unlocked_by": ""})
	_check((loader.call("load_all_resources", _write_temp(data)) as Array).is_empty(), "Duplicate resource across raw and refined must fail")
	data = _raw_content()
	((data["refined_resources"] as Array)[0] as Dictionary).erase("unlocked_by")
	_check((loader.call("load_all_resources", _write_temp(data)) as Array).is_empty(), "Refined resource missing a required key must fail")
	data = _raw_content()
	data.erase("refined_resources")
	_check((loader.call("load_all_resources", _write_temp(data)) as Array).is_empty(), "Missing refined_resources must fail")

	var bdata: Dictionary = _building_content()
	var blist: Array = bdata["buildings"]
	blist.append((blist[0] as Dictionary).duplicate(true))
	_check((loader.call("load_buildings", _write_temp(bdata)) as Dictionary).is_empty(), "Duplicate building id must fail")
	for bad: Array in [
		["slot_type", "underground"],
		["extracts_resource", "unknown_resource"],
		["energy_use", -1],
		["upkeep", {"unknown_resource": 1}],
		["build_cost", []],
	]:
		bdata = _building_content()
		((bdata["buildings"] as Array)[0] as Dictionary)[bad[0]] = bad[1]
		_check((loader.call("load_buildings", _write_temp(bdata)) as Dictionary).is_empty(), "Invalid building field %s must fail" % str(bad[0]))
	bdata = _building_content()
	((bdata["buildings"] as Array)[0] as Dictionary).erase("build_ticks")
	_check((loader.call("load_buildings", _write_temp(bdata)) as Dictionary).is_empty(), "Building missing a required key must fail")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONTENT))


func _add_planet(state: WorldState, id: int, p_type: String, deposits: Dictionary, owner: int = 1, p_size: int = 5) -> Planet:
	var planet: Planet = Planet.new(id, "Planet %d" % id, 1, id, p_type, p_size, deposits)
	planet.set("owner_id", owner)
	state.planets[id] = planet
	return planet


func _all_deposits(richness: int = 1) -> Dictionary:
	return {"titanium_ore": richness, "tungsten_ore": richness, "uranium_ore": richness, "volatiles": richness}


func _queue(engine: SimulationEngine, planet_id: int, building_id: String) -> void:
	engine.call("enqueue_place_building", engine.state.tick, planet_id, building_id)


func _place(engine: SimulationEngine, planet_id: int, building_id: String) -> Array[SimEvent]:
	_queue(engine, planet_id, building_id)
	return engine.step()


func _steps(engine: SimulationEngine, count: int) -> Array[SimEvent]:
	var out: Array[SimEvent] = []
	for _i: int in count:
		out.append_array(engine.step())
	return out


func _count(events: Array[SimEvent], event_type: String) -> int:
	var n: int = 0
	for ev: SimEvent in events:
		if ev.event_type == event_type:
			n += 1
	return n


func _buildings(planet: Planet) -> Array:
	return planet.get("buildings") as Array


func _stock(planet: Planet, resource_id: String) -> int:
	return int(planet.call("get_stockpile", resource_id))


func _building(planet: Planet, building_id: String) -> RefCounted:
	for b: RefCounted in _buildings(planet):
		if str(b.get("building_id")) == building_id:
			return b
	return null


func _assert_status(b: RefCounted, active: bool, reason: String, label: String) -> void:
	if b == null:
		failures.append("%s: building missing" % label)
		return
	_check(
		bool(b.get("active")) == active and str(b.get("stalled_reason")) == reason,
		"%s: expected active=%s reason='%s', got active=%s reason='%s'" % [label, str(active), reason, str(b.get("active")), str(b.get("stalled_reason"))]
	)


func _test_planet_data() -> void:
	for p_type: String in ["rocky", "icy", "gas_giant", "asteroid_belt"]:
		var p: Planet = Planet.new(1, "Test", 1, 1, p_type, 3)
		var d: Dictionary = p.to_dict()
		var planetary: int = 5 if p_type in ["rocky", "icy"] else 0
		_check(int(d.get("planetary_slots", -1)) == planetary, "Wrong default planetary slots for %s" % p_type)
		_check(int(d.get("orbital_slots", -1)) == 4, "Wrong default orbital slots for %s" % p_type)
		_check(int(d.get("owner_id", -1)) == 0, "Planet must default to unowned")
		_check(d.get("stockpile") == {}, "Planet stockpile must default to empty")
		_check(d.get("buildings") == [], "Planet buildings must default to empty")
		_check(int(d.get("energy_produced", -1)) == 0 and int(d.get("energy_consumed", -1)) == 0, "Energy must default to zero")
		for key: String in ["explored", "known"]:
			_check(not d.has(key), "Planet must not have discovery flag %s" % key)

	var planet_script: Script = load("res://sim/data/planet.gd") as Script
	var custom: Planet = planet_script.callv("new", [2, "Custom", 1, 1, "rocky", 3, {}, 0, 1]) as Planet
	_check(int(custom.get("planetary_slots")) == 0 and int(custom.get("orbital_slots")) == 1, "Explicit slot counts must override defaults")

	var planet: Planet = Planet.new(3, "Stock", 1, 1, "rocky", 3)
	_check(_stock(planet, "titanium") == 0, "Missing stock must read as zero")
	planet.call("add_stockpile", "uranium", 3)
	planet.call("add_stockpile", "fuel", 5)
	planet.call("add_stockpile", "uranium", 2)
	_check(_stock(planet, "uranium") == 5, "add_stockpile must accumulate")
	_check(not bool(planet.call("consume_stockpile", "uranium", 6)), "Consuming more than available must fail")
	_check(_stock(planet, "uranium") == 5, "Failed consumption must not change stock")
	_check(bool(planet.call("consume_stockpile", "uranium", 5)), "Consuming exact available amount must succeed")
	_check(_stock(planet, "uranium") == 0, "Exact consumption must leave zero")
	planet.call("add_stockpile", "titanium", 1)
	var keys: Array = (planet.to_dict()["stockpile"] as Dictionary).keys()
	_check(keys == ["fuel", "titanium", "uranium"], "Serialized stockpile keys must be sorted, got %s" % str(keys))

	# Galaxy generation can change a planet's type to guarantee home deposits.
	var converted: Planet = Planet.new(4, "Converted", 1, 1, "gas_giant", 2)
	converted.planet_type = "rocky"
	_check(int(converted.get("planetary_slots")) == 4, "Changed planet type must recompute default planetary slots")
	converted.planet_type = "asteroid_belt"
	_check(int(converted.get("planetary_slots")) == 0, "Changed planet type must recompute default planetary slots to zero")
	custom.planet_type = "gas_giant"
	_check(int(custom.get("orbital_slots")) == 1, "Changing planet type must preserve explicit slots")


func _reject(engine: SimulationEngine, planet_id: int, building_id: String, label: String) -> void:
	var before: Dictionary = engine.state.to_dict()
	before.erase("event_log")
	var active_before: Dictionary = (engine.get("_active_planet_ids") as Dictionary).duplicate()
	var events: Array[SimEvent] = _place(engine, planet_id, building_id)
	var rejected: Array[SimEvent] = []
	for ev: SimEvent in events:
		if ev.event_type == SimEvent.TYPE_ORDER_REJECTED:
			rejected.append(ev)
	_check(rejected.size() == 1, "%s: expected one OrderRejected" % label)
	if rejected.size() == 1:
		_check(not str(rejected[0].data.get("reason", "")).is_empty(), "%s: rejection needs a reason" % label)
	_check(_count(events, "BuildingPlaced") == 0, "%s: must not emit BuildingPlaced" % label)
	var after: Dictionary = engine.state.to_dict()
	_check(before["next_building_id"] == after["next_building_id"], "%s: rejected order consumed a building id" % label)
	_check(before["command_queue"] == after["command_queue"], "%s: rejected order remained queued" % label)
	for key: String in before["planets"]:
		var b: Dictionary = (before["planets"] as Dictionary)[key]
		var a: Dictionary = (after["planets"] as Dictionary)[key]
		_check((b["buildings"] as Array).size() == (a["buildings"] as Array).size(), "%s: rejected order added a building" % label)
	_check(active_before == engine.get("_active_planet_ids"), "%s: rejected order changed active planets" % label)


func _test_placement() -> void:
	var state: WorldState = WorldState.new(1)
	var unowned: Planet = _add_planet(state, 1, "rocky", _all_deposits(), 0)
	var other: Planet = _add_planet(state, 2, "rocky", _all_deposits(), 2)
	var rocky: Planet = _add_planet(state, 3, "rocky", _all_deposits(), 1, 1)
	var belt: Planet = _add_planet(state, 4, "asteroid_belt", _all_deposits(), 1, 1)
	var empty: Planet = _add_planet(state, 5, "rocky", {"titanium_ore": 0}, 1, 1)
	var engine: SimulationEngine = SimulationEngine.new(state)

	_check(int(state.to_dict().get("next_building_id", -1)) == 1, "next_building_id must start at 1")
	_reject(engine, 99, "solar_array", "Unknown planet")
	_reject(engine, 1, "solar_array", "Unowned planet")
	_reject(engine, 2, "solar_array", "Another owner's planet")
	_reject(engine, 3, "unknown_building", "Unknown building")
	_reject(engine, 3, "orbital_titanium_rig", "Disallowed planet type")
	_reject(engine, 5, "titanium_mine", "Zero deposit")
	_reject(engine, 5, "tungsten_mine", "Missing deposit")

	# GalaxyGenerator sets deposit compatibility; exercise each allowed extractor type.
	var matrix_state: WorldState = WorldState.new(2)
	var gas: Planet = _add_planet(matrix_state, 1, "gas_giant", _all_deposits())
	var icy: Planet = _add_planet(matrix_state, 2, "icy", _all_deposits())
	var matrix: SimulationEngine = SimulationEngine.new(matrix_state)
	_reject(matrix, 1, "titanium_mine", "Mine on gas giant")
	_queue(matrix, 1, "volatiles_harvester")
	_queue(matrix, 2, "volatiles_harvester")
	_queue(matrix, 2, "uranium_mine")
	_queue(matrix, 2, "fission_reactor")
	_check(_count(matrix.step(), "BuildingPlaced") == 4, "Allowed gas giant and icy buildings must be placed")
	_check(_buildings(gas).size() == 1 and _buildings(icy).size() == 3, "Matrix placements missing")

	# Rocky size 1: 3 planetary, 2 orbital. Two competing commands in one tick.
	_check(_count(_place(engine, 3, "solar_array"), "BuildingPlaced") == 1, "Solar placement failed")
	_queue(engine, 3, "solar_array")
	_queue(engine, 3, "solar_array")
	var competing: Array[SimEvent] = engine.step()
	_check(_count(competing, "BuildingPlaced") == 1 and _count(competing, "OrderRejected") == 1, "Orbital slot limit must apply within a tick")
	for _i: int in 3:
		_check(_count(_place(engine, 3, "titanium_mine"), "BuildingPlaced") == 1, "Full orbital slots must not block planetary slots")
	_reject(engine, 3, "titanium_mine", "Full planetary slots")
	_reject(engine, 3, "solar_array", "Full orbital slots")
	_check(int(rocky.call("used_slots", "planetary")) == 3, "Wrong used planetary slots")
	_check(int(rocky.call("used_slots", "orbital")) == 2, "Wrong used orbital slots")

	_check(_count(_place(engine, 4, "orbital_titanium_rig"), "BuildingPlaced") == 1, "Orbital titanium rig placement failed")
	_check(_count(_place(engine, 4, "orbital_tungsten_rig"), "BuildingPlaced") == 1, "Orbital tungsten rig placement failed")
	_reject(engine, 4, "solar_array", "Full asteroid belt orbit")

	var seen: Dictionary = {}
	for planet: Planet in [rocky, belt]:
		var serialized: Array = planet.to_dict()["buildings"]
		_check(serialized.size() == _buildings(planet).size(), "Buildings must be serialized")
		for item: Dictionary in serialized:
			for key: String in ["id", "building_id", "slot_type", "active", "stalled_reason"]:
				_check(item.has(key), "Serialized building missing %s" % key)
			var bid: int = int(item["id"])
			_check(not seen.has(bid), "Building instance ids must be unique")
			seen[bid] = true
	_check(int(state.get("next_building_id")) == seen.size() + 1, "next_building_id must follow placed buildings")
	_check(_buildings(unowned).is_empty() and _buildings(other).is_empty() and _buildings(empty).is_empty(), "Invalid targets gained buildings")
	_check(int(rocky.get("owner_id")) == 1, "Placement must not change ownership")

	var active: Dictionary = engine.get("_active_planet_ids")
	_check(active.has(3) and active.has(4) and active.size() == 2, "Placed buildings must register active planets")
	engine.set_state(matrix_state)
	active = engine.get("_active_planet_ids")
	_check(active.has(1) and active.has(2) and active.size() == 2, "set_state must rebuild active planets")
	engine.set_state(WorldState.new(3))
	_check((engine.get("_active_planet_ids") as Dictionary).is_empty(), "set_state must clear stale active planets")
	engine.set_state(state)
	_check((engine.get("_active_planet_ids") as Dictionary).size() == 2, "set_state must restore active planets")

	# Direct command factory and future scheduling.
	var future_state: WorldState = WorldState.new(4)
	var future_planet: Planet = _add_planet(future_state, 1, "rocky", _all_deposits())
	var future_engine: SimulationEngine = SimulationEngine.new(future_state)
	var command_script: Script = load("res://sim/core/command.gd") as Script
	var cmd: Command = command_script.call("place_building", 2, 0, 1, "solar_array") as Command
	future_engine.enqueue_command(cmd)
	_check(_steps(future_engine, 2).is_empty(), "Future PlaceBuilding must not run early")
	var due: Array[SimEvent] = future_engine.step()
	_check(_count(due, "BuildingPlaced") == 1 and _buildings(future_planet).size() == 1, "Future PlaceBuilding must run when due")


func _test_extraction() -> void:
	var state: WorldState = WorldState.new(5)
	var low: Planet = _add_planet(state, 1, "rocky", _all_deposits(1))
	var high: Planet = _add_planet(state, 2, "rocky", _all_deposits(5))
	var belt: Planet = _add_planet(state, 3, "asteroid_belt", _all_deposits(3))
	var gas: Planet = _add_planet(state, 4, "gas_giant", _all_deposits(4))
	var inactive: Planet = _add_planet(state, 5, "rocky", _all_deposits(5))
	var engine: SimulationEngine = SimulationEngine.new(state)
	for id: int in [1, 2]:
		_queue(engine, id, "solar_array")
		_queue(engine, id, "titanium_mine")
		_queue(engine, id, "tungsten_mine")
		_queue(engine, id, "uranium_mine")
	_queue(engine, 3, "solar_array")
	_queue(engine, 3, "orbital_titanium_rig")
	_queue(engine, 3, "orbital_tungsten_rig")
	_queue(engine, 4, "solar_array")
	_queue(engine, 4, "volatiles_harvester")
	engine.step()
	_steps(engine, 9)

	for pair: Array in [[low, 1], [high, 5]]:
		var p: Planet = pair[0]
		var r: int = pair[1]
		_check(_stock(p, "titanium_ore") == 2 * r * 10, "Titanium extraction must scale with richness %d" % r)
		_check(_stock(p, "tungsten_ore") == 2 * r * 10, "Tungsten extraction must scale with richness %d" % r)
		_check(_stock(p, "uranium_ore") == 1 * r * 10, "Uranium extraction must scale with richness %d" % r)
		_check(int(p.get("energy_produced")) == 6 and int(p.get("energy_consumed")) == 5, "Wrong energy balance")
		_check(p.deposits == _all_deposits(r), "Extraction must not deplete deposits")
	_check(_stock(belt, "titanium_ore") == 60 and _stock(belt, "tungsten_ore") == 60, "Orbital extraction must scale with richness")
	_check(_stock(gas, "volatiles") == 80, "Volatiles extraction must scale with richness")
	_check((inactive.get("stockpile") as Dictionary).is_empty(), "Inactive planet must not extract")
	_check(_stock(low, "titanium") == 0, "Extraction must add raw ore, not refined metal")

	var snapshots: Array[String] = []
	var types: Dictionary = {}
	for p_seed: int in range(1, 13):
		var sandbox: WorldState = NewGameSetup.create_sandbox(p_seed, 5)
		var generated_seed: WorldState = WorldState.new(p_seed)
		GalaxyGenerator.generate(generated_seed, 5)
		var home: StarSystem = sandbox.systems[sandbox.home_system_id]
		var expected_id: int = _expected_home_id(generated_seed)
		var expected_home: Planet = sandbox.planets[expected_id]
		_check(
			expected_home.planet_type in ["rocky", "icy"] and expected_home.size >= 2
			and expected_home.planetary_slots == expected_home.size + 2
			and expected_home.orbital_slots == expected_home.size + 1,
			"Seed %d: starter home planet must have viable type, size, and slots" % p_seed
		)
		var owned: int = 0
		for key: Variant in sandbox.planets:
			if int((sandbox.planets[key] as Planet).get("owner_id")) == 1:
				owned += 1
		_check(owned == 1 and int(expected_home.get("owner_id")) == 1, "Seed %d: wrong starter home planet" % p_seed)
		_check(expected_home.get("stockpile") == {"titanium": 100, "tungsten": 80, "uranium": 10, "fuel": 80}, "Wrong starter stockpile")
		var extractor: String = "titanium_mine" if expected_home.planet_type in ["rocky", "icy"] else "orbital_titanium_rig"
		types[expected_home.planet_type] = true
		_check(
			_buildings(expected_home).size() == 2 and _building(expected_home, "solar_array") != null and _building(expected_home, extractor) != null,
			"Seed %d: wrong starter buildings" % p_seed
		)
		_check(sandbox.tick == 0 and sandbox.command_queue.is_empty() and sandbox.event_log.is_empty(), "Sandbox must start at tick 0 with empty logs")
		var starter: SimulationEngine = SimulationEngine.new(sandbox)
		starter.step()
		var gain: int = 2 * int(expected_home.deposits.get("titanium_ore", 0))
		_check(gain > 0 and _stock(expected_home, "titanium_ore") == gain, "Seed %d: starter extraction must run on tick 1" % p_seed)
		_steps(starter, 30)
		_check(_stock(expected_home, "titanium_ore") == gain * 31, "Starter stockpile must grow every tick")
		if p_seed == 1:
			snapshots.append(JSON.stringify(sandbox.to_dict()))
	var again: WorldState = NewGameSetup.create_sandbox(1, 5)
	_steps(SimulationEngine.new(again), 31)
	_check(snapshots.size() == 1 and snapshots[0] == JSON.stringify(again.to_dict()), "Economy must be deterministic for the same seed")

	var generated: WorldState = WorldState.new(1)
	GalaxyGenerator.generate(generated, 30)
	var sandbox30: WorldState = NewGameSetup.create_sandbox(1, 30)
	var same: bool = generated.planets.size() == sandbox30.planets.size() and generated.rng.state == sandbox30.rng.state
	for key: Variant in generated.planets:
		var g: Planet = generated.planets[key]
		var s: Planet = sandbox30.planets.get(key) as Planet
		if s == null:
			same = false
			break
		if s.id == _expected_home_id(generated):
			# Starter setup may adjust only the chosen home planet.
			same = same and s.owner_id == 1 and s.planet_type in ["rocky", "icy"] and s.size >= 2
			same = same and s.size == maxi(g.size, 2)
			for resource: Variant in g.deposits:
				same = same and s.deposits.get(resource) == g.deposits[resource]
			var added: int = s.deposits.size() - g.deposits.size()
			if int(g.deposits.get("titanium_ore", 0)) > 0:
				same = same and added == 0
			else:
				same = same and added == 1 and int(s.deposits.get("titanium_ore", 0)) == 1
		else:
			same = same and g.planet_type == s.planet_type and g.size == s.size and g.deposits == s.deposits
		var expected_slots: int = g.size + 3 if g.planet_type == "terran" else (g.size + 2 if g.planet_type in ["rocky", "icy"] else 0)
		_check(int(g.get("planetary_slots")) == expected_slots, "Generated planet has slots inconsistent with its final type")
		_check(int(g.get("owner_id")) == 0 and _buildings(g).is_empty(), "Galaxy generation itself must not create an economy")
	_check(same, "Starter economy must preserve generated geography outside the home planet and preserve RNG")


func _test_energy() -> void:
	var state: WorldState = WorldState.new(6)
	var p: Planet = _add_planet(state, 1, "rocky", _all_deposits(2))
	var engine: SimulationEngine = SimulationEngine.new(state)

	var first: Array[SimEvent] = _place(engine, 1, "titanium_mine")
	var mine: RefCounted = _building(p, "titanium_mine")
	_check(_count(first, "BuildingStalled") == 1, "Unpowered extractor must stall once")
	_assert_status(mine, false, "insufficient_energy", "No power")
	_check(_stock(p, "titanium_ore") == 0, "Unpowered extractor produced resources")
	var repeated: Array[SimEvent] = _steps(engine, 3)
	_check(_count(repeated, "BuildingStalled") == 0 and _count(repeated, "BuildingResumed") == 0, "Unchanged stall must not repeat events")
	_check(_stock(p, "titanium_ore") == 0, "Unpowered extractor must keep producing zero")

	var resumed: Array[SimEvent] = _place(engine, 1, "solar_array")
	_check(_count(resumed, "BuildingResumed") == 1, "Adding solar must resume the extractor")
	_assert_status(mine, true, "", "Powered")
	_check(_stock(p, "titanium_ore") == 4, "Resumed extractor must produce immediately")

	# 1 + 1 + 2 + 2 = 6: exact balance is sufficient.
	_queue(engine, 1, "titanium_mine")
	_queue(engine, 1, "tungsten_mine")
	_queue(engine, 1, "tungsten_mine")
	engine.step()
	_check(int(p.get("energy_produced")) == 6 and int(p.get("energy_consumed")) == 6, "Expected balanced energy")
	_check(_stock(p, "titanium_ore") == 12 and _stock(p, "tungsten_ore") == 8, "Exact energy balance must allow extraction")

	var deficit: Array[SimEvent] = _place(engine, 1, "uranium_mine")
	_check(_count(deficit, "BuildingStalled") == 5, "Deficit must stall every energy-consuming extractor")
	for b: RefCounted in _buildings(p):
		if str(b.get("building_id")) == "solar_array":
			_assert_status(b, true, "", "Power producer during brownout")
		else:
			_assert_status(b, false, "insufficient_energy", "Brownout")
	_check(int(p.get("energy_produced")) == 6 and int(p.get("energy_consumed")) == 8, "Brownout must record total energy demand")
	var before: Dictionary = (p.get("stockpile") as Dictionary).duplicate()
	var still: Array[SimEvent] = _steps(engine, 3)
	_check(p.get("stockpile") == before, "Brownout must stop all extraction")
	_check(still.is_empty(), "Persistent brownout must not repeat events")

	var restored: Array[SimEvent] = _place(engine, 1, "solar_array")
	_check(_count(restored, "BuildingResumed") == 5, "Restoring power must resume every extractor")
	_check(_stock(p, "titanium_ore") == int(before["titanium_ore"]) + 8, "Extraction must restart after power returns")
	_check(_count(engine.step(), "BuildingResumed") == 0, "Recovery must emit only once")


func _test_upkeep() -> void:
	var state: WorldState = WorldState.new(7)
	var p: Planet = _add_planet(state, 1, "rocky", _all_deposits(1), 1, 1)
	p.call("add_stockpile", "uranium", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	_queue(engine, 1, "fission_reactor")
	_queue(engine, 1, "titanium_mine")
	engine.step()
	var reactor: RefCounted = _building(p, "fission_reactor")
	var mine: RefCounted = _building(p, "titanium_mine")

	# Upkeep occurs after each full day of 24 elapsed ticks.
	_steps(engine, 22)
	_check(state.tick == 23 and _stock(p, "uranium") == 1, "No upkeep before the first full day")
	engine.step()
	_check(state.tick == 24 and _stock(p, "uranium") == 0, "First daily upkeep must consume 1 uranium")
	_assert_status(reactor, true, "", "Paid reactor")

	var quiet: Array[SimEvent] = _steps(engine, 23)
	_check(state.tick == 47 and quiet.is_empty(), "No upkeep events between daily checks")
	_assert_status(reactor, true, "", "Reactor before second day")

	var ore_before: int = _stock(p, "titanium_ore")
	var stalled: Array[SimEvent] = engine.step()
	_check(state.tick == 48, "Expected second daily check")
	_assert_status(reactor, false, "missing_upkeep", "Unpaid reactor")
	_assert_status(mine, false, "insufficient_energy", "Mine dependent on unpaid reactor")
	_check(_count(stalled, "BuildingStalled") == 2, "Missing upkeep and resulting brownout must each emit a stall")
	_check(_stock(p, "uranium") == 0, "Upkeep must not make stock negative")
	_check(int(p.get("energy_produced")) == 0, "Unpaid reactor must produce no energy")
	_check(_stock(p, "titanium_ore") == ore_before, "Extraction must stop when reactor stalls")

	var persistent: Array[SimEvent] = _steps(engine, 3)
	_check(persistent.is_empty(), "Persistent missing upkeep must not repeat events")

	p.call("add_stockpile", "uranium", 1)
	var recovered: Array[SimEvent] = engine.step()
	_check(_stock(p, "uranium") == 0, "Retry must pay upkeep when resources return")
	_assert_status(reactor, true, "", "Recovered reactor")
	_assert_status(mine, true, "", "Recovered mine")
	_check(_count(recovered, "BuildingResumed") == 2, "Reactor and mine must emit recovery events")
	_check(_stock(p, "titanium_ore") == ore_before + 2, "Extraction must resume with the reactor")

	# Two reactors compete for one unit in building order; payment is not partial.
	var shared_state: WorldState = WorldState.new(8)
	var shared: Planet = _add_planet(shared_state, 1, "icy", {}, 1, 1)
	shared.call("add_stockpile", "uranium_ore", 10)
	var shared_engine: SimulationEngine = SimulationEngine.new(shared_state)
	_queue(shared_engine, 1, "fission_reactor")
	_queue(shared_engine, 1, "fission_reactor")
	_steps(shared_engine, 23)
	shared.call("add_stockpile", "uranium", 1)
	shared_engine.step()
	var list: Array = _buildings(shared)
	if list.size() == 2:
		_assert_status(list[0] as RefCounted, true, "", "First shared reactor")
		_assert_status(list[1] as RefCounted, false, "missing_upkeep", "Second shared reactor")
	else:
		failures.append("Shared reactor setup failed")
	_check(_stock(shared, "uranium_ore") == 10 and _stock(shared, "uranium") == 0, "Reactors must consume refined uranium only")


func _test_active_planet_order() -> void:
	var state: WorldState = WorldState.new(9)
	_add_planet(state, 30, "rocky", _all_deposits())
	_add_planet(state, 10, "rocky", _all_deposits())
	_add_planet(state, 20, "rocky", _all_deposits())
	var engine: SimulationEngine = SimulationEngine.new(state)
	for id: int in [30, 20, 10]:
		_queue(engine, id, "titanium_mine")
	engine.step()

	# Force another transition on all planets to observe economy event order.
	for id: int in [30, 20, 10]:
		_queue(engine, id, "solar_array")
	var events: Array[SimEvent] = engine.step()
	var order: Array[int] = []
	for ev: SimEvent in events:
		if ev.event_type == "BuildingResumed":
			order.append(int(ev.data.get("planet_id", -1)))
	_check(order == [10, 20, 30], "Economy events must follow sorted planet ids, got %s" % str(order))

	var source: String = FileAccess.get_file_as_string("res://sim/systems/economy_system.gd")
	_check(not source.contains("planets.values()") and not source.contains("planets.keys()"), "EconomySystem must not enumerate all planets")


func _test_scale() -> void:
	var state: WorldState = NewGameSetup.create_sandbox(7, 2000)
	_check(state.systems.size() == 2000, "Scale test needs 2,000 systems")
	var home: Planet = _home_planet(state)
	var second: Planet = null
	var ids: Array = state.planets.keys()
	ids.sort()
	for id: Variant in ids:
		var candidate: Planet = state.planets[id]
		if candidate != home and candidate.planet_type == "rocky" and int(candidate.deposits.get("titanium_ore", 0)) > 0:
			second = candidate
			break
	if home == null or second == null:
		failures.append("Scale test could not find two planets")
		return
	second.set("owner_id", 1)
	var engine: SimulationEngine = SimulationEngine.new(state)
	_queue(engine, second.id, "solar_array")
	_queue(engine, second.id, "titanium_mine")
	engine.step()
	_check((engine.get("_active_planet_ids") as Dictionary).size() == 2, "Scale test must have exactly two active planets")

	var home_before: int = _stock(home, "titanium_ore")
	var second_before: int = _stock(second, "titanium_ore")
	var start: int = Time.get_ticks_msec()
	for _i: int in 1000:
		engine.step()
	var elapsed: int = Time.get_ticks_msec() - start
	print("Economy scale: %d systems, %d planets, 2 active, 1000 ticks: %d ms (budget %d)" % [
		state.systems.size(), state.planets.size(), elapsed, TICK_BUDGET_MS,
	])
	_check(elapsed <= TICK_BUDGET_MS, "Economy scale test exceeded tick budget: %d ms" % elapsed)
	_check(_stock(home, "titanium_ore") - home_before == 2000 * int(home.deposits["titanium_ore"]), "Scale test home extraction mismatch")
	_check(_stock(second, "titanium_ore") - second_before == 2000 * int(second.deposits["titanium_ore"]), "Scale test second planet extraction mismatch")

	# Removing economy work from the active set must stop it, even if buildings remain.
	var active: Dictionary = engine.get("_active_planet_ids")
	active.erase(second.id)
	var second_stopped: int = _stock(second, "titanium_ore")
	engine.step()
	_check(_stock(second, "titanium_ore") == second_stopped, "Economy must process only planets in the active set")


func _expected_home_id(generated: WorldState) -> int:
	var home: StarSystem = generated.systems[generated.home_system_id]
	var rocky: Array[int] = []
	var icy: Array[int] = []
	var largest: Planet = null
	for pid: int in home.planet_ids:
		var p: Planet = generated.planets[pid]
		if p.planet_type not in ["rocky", "icy"]:
			continue
		if largest == null or p.size > largest.size:
			largest = p
		if p.size >= 2:
			if p.planet_type == "rocky":
				if int(p.deposits.get("titanium_ore", 0)) > 0:
					return p.id
				rocky.append(p.id)
			else:
				icy.append(p.id)
	if not rocky.is_empty():
		return rocky[0]
	if not icy.is_empty():
		return icy[0]
	if largest != null:
		return largest.id
	return home.planet_ids[0]


func _home_planet(state: WorldState) -> Planet:
	if not state.systems.has(state.home_system_id):
		return null
	var home_system: StarSystem = state.systems[state.home_system_id]
	for pid: int in home_system.planet_ids:
		var planet: Planet = state.planets[pid]
		if int(planet.get("owner_id")) == 1:
			return planet
	return null


func _labels(node: Node) -> String:
	var lines: Array[String] = []
	_collect_labels(node, lines)
	return "\n".join(lines)


func _collect_labels(node: Node, lines: Array[String]) -> void:
	if node is Label:
		lines.append((node as Label).text)
	for child: Node in node.get_children():
		_collect_labels(child, lines)


func _test_planet_view() -> void:
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	var main: Control = packed.instantiate() as Control
	root.add_child(main)
	var state: WorldState = main.get("state") as WorldState
	var home: Planet = _home_planet(state)
	if home == null:
		failures.append("UI test: no owned home planet")
		root.remove_child(main)
		main.free()
		return
	main.call("open_planet", home.id)
	for _i: int in 3:
		main.call("step_single_tick")
	var view: Control = main.get("planet_view") as Control
	var text: String = _labels(view)
	var amount: int = _stock(home, "titanium_ore")
	var extractor: RefCounted = _building(home, "titanium_mine") as RefCounted
	var extractor_name: String = "Titanium Mine" if str(extractor.get("building_id")) == "titanium_mine" else "Orbital Titanium Rig"
	var extractor_slot: String = str(extractor.get("slot_type"))
	var rate: int = 2 * int(home.deposits["titanium_ore"])
	_check(amount > 0 and text.contains("titanium_ore: %d" % amount), "PlanetView must show extracted stock, got: %s" % text)
	_check(text.contains("Owner: Owned"), "PlanetView must show ownership")
	_check(
		text.contains("Planetary: %d/%d | Orbital: %d/%d" % [
			int(home.call("used_slots", "planetary")), int(home.get("planetary_slots")),
			int(home.call("used_slots", "orbital")), int(home.get("orbital_slots")),
		]),
		"PlanetView must show used and total slots"
	)
	_check(text.contains("Energy: 12 / 1") and not text.contains("[BROWNOUT]"), "PlanetView must show balanced energy")
	_check(text.contains("Solar Array [orbital] — Active"), "PlanetView must show active solar array")
	_check(
		text.contains("%s [%s] — Active (+%d titanium_ore/tick)" % [extractor_name, extractor_slot, rate]),
		"PlanetView must show extractor output, got: %s" % text
	)
	_check(not text.contains("coming in Slices"), "PlanetView must replace the old placeholder")
	var stock_text: String = text.get_slice("Stockpile", 1).get_slice("Buildings", 0)
	var fuel_pos: int = stock_text.find("fuel: 80")
	var titanium_pos: int = stock_text.find("titanium: 100")
	var ore_pos: int = stock_text.find("titanium_ore:")
	_check(fuel_pos >= 0 and fuel_pos < titanium_pos and titanium_pos < ore_pos, "PlanetView stockpile must be sorted")

	var engine: SimulationEngine = main.get("engine") as SimulationEngine
	# Overload the home planet by adding consumers through commands.
	# Expand fixture capacity so the display check can create a brownout.
	home.set("planetary_slots", 20)
	home.set("orbital_slots", 10)
	_create_brownout(engine, home)
	main.call("open_planet", home.id)
	text = _labels(view)
	_check(text.contains("[BROWNOUT]"), "PlanetView must show brownout")
	_check(text.contains("Stalled (insufficient_energy)"), "PlanetView must show stalled buildings")

	var log_panel: Control = main.get("event_log_panel") as Control
	var entries: Array = log_panel.call("get_displayed_entries") as Array
	var log_text: String = "\n".join(PackedStringArray(entries))
	_check(log_text.contains("BuildingPlaced") and log_text.contains("BuildingStalled"), "Event log must include placement and stall events")

	var events: Array[SimEvent] = [
		SimEvent.new(1, "BuildingPlaced", {"planet_id": home.id, "building_id": "solar_array", "building_instance_id": 1}),
		SimEvent.new(2, "BuildingStalled", {"planet_id": home.id, "building_id": "solar_array", "building_instance_id": 1, "reason": "missing_upkeep"}),
		SimEvent.new(3, "BuildingResumed", {"planet_id": home.id, "building_id": "solar_array", "building_instance_id": 1}),
	]
	var original_log: Array[SimEvent] = state.event_log
	state.event_log = events
	log_panel.call("refresh", state)
	entries = log_panel.call("get_displayed_entries") as Array
	_check(entries.size() == 3, "Event log must display three building events")
	for entry: Variant in entries:
		var line: String = str(entry)
		_check(line.contains(home.name) and line.contains("Solar Array") and not line.contains("{"), "Building event must be formatted readably: %s" % line)
	if entries.size() == 3:
		_check(str(entries[1]).contains("missing_upkeep"), "Stall event must show its reason")
	state.event_log = original_log

	view.call("refresh", state, home.id, false)
	_check(str(view.call("get_deposits_text")).contains("Unsurveyed"), "Hidden deposits must remain hidden")

	var empty_planet: Planet = _add_planet(state, 999999, "rocky", {}, 0, 1)
	view.call("refresh", state, empty_planet.id, true)
	text = _labels(view)
	_check(text.contains("Owner: Unowned") and text.contains("Empty"), "PlanetView must show unowned planet and empty stockpile")
	view.call("refresh", state, -1, true)
	text = _labels(view)
	_check(not text.contains("Owner:") and not text.contains("titanium_ore:"), "PlanetView must clear economy data when no planet is selected")

	root.remove_child(main)
	main.free()


func _create_brownout(engine: SimulationEngine, home: Planet) -> void:
	# The default terran homeworld starts with 11 free energy, so use enough consumers to brown it out.
	var building_id: String = "titanium_mine" if home.planet_type in ["rocky", "terran"] else "orbital_titanium_rig"
	if home.planet_type == "icy":
		building_id = "fuel_synthesizer"
	for _i: int in 14:
		_queue(engine, home.id, building_id)
	engine.step()
