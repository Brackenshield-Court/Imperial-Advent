class_name FleetPanel
extends VBoxContainer
## Displays fleets, ships, live route previews (read-only), and MoveFleet order controls.

signal fleet_selected(fleet_id: int)
signal move_order_requested(fleet_id: int, destination_system_id: int)
signal survey_order_requested(fleet_id: int)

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

var _fleet_ids: Array[int] = []
var _selected_fleet_id: int = -1
var _dest_system_ids: Array[int] = []
var _selected_dest_id: int = -1
var _cached_state: WorldState = null
var _cached_engine: SimulationEngine = null
var _reveal_all: bool = true


func _init() -> void:
	name = "FleetPanel"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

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


func _refresh_selected_fleet(
	state: WorldState,
	engine: SimulationEngine,
	visible_system_ids: Array[int],
	paused: bool
) -> void:
	if _selected_fleet_id == -1 or not state.fleets.has(_selected_fleet_id):
		_status_label.text = "No fleet selected."
		_hauling_label.text = ""
		_ships_label.text = ""
		_dest_selector.clear()
		_dest_system_ids.clear()
		_selected_dest_id = -1
		_preview_label.text = ""
		_issue_button.disabled = true
		_hint_label.text = ""
		_survey_button.disabled = true
		_survey_label.text = ""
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
