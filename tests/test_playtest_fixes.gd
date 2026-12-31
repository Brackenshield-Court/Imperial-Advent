extends SceneTree
## Post-Slice-8 acceptance tests: homeworld viability, fog leaks, wording, and fuel preview.

var failures: Array[String] = []
var _main: Control = null
var _frame: int = 0
var _finished: bool = false
var _e2e_state: WorldState = null


func _initialize() -> void:
	_test_homeworlds()
	_test_seed_one_loop()
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	_main = packed.instantiate() as Control
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _finished or _main == null:
		return false
	_frame += 1
	if _frame < 2:
		return false
	_test_fuel_preview(_main)
	_test_fog(_main)
	_test_route_preview_fog(_main)
	root.remove_child(_main)
	_main.free()
	_main = null
	_finished = true
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
	return true


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _home(state: WorldState) -> Planet:
	if not state.systems.has(state.home_system_id):
		return null
	var home: StarSystem = state.systems[state.home_system_id]
	for pid: int in home.planet_ids:
		var p: Planet = state.planets[pid]
		if p.owner_id == 1:
			return p
	return null


func _count_buildings(planet: Planet, building_id: String) -> int:
	var count: int = 0
	for b: BuildingInstance in planet.buildings:
		if b.building_id == building_id:
			count += 1
	return count


func _surface(p: Planet) -> bool:
	return p.planet_type == "terran" or p.planet_type == "rocky" or p.planet_type == "icy"


func _test_homeworlds() -> void:
	var viable: int = 0
	var started: int = Time.get_ticks_msec()
	for p_seed: int in range(1, 101):
		var state: WorldState = NewGameSetup.create_default_game(p_seed, 30)
		var home: Planet = _home(state)
		var tag: String = "Seed %d: " % p_seed
		if home == null:
			_check(false, tag + "no home planet")
			continue
		var ok: bool = (
			_surface(home)
			and home.size >= 3
			and home.planetary_slots >= 4
			and home.orbital_slots >= 3
			and int(home.deposits.get("titanium_ore", 0)) >= 1
			and _count_buildings(home, "solar_array") == 2
			and _count_buildings(home, "titanium_mine") == 1
		)
		_check(ok, tag + "home planet is not viable: %s" % str({
			"name": home.name, "type": home.planet_type, "size": home.size,
			"planetary_slots": home.planetary_slots, "orbital_slots": home.orbital_slots,
			"deposits": home.deposits, "buildings": home.buildings.size(),
		}))
		if ok:
			viable += 1
		_check(state.fleets.size() == 1 and state.ships.size() == 1, tag + "must keep a single starter scout")
		_check(state.get_system_knowledge(state.home_system_id) == "surveyed", tag + "home system must start surveyed")

		var generated: WorldState = WorldState.new(p_seed)
		GalaxyGenerator.generate(generated, 30)
		_check(generated.rng.state == state.rng.state, tag + "starter setup must not consume RNG")
		var original: Planet = generated.planets[home.id]
		var has_preferred: bool = false
		var largest_surface: int = -1
		var sys: StarSystem = generated.systems[generated.home_system_id]
		var changed: int = 0
		for pid: int in sys.planet_ids:
			var p: Planet = generated.planets[pid]
			if _surface(p):
				largest_surface = maxi(largest_surface, p.size)
				if p.size >= 2:
					has_preferred = true
		for key: Variant in generated.planets:
			var g: Planet = generated.planets[key]
			var s: Planet = state.planets[key]
			if g.id != home.id and (g.planet_type != s.planet_type or g.size != s.size or g.deposits != s.deposits):
				changed += 1
		_check(changed == 0, tag + "only the home planet may differ from generated geography")
		# Slice 10: the default homeworld is promoted to a terran colony of size >= 3.
		_check(home.planet_type == "terran" and home.size >= 3, tag + "default home planet must be a terran world of size >= 3")
		if original.planet_type == "terran" and original.size >= 3:
			_check(home.size == original.size, tag + "existing terran home planet size must be preserved")
		elif has_preferred or largest_surface >= 0:
			_check(_surface(original), tag + "home planet must be chosen from surface planets")
			_check(home.size == maxi(original.size, 3), tag + "home planet size must be raised to at least 3")
		else:
			_check(home.id == sys.planet_ids[0], tag + "must fall back to the first planet")
	print("Homeworld viability: %d/100 seeds (%d ms)" % [viable, Time.get_ticks_msec() - started])
	_check(viable == 100, "All 100 seeds must have a viable homeworld, got %d" % viable)


func _tick(engine: SimulationEngine) -> void:
	var events: Array[SimEvent] = engine.step()
	for ev: SimEvent in events:
		if ev.event_type == SimEvent.TYPE_ORDER_REJECTED:
			_check(false, "Seed 1 order rejected at tick %d: %s" % [_e2e_state.tick, str(ev.data)])
		elif ev.event_type == SimEvent.TYPE_BUILDING_STALLED and str(ev.data.get("reason", "")) == "insufficient_energy":
			_check(false, "Seed 1 brownout at tick %d: %s" % [_e2e_state.tick, str(ev.data)])
	var home: Planet = _home(_e2e_state)
	if home.energy_consumed > home.energy_produced:
		_check(false, "Seed 1 energy demand %d exceeds supply %d at tick %d" % [home.energy_consumed, home.energy_produced, _e2e_state.tick])


func _affordable(home: Planet, costs: Dictionary) -> bool:
	for key: Variant in costs:
		if home.get_stockpile(str(key)) < int(costs[key]):
			return false
	return true


func _build(engine: SimulationEngine, home: Planet, building_id: String) -> bool:
	var defs: Dictionary = ContentLoader.load_buildings()
	var def: Dictionary = defs[building_id]
	var costs: Dictionary = def["build_cost"]
	var before: int = _count_buildings(home, building_id)
	var waited: int = 0
	while not _affordable(home, costs) and waited < 200:
		_tick(engine)
		waited += 1
	if not _affordable(home, costs):
		_check(false, "Seed 1 cannot afford %s; stockpile %s" % [building_id, str(home.stockpile)])
		return false
	engine.enqueue_queue_building(_e2e_state.tick, home.id, building_id)
	_tick(engine)
	var guard: int = 0
	while _count_buildings(home, building_id) <= before and guard < 100:
		_tick(engine)
		guard += 1
	var built: bool = _count_buildings(home, building_id) > before
	_check(built, "Seed 1 failed to build %s" % building_id)
	return built


func _test_seed_one_loop() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	_e2e_state = state
	var engine: SimulationEngine = SimulationEngine.new(state)
	var home: Planet = _home(state)
	if home == null:
		_check(false, "Seed 1 needs a home planet")
		return
	# Add power before the component factory to avoid a brownout.
	if not _build(engine, home, "ore_refinery") or not _build(engine, home, "solar_array"):
		return
	# Accumulate titanium before the factory starts consuming tungsten continuously.
	var waited: int = 0
	while home.get_stockpile("titanium") < 150 and waited < 300:
		_tick(engine)
		waited += 1
	_check(home.get_stockpile("titanium") >= 150, "Seed 1 refinery must accumulate titanium")
	if not _build(engine, home, "component_factory") or not _build(engine, home, "shipyard"):
		return
	_check(_count_buildings(home, "solar_array") == 3, "Seed 1 must have three solar arrays after building one")

	var classes: Dictionary = ContentLoader.load_ship_classes()
	var scout: Dictionary = classes["TEST-scout"]
	var costs: Dictionary = scout["build_cost"]
	waited = 0
	while not _affordable(home, costs) and waited < 200:
		_tick(engine)
		waited += 1
	if not _affordable(home, costs):
		_check(false, "Seed 1 cannot afford TEST-scout; stockpile %s" % str(home.stockpile))
		return
	engine.enqueue_queue_ship(state.tick, home.id, "TEST-scout")
	var guard: int = 0
	while state.ships.size() < 2 and guard < 100:
		_tick(engine)
		guard += 1
	_check(state.ships.size() == 2, "Seed 1 must finish a TEST-scout ship")
	for ship_id: Variant in state.ships:
		var built_ship: Ship = state.ships[ship_id]
		var design: ShipDesign = state.ship_designs[built_ship.design_id]
		_check(design.class_id == "TEST-scout", "Completed ship must be a TEST-scout")
	_check(_count_buildings(home, "shipyard") == 1, "Seed 1 must have a shipyard")
	print("Seed 1 end-to-end: tick %d, ships %d" % [state.tick, state.ships.size()])


func _texts(node: Node) -> String:
	var parts: Array[String] = []
	if node is Label:
		parts.append((node as Label).text)
	elif node is Button:
		parts.append((node as Button).text)
	elif node is ItemList:
		var list: ItemList = node as ItemList
		for i: int in list.item_count:
			parts.append(list.get_item_text(i))
	for child: Node in node.get_children():
		parts.append(_texts(child))
	return "\n".join(parts)


func _button(node: Node, text: String) -> Button:
	var buttons: Dictionary = node.get("_view_buttons") as Dictionary if node.get("_view_buttons") is Dictionary else {}
	if buttons.has(text):
		return buttons[text] as Button
	return null


func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for child: Node in node.get_children():
		var found: Button = _find_button(child, text)
		if found != null:
			return found
	return null


func _log(panel: Control) -> String:
	var entries: Array = panel.call("get_displayed_entries")
	var parts: PackedStringArray = PackedStringArray()
	for entry: Variant in entries:
		parts.append(str(entry))
	return "\n".join(parts)


func _test_fog(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	var engine: SimulationEngine = main.get("engine") as SimulationEngine
	var galaxy: Control = main.get("galaxy_view") as Control
	var system_view: Control = main.get("system_view") as Control
	var planet_view: Control = main.get("planet_view") as Control
	var log_panel: Control = main.get("event_log_panel") as Control
	var planet_button: Button = _button(main, "planet")
	_check(planet_button != null, "Top-bar Planet button must exist")
	if planet_button == null:
		return

	var home: int = state.home_system_id
	var home_planet: Planet = _home(state)
	var known: int = -1
	for nid: int in ExplorationSystem.neighbor_ids(state, home):
		if not (state.systems[nid] as StarSystem).planet_ids.is_empty():
			known = nid
			break
	var unknown: int = -1
	var ids: Array = state.systems.keys()
	ids.sort()
	for key: Variant in ids:
		var sid: int = int(key)
		if state.get_system_knowledge(sid) == "unknown" and not (state.systems[sid] as StarSystem).planet_ids.is_empty():
			unknown = sid
			break
	_check(known != -1 and unknown != -1, "Fixture needs known and unknown systems with planets")
	if known == -1 or unknown == -1:
		return
	var known_planet: Planet = state.planets[(state.systems[known] as StarSystem).planet_ids[0]]
	var unknown_sys: StarSystem = state.systems[unknown]
	var unknown_planet: Planet = state.planets[unknown_sys.planet_ids[0]]

	# Reveal mode retains access to everything and shows the galaxy total.
	main.call("set_debug_reveal_all", true)
	main.call("open_planet", unknown_planet.id)
	_check(str(main.get("active_view")) == "planet", "Debug reveal must allow opening any planet")
	_check(not planet_button.disabled, "Debug reveal must enable the Planet button")
	main.call("show_galaxy_view")
	_check(_texts(galaxy).contains("30 visible / 30 total"), "Debug reveal must show the galaxy total")

	main.call("open_planet", home_planet.id)
	main.call("set_debug_reveal_all", false)
	_check(not planet_button.disabled, "Home planet must remain accessible under fog")
	main.call("open_system", home)
	var home_text: String = _texts(system_view)
	_check(not home_text.contains("Unrevealed System"), "SystemView must not use the old unknown-neighbor label")

	main.call("show_galaxy_view")
	var visible: Array = main.call("get_visible_system_ids")
	var galaxy_text: String = _texts(galaxy)
	_check(galaxy_text.contains("Galaxy (%d visible)" % visible.size()), "Fog must show only the visible system count, got: %s" % galaxy_text)
	_check(not galaxy_text.contains("/ 30 total") and not galaxy_text.contains("30 total"), "Fog must not reveal the total galaxy size")

	# Selecting a known system from the galaxy list must clear planet selection.
	var system_list: ItemList = galaxy.get("_system_list") as ItemList
	var listed: Array = galaxy.get("_listed_system_ids")
	system_list.item_selected.emit(listed.find(known))
	_check(int(main.get("selected_system_id")) == known, "Galaxy selection must select the known system")
	_check(int(main.get("selected_planet_id")) == -1, "Selecting a known system must not select one of its planets")
	_check(planet_button.disabled, "Planet button must be disabled for a known-only system")

	main.call("open_system", home)
	main.call("open_system", known)
	_check(str(main.get("active_view")) == "system" and int(main.get("selected_system_id")) == known, "Known system must open")
	_check(not (state.systems[known] as StarSystem).planet_ids.has(int(main.get("selected_planet_id"))), "Opening a known system must not sync to its planets")
	_check(int(main.get("selected_planet_id")) == -1, "Known system must leave no planet selected")
	_check(planet_button.disabled, "Planet button must stay disabled in a known system")

	var before_planet: String = _texts(planet_view)
	for hidden: Planet in [known_planet, unknown_planet]:
		main.call("open_planet", hidden.id)
		_check(str(main.get("active_view")) != "planet", "Fog must block opening unexplored planet %s" % hidden.name)
		_check(int(main.get("selected_planet_id")) != hidden.id, "Blocked planet must not become selected")
		_check(int(main.get("selected_system_id")) == known, "Blocked planet must not change the selected system")
		_check(_texts(planet_view) == before_planet or not _texts(planet_view).contains(hidden.name), "Blocked planet details must not be rendered")

	main.call("show_galaxy_view")
	main.call("open_system", unknown)
	_check(str(main.get("active_view")) == "galaxy", "Fog must block opening an unknown system")
	_check(int(main.get("selected_system_id")) != unknown, "Blocked system must not become selected")
	_check(not (main.get("_breadcrumb_label") as Label).text.contains(unknown_sys.name), "Blocked system name must not appear in the breadcrumb")

	# Event log masking, including filter changes.
	var original_log: Array[SimEvent] = state.event_log
	var events: Array[SimEvent] = [
		SimEvent.new(3, SimEvent.TYPE_FLEET_DEPARTED, {"fleet_id": 1, "from_system_id": known, "to_system_id": unknown, "arrival_tick": 5}),
		SimEvent.new(5, SimEvent.TYPE_FLEET_PASSED_THROUGH, {"fleet_id": 1, "system_id": unknown, "next_system_id": home, "arrival_tick": 7}),
		SimEvent.new(7, SimEvent.TYPE_FLEET_REDIRECTED, {"fleet_id": 1, "after_system_id": unknown, "destination_system_id": home}),
		SimEvent.new(8, SimEvent.TYPE_FLEET_ARRIVED, {"fleet_id": 1, "system_id": unknown}),
	]
	state.event_log = events
	main.call("set_debug_reveal_all", false)
	var fog_log: String = _log(log_panel)
	_check(fog_log.contains("Unknown system"), "Fogged event log must show Unknown system")
	_check(not fog_log.contains(unknown_sys.name), "Fogged event log must not reveal unknown system name, got: %s" % fog_log)
	_check(fog_log.contains((state.systems[home] as StarSystem).name), "Fogged event log must still show known system names")
	log_panel.call("set_show_pass_through", false)
	_check(not _log(log_panel).contains(unknown_sys.name), "Filtering must preserve event log masking")
	log_panel.call("set_show_pass_through", true)
	_check(not _log(log_panel).contains(unknown_sys.name), "Restoring the filter must preserve event log masking")

	main.call("set_debug_reveal_all", true)
	_check(_log(log_panel).contains(unknown_sys.name), "Debug reveal must restore event log names")
	log_panel.call("refresh", state)
	_check(_log(log_panel).contains(unknown_sys.name), "Event log refresh must default to revealing names")

	var legacy: WorldState = NewGameSetup.create_sandbox(1, 30)
	legacy.event_log = events.duplicate()
	var supports_reveal: bool = false
	for method: Dictionary in log_panel.get_script().get_script_method_list():
		if str(method["name"]) == "refresh" and (method["args"] as Array).size() == 2:
			supports_reveal = true
	_check(supports_reveal, "EventLogPanel.refresh() must accept a reveal_all argument")
	if supports_reveal:
		log_panel.call("refresh", legacy, false)
		_check(_log(log_panel).contains((legacy.systems[unknown] as StarSystem).name), "World without initialized knowledge must keep event log names")
	state.event_log = original_log

	# Toggling reveal off while viewing an unexplored planet must leave that view.
	main.call("open_planet", known_planet.id)
	main.call("set_debug_reveal_all", false)
	_check(str(main.get("active_view")) != "planet", "Disabling reveal must leave an unexplored planet view")
	_check(not (planet_view as Control).is_visible_in_tree(), "Unexplored planet view must be hidden after disabling reveal")

	# Fly to the known system; its planets open, with deposits hidden until surveyed.
	var fleet: Fleet = state.fleets[1]
	var ship: Ship = state.ships[fleet.ship_ids[0]]
	ship.fuel = (state.ship_designs[ship.design_id] as ShipDesign).fuel_capacity
	main.call("open_system", known)
	engine.enqueue_move_fleet(state.tick, 1, known)
	var guard: int = 0
	while guard < 200:
		main.call("step_single_tick")
		guard += 1
		if state.get_system_knowledge(known) == "explored" and not fleet.in_transit:
			break
	_check(state.get_system_knowledge(known) == "explored", "Scout must explore the known system")
	_check(int(main.get("selected_planet_id")) != -1 and (state.systems[known] as StarSystem).planet_ids.has(int(main.get("selected_planet_id"))), "Exploring the selected system must select a planet")
	_check(not planet_button.disabled, "Planet button must enable after exploration")
	main.call("open_planet", known_planet.id)
	_check(str(main.get("active_view")) == "planet", "Explored planet must open under fog")
	_check(
		str(planet_view.call("get_deposits_text")) == "Unsurveyed — send a scout to survey size, slots, and deposits",
		"Explored planet must show survey guidance, got: %s" % str(planet_view.call("get_deposits_text"))
	)

	# Check SystemView neighbor wording on a newly discovered boundary.
	var unknown_lane: int = 0
	var boundary: int = -1
	var hidden_neighbor: int = -1
	for key3: Variant in ids:
		var sid3: int = int(key3)
		var ns: Array[int] = ExplorationSystem.neighbor_ids(state, sid3)
		if sid3 != home and not ns.is_empty():
			boundary = sid3
			hidden_neighbor = ns[0]
			break
	if boundary != -1:
		state.system_knowledge[boundary] = "explored"
		state.system_knowledge[hidden_neighbor] = "unknown"
		main.call("open_system", boundary)
		unknown_lane += 1
		var boundary_text: String = _texts(system_view)
		_check(boundary_text.contains("-> Unknown system ("), "SystemView must label unknown neighbors Unknown system, got: %s" % boundary_text)
		_check(not boundary_text.contains("Unrevealed System"), "SystemView must not use the old unknown-neighbor label")
	_check(unknown_lane > 0, "Fixture must include an unknown lane neighbor")
	main.call("set_debug_reveal_all", true)


func _test_fuel_preview(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	var engine: SimulationEngine = main.get("engine") as SimulationEngine
	var panel: Control = main.get("fleet_panel") as Control
	var fleet: Fleet = state.fleets[1]
	var ship: Ship = state.ships[fleet.ship_ids[0]]
	var design: ShipDesign = state.ship_designs[ship.design_id]
	var issue: Button = _find_button(panel, "Issue Move Order")
	_check(issue != null, "Issue Move Order button must exist")
	if issue == null:
		return

	var one_hop: int = -1
	var two_hop: int = -1
	var ids: Array = state.systems.keys()
	ids.sort()
	for key: Variant in ids:
		var sid: int = int(key)
		var route: Array[Dictionary] = engine.find_route(fleet.system_id, sid)
		if route.size() == 1 and one_hop == -1:
			one_hop = sid
		if route.size() == 2 and two_hop == -1:
			two_hop = sid
	_check(one_hop != -1 and two_hop != -1, "Fuel fixture needs one-hop and two-hop destinations")
	if one_hop == -1 or two_hop == -1:
		return

	var all_ids: Array[int] = []
	for key2: Variant in ids:
		all_ids.append(int(key2))
	ship.fuel = design.fuel_burn_per_jump
	panel.call("refresh", state, engine, all_ids, 1, true)
	panel.call("select_destination_system", two_hop)
	var preview: String = str(panel.call("get_route_preview_text"))
	_check(preview.contains("Insufficient fuel"), "Out-of-range preview must report insufficient fuel, got: %s" % preview)
	_check(preview.contains("2 hops") and preview.contains("1 jump"), "Preview must compare route hops with fleet range, got: %s" % preview)
	_check(issue.disabled, "Out-of-range route must disable Issue Move Order")
	var queued: int = state.command_queue.size()
	panel.call("issue_move_order")
	_check(state.command_queue.size() == queued, "Disabled out-of-range order must not enqueue a command")

	panel.call("select_destination_system", one_hop)
	preview = str(panel.call("get_route_preview_text"))
	_check(preview.contains("Fuel sufficient"), "Exact-range preview must report sufficient fuel, got: %s" % preview)
	_check(not issue.disabled, "Exact-range route must enable Issue Move Order")

	# The weakest ship limits a mixed fleet.
	ship.fuel = design.fuel_capacity
	var extra: Ship = Ship.new(9000, "Low fuel escort", design.id)
	extra.fuel = 0
	state.ships[extra.id] = extra
	fleet.ship_ids.append(extra.id)
	panel.call("refresh", state, engine, all_ids, 1, true)
	panel.call("select_destination_system", one_hop)
	_check(issue.disabled, "Weakest ship without fuel must disable the move")
	_check(str(panel.call("get_route_preview_text")).contains("Insufficient fuel"), "Mixed fleet preview must report insufficient fuel")
	fleet.ship_ids.erase(extra.id)
	state.ships.erase(extra.id)

	# Legacy ships that burn no fuel remain unlimited.
	var original_design: int = ship.design_id
	var free_design: ShipDesign = ShipDesign.new(9001, "Zero burn")
	free_design.fuel_burn_per_jump = 0
	state.ship_designs[free_design.id] = free_design
	ship.design_id = free_design.id
	panel.call("refresh", state, engine, all_ids, 1, true)
	panel.call("select_destination_system", two_hop)
	_check(not issue.disabled, "Fleet that burns no fuel must be able to move")
	_check(str(panel.call("get_route_preview_text")).contains("No fuel required"), "Zero-burn preview must say no fuel is required")
	ship.design_id = original_design
	state.ship_designs.erase(free_design.id)

	ship.fuel = design.fuel_capacity
	panel.call("refresh", state, engine, all_ids, 1, true)
	panel.call("select_destination_system", two_hop)
	_check(not issue.disabled, "Refuelling must re-enable the move")

	# Mid-jump reroute: stopping at the current jump endpoint needs no extra fuel.
	engine.enqueue_move_fleet(state.tick, 1, two_hop)
	engine.step()
	_check(fleet.in_transit, "Scout must depart for reroute check")
	ship.fuel = 0
	panel.call("refresh", state, engine, all_ids, 1, true)
	if fleet.in_transit:
		var jump_end: int = fleet.destination_system_id
		panel.call("select_destination_system", two_hop)
		_check(issue.disabled, "Out-of-range reroute must be disabled")
		panel.call("select_destination_system", jump_end)
		_check(not issue.disabled, "Stopping at the current jump endpoint must remain allowed")
		_check(str(panel.call("get_route_preview_text")).contains("Fuel sufficient"), "Stopping preview must show sufficient fuel")
	# Reset the UI fixture to an independent default game.
	var fresh: WorldState = NewGameSetup.create_default_game(1, 30)
	main.set("state", fresh)
	main.set("engine", SimulationEngine.new(fresh))
	(main.get("planet_view") as Control).call("bind_engine", main.get("engine"))
	main.set("selected_system_id", fresh.home_system_id)
	main.set("selected_planet_id", (fresh.systems[fresh.home_system_id] as StarSystem).planet_ids[0])
	main.call("show_galaxy_view")


func _test_route_preview_fog(main: Control) -> void:
	var previous_state: Variant = main.get("state")
	var previous_engine: Variant = main.get("engine")
	var previous_fleet: int = int(main.get("selected_fleet_id"))
	var panel: Control = main.get("fleet_panel") as Control
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var engine: SimulationEngine = SimulationEngine.new(state)
	var fleet: Fleet = state.fleets[1]
	var home: int = fleet.system_id
	var destination: int = -1
	var middle: int = -1
	var route: Array[Dictionary] = []
	var ids: Array = state.systems.keys()
	ids.sort()
	var all_ids: Array[int] = []
	for key: Variant in ids:
		all_ids.append(int(key))
		if destination != -1:
			continue
		var candidate: Array[Dictionary] = engine.find_route(home, int(key))
		for i: int in range(candidate.size() - 1):
			var hop_id: int = int(candidate[i]["to_system_id"])
			if state.get_system_knowledge(hop_id) == "unknown":
				destination = int(key)
				middle = hop_id
				route = candidate
				break
	_check(destination != -1, "Route fog fixture needs an unknown intermediate system")
	if destination == -1:
		return

	var middle_system: StarSystem = state.systems[middle] as StarSystem
	var dest_system: StarSystem = state.systems[destination] as StarSystem
	middle_system.name = "HiddenIntermediateFixture"
	dest_system.name = "VisibleDestinationFixture"
	state.system_knowledge[middle] = "unknown"
	state.system_knowledge[destination] = "known"

	main.set("state", state)
	main.set("engine", engine)
	(main.get("planet_view") as Control).call("bind_engine", engine)
	main.set("selected_fleet_id", fleet.id)
	main.call("set_debug_reveal_all", false)
	panel.call("select_destination_system", destination)
	var preview: String = str(panel.call("get_route_preview_text"))
	var home_name: String = (state.systems[home] as StarSystem).name
	_check(preview.contains(" -> Unknown system -> ") and preview.begins_with("Route: %s -> " % home_name), "Fogged route preview must show Unknown system for an intermediate hop, got: %s" % preview)
	_check(not preview.contains(middle_system.name), "Fogged route preview must not reveal unknown intermediate system name, got: %s" % preview)
	_check(preview.contains(dest_system.name), "Fogged route preview must still show known destination names")

	# Selecting the destination through the dropdown must preserve masking.
	var selector: OptionButton = panel.get("_dest_selector") as OptionButton
	var dest_ids: Array = panel.get("_dest_system_ids")
	selector.item_selected.emit(dest_ids.find(destination))
	_check(str(panel.call("get_route_preview_text")) == preview, "Changing destination must preserve route preview masking")

	main.call("set_debug_reveal_all", true)
	panel.call("select_destination_system", destination)
	_check(str(panel.call("get_route_preview_text")).contains(middle_system.name), "Debug reveal must restore route preview names")

	main.call("set_debug_reveal_all", false)
	fleet.in_transit = true
	fleet.destination_system_id = middle
	fleet.final_destination_system_id = destination
	fleet.remaining_route = []
	var passed_middle: bool = false
	for hop: Dictionary in route:
		if passed_middle:
			fleet.remaining_route.append(hop)
		elif int(hop["to_system_id"]) == middle:
			passed_middle = true
	main.call("show_galaxy_view")
	for target: int in [middle, destination]:
		panel.call("select_destination_system", target)
		var transit_text: String = _texts(panel)
		_check(not transit_text.contains(middle_system.name), "Fogged transit display must not reveal unknown system name, got: %s" % transit_text)
		_check(str(panel.call("get_route_preview_text")).contains("Unknown system"), "Fogged reroute preview must show Unknown system")

	fleet.in_transit = false
	panel.call("refresh", state, engine, all_ids, fleet.id, true)
	panel.call("select_destination_system", destination)
	_check(str(panel.call("get_route_preview_text")).contains(middle_system.name), "FleetPanel refresh must default to revealing route names")

	var saved_knowledge: Dictionary = state.system_knowledge
	state.system_knowledge = {}
	panel.call("refresh", state, engine, all_ids, fleet.id, true, false)
	panel.call("select_destination_system", destination)
	_check(str(panel.call("get_route_preview_text")).contains(middle_system.name), "World without initialized knowledge must keep route preview names")
	state.system_knowledge = saved_knowledge

	main.set("state", previous_state)
	main.set("engine", previous_engine)
	(main.get("planet_view") as Control).call("bind_engine", previous_engine)
	main.set("selected_fleet_id", previous_fleet)
	main.call("set_debug_reveal_all", true)
