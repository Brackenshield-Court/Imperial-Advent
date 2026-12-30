extends SceneTree
## Slice 9 UI checks: planet logistics controls, fleet controls, and event formatting.

var failures: Array[String] = []


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _node(parent: Node, node_name: String) -> Node:
	return parent.find_child(node_name, true, false)


func _select(selector: OptionButton, value: String) -> void:
	for i: int in selector.item_count:
		if str(selector.get_item_metadata(i)) == value:
			selector.select(i)
			selector.item_selected.emit(i)
			return
	_check(false, "Missing option %s in %s" % [value, selector.name])


func _init() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 5)
	var home: Planet = null
	for key: Variant in state.planets:
		if (state.planets[key] as Planet).owner_id == 1:
			home = state.planets[key]
	var design_id: int = -1
	for key: Variant in state.ship_designs:
		if (state.ship_designs[key] as ShipDesign).class_id == "TEST-hauler":
			design_id = int(key)
	var design: ShipDesign = state.ship_designs[design_id]
	var ship: Ship = Ship.new(2, "Test hauler", design_id)
	ship.fuel = design.fuel_capacity
	state.ships[2] = ship
	var ship_ids: Array[int] = [2]
	var fleet: Fleet = Fleet.new(2, "Test fleet", home.system_id, ship_ids)
	fleet.auto_haul = true
	state.fleets[2] = fleet
	var engine: SimulationEngine = SimulationEngine.new(state)

	var planet_view: Control = (load("res://ui/views/planet_view.gd") as Script).new() as Control
	var panel: Control = (load("res://ui/views/fleet_panel.gd") as Script).new() as Control
	var log_panel: Control = (load("res://ui/views/event_log_panel.gd") as Script).new() as Control
	root.add_child(planet_view)
	root.add_child(panel)
	root.add_child(log_panel)
	planet_view.call("bind_engine", engine)
	planet_view.call("refresh", state, home.id, true)

	_select(_node(planet_view, "LogisticsResourceSelector") as OptionButton, "fuel")
	(_node(planet_view, "StockTargetInput") as SpinBox).value = 20
	(_node(planet_view, "StockKeepInput") as SpinBox).value = 10
	(_node(planet_view, "SetStockTargetButton") as Button).pressed.emit()
	_check(state.command_queue.is_empty(), "UI must not queue a keep level below target")
	(_node(planet_view, "StockKeepInput") as SpinBox).value = 40
	(_node(planet_view, "StockPriorityInput") as SpinBox).value = 3
	planet_view.call("refresh", state, home.id, true)
	_check(int((_node(planet_view, "StockKeepInput") as SpinBox).value) == 40, "Refresh must preserve unsent edits")
	(_node(planet_view, "SetStockTargetButton") as Button).pressed.emit()
	(_node(planet_view, "RefuelReserveInput") as SpinBox).value = 60
	(_node(planet_view, "SetRefuelReserveButton") as Button).pressed.emit()
	_check(state.command_queue.size() == 2 and home.refuel_reserve == 0, "Planet controls only enqueue commands")
	engine.step()
	planet_view.call("refresh", state, home.id, true)
	var summary: String = (_node(planet_view, "LogisticsSummary") as Label).text
	_check(summary.contains("fuel — Target: 20 | Keep: 40 | Priority: 3"), "Planet summary shows stock levels: " + summary)
	_check(summary.contains("Refuel Reserve: 60 fuel"), "Planet summary shows refuel reserve")
	for key: Variant in state.planets:
		var other: Planet = state.planets[key]
		if other.owner_id != 1:
			planet_view.call("refresh", state, other.id, true)
			_check(not (_node(planet_view, "LogisticsControls") as Control).visible, "Unowned planet hides logistics controls")
			break

	var visible: Array[int] = [home.system_id]
	panel.call("refresh", state, engine, visible, fleet.id, false, true)
	var text: String = (panel.get("_hauling_label") as Label).text
	_check(text.contains("Mode: Auto") and text.contains("Fuel: 48/48") and text.contains("6 jumps"), "Fleet panel shows mode, fuel and range: " + text)
	_check(not (_node(panel, "ManualCargoControls") as Control).visible, "Automatic fleet hides manual cargo controls")
	(_node(panel, "AutoHaulToggle") as Button).pressed.emit()
	engine.step()
	panel.call("refresh", state, engine, visible, fleet.id, false, true)
	_check(not fleet.auto_haul and (_node(panel, "ManualCargoControls") as Control).visible, "Manual fleet shows manual cargo controls")

	_select(_node(panel, "ManualCargoResource") as OptionButton, "fuel")
	(_node(panel, "ManualCargoAmount") as SpinBox).value = 10
	(_node(panel, "ManualLoadButton") as Button).pressed.emit()
	engine.step()
	_check(int(fleet.cargo.get("fuel", 0)) == 10, "Load button transfers fuel to fleet")
	panel.call("refresh", state, engine, visible, fleet.id, false, true)
	(_node(panel, "ManualUnloadButton") as Button).pressed.emit()
	engine.step()
	_check(fleet.cargo.is_empty(), "Unload button returns cargo")
	panel.call("refresh", state, engine, visible, fleet.id, false, true)
	(_node(panel, "AutoHaulToggle") as Button).pressed.emit()
	engine.step()
	_check(fleet.auto_haul, "Toggle restores automatic mode")

	log_panel.call("refresh", state, true)
	var entries: Array[String] = log_panel.call("get_displayed_entries") as Array[String]
	var log_text: String = "\n".join(entries)
	_check(log_text.contains("set to 20 (keep 40, priority 3)"), "Log formats keep level")
	_check(log_text.contains("refuel reserve set to 60 fuel"), "Log formats refuel reserve")
	_check(log_text.contains("manually unloaded 10 fuel"), "Log formats manual unloading")

	for node: Control in [planet_view, panel, log_panel]:
		root.remove_child(node)
		node.free()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
