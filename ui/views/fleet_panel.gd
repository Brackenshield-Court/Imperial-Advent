class_name FleetPanel
extends VBoxContainer
## Displays fleets, ships, live route previews (read-only), and MoveFleet order controls.

signal fleet_selected(fleet_id: int)
signal move_order_requested(fleet_id: int, destination_system_id: int)
signal survey_order_requested(fleet_id: int)
signal logistics_command_queued

var _fleet_list: ItemList
var _status_label: Label
var _hauling_label: Label
var _ships_label: Label
var _dest_selector: OptionButton
var _preview_label: Label
var _issue_button: Button
var _hint_label: Label
var _survey_button: Button
var _survey_label: Label

var _mode_button: Button
var _manual_box: VBoxContainer
var _manual_planet: OptionButton
var _manual_resource: OptionButton
var _manual_amount: SpinBox
var _load_button: Button
var _unload_button: Button
var _manual_hint: Label

var _fleet_ids: Array[int] = []
var _selected_fleet_id: int = -1
var _dest_system_ids: Array[int] = []
var _selected_dest_id: int = -1
var _cached_state: WorldState = null
var _cached_engine: SimulationEngine = null
var _reveal_all: bool = true

var _colonize_box: VBoxContainer
var _colonize_planet: OptionButton
var _colonize_button: Button
var _outpost_button: Button

var _reinforce_box: VBoxContainer
var _reinforce_label: Label
var _template_class: OptionButton
var _template_count: SpinBox
var _template_button: Button
var _reinforce_toggle: Button
var _merge_selector: OptionButton
var _merge_button: Button
var _scroll: ScrollContainer
var _content: VBoxContainer


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN or what == NOTIFICATION_CHILD_ORDER_CHANGED:
		_adopt_children()


func _adopt_children() -> void:
	if _content == null:
		return
	for child: Node in get_children():
		if child == _scroll:
			continue
		remove_child(child)
		_content.add_child(child)


func _init() -> void:
	name = "FleetPanel"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Contents live in their own vertical scroll so the dock never raises the
	# window's minimum height. Some sections are built lazily, so children added
	# later are moved into the scroll on the next notification.
	_scroll = ScrollContainer.new()
	_scroll.name = "FleetPanelScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_content = VBoxContainer.new()
	_content.name = "FleetPanelContent"
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_content)

	var title: Label = Label.new()
	title.text = "Fleets & Orders"
	add_child(title)

	_fleet_list = ItemList.new()
	_fleet_list.custom_minimum_size = Vector2(0, 90)
	_fleet_list.item_selected.connect(_on_fleet_item_selected)
	add_child(_fleet_list)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status_label)

	_hauling_label = Label.new()
	_hauling_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_hauling_label)
	_build_logistics_controls()
	_build_reinforcement_controls()

	var ships_title: Label = Label.new()
	ships_title.text = "Ships"
	add_child(ships_title)

	_ships_label = Label.new()
	_ships_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_ships_label)

	var order_title: Label = Label.new()
	order_title.text = "Move Order Destination"
	add_child(order_title)

	_dest_selector = OptionButton.new()
	_dest_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dest_selector.item_selected.connect(_on_dest_item_selected)
	add_child(_dest_selector)

	_preview_label = Label.new()
	_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_preview_label)

	_issue_button = Button.new()
	_issue_button.text = "Issue Move Order"
	_issue_button.pressed.connect(issue_move_order)
	add_child(_issue_button)

	_hint_label = Label.new()
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_hint_label)

	_survey_button = Button.new()
	_survey_button.text = "Survey System"
	_survey_button.disabled = true
	_survey_button.pressed.connect(issue_survey_order)
	add_child(_survey_button)

	_survey_label = Label.new()
	_survey_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_survey_label)


func refresh(
	state: WorldState,
	engine: SimulationEngine,
	visible_system_ids: Array[int],
	selected_fleet_id: int,
	paused: bool,
	reveal_all: bool = true
) -> void:
	_cached_state = state
	_reveal_all = reveal_all
	_cached_engine = engine
	_selected_fleet_id = selected_fleet_id

	_fleet_ids.clear()
	var keys: Array = state.fleets.keys()
	keys.sort()
	for raw_key: Variant in keys:
		_fleet_ids.append(int(raw_key))

	_fleet_list.clear()
	var selected_idx: int = -1
	for i: int in _fleet_ids.size():
		var f_id: int = _fleet_ids[i]
		var fleet: Fleet = state.fleets[f_id]
		var state_tag: String = "In transit" if fleet.in_transit else "Idle"
		_fleet_list.add_item("[%d] %s (%s)" % [fleet.id, fleet.name, state_tag])
		if f_id == _selected_fleet_id:
			selected_idx = i

	if selected_idx != -1:
		_fleet_list.select(selected_idx)
	elif not _fleet_ids.is_empty():
		_selected_fleet_id = _fleet_ids[0]
		_fleet_list.select(0)
	else:
		_selected_fleet_id = -1

	_refresh_selected_fleet(state, engine, visible_system_ids, paused)
	_refresh_reinforcement(state, _selected_fleet())


func _refresh_selected_fleet(
	state: WorldState,
	engine: SimulationEngine,
	visible_system_ids: Array[int],
	paused: bool
) -> void:
	if _selected_fleet_id == -1 or not state.fleets.has(_selected_fleet_id):
		_status_label.text = "No fleet selected."
		_hauling_label.text = ""
		_mode_button.visible = false
		_manual_box.visible = false
		_ships_label.text = ""
		_reinforce_box.visible = false
		_dest_selector.clear()
		_dest_system_ids.clear()
		_selected_dest_id = -1
		_preview_label.text = ""
		_issue_button.disabled = true
		_hint_label.text = ""
		_survey_button.disabled = true
		_survey_label.text = ""
		_colonize_box.visible = false
		return

	var fleet: Fleet = state.fleets[_selected_fleet_id]
	if fleet.in_transit:
		var next_name: String = _system_name(state, fleet.destination_system_id)
		var final_name: String = _system_name(state, fleet.final_destination_system_id)
		var hops_left: int = 1 + fleet.remaining_route.size()
		_status_label.text = "In transit -> %s (arrives tick %d) | Final: %s (%d hops left)" % [
			next_name,
			fleet.arrival_tick,
			final_name,
			hops_left,
		]
	else:
		_status_label.text = "Stationed at %s" % _system_name(state, fleet.system_id)

	_refresh_hauling(state, fleet)
	_refresh_survey(state, fleet)
	_refresh_colonize(state, fleet)

	var ship_lines: Array[String] = []
	for ship_id: int in fleet.ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id]
		var design_name: String = "Unknown"
		var max_hull: float = 100.0
		var max_fuel: int = 0
		if state.ship_designs.has(ship.design_id):
			var design: ShipDesign = state.ship_designs[ship.design_id]
			design_name = design.name
			max_hull = design.max_hull
			max_fuel = design.fuel_capacity
		ship_lines.append("%s (%s) — Hull %.0f/%.0f | Fuel %d/%d" % [
			ship.name,
			design_name,
			ship.current_hull,
			max_hull,
			ship.fuel,
			max_fuel,
		])
	_ships_label.text = "\n".join(ship_lines) if not ship_lines.is_empty() else "No ships"
	var jumps: int = MovementSystem.fleet_max_jumps(state, fleet)
	if jumps < 0:
		_ships_label.text += "\nFleet range: No fuel required"
	else:
		_ships_label.text += "\nFleet range: %d jumps (weakest ship)" % jumps

	# Populate destination selector with visible systems.
	var prev_dest: int = _selected_dest_id
	_dest_selector.clear()
	_dest_system_ids.clear()
	var sorted_visible: Array[int] = visible_system_ids.duplicate()
	sorted_visible.sort()
	var matched_idx: int = -1
	for sys_id: int in sorted_visible:
		if not state.systems.has(sys_id):
			continue
		if not fleet.in_transit and sys_id == fleet.system_id:
			continue
		var sys: StarSystem = state.systems[sys_id]
		var idx: int = _dest_system_ids.size()
		_dest_system_ids.append(sys_id)
		_dest_selector.add_item("[%d] %s" % [sys.id, _system_name(state, sys_id)], sys_id)
		if sys_id == prev_dest:
			matched_idx = idx

	if matched_idx != -1:
		_dest_selector.select(matched_idx)
		_selected_dest_id = prev_dest
	elif not _dest_system_ids.is_empty():
		_dest_selector.select(0)
		_selected_dest_id = _dest_system_ids[0]
	else:
		_selected_dest_id = -1

	_update_route_preview(state, engine)

	if paused and not state.command_queue.is_empty():
		_hint_label.text = "Order queued for tick %d — unpause or press +1 Tick" % state.tick
	else:
		_hint_label.text = ""


func _refresh_survey(state: WorldState, fleet: Fleet) -> void:
	var knowledge: String = state.get_system_knowledge(fleet.system_id)
	if fleet.survey_ticks_remaining > 0:
		_survey_label.text = "Surveying: %d/%dt" % [fleet.survey_ticks_remaining, ExplorationSystem.SURVEY_TICKS]
	else:
		_survey_label.text = "System knowledge: %s" % knowledge.capitalize()
	var can_survey: bool = (
		not fleet.in_transit
		and fleet.survey_ticks_remaining <= 0
		and ExplorationSystem.fleet_has_scout(state, fleet)
		and ExplorationSystem.knowledge_rank(knowledge) < ExplorationSystem.knowledge_rank(ExplorationSystem.KNOWLEDGE_SURVEYED)
		and not state.system_knowledge.is_empty()
	)
	_survey_button.disabled = not can_survey


func issue_survey_order() -> void:
	if _selected_fleet_id == -1 or _survey_button.disabled:
		return
	survey_order_requested.emit(_selected_fleet_id)


func _refresh_hauling(state: WorldState, fleet: Fleet) -> void:
	var items: Array[String] = []
	var keys: Array = fleet.cargo.keys()
	keys.sort()
	for key: Variant in keys:
		var amount: int = int(fleet.cargo[key])
		if amount > 0:
			items.append("%d %s" % [amount, str(key)])
	var cargo_text: String = ", ".join(items) if not items.is_empty() else "empty"
	var job_text: String = "none"
	if not fleet.haul_job.is_empty():
		var job: Dictionary = fleet.haul_job
		var phase: String = str(job.get("phase", ""))
		var phase_text: String = "to pickup" if phase == "to_pickup" else "to dropoff"
		job_text = "%d %s from %s -> %s (%s)" % [
			int(job.get("amount", 0)),
			str(job.get("resource_id", "")),
			_planet_name(state, int(job.get("source_planet_id", -1))),
			_planet_name(state, int(job.get("dest_planet_id", -1))),
			phase_text,
		]
	var decision: String = fleet.last_haul_decision if not fleet.last_haul_decision.is_empty() else "none"
	_hauling_label.text = "Auto-Haul: %s\nCargo: %s (%d/%d)\nHaul Job: %s\nLast Decision: %s" % [
		"ON" if fleet.auto_haul else "OFF",
		cargo_text,
		fleet.get_cargo_used(),
		fleet.get_cargo_capacity(state),
		job_text,
		decision,
	]
	_refresh_logistics_controls(state, fleet)


func _planet_name(state: WorldState, planet_id: int) -> String:
	if state.planets.has(planet_id):
		var planet: Planet = state.planets[planet_id] as Planet
		if not _reveal_all and not state.system_knowledge.is_empty() and state.get_system_knowledge(planet.system_id) == ExplorationSystem.KNOWLEDGE_UNKNOWN:
			return "Unknown system"
		return planet.name
	return "Planet %d" % planet_id


func _update_route_preview(state: WorldState, engine: SimulationEngine) -> void:
	if _selected_fleet_id == -1 or not state.fleets.has(_selected_fleet_id) or _selected_dest_id == -1:
		_preview_label.text = "No destination selected."
		_issue_button.disabled = true
		return

	var fleet: Fleet = state.fleets[_selected_fleet_id]
	var origin_id: int = fleet.destination_system_id if fleet.in_transit else fleet.system_id

	if fleet.in_transit and _selected_dest_id == fleet.destination_system_id:
		_preview_label.text = "Reroute: Stop at %s after current jump (arrives tick %d)\n%s" % [
			_system_name(state, fleet.destination_system_id),
			fleet.arrival_tick,
			_fuel_preview(state, fleet, 0),
		]
		_issue_button.disabled = false
		return

	var route: Array[Dictionary] = engine.find_route(origin_id, _selected_dest_id)
	if route.is_empty():
		_preview_label.text = "Unreachable"
		_issue_button.disabled = true
		return

	var hop_names: Array[String] = [_system_name(state, origin_id)]
	var total_ticks: int = 0
	for hop: Dictionary in route:
		var to_id: int = int(hop["to_system_id"])
		total_ticks += int(hop["travel_ticks"])
		hop_names.append(_system_name(state, to_id))

	var prefix: String = "Reroute after %s: " % _system_name(state, origin_id) if fleet.in_transit else "Route: "
	_preview_label.text = "%s%s (%d hops, %d ticks)\n%s" % [
		prefix,
		" -> ".join(hop_names),
		route.size(),
		total_ticks,
		_fuel_preview(state, fleet, route.size()),
	]
	var max_jumps: int = MovementSystem.fleet_max_jumps(state, fleet)
	_issue_button.disabled = max_jumps >= 0 and route.size() > max_jumps


func _fuel_preview(state: WorldState, fleet: Fleet, hops: int) -> String:
	var max_jumps: int = MovementSystem.fleet_max_jumps(state, fleet)
	if max_jumps < 0:
		return "No fuel required"
	if hops > max_jumps:
		return "Insufficient fuel: route needs %d hops; weakest ship has range of %d jumps" % [hops, max_jumps]
	return "Fuel sufficient: route needs %d hops; weakest ship has range of %d jumps" % [hops, max_jumps]


func select_destination_system(system_id: int) -> void:
	for i: int in _dest_system_ids.size():
		if _dest_system_ids[i] == system_id:
			_dest_selector.select(i)
			_selected_dest_id = system_id
			if _cached_state != null and _cached_engine != null:
				_update_route_preview(_cached_state, _cached_engine)
			return


func get_route_preview_text() -> String:
	return _preview_label.text


func issue_move_order() -> void:
	if _selected_fleet_id == -1 or _selected_dest_id == -1 or _issue_button.disabled:
		return
	move_order_requested.emit(_selected_fleet_id, _selected_dest_id)


func show_queued_hint(target_tick: int) -> void:
	_hint_label.text = "Order queued for tick %d — unpause or press +1 Tick" % target_tick


func _system_name(state: WorldState, sys_id: int) -> String:
	if state.systems.has(sys_id):
		if not _reveal_all and not state.system_knowledge.is_empty() and state.get_system_knowledge(sys_id) == ExplorationSystem.KNOWLEDGE_UNKNOWN:
			return "Unknown system"
		return (state.systems[sys_id] as StarSystem).name
	return "System %d" % sys_id


func _on_fleet_item_selected(index: int) -> void:
	if index < 0 or index >= _fleet_ids.size():
		return
	_selected_fleet_id = _fleet_ids[index]
	fleet_selected.emit(_selected_fleet_id)


func _on_dest_item_selected(index: int) -> void:
	if index < 0 or index >= _dest_system_ids.size():
		return
	_selected_dest_id = _dest_system_ids[index]
	if _cached_state != null and _cached_engine != null:
		_update_route_preview(_cached_state, _cached_engine)


func _build_logistics_controls() -> void:
	_mode_button = Button.new()
	_mode_button.name = "AutoHaulToggle"
	_mode_button.text = "Switch to Auto"
	_mode_button.pressed.connect(_on_mode_pressed)
	_mode_button.visible = false
	add_child(_mode_button)

	_manual_box = VBoxContainer.new()
	_manual_box.name = "ManualCargoControls"
	add_child(_manual_box)
	var title: Label = Label.new()
	title.text = "Manual Cargo Transfer"
	_manual_box.add_child(title)

	var row: HFlowContainer = HFlowContainer.new()
	_manual_box.add_child(row)
	_manual_planet = OptionButton.new()
	_manual_planet.name = "ManualCargoPlanet"
	_manual_planet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_manual_planet.item_selected.connect(_on_manual_planet_selected)
	row.add_child(_manual_planet)
	_manual_resource = OptionButton.new()
	_manual_resource.name = "ManualCargoResource"
	_manual_resource.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_manual_resource)
	_manual_amount = SpinBox.new()
	_manual_amount.name = "ManualCargoAmount"
	_manual_amount.min_value = 1
	_manual_amount.max_value = 1000000
	_manual_amount.step = 1
	_manual_amount.value = 1
	_manual_amount.prefix = "Amount"
	_manual_amount.custom_minimum_size.x = 120
	row.add_child(_manual_amount)

	var buttons: HBoxContainer = HBoxContainer.new()
	_manual_box.add_child(buttons)
	_load_button = Button.new()
	_load_button.name = "ManualLoadButton"
	_load_button.text = "Load"
	_load_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_load_button.pressed.connect(_on_manual_transfer.bind(true))
	buttons.add_child(_load_button)
	_unload_button = Button.new()
	_unload_button.name = "ManualUnloadButton"
	_unload_button.text = "Unload"
	_unload_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_unload_button.pressed.connect(_on_manual_transfer.bind(false))
	buttons.add_child(_unload_button)
	_manual_hint = Label.new()
	_manual_hint.name = "ManualCargoHint"
	_manual_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_manual_box.add_child(_manual_hint)
	_manual_box.visible = false


static func _selected_meta(selector: OptionButton) -> String:
	var index: int = selector.selected
	if index < 0 or index >= selector.item_count:
		return ""
	return str(selector.get_item_metadata(index))


static func _fill_options(selector: OptionButton, values: Array[String], captions: Array[String]) -> void:
	var previous: String = _selected_meta(selector)
	var same: bool = selector.item_count == values.size()
	if same:
		for i: int in values.size():
			if str(selector.get_item_metadata(i)) != values[i] or selector.get_item_text(i) != captions[i]:
				same = false
				break
	if not same:
		selector.clear()
		for i: int in values.size():
			selector.add_item(captions[i])
			selector.set_item_metadata(i, values[i])
	var index: int = values.find(previous)
	if index >= 0:
		selector.select(index)
	elif not values.is_empty():
		selector.select(0)


func _pending_auto_mode(state: WorldState, fleet: Fleet) -> bool:
	var mode: bool = fleet.auto_haul
	for cmd: Command in state.command_queue:
		if cmd.command_type == Command.TYPE_SET_AUTO_HAUL and int(cmd.payload.get("fleet_id", -1)) == fleet.id:
			mode = bool(cmd.payload.get("enabled", mode))
	return mode


func _refresh_logistics_controls(state: WorldState, fleet: Fleet) -> void:
	var fuel: int = 0
	var capacity: int = 0
	for ship_id: int in fleet.ship_ids:
		if state.ships.has(ship_id):
			var ship: Ship = state.ships[ship_id] as Ship
			fuel += ship.fuel
			if state.ship_designs.has(ship.design_id):
				capacity += (state.ship_designs[ship.design_id] as ShipDesign).fuel_capacity
	var jumps: int = MovementSystem.fleet_max_jumps(state, fleet)
	var range_text: String = "no fuel required"
	if jumps >= 0:
		range_text = "%d jumps (full tank: %d)" % [jumps, MovementSystem.fleet_max_jumps_when_full(state, fleet)]
	_hauling_label.text = "Mode: %s | Fuel: %d/%d | Range: %s\n%s" % [
		"Auto" if fleet.auto_haul else "Manual", fuel, capacity, range_text, _hauling_label.text,
	]

	var next_mode: bool = _pending_auto_mode(state, fleet)
	_mode_button.visible = true
	_mode_button.disabled = _cached_engine == null
	_mode_button.text = "Switch to Manual" if next_mode else "Switch to Auto"
	var pending: bool = false
	var pending_transfers: int = 0
	for cmd: Command in state.command_queue:
		var fid: Variant = cmd.payload.get("fleet_id", null)
		if not (fid is int or fid is float) or int(fid) != fleet.id:
			continue
		if cmd.command_type == Command.TYPE_SET_AUTO_HAUL:
			pending = true
		elif not fleet.auto_haul and cmd.command_type in [Command.TYPE_HAUL_LOAD, Command.TYPE_HAUL_UNLOAD]:
			pending_transfers += 1
	if pending:
		_hauling_label.text += "\nPending: switch to %s" % ("Auto" if next_mode else "Manual")

	var planet_values: Array[String] = []
	var planet_captions: Array[String] = []
	if not fleet.auto_haul and not fleet.in_transit:
		var owned: Array[int] = []
		if state.systems.has(fleet.system_id):
			var system: StarSystem = state.systems[fleet.system_id] as StarSystem
			for planet_id: int in system.planet_ids:
				if state.planets.has(planet_id):
					var planet: Planet = state.planets[planet_id] as Planet
					if planet.owner_id == 1 and planet.system_id == fleet.system_id:
						owned.append(planet_id)
		owned.sort()
		for planet_id: int in owned:
			planet_values.append(str(planet_id))
			planet_captions.append(_planet_name(state, planet_id))
	_manual_box.visible = not planet_values.is_empty()
	if not _manual_box.visible:
		return
	_fill_options(_manual_planet, planet_values, planet_captions)
	_fill_manual_resources(state, fleet)
	_manual_hint.text = "Pending manual transfers: %d" % pending_transfers if pending_transfers > 0 else ""


func _fill_manual_resources(state: WorldState, fleet: Fleet) -> void:
	var resources: Array[String] = []
	var selected: String = _selected_meta(_manual_planet)
	var planet: Planet = null
	if selected.is_valid_int() and state.planets.has(int(selected)):
		planet = state.planets[int(selected)] as Planet
		for key: Variant in planet.stockpile:
			if planet.get_stockpile(str(key)) > 0:
				resources.append(str(key))
	for key: Variant in fleet.cargo:
		if int(fleet.cargo[key]) > 0 and not resources.has(str(key)):
			resources.append(str(key))
	resources.sort()
	var captions: Array[String] = []
	for resource_id: String in resources:
		var stock: int = planet.get_stockpile(resource_id) if planet != null else 0
		captions.append("%s (planet %d, cargo %d)" % [resource_id, stock, int(fleet.cargo.get(resource_id, 0))])
	_fill_options(_manual_resource, resources, captions)
	_load_button.disabled = _cached_engine == null or resources.is_empty()
	_unload_button.disabled = _cached_engine == null or fleet.cargo.is_empty()


func _selected_fleet() -> Fleet:
	if _cached_state == null or not _cached_state.fleets.has(_selected_fleet_id):
		return null
	return _cached_state.fleets[_selected_fleet_id] as Fleet


func _on_manual_planet_selected(_index: int) -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet != null:
		_fill_manual_resources(_cached_state, fleet)


func _on_mode_pressed() -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet == null or _cached_engine == null:
		return
	var enable: bool = not _pending_auto_mode(_cached_state, fleet)
	_cached_engine.enqueue_command(Command.set_auto_haul(_cached_state.tick, 0, fleet.id, enable))
	_after_logistics_order()


func _on_manual_transfer(loading: bool) -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet == null or _cached_engine == null or fleet.auto_haul or fleet.in_transit:
		return
	var planet_text: String = _selected_meta(_manual_planet)
	var resource_id: String = _selected_meta(_manual_resource)
	if not planet_text.is_valid_int() or resource_id.is_empty():
		return
	var amount: int = int(_manual_amount.value)
	var planet_id: int = int(planet_text)
	var cmd: Command
	if loading:
		cmd = Command.haul_load(_cached_state.tick, 0, fleet.id, planet_id, resource_id, amount)
	else:
		cmd = Command.haul_unload(_cached_state.tick, 0, fleet.id, planet_id, resource_id, amount)
	_cached_engine.enqueue_command(cmd)
	_after_logistics_order()


func _after_logistics_order() -> void:
	if not logistics_command_queued.get_connections().is_empty():
		logistics_command_queued.emit()
	else:
		var fleet: Fleet = _selected_fleet()
		if fleet != null:
			_refresh_hauling(_cached_state, fleet)


func _build_reinforcement_controls() -> void:
	_reinforce_box = VBoxContainer.new()
	_reinforce_box.name = "ReinforcementControls"
	add_child(_reinforce_box)
	var title: Label = Label.new()
	title.text = "Fleet Template & Reinforcement"
	_reinforce_box.add_child(title)
	_reinforce_label = Label.new()
	_reinforce_label.name = "ReinforcementSummary"
	_reinforce_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reinforce_box.add_child(_reinforce_label)

	var row: HFlowContainer = HFlowContainer.new()
	_reinforce_box.add_child(row)
	_template_class = OptionButton.new()
	_template_class.name = "FleetTemplateClass"
	row.add_child(_template_class)
	var classes: Dictionary = ContentLoader.load_ship_classes()
	var ids: Array = classes.keys()
	ids.sort()
	for key: Variant in ids:
		_template_class.add_item(str(key))
		_template_class.set_item_metadata(_template_class.item_count - 1, str(key))
	_template_count = SpinBox.new()
	_template_count.name = "FleetTemplateCount"
	_template_count.min_value = 0
	_template_count.max_value = 100
	_template_count.step = 1
	_template_count.prefix = "Target"
	_template_count.custom_minimum_size.x = 120
	row.add_child(_template_count)
	_template_button = Button.new()
	_template_button.name = "SetFleetTemplateButton"
	_template_button.text = "Set Template"
	_template_button.pressed.connect(_on_template_pressed)
	row.add_child(_template_button)

	_reinforce_toggle = Button.new()
	_reinforce_toggle.name = "AutoReinforceToggle"
	_reinforce_toggle.text = "Enable Auto-Reinforce"
	_reinforce_toggle.pressed.connect(_on_reinforce_toggle_pressed)
	_reinforce_box.add_child(_reinforce_toggle)

	var merge_row: HFlowContainer = HFlowContainer.new()
	_reinforce_box.add_child(merge_row)
	_merge_selector = OptionButton.new()
	_merge_selector.name = "MergeFleetSelector"
	merge_row.add_child(_merge_selector)
	_merge_button = Button.new()
	_merge_button.name = "MergeFleetButton"
	_merge_button.text = "Merge Into Selected"
	_merge_button.pressed.connect(_on_merge_pressed)
	merge_row.add_child(_merge_button)
	_reinforce_box.visible = false


func _refresh_reinforcement(state: WorldState, fleet: Fleet) -> void:
	_reinforce_box.visible = fleet != null
	if fleet == null:
		return
	var lines: Array[String] = []
	var keys: Array = fleet.target_composition.keys()
	keys.sort()
	for key: Variant in keys:
		lines.append("%s: %d" % [str(key), int(fleet.target_composition[key])])
	var template_text: String = ", ".join(lines) if not lines.is_empty() else "none"
	var summary: String = "Template: %s\nAuto-Reinforce: %s" % [template_text, "ON" if fleet.auto_reinforce else "OFF"]
	if fleet.reinforce_target_fleet_id > 0:
		summary += "\nReinforcing Fleet #%d" % fleet.reinforce_target_fleet_id
	if not fleet.reinforce_status.is_empty():
		summary += "\nReinforcement status: %s" % fleet.reinforce_status
	if fleet.stuck_reason != "":
		summary += "\nStuck: %s (%d idle ticks)" % [fleet.stuck_reason, fleet.idle_ticks]
	_reinforce_label.text = summary
	_reinforce_toggle.text = "Disable Auto-Reinforce" if fleet.auto_reinforce else "Enable Auto-Reinforce"
	_reinforce_toggle.disabled = _cached_engine == null
	_template_button.disabled = _cached_engine == null or _template_class.item_count == 0

	var previous: int = -1
	if _merge_selector.selected >= 0 and _merge_selector.selected < _merge_selector.item_count:
		previous = int(_merge_selector.get_item_metadata(_merge_selector.selected))
	_merge_selector.clear()
	var ids: Array = state.fleets.keys()
	ids.sort()
	if not fleet.in_transit:
		for key: Variant in ids:
			var other: Fleet = state.fleets[key] as Fleet
			if other.id == fleet.id or other.in_transit or other.system_id != fleet.system_id:
				continue
			_merge_selector.add_item("%s (#%d)" % [other.name, other.id])
			_merge_selector.set_item_metadata(_merge_selector.item_count - 1, other.id)
			if other.id == previous:
				_merge_selector.select(_merge_selector.item_count - 1)
	_merge_button.disabled = _cached_engine == null or _merge_selector.item_count == 0
	_merge_selector.visible = _merge_selector.item_count > 0
	_merge_button.visible = _merge_selector.item_count > 0


func _on_template_pressed() -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet == null or _cached_engine == null or _template_class.selected < 0:
		return
	var class_id: String = str(_template_class.get_item_metadata(_template_class.selected))
	_cached_engine.enqueue_command(Command.set_fleet_template(
		_cached_state.tick, 0, fleet.id, class_id, int(_template_count.value)
	))
	_after_logistics_order()


func _on_reinforce_toggle_pressed() -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet == null or _cached_engine == null:
		return
	_cached_engine.enqueue_command(Command.set_auto_reinforce(_cached_state.tick, 0, fleet.id, not fleet.auto_reinforce))
	_after_logistics_order()


func _on_merge_pressed() -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet == null or _cached_engine == null or _merge_selector.selected < 0:
		return
	var source_id: int = int(_merge_selector.get_item_metadata(_merge_selector.selected))
	_cached_engine.enqueue_command(Command.merge_fleets(_cached_state.tick, 0, source_id, fleet.id))
	_after_logistics_order()


func _build_colonize_controls() -> void:
	_colonize_box = VBoxContainer.new()
	_colonize_box.name = "ColonizeControls"
	add_child(_colonize_box)
	var row: HBoxContainer = HBoxContainer.new()
	_colonize_box.add_child(row)
	_colonize_planet = OptionButton.new()
	_colonize_planet.name = "ColonizePlanetSelector"
	_colonize_planet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colonize_planet.item_selected.connect(_on_colonize_planet_selected)
	row.add_child(_colonize_planet)
	_colonize_button = Button.new()
	_colonize_button.name = "FleetColonizeButton"
	_colonize_button.text = "Colonize"
	_colonize_button.pressed.connect(_on_fleet_colonize.bind("colony"))
	row.add_child(_colonize_button)
	_outpost_button = Button.new()
	_outpost_button.name = "FleetOutpostButton"
	_outpost_button.text = "Establish Outpost"
	_outpost_button.pressed.connect(_on_fleet_colonize.bind("outpost"))
	row.add_child(_outpost_button)
	_colonize_box.visible = false


func _refresh_colonize(state: WorldState, fleet: Fleet) -> void:
	if _colonize_box == null:
		_build_colonize_controls()
	var surveyed: bool = state.system_knowledge.is_empty() or state.get_system_knowledge(fleet.system_id) == ExplorationSystem.KNOWLEDGE_SURVEYED
	var has_colony: bool = PlanetView._fleet_has_role(state, fleet, "colony")
	var has_outpost: bool = PlanetView._fleet_has_role(state, fleet, "outpost")
	if fleet.in_transit or not surveyed or not (has_colony or has_outpost) or not state.systems.has(fleet.system_id):
		_colonize_box.visible = false
		return
	var previous: String = _selected_meta(_colonize_planet)
	var ids: Array[int] = (state.systems[fleet.system_id] as StarSystem).planet_ids.duplicate()
	ids.sort()
	var values: Array[String] = []
	var captions: Array[String] = []
	for planet_id: int in ids:
		if not state.planets.has(planet_id):
			continue
		var planet: Planet = state.planets[planet_id] as Planet
		var colony_target: bool = planet.is_surface() and (planet.owner_id == 0 or (planet.owner_id == 1 and planet.settlement_type == "outpost"))
		if planet.owner_id != 0 and not colony_target:
			continue
		values.append(str(planet_id))
		captions.append("%s (%s) — %s" % [planet.name, planet.planet_type, PlanetView.settlement_label(planet)])
	if values.is_empty():
		_colonize_box.visible = false
		return
	_colonize_box.visible = true
	_fill_options(_colonize_planet, values, captions)
	var index: int = values.find(previous)
	_colonize_planet.select(index if index >= 0 else 0)
	_update_colonize_buttons(state, fleet)


func _update_colonize_buttons(state: WorldState, fleet: Fleet) -> void:
	var planet_text: String = _selected_meta(_colonize_planet)
	if not planet_text.is_valid_int() or not state.planets.has(int(planet_text)):
		_colonize_button.disabled = true
		_outpost_button.disabled = true
		return
	var planet: Planet = state.planets[int(planet_text)] as Planet
	var colony_target: bool = planet.is_surface() and (planet.owner_id == 0 or (planet.owner_id == 1 and planet.settlement_type == "outpost"))
	_colonize_button.visible = PlanetView._fleet_has_role(state, fleet, "colony")
	_outpost_button.visible = PlanetView._fleet_has_role(state, fleet, "outpost")
	_colonize_button.disabled = _cached_engine == null or not colony_target
	_outpost_button.disabled = _cached_engine == null or planet.owner_id != 0


func _on_colonize_planet_selected(_index: int) -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet != null:
		_update_colonize_buttons(_cached_state, fleet)


func _on_fleet_colonize(mode: String) -> void:
	var fleet: Fleet = _selected_fleet()
	if fleet == null or _cached_engine == null:
		return
	var planet_text: String = _selected_meta(_colonize_planet)
	if not planet_text.is_valid_int():
		return
	_cached_engine.enqueue_command(Command.colonize_planet(_cached_state.tick, 0, fleet.id, int(planet_text), mode))
	_after_logistics_order()
