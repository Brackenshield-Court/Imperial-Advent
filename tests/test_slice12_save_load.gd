extends SceneTree
## Slice 12 acceptance tests: save and load with bit-identical continuation.

const SAVE_DIR: String = "user://saves"
const QUICKSAVE: String = "user://saves/quicksave.json"

var failures: Array[String] = []
var _main: Control = null
var _frame: int = 0
var _finished: bool = false


func _initialize() -> void:
	if _check_prerequisites():
		_test_round_trip()
		_test_continuation_scenarios()
		_test_rng_precision()
		_test_json_traps()
		_test_robustness()
		_test_indexes()
		_test_scale()
		_test_gitignore()
	_test_over_template()
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	if packed != null:
		_main = packed.instantiate() as Control
		root.add_child(_main)


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_frame += 1
	if _frame < 2:
		return false
	if _main != null:
		_test_ui_smoke()
		root.remove_child(_main)
		_main.free()
		_main = null
	_finish()
	return true


func _finish() -> void:
	_finished = true
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _has_method(path: String, method: String) -> bool:
	if not ResourceLoader.exists(path) and not FileAccess.file_exists(path):
		return false
	var script: Script = load(path) as Script
	if script == null:
		return false
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


func _check_prerequisites() -> bool:
	_check(FileAccess.file_exists("res://sim/core/save_system.gd"), "sim/core/save_system.gd is missing")
	for method: String in ["serialize", "deserialize", "save_to_file", "load_from_file"]:
		_check(_has_method("res://sim/core/save_system.gd", method), "SaveSystem.%s is missing" % method)
	var classes: Array[String] = [
		"sim/core/world_state.gd", "sim/data/star_system.gd", "sim/data/lane.gd", "sim/data/planet.gd",
		"sim/data/building_instance.gd", "sim/data/construction_item.gd", "sim/data/ship_construction_item.gd",
		"sim/data/ship_design.gd", "sim/data/ship.gd", "sim/data/fleet.gd", "sim/core/command.gd", "sim/core/sim_event.gd",
	]
	for path: String in classes:
		_check(_has_method("res://" + path, "from_dict"), "%s is missing from_dict" % path)
	return failures.is_empty()


# ---------------------------------------------------------------- helpers

func _save_api() -> Script:
	return load("res://sim/core/save_system.gd") as Script


func _serialize(state: WorldState) -> String:
	return str(_save_api().call("serialize", state))


func _deserialize(text: String) -> Dictionary:
	return _save_api().call("deserialize", text) as Dictionary


func _canon(state: WorldState) -> String:
	return JSON.stringify(state.to_dict(), "", true)


func _events_json(state: WorldState) -> String:
	var out: Array = []
	for ev: SimEvent in state.event_log:
		out.append(ev.to_dict())
	return JSON.stringify(out, "", true)


func _loaded(state: WorldState) -> WorldState:
	var result: Dictionary = _deserialize(_serialize(state))
	if not bool(result.get("ok", false)):
		_check(false, "Save round trip failed: %s" % str(result.get("error", "")))
		return null
	return result.get("state") as WorldState


func _home(state: WorldState) -> Planet:
	var ids: Array = state.planets.keys()
	ids.sort()
	for key: Variant in ids:
		if (state.planets[key] as Planet).owner_id == 1:
			return state.planets[key] as Planet
	return null


func _fleet_with_role(state: WorldState, role: String) -> Fleet:
	var ids: Array = state.fleets.keys()
	ids.sort()
	for key: Variant in ids:
		var f: Fleet = state.fleets[key] as Fleet
		if f.ship_ids.is_empty() or not state.ships.has(f.ship_ids[0]):
			continue
		var ship: Ship = state.ships[f.ship_ids[0]] as Ship
		if state.ship_designs.has(ship.design_id) and (state.ship_designs[ship.design_id] as ShipDesign).role == role:
			return f
	return null


func _neighbour(state: WorldState, system_id: int) -> int:
	var system: StarSystem = state.systems[system_id] as StarSystem
	for lane_id: int in system.lane_ids:
		var lane: Lane = state.lanes[lane_id] as Lane
		return lane.system_b_id if lane.system_a_id == system_id else lane.system_a_id
	return -1


## Scripted mix of commands, issued relative to the current tick.
func _script(e: SimulationEngine, step_index: int) -> void:
	var state: WorldState = e.state
	var home: Planet = _home(state)
	if home == null:
		return
	var t: int = state.tick
	match step_index:
		0:
			home.stockpile["titanium"] = 2000
			home.stockpile["tungsten"] = 1000
			home.stockpile["hull_parts"] = 300
			home.stockpile["fuel"] = 500
			e.enqueue_command(Command.set_stock_target(t, 0, home.id, "titanium", 50, 2, 80, 3))
			e.enqueue_command(Command.set_refuel_reserve(t, 0, home.id, 40))
			e.enqueue_command(Command.queue_building(t, 0, home.id, "titanium_mine"))
		2:
			e.enqueue_command(Command.queue_ship(t, 0, home.id, "TEST-hauler"))
			e.enqueue_command(Command.queue_ship(t, 0, home.id, "TEST-scout"))
		4:
			var scout: Fleet = _fleet_with_role(state, "scout")
			if scout != null and not scout.in_transit:
				var dest: int = _neighbour(state, scout.system_id)
				if dest >= 0:
					e.enqueue_command(Command.move_fleet(t, 0, scout.id, dest))
		8:
			var scout2: Fleet = _fleet_with_role(state, "scout")
			if scout2 != null:
				e.enqueue_command(Command.survey_system(t, 0, scout2.id))
		10:
			for b: BuildingInstance in home.buildings:
				if b.building_id == "shipyard":
					e.enqueue_command(Command.upgrade_shipyard(t, 0, home.id, b.id, "slipway"))
					break
		12:
			var scout3: Fleet = _fleet_with_role(state, "scout")
			if scout3 != null:
				e.enqueue_command(Command.set_fleet_template(t, 0, scout3.id, "TEST-scout", 2))
				e.enqueue_command(Command.set_auto_reinforce(t, 0, scout3.id, true))
		16:
			for b: BuildingInstance in home.buildings:
				if b.building_id == "titanium_mine" or b.building_id == "solar_array":
					e.enqueue_command(Command.set_building_paused(t, 0, home.id, b.id, true))
					break
		18:
			for b: BuildingInstance in home.buildings:
				if b.building_id == "ore_refinery" and not b.recipe_id.is_empty():
					e.enqueue_command(Command.set_building_recipe(t, 0, home.id, b.id, b.recipe_id))
					break
		20:
			for b: BuildingInstance in home.buildings:
				if b.paused:
					e.enqueue_command(Command.set_building_paused(t, 0, home.id, b.id, false))
					break
		22:
			var scout4: Fleet = _fleet_with_role(state, "scout")
			if scout4 != null and not scout4.in_transit:
				for pid: int in (state.systems[scout4.system_id] as StarSystem).planet_ids:
					var planet: Planet = state.planets[pid] as Planet
					if planet.owner_id == 0:
						e.enqueue_command(Command.colonize_planet(t, 0, scout4.id, planet.id))
						break
		26:
			var ids: Array = state.fleets.keys()
			ids.sort()
			if ids.size() >= 2:
				e.enqueue_command(Command.merge_fleets(t, 0, int(ids[1]), int(ids[0])))
		28:
			for b: BuildingInstance in home.buildings:
				if b.building_id == "titanium_mine":
					e.enqueue_command(Command.demolish_building(t, 0, home.id, b.id))
					break
		24:
			var hauler: Fleet = _fleet_with_role(state, "hauler")
			if hauler != null:
				e.enqueue_command(Command.set_auto_haul(t, 0, hauler.id, true))
		30:
			# Future-dated commands stay queued across a save.
			e.enqueue_command(Command.set_stock_target(t + 40, 0, home.id, "tungsten", 10, 1, 10, 2))
			e.enqueue_command(Command.set_refuel_reserve(t + 45, 0, home.id, 20))
		_:
			pass


func _run_scripted(e: SimulationEngine, ticks: int, offset: int = 0) -> void:
	for i: int in ticks:
		_script(e, offset + i)
		e.step()


# ---------------------------------------------------------------- tests

func _test_round_trip() -> void:
	for seed_value: int in range(1, 6):
		var state: WorldState = NewGameSetup.create_default_game(seed_value, 30)
		var e: SimulationEngine = SimulationEngine.new(state)
		_run_scripted(e, 50)
		var loaded: WorldState = _loaded(state)
		if loaded == null:
			continue
		_check(_canon(loaded) == _canon(state), "Seed %d: loaded state differs from the saved state" % seed_value)
		_check(loaded.tick == state.tick and loaded.event_log.size() == state.event_log.size(), "Seed %d: tick and event log survive the round trip" % seed_value)
		_check(loaded.rng.state == state.rng.state, "Seed %d: rng.state survives the round trip" % seed_value)
		var text: String = _serialize(state)
		var parsed: Variant = JSON.parse_string(text)
		_check(parsed is Dictionary, "Seed %d: save is a JSON object" % seed_value)
		if parsed is Dictionary:
			var env: Dictionary = parsed
			_check(str(env.get("format", "")) == "imperial-advent-save", "Seed %d: envelope format" % seed_value)
			_check(int(env.get("schema_version", -1)) == 1, "Seed %d: schema_version is 1" % seed_value)
			_check(int(env.get("saved_tick", -1)) == state.tick, "Seed %d: saved_tick matches" % seed_value)
			_check(env.has("game_version") and env.has("world"), "Seed %d: envelope has game_version and world" % seed_value)
			var world: Dictionary = env.get("world", {})
			_check(world.get("rng_state") is String, "Seed %d: rng_state is stored as a string" % seed_value)
		var again: String = _serialize(loaded) if loaded != null else ""
		_check(again == text, "Seed %d: saving a loaded game reproduces the same file" % seed_value)


func _scenario_flags(state: WorldState) -> Dictionary:
	var flags: Dictionary = {"jump": false, "haul": false, "survey": false, "recipe": false, "queued": false, "reinforce": false}
	for key: Variant in state.fleets:
		var f: Fleet = state.fleets[key] as Fleet
		if f.in_transit:
			flags["jump"] = true
		if not f.haul_job.is_empty() and str(f.haul_job.get("phase", "")) == "to_dropoff":
			flags["haul"] = true
		if f.survey_ticks_remaining > 0:
			flags["survey"] = true
		if f.reinforce_target_fleet_id > 0:
			flags["reinforce"] = true
	for key: Variant in state.planets:
		for b: BuildingInstance in (state.planets[key] as Planet).buildings:
			if b.inputs_reserved:
				flags["recipe"] = true
	if not state.command_queue.is_empty():
		flags["queued"] = true
	return flags


func _scenario_state(seed_value: int, wanted: String) -> WorldState:
	if wanted == "haul" or wanted == "recipe":
		return NewGameSetup.create_hauling_prototype(seed_value, 30)
	var state: WorldState = NewGameSetup.create_default_game(seed_value, 30)
	if wanted == "reinforce":
		var home: Planet = _home(state)
		var defs: Dictionary = ContentLoader.load_buildings()
		EconomySystem.create_building(state, home, defs["shipyard"] as Dictionary)
		home.stockpile["titanium"] = 2000
		home.stockpile["tungsten"] = 1000
		home.stockpile["hull_parts"] = 300
		home.stockpile["fuel"] = 500
	return state


func _drive_scenario(e: SimulationEngine, wanted: String, i: int, flags: Dictionary) -> void:
	var state: WorldState = e.state
	if wanted == "jump" or wanted == "queued" or wanted == "survey":
		_script(e, i)
	if wanted == "survey":
		var scout: Fleet = _fleet_with_role(state, "scout")
		if scout != null and not scout.in_transit and scout.system_id != state.home_system_id and scout.survey_ticks_remaining == 0 and not bool(flags.get("survey_ordered", false)):
			e.enqueue_command(Command.survey_system(state.tick, 0, scout.id))
			flags["survey_ordered"] = true
	if wanted == "reinforce" and i == 0:
		var parent: Fleet = _fleet_with_role(state, "scout")
		if parent != null:
			var dest: int = _neighbour(state, parent.system_id)
			e.enqueue_command(Command.set_fleet_template(state.tick, 0, parent.id, "TEST-scout", 3))
			e.enqueue_command(Command.set_auto_reinforce(state.tick, 0, parent.id, true))
			if dest >= 0:
				e.enqueue_command(Command.move_fleet(state.tick, 0, parent.id, dest))
	if wanted == "queued" and i == 30:
		var home: Planet = _home(state)
		if home != null:
			e.enqueue_command(Command.set_refuel_reserve(state.tick + 20, 0, home.id, 12))


func _continuation(seed_value: int, wanted: String, max_ticks: int = 500) -> void:
	var state: WorldState = _scenario_state(seed_value, wanted)
	var e: SimulationEngine = SimulationEngine.new(state)
	var found: int = -1
	var local: Dictionary = {}
	for i: int in max_ticks:
		_drive_scenario(e, wanted, i, local)
		e.step()
		var flags: Dictionary = _scenario_flags(state)
		if bool(flags.get(wanted, false)):
			found = i
			break
	_check(found >= 0, "Seed %d: scenario '%s' was reached" % [seed_value, wanted])
	if found < 0:
		return
	var loaded: WorldState = _loaded(state)
	if loaded == null:
		return
	_check(_canon(loaded) == _canon(state), "Seed %d %s: loaded snapshot equals saved snapshot" % [seed_value, wanted])
	if wanted == "reinforce":
		var saw_status: bool = false
		var saw_template: bool = false
		for key: Variant in state.fleets:
			var f: Fleet = state.fleets[key] as Fleet
			if f.reinforce_target_fleet_id > 0:
				saw_status = true
			if not f.target_composition.is_empty():
				saw_template = true
		_check(saw_status, "Seed %d reinforce: a replacement fleet is mid catch-up" % seed_value)
		_check(saw_template, "Seed %d reinforce: a fleet template is present at save time" % seed_value)
		_check(loaded.fleets.size() == state.fleets.size(), "Seed %d reinforce: fleets survive load" % seed_value)
	var e2: SimulationEngine = SimulationEngine.new(loaded)
	for k: int in range(1, 301):
		_drive_scenario(e, wanted, found + k, local)
		_drive_scenario(e2, wanted, found + k, local)
		e.step()
		e2.step()
		if k in [1, 10, 100, 300]:
			_check(_canon(e.state) == _canon(e2.state), "Seed %d %s: state differs at +%d ticks" % [seed_value, wanted, k])
			_check(_events_json(e.state) == _events_json(e2.state), "Seed %d %s: event logs differ at +%d ticks" % [seed_value, wanted, k])
	_check(e.state.rng.state == e2.state.rng.state, "Seed %d %s: rng state differs after continuation" % [seed_value, wanted])


func _test_continuation_scenarios() -> void:
	for wanted: String in ["jump", "haul", "survey", "recipe", "queued", "reinforce"]:
		var reached: bool = false
		for seed_value: int in range(1, 6):
			var probe: WorldState = _scenario_state(seed_value, wanted)
			var pe: SimulationEngine = SimulationEngine.new(probe)
			var local: Dictionary = {}
			var ok: bool = false
			for i: int in 500:
				_drive_scenario(pe, wanted, i, local)
				pe.step()
				if bool(_scenario_flags(probe).get(wanted, false)):
					ok = true
					break
			if ok:
				_continuation(seed_value, wanted)
				reached = true
				break
		_check(reached, "No seed reached scenario '%s'" % wanted)


func _test_rng_precision() -> void:
	var state: WorldState = NewGameSetup.create_default_game(3, 30)
	var e: SimulationEngine = SimulationEngine.new(state)
	_run_scripted(e, 20)
	var loaded: WorldState = _loaded(state)
	if loaded == null:
		return
	var e2: SimulationEngine = SimulationEngine.new(loaded)
	var same: bool = true
	var big: bool = false
	for _i: int in 1000:
		e.step()
		e2.step()
		if e.state.last_heartbeat_roll != e2.state.last_heartbeat_roll:
			same = false
	_check(same, "Heartbeat rolls match for 1,000 ticks after load")
	# Force a state above 2^53 to exercise 64-bit precision.
	state.rng.state = 9223372036854775807 - 12345
	var text: String = _serialize(state)
	var result: Dictionary = _deserialize(text)
	_check(bool(result.get("ok", false)), "Save with a large rng state loads")
	if bool(result.get("ok", false)):
		var l2: WorldState = result["state"] as WorldState
		big = l2.rng.state == state.rng.state
		_check(big, "rng.state above 2^53 round-trips exactly (got %d, want %d)" % [l2.rng.state, state.rng.state])
	_check(text.contains("\"%d\"" % state.rng.state), "Large rng.state is written as a decimal string")


func _roundtrip_obj(obj: RefCounted) -> RefCounted:
	var text: String = JSON.stringify(obj.call("to_dict"), "", true)
	var parsed: Dictionary = JSON.parse_string(text) as Dictionary
	var script: Script = obj.get_script() as Script
	return script.call("from_dict", parsed) as RefCounted


func _test_json_traps() -> void:
	# Int coercion and typed arrays.
	var f: Fleet = Fleet.new(7, "F", 3, [4, 5] as Array[int])
	f.remaining_route = [{"to_system_id": 2, "lane_id": 1, "travel_ticks": 3}] as Array[Dictionary]
	f.cargo = {"titanium": 9}
	f.target_composition = {"TEST-scout": 2}
	f.reinforce_status = "Stranded: route exceeds fuel range"
	var lf: Fleet = _roundtrip_obj(f) as Fleet
	_check(lf != null and lf.to_dict() == f.to_dict(), "Fleet round-trips through JSON")
	if lf != null:
		_check(typeof(lf.id) == TYPE_INT and typeof(lf.system_id) == TYPE_INT, "Fleet ids are ints after load")
		_check(lf.ship_ids.get_typed_builtin() == TYPE_INT, "Fleet.ship_ids is rebuilt as Array[int]")
		_check(lf.remaining_route.get_typed_builtin() == TYPE_DICTIONARY, "Fleet.remaining_route is rebuilt as Array[Dictionary]")
		_check(typeof(lf.cargo["titanium"]) == TYPE_INT and typeof(lf.target_composition["TEST-scout"]) == TYPE_INT, "Fleet cargo and template values are ints")

	var sys: StarSystem = StarSystem.new(2, "S", Vector2(12.5, -3.25), [1, 2] as Array[int], [4] as Array[int])
	var ls: StarSystem = _roundtrip_obj(sys) as StarSystem
	_check(ls != null and ls.position == sys.position, "StarSystem position round-trips")
	if ls != null:
		_check(ls.planet_ids.get_typed_builtin() == TYPE_INT and ls.lane_ids.get_typed_builtin() == TYPE_INT, "StarSystem id arrays are rebuilt typed")

	# Planet slots after planet_type setter.
	var p: Planet = Planet.new(5, "P", 1, 0, "gas_giant", 2, {"titanium_ore": 3}, 9, 8)
	p.stock_max_jumps = {"fuel": 2}
	p.stock_keep = {"fuel": 4}
	var lp: Planet = _roundtrip_obj(p) as Planet
	_check(lp != null and lp.planetary_slots == 9 and lp.orbital_slots == 8, "Custom planet slots survive load (got %s/%s)" % [str(lp.planetary_slots) if lp != null else "?", str(lp.orbital_slots) if lp != null else "?"])
	if lp != null:
		_check(lp.to_dict() == p.to_dict(), "Planet round-trips through JSON")
		_check(typeof(lp.deposits["titanium_ore"]) == TYPE_INT and typeof(lp.stock_max_jumps["fuel"]) == TYPE_INT, "Planet resource dictionaries hold ints")

	var state: WorldState = NewGameSetup.create_default_game(2, 30)
	var e: SimulationEngine = SimulationEngine.new(state)
	_run_scripted(e, 50)
	var loaded: WorldState = _loaded(state)
	if loaded == null:
		return
	for key: Variant in loaded.systems.keys():
		_check(typeof(key) == TYPE_INT, "Loaded systems registry uses int keys")
		break
	for registry: Dictionary in [loaded.planets, loaded.fleets, loaded.ships, loaded.ship_designs, loaded.lanes, loaded.system_knowledge]:
		for key: Variant in registry.keys():
			_check(typeof(key) == TYPE_INT, "Loaded registries use int keys")
			break
	for cmd: Command in loaded.command_queue:
		_check(typeof(cmd.target_tick) == TYPE_INT and typeof(cmd.sequence_number) == TYPE_INT, "Loaded commands have int ticks")
	if not loaded.event_log.is_empty():
		_check(typeof(loaded.event_log[0].tick) == TYPE_INT, "Loaded events have int ticks")
	_check(typeof(loaded.tick) == TYPE_INT and typeof(loaded.next_fleet_id) == TYPE_INT, "Loaded world counters are ints")


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _test_robustness() -> void:
	var state: WorldState = NewGameSetup.create_default_game(4, 30)
	var e: SimulationEngine = SimulationEngine.new(state)
	_run_scripted(e, 30)
	var good: String = _serialize(state)
	var before: String = _canon(state)
	var cases: Dictionary = {
		"invalid JSON": "{not json",
		"truncated file": good.substr(0, good.length() / 2),
	}
	var env: Dictionary = JSON.parse_string(good) as Dictionary
	var wrong: Dictionary = env.duplicate(true)
	wrong["format"] = "something-else"
	cases["wrong format"] = JSON.stringify(wrong)
	var future: Dictionary = env.duplicate(true)
	future["schema_version"] = 999
	cases["future schema"] = JSON.stringify(future)
	var missing: Dictionary = env.duplicate(true)
	missing.erase("world")
	cases["missing world"] = JSON.stringify(missing)
	for label: String in cases:
		var result: Dictionary = _deserialize(str(cases[label]))
		_check(not bool(result.get("ok", true)), "%s is rejected" % label)
		_check(not str(result.get("error", "")).is_empty(), "%s reports a readable error" % label)
		_check(result.get("state") == null, "%s returns no state" % label)
		var path: String = SAVE_DIR + "/bad.json"
		_write(path, str(cases[label]))
		var file_result: Dictionary = _save_api().call("load_from_file", path) as Dictionary
		_check(not bool(file_result.get("ok", true)), "%s is rejected when loaded from a file" % label)
		_check(_canon(state) == before, "%s leaves the running game unchanged" % label)
	var absent: Dictionary = _save_api().call("load_from_file", SAVE_DIR + "/does-not-exist.json") as Dictionary
	_check(not bool(absent.get("ok", true)) and not str(absent.get("error", "")).is_empty(), "Missing save file reports an error")

	var save_err: Error = int(_save_api().call("save_to_file", state, QUICKSAVE)) as Error
	_check(save_err == OK and FileAccess.file_exists(QUICKSAVE), "Quick save writes under user://saves")
	var ok_result: Dictionary = _save_api().call("load_from_file", QUICKSAVE) as Dictionary
	_check(bool(ok_result.get("ok", false)) and _canon(ok_result["state"] as WorldState) == before, "Quick save loads back identically")


func _indexes(e: SimulationEngine) -> String:
	var names: Array[String] = [
		"_active_fleet_ids", "_idle_fleet_ids", "_active_planet_ids", "_owned_planet_ids",
		"_auto_hauler_fleet_ids", "_surveying_fleet_ids", "_auto_reinforce_fleet_ids", "_reinforcing_fleet_ids",
	]
	var out: Dictionary = {}
	for n: String in names:
		var d: Dictionary = e.get(n) as Dictionary
		var keys: Array = d.keys()
		keys.sort()
		out[n] = keys
	return JSON.stringify(out)


func _test_indexes() -> void:
	var state: WorldState = NewGameSetup.create_default_game(5, 30)
	var e: SimulationEngine = SimulationEngine.new(state)
	_run_scripted(e, 60)
	var loaded: WorldState = _loaded(state)
	if loaded == null:
		return
	var e2: SimulationEngine = SimulationEngine.new(loaded)
	_check(_indexes(e) == _indexes(e2), "Indexes rebuilt from a loaded state match the live engine: %s vs %s" % [_indexes(e), _indexes(e2)])
	var text: String = _serialize(state)
	_check(not text.contains("_owned_planet_ids") and not text.contains("_auto_hauler"), "Engine indexes are not saved")


func _test_scale() -> void:
	var state: WorldState = NewGameSetup.create_default_game(7, 2000)
	var e: SimulationEngine = SimulationEngine.new(state)
	for _i: int in 50:
		e.step()
	var start: int = Time.get_ticks_msec()
	var text: String = _serialize(state)
	var mid: int = Time.get_ticks_msec()
	var result: Dictionary = _deserialize(text)
	var end: int = Time.get_ticks_msec()
	print("Slice 12 scale: 2,000 systems save %d ms, load %d ms, combined %d ms (budget 2000 ms)" % [mid - start, end - mid, end - start])
	_check(bool(result.get("ok", false)), "Scale save loads")
	_check(end - start < 2000, "Save + load of a 2,000-system game finishes under 2 s")
	if bool(result.get("ok", false)):
		_check(_canon(result["state"] as WorldState) == _canon(state), "Scale load matches the saved state")


func _test_gitignore() -> void:
	var text: String = FileAccess.get_file_as_string("res://.gitignore")
	_check(text.contains("saves/") and text.contains("*.save.json"), ".gitignore guards saves/ and *.save.json")


func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for child: Node in node.get_children():
		var found: Button = _find_button(child, text)
		if found != null:
			return found
	return null


func _test_ui_smoke() -> void:
	# The inline Save/Load bar was removed in the review fixes; the Game menu, F5 and F9
	# replace it, and they call the same quick_save/quick_load methods.
	var state: WorldState = _main.get("state") as WorldState
	for _i: int in 12:
		_main.call("step_single_tick")
	var tick: int = state.tick
	var snapshot: String = _canon(state)
	_main.call("quick_save")
	_check(FileAccess.file_exists(QUICKSAVE), "Quick save writes the quick save")
	for _i: int in 5:
		_main.call("step_single_tick")
	_main.call("quick_load")
	var after: WorldState = _main.get("state") as WorldState
	_check(after.tick == tick and _canon(after) == snapshot, "Quick load restores the saved tick and state")
	_write(QUICKSAVE, "{broken")
	_main.call("quick_load")
	var still: WorldState = _main.get("state") as WorldState
	_check(still.tick == tick and _canon(still) == snapshot, "Failed UI load leaves the game unchanged")
	var label: Label = _main.find_child("SaveLoadMessage", true, false) as Label
	_check(label != null and not label.text.is_empty(), "Failed UI load shows an error label")
	# The inline save list was removed; saved files are listed in Game > Load.
	var game_menu: PopupMenu = null
	for node: Node in _main.find_children("*", "MenuButton", true, false):
		if (node as MenuButton).text == "Game":
			game_menu = (node as MenuButton).get_popup()
	if game_menu != null:
		game_menu.about_to_popup.emit()
	var load_menu: PopupMenu = game_menu.get_node_or_null("LoadMenu") as PopupMenu if game_menu != null else null
	_check(load_menu != null and load_menu.item_count >= 1, "Game > Load lists save files")


func _test_over_template() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	NewGameSetup.register_test_ship_classes(state)
	var design_id: int = -1
	for key: Variant in state.ship_designs:
		if (state.ship_designs[key] as ShipDesign).class_id == "TEST-scout":
			design_id = int(key)
			break
	_check(design_id > 0, "TEST-scout design exists for the over-template test")
	if design_id < 0:
		return
	var home: int = state.home_system_id
	state.ships[101] = Ship.new(101, "A", design_id)
	state.ships[102] = Ship.new(102, "B", design_id)
	var a: Fleet = Fleet.new(201, "Target", home, [101] as Array[int])
	var b: Fleet = Fleet.new(202, "Source", home, [102] as Array[int])
	a.target_composition = {"TEST-scout": 1}
	state.fleets[201] = a
	state.fleets[202] = b
	var e: SimulationEngine = SimulationEngine.new(state)
	e.enqueue_command(Command.merge_fleets(state.tick, 0, 202, 201))
	e.step()
	var notes: int = 0
	for ev: SimEvent in state.event_log:
		if ev.event_type == "FleetOverTemplate":
			notes += 1
	_check(state.fleets.has(201) and (state.fleets[201] as Fleet).ship_ids.size() == 2, "Merge combines the fleets")
	_check(notes == 1, "A merge over the template count emits one FleetOverTemplate note, got %d" % notes)
	var merged_index: int = -1
	var note_index: int = -1
	for i: int in state.event_log.size():
		if state.event_log[i].event_type == "FleetsMerged":
			merged_index = i
		elif state.event_log[i].event_type == "FleetOverTemplate":
			note_index = i
	_check(merged_index >= 0 and note_index == merged_index + 1, "FleetOverTemplate immediately follows FleetsMerged (merged %d, note %d)" % [merged_index, note_index])
	if note_index >= 0:
		_check(str(state.event_log[note_index].data.get("class_id", "")) == "TEST-scout", "FleetOverTemplate names the class over its template count")

	var under: WorldState = NewGameSetup.create_default_game(1, 30)
	NewGameSetup.register_test_ship_classes(under)
	under.ships[101] = Ship.new(101, "A", design_id)
	under.ships[102] = Ship.new(102, "B", design_id)
	var c: Fleet = Fleet.new(201, "Target", under.home_system_id, [101] as Array[int])
	var d: Fleet = Fleet.new(202, "Source", under.home_system_id, [102] as Array[int])
	c.target_composition = {"TEST-scout": 2}
	under.fleets[201] = c
	under.fleets[202] = d
	var e2: SimulationEngine = SimulationEngine.new(under)
	e2.enqueue_command(Command.merge_fleets(under.tick, 0, 202, 201))
	e2.step()
	var notes2: int = 0
	for ev: SimEvent in under.event_log:
		if ev.event_type == "FleetOverTemplate":
			notes2 += 1
	_check((under.fleets[201] as Fleet).ship_ids.size() == 2, "Within-template merge still combines the fleets")
	_check(notes2 == 0, "A merge that stays within the template emits no FleetOverTemplate note")
