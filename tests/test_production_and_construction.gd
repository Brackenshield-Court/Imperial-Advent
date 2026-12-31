extends SceneTree
## Slice 6 acceptance tests: recipes, construction, production chains, stalls, and UI.

const TEMP_CONTENT: String = "user://test_production_and_construction_content.json"

var failures: Array[String] = []
var _ui_pending: bool = false


func _initialize() -> void:
	if not _check_prerequisites():
		_finish()
		return
	_test_content()
	_test_construction()
	_test_construction_rejections()
	_test_two_step_chain()
	_test_missing_inputs()
	_test_brownout()
	_test_set_recipe()
	_test_other_recipes_and_upkeep()
	_test_active_order()
	_ui_pending = true


func _process(_delta: float) -> bool:
	if _ui_pending:
		_ui_pending = false
		_test_planet_view()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONTENT))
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
	_check(_has_script_method(loader, "load_recipes"), "ContentLoader.load_recipes is missing")
	var engine_script: Script = load("res://sim/core/simulation_engine.gd") as Script
	for method: String in ["enqueue_queue_building", "enqueue_set_building_recipe"]:
		_check(_has_script_method(engine_script, method), "SimulationEngine.%s is missing" % method)
	_check(FileAccess.file_exists("res://sim/data/construction_item.gd"), "ConstructionItem is missing")
	_check(FileAccess.file_exists("res://content/recipes.json"), "content/recipes.json is missing")
	return failures.is_empty()


func _write_temp(data: Dictionary) -> String:
	var file: FileAccess = FileAccess.open(TEMP_CONTENT, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	return TEMP_CONTENT


func _recipe() -> Dictionary:
	return {
		"id": "custom_recipe",
		"name": "Custom Recipe",
		"building_id": "component_factory",
		"inputs": {"titanium": 1, "tungsten": 3},
		"outputs": {"hull_parts": 2, "fuel": 1},
		"ticks": 3,
		"unlocked_by": "",
	}


func _load_temp(loader: Script, data: Dictionary) -> Dictionary:
	return loader.call("load_recipes", _write_temp(data)) as Dictionary


func _add_planet(
	state: WorldState,
	id: int,
	p_type: String = "rocky",
	owner: int = 1,
	planetary: int = 10,
	orbital: int = 10
) -> Planet:
	var p: Planet = Planet.new(
		id, "Planet %d" % id, 1, id, p_type, 5,
		{"titanium_ore": 1, "tungsten_ore": 1, "uranium_ore": 1, "volatiles": 1},
		planetary, orbital
	)
	p.owner_id = owner
	state.planets[id] = p
	return p


func _add(state: WorldState, p: Planet, building_id: String) -> BuildingInstance:
	var defs: Dictionary = ContentLoader.load_buildings()
	return EconomySystem.create_building(state, p, defs[building_id] as Dictionary)


func _events(events: Array[SimEvent], event_type: String) -> Array[SimEvent]:
	var out: Array[SimEvent] = []
	for ev: SimEvent in events:
		if ev.event_type == event_type:
			out.append(ev)
	return out


func _count(events: Array[SimEvent], event_type: String) -> int:
	return _events(events, event_type).size()


func _steps(engine: SimulationEngine, count: int) -> Array[SimEvent]:
	var out: Array[SimEvent] = []
	for _i: int in count:
		out.append_array(engine.step())
	return out


func _queue(engine: SimulationEngine, planet_id: int, building_id: String) -> void:
	engine.call("enqueue_queue_building", engine.state.tick, planet_id, building_id)


func _set_recipe(engine: SimulationEngine, planet_id: int, instance_id: int, recipe_id: String) -> Array[SimEvent]:
	engine.call("enqueue_set_building_recipe", engine.state.tick, planet_id, instance_id, recipe_id)
	return engine.step()


func _find(p: Planet, building_id: String) -> BuildingInstance:
	for b: BuildingInstance in p.buildings:
		if b.building_id == building_id:
			return b
	return null


func _reason_count(events: Array[SimEvent], event_type: String, instance_id: int, reason: String) -> int:
	var n: int = 0
	for ev: SimEvent in events:
		if ev.event_type == event_type and int(ev.data.get("building_instance_id", -1)) == instance_id:
			if str(ev.data.get("reason", "")) == reason:
				n += 1
	return n


func _status(b: BuildingInstance, active: bool, reason: String, label: String) -> void:
	_check(
		b.active == active and b.stalled_reason == reason,
		"%s: expected active=%s reason='%s', got active=%s reason='%s'" % [label, str(active), reason, str(b.active), b.stalled_reason]
	)


func _test_content() -> void:
	var loader: Script = load("res://sim/core/content_loader.gd") as Script
	var recipes: Dictionary = loader.call("load_recipes") as Dictionary
	var expected: Dictionary = {
		"refine_titanium": ["ore_refinery", {"titanium_ore": 4}, {"titanium": 2}, 2],
		"refine_tungsten": ["ore_refinery", {"tungsten_ore": 4}, {"tungsten": 2}, 2],
		"refine_uranium": ["ore_refinery", {"uranium_ore": 4}, {"uranium": 1}, 4],
		"refine_fuel": ["fuel_synthesizer", {"volatiles": 4}, {"fuel": 4}, 2],
		"fabricate_hull_parts": ["component_factory", {"titanium": 4, "tungsten": 2}, {"hull_parts": 1}, 4],
	}
	_check(recipes.size() == 5, "Expected 5 recipes, got %d" % recipes.size())
	for id: String in expected:
		_check(recipes.has(id), "Missing recipe %s" % id)
		if not recipes.has(id):
			continue
		var r: Dictionary = recipes[id]
		var e: Array = expected[id]
		_check(r.get("id") == id and not str(r.get("name", "")).is_empty(), "Bad recipe identity for %s" % id)
		_check(r.get("building_id") == e[0] and r.get("inputs") == e[1] and r.get("outputs") == e[2], "Bad recipe definition for %s" % id)
		_check(r.get("ticks") is int and int(r.get("ticks", 0)) == int(e[3]), "Bad ticks for %s" % id)
		_check(r.get("unlocked_by") == "", "Recipe unlocked_by must be empty for %s" % id)
		for field: String in ["inputs", "outputs"]:
			var amounts: Dictionary = r.get(field, {})
			for key: Variant in amounts:
				_check(amounts[key] is int, "%s.%s amounts must be integers" % [id, field])

	var custom: Dictionary = _load_temp(loader, {"recipes": [_recipe()]})
	_check(custom.has("custom_recipe"), "A custom multi-input, multi-output recipe must load")
	if custom.has("custom_recipe"):
		var c: Dictionary = custom["custom_recipe"]
		_check((c["outputs"] as Dictionary).size() == 2, "Multiple outputs must be preserved")

	_check(_load_temp(loader, {}).is_empty(), "Missing recipes array must fail")
	_check((loader.call("load_recipes", "user://missing_slice6_recipes.json") as Dictionary).is_empty(), "Missing recipe file must fail")
	_check(_load_temp(loader, {"recipes": {}}).is_empty(), "Non-array recipes must fail")
	_check(_load_temp(loader, {"recipes": [42]}).is_empty(), "Non-object recipe must fail")
	_check(_load_temp(loader, {"recipes": [_recipe(), _recipe()]}).is_empty(), "Duplicate recipe ids must fail")

	var second: Dictionary = _recipe()
	second["id"] = "valid_second"
	for key: String in ["id", "name", "building_id", "inputs", "outputs", "ticks", "unlocked_by"]:
		var missing: Dictionary = _recipe()
		missing.erase(key)
		_check(_load_temp(loader, {"recipes": [second, missing]}).is_empty(), "Recipe missing %s must reject the whole file" % key)

	var bad_values: Array = [
		["id", ""], ["id", 3],
		["name", ""], ["name", 3],
		["building_id", ""], ["building_id", "unknown_building"], ["building_id", 3],
		["inputs", []], ["inputs", {"unknown_resource": 1}],
		["outputs", "hull_parts"], ["outputs", {"unknown_resource": 1}], ["outputs", {}],
		["ticks", 0], ["ticks", -1], ["ticks", 1.5], ["ticks", "2"], ["ticks", true], ["ticks", null],
		["unlocked_by", 3], ["unlocked_by", null],
	]
	for field: String in ["inputs", "outputs"]:
		for amount: Variant in [0, -1, 1.5, "2", true, null]:
			bad_values.append([field, {"titanium": amount}])
	for bad: Array in bad_values:
		var r: Dictionary = _recipe()
		r[bad[0]] = bad[1]
		_check(_load_temp(loader, {"recipes": [second, r]}).is_empty(), "Malformed recipe must fail: %s" % str(bad))

	var fuel_refining: Dictionary = _recipe()
	fuel_refining["building_id"] = "ore_refinery"
	fuel_refining["inputs"] = {"titanium_ore": 4, "fuel": 1}
	_check(_load_temp(loader, {"recipes": [fuel_refining]}).is_empty(), "Refining must not consume fuel")

	var hull_found: bool = false
	for resource: Dictionary in ContentLoader.load_all_resources():
		if str(resource["id"]) == "hull_parts":
			hull_found = resource.get("name") == "Hull Parts" and resource.get("unlocked_by") == ""
	_check(hull_found, "hull_parts must be a refined resource")
	for resource: Dictionary in ContentLoader.load_resources():
		_check(str(resource["id"]) != "hull_parts", "hull_parts must not be a raw deposit")

	var defs: Dictionary = ContentLoader.load_buildings()
	var expected_buildings: Dictionary = {
		"ore_refinery": ["Ore Refinery", "planetary", ["rocky", "terran", "icy"], 3, {"titanium": 30}, 12, "refine_titanium"],
		"fuel_synthesizer": ["Fuel Synthesizer", "orbital", ["rocky", "terran", "icy", "gas_giant", "asteroid_belt"], 2, {"titanium": 25}, 12, "refine_fuel"],
		"component_factory": ["Component Factory", "planetary", ["rocky", "terran", "icy"], 4, {"titanium": 40, "tungsten": 15}, 16, "fabricate_hull_parts"],
	}
	for id: String in expected_buildings:
		_check(defs.has(id), "Missing production building %s" % id)
		if not defs.has(id):
			continue
		var def: Dictionary = defs[id]
		var e: Array = expected_buildings[id]
		var fields: Array[String] = ["name", "slot_type", "allowed_planet_types", "energy_use", "build_cost", "build_ticks", "default_recipe_id"]
		for i: int in fields.size():
			_check(def.get(fields[i]) == e[i], "%s.%s expected %s, got %s" % [id, fields[i], str(e[i]), str(def.get(fields[i]))])
		_check(def.get("extracts_resource") == "" and int(def.get("base_output_per_tick", -1)) == 0, "%s must not extract" % id)
		_check(int(def.get("energy_output", -1)) == 0 and def.get("upkeep") == {} and def.get("unlocked_by") == "", "%s has unexpected energy, upkeep, or unlock" % id)
	_check((defs["solar_array"] as Dictionary).get("default_recipe_id") == "", "default_recipe_id must default to empty")

	var building_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://content/buildings.json")) as Dictionary
	((building_data["buildings"] as Array)[0] as Dictionary)["default_recipe_id"] = 5
	_check((loader.call("load_buildings", _write_temp(building_data)) as Dictionary).is_empty(), "Non-string default_recipe_id must fail")

	var fresh: Dictionary = BuildingInstance.new().to_dict()
	_check(fresh.get("recipe_id") == "" and fresh.get("production_progress") == 0 and fresh.get("inputs_reserved") == false, "Building production fields need compatible defaults")
	_check(WorldState.new().to_dict().get("next_construction_id") == 1, "next_construction_id must start at 1")


func _test_construction() -> void:
	var state: WorldState = WorldState.new(1)
	var p: Planet = _add_planet(state, 1, "rocky", 1, 2, 1)
	p.stockpile = {"titanium": 200, "tungsten": 20}
	var engine: SimulationEngine = SimulationEngine.new(state)
	_check((engine.get("_active_planet_ids") as Dictionary).is_empty(), "Empty planet must start inactive")

	_queue(engine, 1, "ore_refinery")
	_queue(engine, 1, "component_factory")
	_queue(engine, 1, "titanium_mine")
	_queue(engine, 1, "fuel_synthesizer")
	_queue(engine, 1, "solar_array")
	var events: Array[SimEvent] = engine.step()
	_check(_count(events, "ConstructionQueued") == 3, "Expected three queued constructions")
	_check(_count(events, "OrderRejected") == 2, "Over-slot planetary and orbital construction must be rejected")
	_check(p.get_stockpile("titanium") == 200 - 30 - 40 - 25, "Construction must deduct only accepted costs")
	_check(p.get_stockpile("tungsten") == 5, "Construction must deduct every cost resource")
	_check(p.buildings.is_empty(), "Queued buildings must not appear immediately")
	_check(p.used_slots("planetary") == 2 and p.used_slots("orbital") == 1, "Queued construction must reserve slots immediately")
	_check((engine.get("_active_planet_ids") as Dictionary).has(1), "Construction-only planet must be active")

	var queue: Array = p.get("construction_queue") as Array
	if queue.size() != 3:
		_check(false, "Expected three construction items, got %d" % queue.size())
		return
	var first: RefCounted = queue[0] as RefCounted
	var first_data: Dictionary = first.call("to_dict") as Dictionary
	_check(first_data == {"id": 1, "building_id": "ore_refinery", "slot_type": "planetary", "ticks_remaining": 11, "total_ticks": 12}, "Unexpected construction item: %s" % str(first_data))
	_check(int((queue[1] as RefCounted).get("id")) == 2 and int((queue[2] as RefCounted).get("id")) == 3, "Construction ids must be sequential")
	_check(int((queue[1] as RefCounted).get("ticks_remaining")) == 16, "Only the front construction item advances")
	_check((p.to_dict().get("construction_queue", []) as Array).size() == 3, "Planet must serialize its construction queue")
	_check(state.to_dict().get("next_construction_id") == 4, "World must serialize next construction id")

	engine.set_state(state)
	_check((engine.get("_active_planet_ids") as Dictionary).has(1), "set_state must restore construction-only active planets")
	engine.enqueue_place_building(state.tick, 1, "solar_array")
	_check(_count(engine.step(), "OrderRejected") == 1, "PlaceBuilding must respect reserved slots")

	events = _steps(engine, 9)
	_check(_count(events, "ConstructionCompleted") == 0 and p.buildings.is_empty(), "Refinery completed before 12 ticks")
	events = engine.step()
	_check(_count(events, "ConstructionCompleted") == 1, "Refinery must complete after 12 ticks, state tick %d" % state.tick)
	var refinery: BuildingInstance = _find(p, "ore_refinery")
	_check(refinery != null, "Completed refinery missing")
	if refinery != null:
		_check(refinery.get("recipe_id") == "refine_titanium", "Completed building must use default recipe")
		_check(refinery.slot_type == "planetary", "Completed building must keep its slot type")
	_check(p.used_slots("planetary") == 2 and p.used_slots("orbital") == 1, "Completion must transfer the reserved slot without doubling it")
	_check(queue.size() == 2, "Completed item must leave the queue")

	events = _steps(engine, 16)
	_check(_count(events, "ConstructionCompleted") == 1 and _find(p, "component_factory") != null, "Second item must complete after 16 further ticks")
	events = _steps(engine, 12)
	_check(_count(events, "ConstructionCompleted") == 1 and _find(p, "fuel_synthesizer") != null, "Third item must complete")
	_check(queue.is_empty(), "Queue must be empty after all items complete")


func _assert_queue_rejected(engine: SimulationEngine, planet_id: int, building_id: String, label: String) -> void:
	var before: Dictionary = {}
	for key: Variant in engine.state.planets:
		var p: Planet = engine.state.planets[key] as Planet
		before[key] = {
			"stock": p.stockpile.duplicate(true),
			"queue": (p.to_dict().get("construction_queue", []) as Array).size(),
		}
	var next_id: int = int(engine.state.get("next_construction_id"))
	var active: Dictionary = (engine.get("_active_planet_ids") as Dictionary).duplicate()
	_queue(engine, planet_id, building_id)
	var events: Array[SimEvent] = engine.step()
	var rejected: Array[SimEvent] = _events(events, "OrderRejected")
	_check(rejected.size() == 1, "%s: expected OrderRejected" % label)
	if not rejected.is_empty():
		_check(not str(rejected[0].data.get("reason", "")).is_empty(), "%s: rejection needs a reason" % label)
	_check(_count(events, "ConstructionQueued") == 0, "%s: rejected construction was queued" % label)
	_check(int(engine.state.get("next_construction_id")) == next_id, "%s: rejected construction consumed an id" % label)
	_check(active == engine.get("_active_planet_ids"), "%s: rejected construction changed active planets" % label)
	for key: Variant in engine.state.planets:
		var p: Planet = engine.state.planets[key] as Planet
		var b: Dictionary = before[key]
		_check(p.stockpile == b["stock"], "%s: rejected construction changed stock" % label)
		_check((p.to_dict().get("construction_queue", []) as Array).size() == int(b["queue"]), "%s: rejected construction changed queue" % label)


func _test_construction_rejections() -> void:
	var state: WorldState = WorldState.new(2)
	var p: Planet = _add_planet(state, 1)
	var unowned: Planet = _add_planet(state, 2, "rocky", 0)
	var other: Planet = _add_planet(state, 3, "rocky", 2)
	var gas: Planet = _add_planet(state, 4, "gas_giant")
	var rich: Planet = _add_planet(state, 5)
	for planet: Planet in [unowned, other, gas, rich]:
		planet.stockpile = {"titanium": 100, "tungsten": 100}
	p.stockpile = {"titanium": 100, "tungsten": 14}
	var engine: SimulationEngine = SimulationEngine.new(state)

	_assert_queue_rejected(engine, 1, "component_factory", "Insufficient second resource")
	_assert_queue_rejected(engine, 99, "solar_array", "Unknown planet")
	_assert_queue_rejected(engine, 1, "unknown_building", "Unknown building")
	_assert_queue_rejected(engine, 2, "solar_array", "Unowned planet")
	_assert_queue_rejected(engine, 3, "solar_array", "Another owner's planet")
	_assert_queue_rejected(engine, 4, "ore_refinery", "Disallowed planet type")
	p.deposits["tungsten_ore"] = 0
	_assert_queue_rejected(engine, 1, "tungsten_mine", "Missing deposit")
	rich.stockpile = {}
	_assert_queue_rejected(engine, 5, "solar_array", "Empty stockpile")

	engine.enqueue_command(Command.new(state.tick, 0, "QueueBuilding", {"planet_id": 1}))
	_check(_count(engine.step(), "OrderRejected") == 1, "Malformed QueueBuilding must be rejected")

	engine.call("enqueue_queue_building", state.tick + 2, 4, "fuel_synthesizer")
	_check(_count(engine.step(), "ConstructionQueued") == 0, "Future construction must wait")
	_check(_count(_steps(engine, 2), "ConstructionQueued") == 1, "Future construction must run when due")


func _test_two_step_chain() -> void:
	var state: WorldState = WorldState.new(3)
	var p: Planet = _add_planet(state, 1)
	_add(state, p, "solar_array")
	_add(state, p, "solar_array")
	# Factory first, so later-stage production timing is independent of building order.
	var refinery: BuildingInstance = _add(state, p, "ore_refinery")
	var factory: BuildingInstance = _add(state, p, "component_factory")
	_add(state, p, "titanium_mine")
	_add(state, p, "tungsten_mine")
	p.stockpile = {"fuel": 7}
	var engine: SimulationEngine = SimulationEngine.new(state)

	# First two titanium cycles need enough ore; refund-free chain starts from zero ore.
	var events: Array[SimEvent] = _steps(engine, 6)
	_check(p.get_stockpile("titanium") >= 4, "Titanium mine and refinery must produce refined titanium")
	_check(p.energy_consumed == 10, "Production buildings must add their energy demand, got %d" % p.energy_consumed)
	events.append_array(_set_recipe(engine, 1, refinery.id, "refine_tungsten"))
	_check(_count(events, "RecipeChanged") == 1, "Chain must switch refinery to tungsten")
	events.append_array(_steps(engine, 12))
	_check(p.get_stockpile("hull_parts") >= 1, "Two-step chain must produce hull parts from raw ore, stock: %s" % str(p.stockpile))
	_check(p.get_stockpile("fuel") == 7, "Refining and fabrication must never consume fuel")
	_check(factory.get("recipe_id") == "fabricate_hull_parts", "Factory must keep its default recipe")

	# Exact accounting for each cycle.
	var exact_state: WorldState = WorldState.new(4)
	var e: Planet = _add_planet(exact_state, 1)
	_add(exact_state, e, "solar_array")
	_add(exact_state, e, "solar_array")
	var er: BuildingInstance = _add(exact_state, e, "ore_refinery")
	var ef: BuildingInstance = _add(exact_state, e, "component_factory")
	e.stockpile = {"titanium_ore": 8}
	var exact: SimulationEngine = SimulationEngine.new(exact_state)
	_steps(exact, 4)
	_check(e.get_stockpile("titanium_ore") == 0, "Two refining cycles consume 8 titanium ore")
	# The factory may already hold the refined inputs.
	if bool(ef.get("inputs_reserved")):
		_check(e.get_stockpile("titanium") == 0, "Factory reserves all four titanium")
	else:
		_check(e.get_stockpile("titanium") == 4, "Two refining cycles produce four titanium")
	e.stockpile["tungsten_ore"] = 4
	_set_recipe(exact, 1, er.id, "refine_tungsten")
	_steps(exact, 6)
	_check(e.get_stockpile("hull_parts") == 1, "Exact chain must produce one hull part, stock: %s" % str(e.stockpile))
	_check(e.get_stockpile("titanium") == 0 and e.get_stockpile("tungsten") == 0, "Factory must consume 4 titanium and 2 tungsten")


func _test_missing_inputs() -> void:
	var state: WorldState = WorldState.new(5)
	var p: Planet = _add_planet(state, 1)
	_add(state, p, "solar_array")
	var factory: BuildingInstance = _add(state, p, "component_factory")
	p.stockpile = {"titanium": 4, "tungsten": 1, "fuel": 3}
	var engine: SimulationEngine = SimulationEngine.new(state)

	var events: Array[SimEvent] = engine.step()
	_status(factory, false, "missing_inputs", "Partial inputs")
	_check(_reason_count(events, "BuildingStalled", factory.id, "missing_inputs") == 1, "Missing inputs must emit one stall")
	_check(p.get_stockpile("titanium") == 4 and p.get_stockpile("tungsten") == 1, "Missing inputs must not deduct partial inputs")
	_check(not bool(factory.get("inputs_reserved")) and int(factory.get("production_progress")) == 0, "Stalled factory must not start a cycle")
	events = _steps(engine, 3)
	_check(_count(events, "BuildingStalled") == 0 and _count(events, "BuildingResumed") == 0, "Persistent missing inputs must not repeat events")

	p.add_stockpile("tungsten", 1)
	p.add_stockpile("titanium", 4)
	events = engine.step()
	_status(factory, true, "", "Inputs arrived")
	_check(_reason_count(events, "BuildingResumed", factory.id, "missing_inputs") == 1, "Arriving inputs must emit BuildingResumed")
	_check(p.get_stockpile("titanium") == 4 and p.get_stockpile("tungsten") == 0, "Starting a cycle reserves inputs once")
	_check(bool(factory.get("inputs_reserved")) and int(factory.get("production_progress")) == 1, "First production tick must make progress")

	_steps(engine, 2)
	_check(p.get_stockpile("hull_parts") == 0, "Factory must not finish before 4 ticks")
	engine.step()
	_check(p.get_stockpile("hull_parts") == 1, "Factory must finish on the 4th tick")
	_check(not bool(factory.get("inputs_reserved")) and int(factory.get("production_progress")) == 0, "Completed cycle must reset")
	events = engine.step()
	_status(factory, false, "missing_inputs", "Next cycle without inputs")
	_check(_reason_count(events, "BuildingStalled", factory.id, "missing_inputs") == 1, "A new shortage must emit a new stall")
	_check(p.get_stockpile("titanium") == 4, "Remaining titanium must not be partially consumed")


func _test_brownout() -> void:
	var state: WorldState = WorldState.new(6)
	var p: Planet = _add_planet(state, 1)
	_add(state, p, "solar_array")
	var refinery: BuildingInstance = _add(state, p, "ore_refinery")
	p.stockpile = {"titanium_ore": 12, "fuel": 5}
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.step()
	_check(p.get_stockpile("titanium_ore") == 8, "Refinery must reserve 4 ore")
	_check(bool(refinery.get("inputs_reserved")) and int(refinery.get("production_progress")) == 1, "Refinery should be mid-cycle")

	var extra: BuildingInstance = _add(state, p, "component_factory")
	var events: Array[SimEvent] = engine.step()
	_status(refinery, false, "insufficient_energy", "Brownout")
	_check(_reason_count(events, "BuildingStalled", refinery.id, "insufficient_energy") == 1, "Brownout must emit a stall")
	events = _steps(engine, 3)
	_check(_count(events, "BuildingStalled") == 0, "Persistent brownout must not repeat stalls")
	_check(bool(refinery.get("inputs_reserved")) and int(refinery.get("production_progress")) == 1, "Brownout must preserve reserved inputs and progress")
	_check(p.get_stockpile("titanium_ore") == 8 and p.get_stockpile("titanium") == 0, "Brownout must neither consume nor produce")
	var saved: Dictionary = refinery.to_dict()
	_check(saved.get("recipe_id") == "refine_titanium" and saved.get("production_progress") == 1 and saved.get("inputs_reserved") == true, "Mid-cycle production must be serialized")

	p.buildings.erase(extra)
	events = engine.step()
	_status(refinery, true, "", "Power restored")
	_check(_reason_count(events, "BuildingResumed", refinery.id, "insufficient_energy") == 1, "Restoring power must emit BuildingResumed")
	_check(p.get_stockpile("titanium") == 2 and p.get_stockpile("titanium_ore") == 8, "Restored cycle must finish without charging inputs again")
	_check(p.get_stockpile("fuel") == 5, "Brownout recovery must not consume fuel")

	# An unpowered building must not reserve inputs for a new cycle.
	var cold_state: WorldState = WorldState.new(7)
	var cold: Planet = _add_planet(cold_state, 1)
	var cold_refinery: BuildingInstance = _add(cold_state, cold, "ore_refinery")
	cold.stockpile = {"titanium_ore": 4}
	var cold_engine: SimulationEngine = SimulationEngine.new(cold_state)
	cold_engine.step()
	_status(cold_refinery, false, "insufficient_energy", "Unpowered start")
	_check(cold.get_stockpile("titanium_ore") == 4 and not bool(cold_refinery.get("inputs_reserved")), "Unpowered building reserved inputs")


func _test_set_recipe() -> void:
	var state: WorldState = WorldState.new(8)
	var p: Planet = _add_planet(state, 1)
	var unowned: Planet = _add_planet(state, 2, "rocky", 0)
	_add(state, p, "solar_array")
	var refinery: BuildingInstance = _add(state, p, "ore_refinery")
	var solar: BuildingInstance = _find(p, "solar_array")
	var foreign: BuildingInstance = _add(state, unowned, "ore_refinery")
	p.stockpile = {"tungsten_ore": 8}
	unowned.stockpile = {}
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.step()
	_status(refinery, false, "missing_inputs", "No titanium ore")

	for bad: Array in [
		[1, refinery.id, "fabricate_hull_parts"],
		[1, refinery.id, "unknown_recipe"],
		[1, 999, "refine_tungsten"],
		[99, refinery.id, "refine_tungsten"],
		[2, foreign.id, "refine_tungsten"],
		[1, solar.id, "refine_tungsten"],
		[1, refinery.id, ""],
	]:
		var rejected: Array[SimEvent] = _set_recipe(engine, int(bad[0]), int(bad[1]), str(bad[2]))
		_check(_count(rejected, "OrderRejected") == 1 and _count(rejected, "RecipeChanged") == 0, "Invalid recipe change must fail: %s" % str(bad))
		_check(refinery.get("recipe_id") == "refine_titanium", "Rejected change altered the recipe")
		_status(refinery, false, "missing_inputs", "Rejected change keeps status")

	var events: Array[SimEvent] = _set_recipe(engine, 1, refinery.id, "refine_tungsten")
	var changed: Array[SimEvent] = _events(events, "RecipeChanged")
	_check(changed.size() == 1, "Valid recipe change must emit RecipeChanged")
	if changed.size() == 1:
		_check(changed[0].data.get("recipe_id") == "refine_tungsten" and changed[0].data.get("previous_recipe_id") == "refine_titanium", "RecipeChanged must identify old and new recipes")
	_check(refinery.get("recipe_id") == "refine_tungsten", "Refinery must switch to tungsten")
	_status(refinery, true, "", "Switched recipe")
	_check(int(refinery.get("production_progress")) == 1 and bool(refinery.get("inputs_reserved")), "New recipe must start a cycle")
	_check(p.get_stockpile("tungsten_ore") == 4, "New recipe must reserve tungsten ore")

	p.add_stockpile("uranium_ore", 4)
	events = _set_recipe(engine, 1, refinery.id, "refine_uranium")
	_check(_count(events, "RecipeChanged") == 1, "Mid-cycle switch must succeed")
	_check(int(refinery.get("production_progress")) == 1 and bool(refinery.get("inputs_reserved")), "Mid-cycle switch must reset progress and start the new recipe")
	_check(p.get_stockpile("uranium_ore") == 0 and p.get_stockpile("tungsten") == 0, "Mid-cycle switch must abandon the old cycle")
	_steps(engine, 3)
	_check(p.get_stockpile("uranium") == 1, "Uranium refining takes four ticks")

	# Switching during a brownout must preserve the energy stall.
	var dark_state: WorldState = WorldState.new(9)
	var dark: Planet = _add_planet(dark_state, 1)
	var dark_refinery: BuildingInstance = _add(dark_state, dark, "ore_refinery")
	var dark_engine: SimulationEngine = SimulationEngine.new(dark_state)
	dark_engine.step()
	dark.stockpile = {}
	_set_recipe(dark_engine, 1, dark_refinery.id, "refine_tungsten")
	_status(dark_refinery, false, "insufficient_energy", "Switch during brownout")

	# Clearing a missing-input stall is visible even if the new recipe then waits for other reasons.
	engine.enqueue_command(Command.new(state.tick, 0, "SetBuildingRecipe", {"planet_id": 1, "recipe_id": "refine_titanium"}))
	_check(_count(engine.step(), "OrderRejected") == 1, "Malformed SetBuildingRecipe must be rejected")


func _test_other_recipes_and_upkeep() -> void:
	var state: WorldState = WorldState.new(10)
	var p: Planet = _add_planet(state, 1, "gas_giant")
	_add(state, p, "solar_array")
	_add(state, p, "fuel_synthesizer")
	p.stockpile = {"volatiles": 4}
	var engine: SimulationEngine = SimulationEngine.new(state)
	engine.step()
	_check(p.get_stockpile("fuel") == 0 and p.get_stockpile("volatiles") == 0, "Fuel synthesis starts by reserving volatiles")
	engine.step()
	_check(p.get_stockpile("fuel") == 4, "Fuel synthesizer must produce 4 fuel")

	var up: WorldState = WorldState.new(11)
	var u: Planet = _add_planet(up, 1)
	_add(up, u, "solar_array")
	var refinery: BuildingInstance = _add(up, u, "ore_refinery")
	u.stockpile = {"titanium_ore": 8}
	var up_engine: SimulationEngine = SimulationEngine.new(up)
	up_engine.step()
	var economy: EconomySystem = up_engine.get("_economy") as EconomySystem
	var defs: Dictionary = economy.get_building_defs().duplicate(true)
	(defs["ore_refinery"] as Dictionary)["upkeep"] = {"uranium": 1}
	economy.set("_building_defs", defs)
	up.tick = 23
	up_engine.step()
	_status(refinery, false, "missing_upkeep", "Unpaid production upkeep")
	up_engine.step()
	_check(bool(refinery.get("inputs_reserved")) and int(refinery.get("production_progress")) == 1, "Missing upkeep must preserve production")
	_check(u.get_stockpile("titanium") == 0 and u.get_stockpile("titanium_ore") == 4, "Missing upkeep must pause production")
	u.add_stockpile("uranium", 1)
	up_engine.step()
	_status(refinery, true, "", "Upkeep paid")
	_check(u.get_stockpile("titanium") == 2, "Production must resume after upkeep")


func _test_active_order() -> void:
	var state: WorldState = WorldState.new(12)
	for id: int in [30, 10, 20, 40]:
		var p: Planet = _add_planet(state, id)
		p.stockpile = {"titanium": 100}
	var engine: SimulationEngine = SimulationEngine.new(state)
	for id: int in [30, 10, 20]:
		_queue(engine, id, "solar_array")
	engine.step()
	engine.set_state(state)
	var active: Dictionary = engine.get("_active_planet_ids")
	_check(active.size() == 3 and not active.has(40), "Only construction planets must be active")
	# This planet has a queue but is absent from the active set, so it must not advance.
	active.erase(20)
	var events: Array[SimEvent] = _steps(engine, 9)
	var order: Array[int] = []
	for ev: SimEvent in _events(events, "ConstructionCompleted"):
		order.append(int(ev.data.get("planet_id", -1)))
	_check(order == [10, 30], "Construction must visit only active planets in sorted order, got %s" % str(order))
	var skipped: Planet = state.planets[20] as Planet
	_check(skipped.buildings.is_empty(), "Inactive planet construction advanced")


func _labels(node: Node, lines: Array[String]) -> void:
	if not (node is CanvasItem) or (node as CanvasItem).visible:
		if node is Label:
			lines.append((node as Label).text)
		for child: Node in node.get_children():
			_labels(child, lines)


func _text(node: Node) -> String:
	var lines: Array[String] = []
	_labels(node, lines)
	return "\n".join(lines)


func _find_recipe_option(selector: OptionButton, value: String) -> int:
	for i: int in selector.item_count:
		if str(selector.get_item_metadata(i)) == value:
			return i
	return -1


func _select(selector: OptionButton, index: int) -> void:
	selector.select(index)
	selector.item_selected.emit(index)


func _test_planet_view() -> void:
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	var main: Control = packed.instantiate() as Control
	root.add_child(main)
	var state: WorldState = main.get("state") as WorldState
	var p: Planet = _add_planet(state, 900001, "rocky")
	var unowned: Planet = _add_planet(state, 900002, "rocky", 0)
	p.stockpile = {"titanium": 100, "tungsten": 20, "tungsten_ore": 8}
	_add(state, p, "solar_array")
	main.call("open_planet", p.id)
	var view: Control = main.get("planet_view") as Control
	var selector: OptionButton = view.find_child("QueueBuildingSelector", true, false) as OptionButton
	var build: Button = view.find_child("BuildButton", true, false) as Button
	if selector == null or build == null:
		_check(false, "PlanetView must provide construction selector and Build button")
		root.remove_child(main)
		main.free()
		return

	var index: int = _find_recipe_option(selector, "ore_refinery")
	_check(index >= 0, "Construction selector must offer Ore Refinery")
	_check(_find_recipe_option(selector, "orbital_titanium_rig") == -1, "Construction selector must hide buildings for other planet types")
	if index >= 0:
		var label: String = selector.get_item_text(index)
		_check(label.contains("30") and label.contains("titanium") and label.contains("planetary"), "Construction option must show cost and slot type: %s" % label)
		selector.select(index)
	var pending: int = state.command_queue.size()
	build.pressed.emit()
	_check(state.command_queue.size() == pending + 1, "Build must enqueue a command")
	if state.command_queue.size() == pending + 1:
		_check(state.command_queue[-1].command_type == "QueueBuilding", "Build must enqueue QueueBuilding")
	_check(p.get_stockpile("titanium") == 100, "UI must not deduct resources directly")
	_check(_find_recipe_option(selector, "ore_refinery") == selector.selected, "Selection must persist across refresh")

	main.call("step_single_tick")
	var text: String = _text(view)
	_check(text.contains("Construction Queue"), "PlanetView must show Construction Queue")
	_check(text.contains("Ore Refinery") and text.contains("11"), "PlanetView must show queued building and remaining time: %s" % text)

	for _i: int in 11:
		main.call("step_single_tick")
	var refinery: BuildingInstance = _find(p, "ore_refinery")
	_check(refinery != null, "UI-built refinery must complete")
	if refinery != null:
		var recipe_selector: OptionButton = view.find_child("RecipeSelector_%d" % refinery.id, true, false) as OptionButton
		_check(recipe_selector != null, "Production building must have a recipe selector")
		text = _text(view)
		_check(text.contains("refine_titanium"), "PlanetView must display the current recipe")
		if recipe_selector != null:
			_check(recipe_selector.item_count == 3, "Recipe selector must list only compatible recipes")
			var tungsten: int = _find_recipe_option(recipe_selector, "refine_tungsten")
			_check(tungsten >= 0 and _find_recipe_option(recipe_selector, "fabricate_hull_parts") == -1, "Recipe selector has wrong recipes")
			if tungsten >= 0:
				_select(recipe_selector, tungsten)
				_check(not state.command_queue.is_empty() and state.command_queue[-1].command_type == "SetBuildingRecipe", "Recipe selector must enqueue SetBuildingRecipe")
				_check(refinery.get("recipe_id") == "refine_titanium", "Recipe UI must wait for the command to apply")
				main.call("step_single_tick")
				_check(refinery.get("recipe_id") == "refine_tungsten", "Recipe command must apply on next tick")
				text = _text(view)
				_check(text.contains("refine_tungsten 1/2t"), "PlanetView must show recipe progress: %s" % text)

	var log_panel: Control = main.get("event_log_panel") as Control
	var entries: Array = log_panel.call("get_displayed_entries") as Array
	var relevant: Dictionary = {}
	for entry: String in entries:
		for kind: String in ["ConstructionQueued", "ConstructionCompleted", "RecipeChanged"]:
			if entry.contains(kind) and entry.contains(p.name):
				relevant[kind] = entry
	for kind: String in ["ConstructionQueued", "ConstructionCompleted", "RecipeChanged"]:
		_check(relevant.has(kind), "Event log missing readable %s" % kind)
		if relevant.has(kind):
			_check(not str(relevant[kind]).contains("{"), "Event log must format %s" % kind)

	main.call("open_planet", unowned.id)
	_check(not selector.is_visible_in_tree() and not build.is_visible_in_tree(), "Construction controls must be hidden on unowned planets")
	if refinery != null:
		_check(view.find_child("RecipeSelector_%d" % refinery.id, true, false) == null, "Recipe selectors from another planet must be removed")
	view.call("refresh", state, -1, true)
	_check(not build.is_visible_in_tree(), "Construction controls must hide when no planet is selected")

	root.remove_child(main)
	main.free()
