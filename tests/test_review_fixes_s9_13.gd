extends SceneTree
## Regression tests for the independent review of Slices 9-13.

const QUICKSAVE: String = "user://saves/quicksave.json"

var failures: Array[String] = []
var _main: Control = null
var _frame: int = 0


func _initialize() -> void:
	_test_dual_shipyard()
	_test_save_validation()
	_test_atomic_save()
	_test_reinforcement_index_after_colonize()
	_test_starvation_fuel_range()
	_test_map_transit_fog()
	_test_history_timing()
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	_main = packed.instantiate() as Control
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 3:
		return false
	_test_ui()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
	return true


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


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


func _planet(state: WorldState, id: int, system_id: int, stock: Dictionary = {}, owner: int = 1) -> Planet:
	var p: Planet = Planet.new(id, "Planet %d" % id, system_id, id, "rocky", 6)
	p.owner_id = owner
	p.settlement_type = "colony" if owner == 1 else ""
	p.stockpile = stock.duplicate()
	state.planets[id] = p
	(state.systems[system_id] as StarSystem).planet_ids.append(id)
	return p


func _test_dual_shipyard() -> void:
	var state: WorldState = _world()
	var home: Planet = _planet(state, 1, 1, {"titanium": 2000, "tungsten": 2000, "hull_parts": 500, "fuel": 100})
	var defs: Dictionary = ContentLoader.load_buildings()
	var yard_a: BuildingInstance = EconomySystem.create_building(state, home, defs["shipyard"] as Dictionary)
	var yard_b: BuildingInstance = EconomySystem.create_building(state, home, defs["shipyard"] as Dictionary)
	for _i: int in 3:
		EconomySystem.create_building(state, home, defs["solar_array"] as Dictionary)
	EconomySystem.update_energy(home, defs)
	yard_a.max_hull_scale = 3
	yard_b.max_hull_scale = 2
	var e: SimulationEngine = SimulationEngine.new(state)
	e.enqueue_command(Command.queue_ship(0, 0, home.id, "TEST-scout"))
	e.enqueue_command(Command.queue_ship(0, 1, home.id, "TEST-freighter"))
	e.step()
	_check(home.ship_queue.size() == 2, "Both ships are queued")
	var scout_before: int = -1
	var freighter_before: int = -1
	for item: ShipConstructionItem in home.ship_queue:
		if item.ship_class_id == "TEST-scout":
			scout_before = item.ticks_remaining
		elif item.ship_class_id == "TEST-freighter":
			freighter_before = item.ticks_remaining
	e.step()
	var scout_after: int = scout_before
	var freighter_after: int = freighter_before
	for item: ShipConstructionItem in home.ship_queue:
		if item.ship_class_id == "TEST-scout":
			scout_after = item.ticks_remaining
		elif item.ship_class_id == "TEST-freighter":
			freighter_after = item.ticks_remaining
	_check(scout_after < scout_before, "Scout progresses on the smaller yard (%d -> %d)" % [scout_before, scout_after])
	_check(freighter_after < freighter_before, "Scale-3 hull progresses on the larger yard (%d -> %d)" % [freighter_before, freighter_after])
	var built: Dictionary = {}
	for _i: int in 80:
		e.step()
	for key: Variant in state.ships:
		var ship: Ship = state.ships[key] as Ship
		if state.ship_designs.has(ship.design_id):
			built[(state.ship_designs[ship.design_id] as ShipDesign).class_id] = true
	_check(built.has("TEST-scout") and built.has("TEST-freighter"), "Both the scout and the scale-3 hull are built, got %s" % str(built.keys()))


func _test_save_validation() -> void:
	var state: WorldState = NewGameSetup.create_default_game(2, 30)
	var good: String = SaveSystem.serialize(state)
	var env: Dictionary = JSON.parse_string(good) as Dictionary
	var before: String = JSON.stringify(state.to_dict(), "", true)
	var cases: Dictionary = {}
	for v: Variant in [0, -5, 0.5]:
		var c: Dictionary = env.duplicate(true)
		c["schema_version"] = v
		cases["schema_version %s" % str(v)] = JSON.stringify(c)
	for key: String in ["tick", "systems", "planets"]:
		var c: Dictionary = env.duplicate(true)
		(c["world"] as Dictionary).erase(key)
		cases["world missing %s" % key] = JSON.stringify(c)
	var empty: Dictionary = env.duplicate(true)
	empty["world"] = {}
	cases["empty world"] = JSON.stringify(empty)
	for label: String in cases:
		var result: Dictionary = SaveSystem.deserialize(str(cases[label]))
		_check(not bool(result.get("ok", true)), "%s is rejected" % label)
		_check(not str(result.get("error", "")).is_empty(), "%s reports a readable error" % label)
		_check(result.get("state") == null, "%s returns no state" % label)
	_check(JSON.stringify(state.to_dict(), "", true) == before, "Rejected loads leave the running game unchanged")
	_check(bool(SaveSystem.deserialize(good).get("ok", false)), "A valid save still loads")


func _test_atomic_save() -> void:
	var state: WorldState = NewGameSetup.create_default_game(3, 30)
	var path: String = "user://saves/atomic.json"
	_check(SaveSystem.save_to_file(state, path) == OK, "Initial atomic save succeeds")
	var original: String = FileAccess.get_file_as_string(path)
	# Block the temp file by making its path a directory, so the write cannot complete.
	var tmp: String = path + ".tmp"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tmp))
	state.tick = 99
	var err: Error = SaveSystem.save_to_file(state, path)
	_check(err != OK, "Save reports failure when the temp file cannot be written")
	_check(FileAccess.get_file_as_string(path) == original, "Failed save leaves the existing slot intact")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	_check(SaveSystem.save_to_file(state, path) == OK, "Save succeeds after the obstruction is removed")
	_check(not FileAccess.file_exists(tmp), "Temp file is renamed away after a successful save")
	var loaded: Dictionary = SaveSystem.load_from_file(path)
	_check(bool(loaded.get("ok", false)) and (loaded["state"] as WorldState).tick == 99, "Replaced slot holds the new save")


func _test_reinforcement_index_after_colonize() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var target: Planet = null
	var ids: Array = state.planets.keys()
	ids.sort()
	for key: Variant in ids:
		var p: Planet = state.planets[key] as Planet
		if p.owner_id == 0 and p.is_surface():
			target = p
			break
	if target == null:
		_check(false, "Found an unowned surface planet")
		return
	state.system_knowledge[target.system_id] = "surveyed"
	var design_id: int = -1
	for key: Variant in state.ship_designs:
		if (state.ship_designs[key] as ShipDesign).class_id == "TEST-colony":
			design_id = int(key)
	if design_id < 0:
		var d: ShipDesign = ShipDesign.from_class_def(90, (ContentLoader.load_ship_classes() as Dictionary)["TEST-colony"] as Dictionary)
		state.ship_designs[d.id] = d
		design_id = d.id
	var ship: Ship = Ship.new(500, "Colony", design_id)
	ship.fuel = 999
	state.ships[500] = ship
	var fleet: Fleet = Fleet.new(500, "Colony fleet", target.system_id, [500] as Array[int])
	fleet.auto_reinforce = true
	state.fleets[500] = fleet
	var e: SimulationEngine = SimulationEngine.new(state)
	e.enqueue_command(Command.colonize_planet(state.tick, 0, 500, target.id, "colony"))
	e.step()
	_check(target.owner_id == 1, "Colony fleet colonizes the planet")
	if not state.fleets.has(500):
		_check(not (e.get("_auto_reinforce_fleet_ids") as Dictionary).has(500), "Removed colony fleet leaves the auto-reinforce index")
		_check(not (e.get("_reinforcing_fleet_ids") as Dictionary).has(500), "Removed colony fleet leaves the reinforcing index")
	else:
		_check(false, "Colony fleet with one ship is removed after colonizing")


func _test_starvation_fuel_range() -> void:
	var state: WorldState = _world()
	var dest: Planet = _planet(state, 1, 3, {})
	dest.stock_targets = {"titanium": 10}
	var source: Planet = _planet(state, 2, 1, {"titanium": 50})
	source.stock_targets = {"titanium": 0}
	source.stock_keep = {"titanium": 0}
	var design: ShipDesign = null
	for key: Variant in state.ship_designs:
		if (state.ship_designs[key] as ShipDesign).class_id == "TEST-hauler":
			design = state.ship_designs[key]
	if design == null:
		design = ShipDesign.from_class_def(80, (ContentLoader.load_ship_classes() as Dictionary)["TEST-hauler"] as Dictionary)
		state.ship_designs[design.id] = design
	var ship: Ship = Ship.new(1, "Hauler", design.id)
	ship.fuel = design.fuel_capacity
	state.ships[1] = ship
	var fleet: Fleet = Fleet.new(1, "Hauler 1", 3, [1] as Array[int])
	fleet.auto_haul = true
	state.fleets[1] = fleet
	# Each leg is within a full tank, but the round trip is not, and the source has no fuel to refuel.
	design.fuel_capacity = design.fuel_burn_per_jump * 2
	ship.fuel = design.fuel_capacity
	var e: SimulationEngine = SimulationEngine.new(state)
	e.step()
	var owned: Dictionary = e.get("_owned_planet_ids") as Dictionary
	var haulers: Dictionary = e.get("_auto_hauler_fleet_ids") as Dictionary
	var board: Dictionary = HaulingSystem.new().build_status_board(state, Callable(e, "find_route"), owned, haulers)
	var reason: String = "<none>"
	for row: Variant in board.get("shortages", []):
		if int((row as Dictionary).get("planet_id", -1)) == 1 and str((row as Dictionary).get("resource_id", "")) == "titanium":
			reason = str((row as Dictionary).get("starvation_reason", ""))
	print("Review fixes: starvation reason for round trip beyond fuel range: ", reason)
	_check(reason == "Auto-haulers lack fuel range", "Starvation reason matches the fuel-range rejection, got '%s'" % reason)


func _test_map_transit_fog() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var home: int = state.home_system_id
	var unknown: int = -1
	var known_other: int = -1
	for lane_id: int in (state.systems[home] as StarSystem).lane_ids:
		var other: int = (state.lanes[lane_id] as Lane).other_system(home)
		state.system_knowledge[other] = "unknown"
		unknown = other
		break
	var fleet: Fleet = state.fleets[1] as Fleet
	fleet.in_transit = true
	fleet.system_id = home
	fleet.destination_system_id = unknown
	var map: Control = (load("res://ui/views/galaxy_map_view.gd") as Script).new() as Control
	root.add_child(map)
	var visible: Array[int] = []
	for key: Variant in state.systems:
		if state.get_system_knowledge(int(key)) != "unknown":
			visible.append(int(key))
	var drawn: Dictionary = map.call("build_draw_list", state, visible, -1, -1, false)
	var found: bool = false
	for f: Dictionary in drawn.get("fleets", []):
		if int(f.get("id", -1)) == 1:
			found = true
			var pos: Vector2 = f["pos"]
			var home_pos: Vector2 = (state.systems[home] as StarSystem).position
			_check(pos.distance_to(home_pos) < 0.01, "In-transit fleet toward an unknown system is anchored on the visible endpoint, got %s" % str(pos))
	_check(found, "In-transit fleet leaving a visible system is still drawn")
	state.system_knowledge[unknown] = "known"
	visible.append(unknown)
	drawn = map.call("build_draw_list", state, visible, -1, -1, false)
	for f: Dictionary in drawn.get("fleets", []):
		if int(f.get("id", -1)) == 1:
			var mid: Vector2 = ((state.systems[home] as StarSystem).position + (state.systems[unknown] as StarSystem).position) * 0.5
			_check((f["pos"] as Vector2).distance_to(mid) < 0.01, "In-transit fleet between two visible systems stays at the midpoint")
	map.queue_free()


func _test_history_timing() -> void:
	var state: WorldState = NewGameSetup.create_hauling_prototype(7, 2000)
	var engine: SimulationEngine = SimulationEngine.new(state)
	for _i: int in 30:
		engine.step()
	var recorder: HistoryRecorder = HistoryRecorder.new()
	if recorder.has_method("bind_engine"):
		recorder.call("bind_engine", engine)
	var worst: int = 0
	var total: int = 0
	var n: int = 0
	for _i: int in 60:
		engine.step()
		var t0: int = Time.get_ticks_usec()
		recorder.sample(state, true)
		var dt: int = Time.get_ticks_usec() - t0
		if state.tick % 6 == 0:
			worst = maxi(worst, dt)
			total += dt
			n += 1
	print("Review fixes: HistoryRecorder sample on 2,000 systems avg %.2f ms, worst %.2f ms over %d samples" % [float(total) / 1000.0 / maxf(1.0, float(n)), float(worst) / 1000.0, n])
	_check(worst < 16000, "HistoryRecorder sampling stays under 16 ms on 2,000 systems")


func _find_menu(node: Node, text: String) -> MenuButton:
	if node is MenuButton and (node as MenuButton).text == text:
		return node as MenuButton
	for child: Node in node.get_children():
		var found: MenuButton = _find_menu(child, text)
		if found != null:
			return found
	return null


func _test_ui() -> void:
	var state: WorldState = _main.get("state") as WorldState
	# B6
	_main.call("new_game", 1)
	_main.set("debug_reveal_all", true)
	_main.call("open_planet", -1)
	_check(str(_main.get("active_view")) != "planet", "View > Planet with no selected planet does not open an empty planet view, got %s" % str(_main.get("active_view")))

	# B9
	var game: MenuButton = _find_menu(_main, "Game")
	_check(game != null, "Game menu exists")
	if game != null:
		var popup: PopupMenu = game.get_popup()
		var labels: Array[String] = []
		for i: int in popup.item_count:
			labels.append("separator" if popup.is_item_separator(i) else popup.get_item_text(i))
		_check(labels.size() >= 5 and labels[0] == "New Game" and labels[1] == "Save" and labels[2].begins_with("Load") and labels[3] == "separator" and labels[4] == "Quit", "Game menu order is New Game, Save, Load, separator, Quit; got %s" % str(labels))

	# D3
	var inline_save: bool = false
	for node: Node in _main.find_children("*", "Button", true, false):
		var b: Button = node as Button
		# The fleet panel's cargo "Load" button is unrelated to save files.
		if (b.text == "Save" or b.text == "Load") and not (b is MenuButton) and b.is_visible_in_tree() and not str(b.get_path()).contains("FleetPanel"):
			inline_save = true
	_check(not inline_save, "Old inline Save/Load buttons are removed")
	_check(_main.find_child("SaveFileList", true, false) == null or not (_main.find_child("SaveFileList", true, false) as Control).is_visible_in_tree(), "Old inline save list is removed")

	# B2
	state = _main.get("state") as WorldState
	_main.call("open_system", state.home_system_id)
	var orbit: Control = (_main.get("system_view") as Node).find_child("OrbitDiagram", true, false) as Control
	_check(orbit != null and orbit.has_method("planet_at"), "Orbit diagram supports hit-testing")
	if orbit != null and orbit.has_method("planet_at") and orbit.has_method("planet_screen_position"):
		var home_sys: StarSystem = state.systems[state.home_system_id]
		var pid: int = home_sys.planet_ids[0]
		var pos: Vector2 = orbit.call("planet_screen_position", pid)
		_check(int(orbit.call("planet_at", pos)) == pid, "Orbit diagram hit-test finds the planet under the cursor")
		orbit.call("click_at", pos)
		_check(str(_main.get("active_view")) == "planet" and int(_main.get("selected_planet_id")) == pid, "Clicking a planet in the orbit diagram opens PlanetView")

	# B3
	_main.call("set_debug_reveal_all", false)
	var unknown: int = -1
	for key: Variant in state.systems:
		if state.get_system_knowledge(int(key)) == "unknown":
			unknown = int(key)
			break
	var hauler: Fleet = null
	for key: Variant in state.fleets:
		if (state.fleets[key] as Fleet).auto_haul:
			hauler = state.fleets[key]
	if hauler == null:
		var design_id: int = -1
		for key: Variant in state.ship_designs:
			if (state.ship_designs[key] as ShipDesign).class_id == "TEST-hauler":
				design_id = int(key)
		var s: Ship = Ship.new(700, "Hauler", design_id)
		state.ships[700] = s
		hauler = Fleet.new(700, "Hauler 700", unknown, [700] as Array[int])
		hauler.auto_haul = true
		state.fleets[700] = hauler
		(_main.get("engine") as SimulationEngine).set_state(state)
	else:
		hauler.system_id = unknown
		hauler.in_transit = false
	_main.call("show_logistics_board_view")
	var board: Node = _main.get("logistics_board_view") as Node
	var label: Label = board.find_child("LogisticsBoardHaulers", true, false) as Label
	var unknown_name: String = (state.systems[unknown] as StarSystem).name
	_check(label != null and not label.text.contains(unknown_name), "Logistics board hides unknown system names when Reveal is off, got: %s" % (label.text if label != null else ""))
	_main.call("set_debug_reveal_all", true)

	# B7
	for node_name: String in ["ManualCargoAmount", "FleetTemplateCount"]:
		var spin: SpinBox = _main.find_child(node_name, true, false) as SpinBox
		_check(spin != null and spin.custom_minimum_size.x >= 110.0, "%s is wide enough for its prefix" % node_name)

	# B8
	var charts: Control = _main.get("charts_view") as Control
	var parent: Node = charts.get_parent() if charts != null else null
	_check(parent is ScrollContainer, "ChartsView is inside a ScrollContainer")
	if charts != null:
		_check(charts.size_flags_vertical != Control.SIZE_EXPAND_FILL, "ChartsView keeps its content height so the scroll container can scroll")

	# D2
	for _i: int in 12:
		_main.call("step_single_tick")
	_main.call("show_charts_view")
	var legend: Node = charts.find_child("ChartLegend", true, false) if charts != null else null
	var swatches: int = charts.find_children("LegendSwatch_*", "ColorRect", true, false).size() if charts != null else 0
	_check(legend != null and swatches >= 1, "Chart legend shows colour swatches, got %d" % swatches)
