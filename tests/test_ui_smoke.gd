extends SceneTree
## Headless UI smoke test for Slice 4: Text UI shell.
## Verifies main scene loading, visibility projection toggle, view navigation,
## multi-hop MoveFleet orders via UI, Event Log filtering, and mid-jump rerouting.

const MAIN_SCENE_PATH: String = "res://ui/main.tscn"

var failures: Array[String] = []
var _main: Control = null
var _done: bool = false


func _initialize() -> void:
	var configured_main: String = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	_check(
		configured_main == MAIN_SCENE_PATH,
		"Expected application/run/main_scene='%s', got '%s'" % [MAIN_SCENE_PATH, configured_main]
	)

	if not ResourceLoader.exists(MAIN_SCENE_PATH):
		failures.append("Main scene does not exist: %s" % MAIN_SCENE_PATH)
		_finish()
		return

	var packed: PackedScene = load(MAIN_SCENE_PATH) as PackedScene
	if packed == null:
		failures.append("Failed to load PackedScene: %s" % MAIN_SCENE_PATH)
		_finish()
		return

	_main = packed.instantiate() as Control
	if _main == null:
		failures.append("Main scene root is not a Control")
		_finish()
		return

	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	if _main != null:
		_test_initial_state(_main)
		_test_debug_reveal_toggle(_main)
		_test_view_navigation(_main)
		_test_multi_hop_order_and_event_log(_main)
		_test_mid_jump_reroute(_main)
		root.remove_child(_main)
		_main.free()
		_main = null
	_finish()
	return true


func _finish() -> void:
	_done = true
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _test_initial_state(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	var engine: SimulationEngine = main.get("engine") as SimulationEngine
	_check(state != null, "Main should hold a non-null WorldState")
	_check(engine != null, "Main should hold a non-null SimulationEngine")
	if state == null or engine == null:
		return

	_check(bool(main.get("paused")) == true, "Main should start paused")
	_check(state.tick == 0, "Sandbox should start at tick 0, got %d" % state.tick)
	_check(state.systems.size() == 30, "Sandbox should have 30 systems, got %d" % state.systems.size())
	_check(state.fleets.size() == 1, "Sandbox should have 1 starter fleet, got %d" % state.fleets.size())
	_check(state.fleets.has(1), "Starter fleet should have id 1")
	if state.fleets.has(1):
		var fleet: Fleet = state.fleets[1]
		_check(
			fleet.system_id == state.home_system_id,
			"Starter fleet should start in home_system_id (%d), got %d" % [state.home_system_id, fleet.system_id]
		)
		_check(not fleet.in_transit, "Starter fleet should start idle")
		_check(fleet.ship_ids.size() == 1, "Starter fleet should have 1 ship")

	_check(
		bool(main.get("debug_reveal_all")) == true,
		"Debug: Reveal Galaxy should default to true for pre-launch testing"
	)
	var visible_ids: Array[int] = main.call("get_visible_system_ids")
	_check(
		visible_ids.size() == 30,
		"With Debug: Reveal Galaxy true, all 30 systems should be visible, got %d" % visible_ids.size()
	)


func _test_debug_reveal_toggle(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	if state == null:
		return

	main.call("set_debug_reveal_all", false)
	_check(bool(main.get("debug_reveal_all")) == false, "Debug: Reveal Galaxy should toggle to false")

	var restricted_ids: Array[int] = main.call("get_visible_system_ids")
	_check(
		restricted_ids.has(state.home_system_id),
		"Restricted visibility must include home_system_id"
	)
	_check(
		restricted_ids.size() > 1 and restricted_ids.size() < 30,
		"Restricted visibility should show local neighborhood (< 30), got %d" % restricted_ids.size()
	)

	# Check that a non-home visible system hides planet deposits when unrevealed.
	var neighbor_sys_id: int = -1
	for sys_id: int in restricted_ids:
		if sys_id != state.home_system_id:
			var sys: StarSystem = state.systems[sys_id]
			if not sys.planet_ids.is_empty():
				neighbor_sys_id = sys_id
				break
	if neighbor_sys_id != -1:
		var neighbor_sys: StarSystem = state.systems[neighbor_sys_id]
		var planet_id: int = neighbor_sys.planet_ids[0]
		main.call("open_planet", planet_id)
		var planet_view: Control = main.get("planet_view") as Control
		_check(planet_view != null, "Main should expose planet_view")
		_check(
			str(main.get("active_view")) != "planet" and int(main.get("selected_planet_id")) != planet_id,
			"Unexplored planet should not open when Debug Reveal is false"
		)
		if planet_view != null:
			# Explore the neighbor in this fixture to verify the next visibility level.
			state.system_knowledge[neighbor_sys_id] = "explored"
			main.call("open_planet", planet_id)
			var dep_text: String = str(planet_view.call("get_deposits_text"))
			_check(
				str(main.get("active_view")) == "planet" and dep_text.contains("Unrevealed"),
				"Non-home planet deposits should be hidden when Debug Reveal is false, got: %s" % dep_text
			)
			state.system_knowledge[neighbor_sys_id] = "known"
			main.call("open_system", state.home_system_id)

	main.call("set_debug_reveal_all", true)
	var all_ids: Array[int] = main.call("get_visible_system_ids")
	_check(
		all_ids.size() == 30,
		"Toggling Debug: Reveal Galaxy back to true should reveal all 30 systems, got %d" % all_ids.size()
	)

	# Verify toggling Reveal off while viewing a distant system snaps back to home and Galaxy view.
	var distant_sys_id: int = -1
	for sys_id: int in all_ids:
		if not restricted_ids.has(sys_id):
			distant_sys_id = sys_id
			break
	_check(distant_sys_id != -1, "Should find a distant system outside the local neighborhood")
	if distant_sys_id != -1:
		main.call("open_system", distant_sys_id)
		_check(int(main.get("selected_system_id")) == distant_sys_id, "Should open distant system while revealed")
		main.call("set_debug_reveal_all", false)
		_check(
			int(main.get("selected_system_id")) == state.home_system_id,
			"Toggling Reveal off from a distant system should snap selection to home_system_id"
		)
		_check(
			str(main.get("active_view")) == "galaxy",
			"Toggling Reveal off from a distant system view should return active_view to 'galaxy'"
		)
		main.call("set_debug_reveal_all", true)


func _test_view_navigation(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	if state == null:
		return

	main.call("show_galaxy_view")
	_check(str(main.get("active_view")) == "galaxy", "Expected active_view='galaxy'")

	main.call("open_system", state.home_system_id)
	_check(str(main.get("active_view")) == "system", "Expected active_view='system'")
	_check(
		int(main.get("selected_system_id")) == state.home_system_id,
		"Expected selected_system_id == home_system_id"
	)

	var home_sys: StarSystem = state.systems[state.home_system_id]
	_check(not home_sys.planet_ids.is_empty(), "Home system should have at least one planet")
	if not home_sys.planet_ids.is_empty():
		var target_planet_id: int = home_sys.planet_ids[0]
		main.call("open_planet", target_planet_id)
		_check(str(main.get("active_view")) == "planet", "Expected active_view='planet'")
		_check(
			int(main.get("selected_planet_id")) == target_planet_id,
			"Expected selected_planet_id == %d" % target_planet_id
		)


func _find_multi_hop_target(engine: SimulationEngine, origin_id: int, min_hops: int) -> int:
	var sys_ids: Array = engine.state.systems.keys()
	sys_ids.sort()
	for raw_id: Variant in sys_ids:
		var cand_id: int = int(raw_id)
		if cand_id == origin_id:
			continue
		var route: Array[Dictionary] = engine.find_route(origin_id, cand_id)
		if route.size() >= min_hops:
			return cand_id
	return -1


func _test_multi_hop_order_and_event_log(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	var engine: SimulationEngine = main.get("engine") as SimulationEngine
	var fleet_panel: Control = main.get("fleet_panel") as Control
	var event_log_panel: Control = main.get("event_log_panel") as Control
	_check(fleet_panel != null, "Main should expose fleet_panel")
	_check(event_log_panel != null, "Main should expose event_log_panel")
	if state == null or engine == null or fleet_panel == null or event_log_panel == null:
		return

	var fleet: Fleet = state.fleets[1]
	var dest_id: int = _find_multi_hop_target(engine, fleet.system_id, 2)
	_check(dest_id != -1, "Should find a multi-hop destination (>= 2 hops) from home system")
	if dest_id == -1:
		return

	fleet_panel.call("select_destination_system", dest_id)
	var preview: String = str(fleet_panel.call("get_route_preview_text"))
	_check(
		not preview.is_empty() and not preview.contains("Unreachable"),
		"Route preview should describe valid route, got: %s" % preview
	)

	fleet_panel.call("issue_move_order")
	_check(
		state.command_queue.size() == 1,
		"Issuing MoveFleet via UI should enqueue 1 Command, got %d" % state.command_queue.size()
	)

	# Step one tick manually (+1 Tick) to depart, then drive remaining ticks via _process.
	main.call("step_single_tick")
	_check(state.tick == 1, "Single-step should advance tick to 1, got %d" % state.tick)
	_check(fleet.in_transit, "Fleet 1 should be in transit after departure tick")

	main.call("set_speed_multiplier", 5)
	main.call("set_paused", false)
	var guard_frames: int = 0
	while fleet.in_transit and guard_frames < 200:
		main._process(1.0)
		guard_frames += 1
	main.call("set_paused", true)

	_check(
		not fleet.in_transit and fleet.system_id == dest_id,
		"Fleet 1 should arrive at destination %d, ended at %d (in_transit=%s)" % [
			dest_id, fleet.system_id, str(fleet.in_transit)
		]
	)

	var departed_count: int = 0
	var passed_count: int = 0
	var arrived_count: int = 0
	for ev: SimEvent in state.event_log:
		if ev.event_type == SimEvent.TYPE_FLEET_DEPARTED:
			departed_count += 1
		elif ev.event_type == SimEvent.TYPE_FLEET_PASSED_THROUGH:
			passed_count += 1
		elif ev.event_type == SimEvent.TYPE_FLEET_ARRIVED:
			arrived_count += 1

	_check(departed_count >= 1, "Event log should record FleetDeparted")
	_check(passed_count >= 1, "Event log should record FleetPassedThrough for multi-hop journey")
	_check(arrived_count >= 1, "Event log should record FleetArrived")

	var displayed_all: Array[String] = event_log_panel.call("get_displayed_entries")
	var has_passed_when_shown: bool = false
	for line: String in displayed_all:
		if line.contains(SimEvent.TYPE_FLEET_PASSED_THROUGH):
			has_passed_when_shown = true
			break
	_check(has_passed_when_shown, "Event log UI should show FleetPassedThrough by default")

	var raw_log_size_before: int = state.event_log.size()
	event_log_panel.call("set_show_pass_through", false)
	var displayed_filtered: Array[String] = event_log_panel.call("get_displayed_entries")
	var has_passed_when_hidden: bool = false
	for line: String in displayed_filtered:
		if line.contains(SimEvent.TYPE_FLEET_PASSED_THROUGH):
			has_passed_when_hidden = true
			break
	_check(not has_passed_when_hidden, "Event log UI should hide FleetPassedThrough when filter is off")
	_check(
		state.event_log.size() == raw_log_size_before,
		"Toggling pass-through filter must not mutate state.event_log"
	)

	event_log_panel.call("set_show_pass_through", true)


func _test_mid_jump_reroute(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	var engine: SimulationEngine = main.get("engine") as SimulationEngine
	var fleet_panel: Control = main.get("fleet_panel") as Control
	if state == null or engine == null or fleet_panel == null:
		return

	var fleet: Fleet = state.fleets[1]
	# Refill the test fixture so this test isolates the mid-jump reroute controls.
	for ship_id: int in fleet.ship_ids:
		var ship: Ship = state.ships[ship_id] as Ship
		var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
		ship.fuel = design.fuel_capacity
	var dest_a: int = _find_multi_hop_target(engine, fleet.system_id, 2)
	_check(dest_a != -1, "Should find multi-hop dest_a for reroute test")
	if dest_a == -1:
		return

	fleet_panel.call("select_destination_system", dest_a)
	fleet_panel.call("issue_move_order")
	main.call("step_single_tick")
	_check(fleet.in_transit, "Fleet should be in transit before reroute")
	if not fleet.in_transit:
		return

	# Pick a new destination distinct from dest_a and the current jump's endpoint.
	var jump_end_id: int = fleet.destination_system_id
	var dest_b: int = -1
	var sys_ids: Array = state.systems.keys()
	sys_ids.sort()
	for raw_id: Variant in sys_ids:
		var cand_id: int = int(raw_id)
		if cand_id != dest_a and cand_id != jump_end_id and cand_id != fleet.system_id:
			var route: Array[Dictionary] = engine.find_route(jump_end_id, cand_id)
			if not route.is_empty():
				dest_b = cand_id
				break

	_check(dest_b != -1, "Should find alternate reroute target dest_b")
	if dest_b == -1:
		return

	fleet_panel.call("select_destination_system", dest_b)
	fleet_panel.call("issue_move_order")

	var guard_ticks: int = 0
	while fleet.in_transit and guard_ticks < 500:
		main.call("step_single_tick")
		guard_ticks += 1

	var redirected_found: bool = false
	for ev: SimEvent in state.event_log:
		if ev.event_type == SimEvent.TYPE_FLEET_REDIRECTED and int(ev.data.get("destination_system_id", -1)) == dest_b:
			redirected_found = true
			break

	_check(redirected_found, "Mid-jump reroute through UI should emit FleetRedirected")
	_check(
		not fleet.in_transit and fleet.system_id == dest_b,
		"Redirected fleet should arrive at dest_b (%d), ended at %d" % [dest_b, fleet.system_id]
	)
