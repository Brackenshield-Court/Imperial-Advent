class_name PlanetView
extends VBoxContainer
## Displays one planet's metadata, resource deposits (subject to visibility), and local economy.

signal open_system_requested(system_id: int)
signal economy_command_queued

var _back_button: Button
var _header_label: Label
var _deposits_label: Label
var _overview_label: Label
var _stockpile_label: Label
var _buildings_label: Label
var _building_defs: Dictionary = {}
var _parent_system_id: int = -1
var _engine: SimulationEngine
var _state: WorldState
var _planet_id: int = -1
var _deposits_visible: bool = false
var _recipe_defs: Dictionary = {}
var _production_box: VBoxContainer
var _construction_box: VBoxContainer
var _queue_label: Label
var _build_selector: OptionButton
var _build_button: Button
var _pending_label: Label
var _recipe_rows: Dictionary = {}
var _ship_class_defs: Dictionary = {}
var _shipyard_box: VBoxContainer
var _shipyard_queue_label: Label
var _ship_selector: OptionButton
var _ship_button: Button
var _logistics_box: VBoxContainer
var _logistics_label: Label
var _logistics_resource: OptionButton
var _target_input: SpinBox
var _keep_input: SpinBox
var _priority_input: SpinBox
var _reserve_input: SpinBox
var _logistics_apply: Button
var _reserve_apply: Button
var _logistics_message: Label
var _logistics_resource_ids: Array[String] = []
var _logistics_context: String = ""
var _reserve_context: String = ""


func _init() -> void:
	name = "PlanetView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(top_row)

	_back_button = Button.new()
	_back_button.text = "< System"
	_back_button.pressed.connect(_on_back_pressed)
	top_row.add_child(_back_button)

	_header_label = Label.new()
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_label.text = "Planet View"
	top_row.add_child(_header_label)

	var dep_title: Label = Label.new()
	dep_title.text = "Resource Deposits"
	add_child(dep_title)

	_deposits_label = Label.new()
	_deposits_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_deposits_label)

	var sep: HSeparator = HSeparator.new()
	add_child(sep)

	_building_defs = ContentLoader.load_buildings()

	_overview_label = _add_text_label()

	var stock_title: Label = Label.new()
	stock_title.text = "Stockpile"
	add_child(stock_title)
	_stockpile_label = _add_text_label()

	var buildings_title: Label = Label.new()
	buildings_title.text = "Buildings"
	add_child(buildings_title)
	_buildings_label = _add_text_label()
	_build_production_controls()
	_build_logistics_controls()
	_build_shipyard_controls()


func _add_text_label() -> Label:
	var label: Label = Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(label)
	return label


func get_deposits_text() -> String:
	return _deposits_label.text


func refresh(state: WorldState, planet_id: int, deposits_visible: bool) -> void:
	if not state.planets.has(planet_id):
		_parent_system_id = -1
		_back_button.disabled = true
		_header_label.text = "No planet selected"
		_deposits_label.text = ""
		_overview_label.text = ""
		_stockpile_label.text = ""
		_buildings_label.text = ""
		_logistics_box.visible = false
		_logistics_context = ""
		_reserve_context = ""
		_clear_production_controls()
		return

	var planet: Planet = state.planets[planet_id]
	_parent_system_id = planet.system_id
	_back_button.disabled = not state.systems.has(_parent_system_id)
	if state.systems.has(_parent_system_id):
		var parent_sys: StarSystem = state.systems[_parent_system_id]
		_back_button.text = "< %s" % parent_sys.name
	else:
		_back_button.text = "< System"

	_header_label.text = "%s — Orbit %d | Type: %s | Size: %d" % [
		planet.name,
		planet.orbit_index,
		planet.planet_type,
		planet.size,
	]

	_refresh_economy(planet, deposits_visible)
	_deposits_visible = deposits_visible
	_refresh_production_controls(state, planet, deposits_visible)
	_refresh_logistics_controls(state, planet)
	_refresh_shipyard_controls(state, planet)

	if not deposits_visible:
		_deposits_label.text = "Unrevealed — survey this system to reveal deposits"
		return

	if planet.deposits.is_empty():
		_deposits_label.text = "None"
		return

	var keys: Array = planet.deposits.keys()
	keys.sort()
	var lines: Array[String] = []
	for raw_key: Variant in keys:
		var res_id: String = str(raw_key)
		lines.append("%s: richness %d" % [res_id, int(planet.deposits[raw_key])])
	_deposits_label.text = "\n".join(lines)


func _refresh_economy(planet: Planet, deposits_visible: bool) -> void:
	var owner_text: String = "Owned" if planet.owner_id == 1 else "Unowned"
	if planet.owner_id != 0 and planet.owner_id != 1:
		owner_text = "Owner %d" % planet.owner_id
	var energy_text: String = "Energy: %d / %d" % [planet.energy_produced, planet.energy_consumed]
	if planet.energy_consumed > planet.energy_produced:
		energy_text += " [BROWNOUT]"
	var overview: Array[String] = [
		"Owner: %s" % owner_text,
		"Planetary: %d/%d | Orbital: %d/%d" % [
			planet.used_slots("planetary"),
			planet.planetary_slots,
			planet.used_slots("orbital"),
			planet.orbital_slots,
		],
		energy_text,
	]
	_overview_label.text = "\n".join(overview)

	var stock_keys: Array = planet.stockpile.keys()
	stock_keys.sort()
	var stock_lines: Array[String] = []
	for key: Variant in stock_keys:
		stock_lines.append("%s: %d" % [str(key), planet.get_stockpile(str(key))])
	_stockpile_label.text = "Empty" if stock_lines.is_empty() else "\n".join(stock_lines)

	var building_lines: Array[String] = []
	for building: BuildingInstance in planet.buildings:
		var def: Dictionary = _building_defs.get(building.building_id, {})
		var building_name: String = str(def.get("name", building.building_id))
		var status: String = ""
		if not building.active:
			status = "Stalled (%s)" % building.stalled_reason
		else:
			status = "Active"
			var extracts: String = str(def.get("extracts_resource", ""))
			# Extraction output reveals deposit richness, so follow the deposit visibility gate.
			if not extracts.is_empty() and deposits_visible:
				status += " (+%d %s/tick)" % [EconomySystem.extraction_rate(planet, def), extracts]
		var line: String = "%s [%s] — %s" % [building_name, building.slot_type, status]
		if _recipe_defs.has(building.recipe_id):
			var recipe: Dictionary = _recipe_defs[building.recipe_id]
			line += " | %s %d/%dt" % [building.recipe_id, building.production_progress, int(recipe["ticks"])]
		building_lines.append(line)
	_buildings_label.text = "None" if building_lines.is_empty() else "\n".join(building_lines)


func bind_engine(engine: SimulationEngine) -> void:
	_engine = engine


func _build_production_controls() -> void:
	_recipe_defs = ContentLoader.load_recipes()

	_production_box = VBoxContainer.new()
	_production_box.name = "ProductionControls"
	add_child(_production_box)

	_construction_box = VBoxContainer.new()
	_construction_box.name = "ConstructionControls"
	add_child(_construction_box)

	var queue_title: Label = Label.new()
	queue_title.text = "Construction Queue"
	_construction_box.add_child(queue_title)

	_queue_label = Label.new()
	_queue_label.name = "ConstructionQueueLabel"
	_queue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_construction_box.add_child(_queue_label)

	var row: HBoxContainer = HBoxContainer.new()
	_construction_box.add_child(row)
	var queue_caption: Label = Label.new()
	queue_caption.text = "Queue Building"
	row.add_child(queue_caption)

	_build_selector = OptionButton.new()
	_build_selector.name = "QueueBuildingSelector"
	_build_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_build_selector)

	_build_button = Button.new()
	_build_button.name = "BuildButton"
	_build_button.text = "Build"
	_build_button.pressed.connect(_on_build_pressed)
	row.add_child(_build_button)

	_pending_label = Label.new()
	_pending_label.name = "PendingEconomyOrders"
	_pending_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_construction_box.add_child(_pending_label)

	_construction_box.visible = false
	_production_box.visible = false


func _clear_production_controls() -> void:
	_planet_id = -1
	_shipyard_box.visible = false
	_shipyard_queue_label.text = ""
	_ship_selector.clear()
	_construction_box.visible = false
	_production_box.visible = false
	_queue_label.text = ""
	_pending_label.text = ""
	_build_selector.clear()
	for key: Variant in _recipe_rows.keys():
		var row: HBoxContainer = _recipe_rows[key] as HBoxContainer
		_production_box.remove_child(row)
		row.queue_free()
	_recipe_rows.clear()


func _pending_orders(planet_id: int) -> Dictionary:
	var pending: Dictionary = {}
	if _state == null:
		return pending
	var captions: Array[String] = []
	for cmd: Command in _state.command_queue:
		if cmd.command_type != Command.TYPE_QUEUE_BUILDING and cmd.command_type != Command.TYPE_SET_BUILDING_RECIPE:
			continue
		var pid: Variant = cmd.payload.get("planet_id", null)
		if not (pid is int or pid is float) or int(pid) != planet_id:
			continue
		if cmd.command_type == Command.TYPE_QUEUE_BUILDING:
			var building_id: String = str(cmd.payload.get("building_id", ""))
			captions.append("Pending: build %s" % _building_name(building_id))
		else:
			var instance_var: Variant = cmd.payload.get("building_instance_id", -1)
			if instance_var is int or instance_var is float:
				pending[int(instance_var)] = str(cmd.payload.get("recipe_id", ""))
			captions.append("Pending: switch to %s" % str(cmd.payload.get("recipe_id", "")))
	_pending_label.text = "\n".join(captions)
	return pending


func _building_name(building_id: String) -> String:
	var def: Dictionary = _building_defs.get(building_id, {})
	return str(def.get("name", building_id))


func _refresh_production_controls(state: WorldState, planet: Planet, deposits_visible: bool) -> void:
	var changed_planet: bool = _planet_id != planet.id or _state != state
	if changed_planet:
		_clear_production_controls()
	_state = state
	_planet_id = planet.id
	if planet.owner_id != 1:
		_clear_production_controls()
		return

	_construction_box.visible = true
	var queue_lines: Array[String] = []
	for i: int in planet.construction_queue.size():
		var item: ConstructionItem = planet.construction_queue[i]
		var line: String = "%d. %s [%s] — %d/%dt remaining" % [
			i + 1, _building_name(item.building_id), item.slot_type, item.ticks_remaining, item.total_ticks
		]
		if i > 0:
			line += " (waiting)"
		queue_lines.append(line)
	_queue_label.text = "Empty" if queue_lines.is_empty() else "\n".join(queue_lines)

	var previous: String = ""
	if _build_selector.selected >= 0 and _build_selector.selected < _build_selector.item_count:
		previous = str(_build_selector.get_item_metadata(_build_selector.selected))

	var options: Array[String] = []
	var captions: Array[String] = []
	var building_ids: Array = _building_defs.keys()
	building_ids.sort()
	for key: Variant in building_ids:
		var building_id: String = str(key)
		var def: Dictionary = _building_defs[building_id]
		var allowed: Array = def["allowed_planet_types"]
		if not allowed.has(planet.planet_type):
			continue
		var extracts: String = str(def.get("extracts_resource", ""))
		# Filtering extractors reveals deposits, so only do it when deposits are visible.
		if deposits_visible and not extracts.is_empty() and int(planet.deposits.get(extracts, 0)) <= 0:
			continue
		options.append(building_id)
		captions.append("%s — %s [%s]" % [
			str(def["name"]), _format_cost(def["build_cost"] as Dictionary), str(def["slot_type"])
		])

	_set_options(_build_selector, options, captions, previous)
	if _build_selector.item_count > 0 and _build_selector.selected < 0:
		_build_selector.select(0)
	_build_selector.disabled = _build_selector.item_count == 0
	_build_button.disabled = _build_selector.item_count == 0 or _engine == null

	var pending: Dictionary = _pending_orders(planet.id)
	_refresh_recipe_controls(planet, pending)


func _refresh_recipe_controls(planet: Planet, pending: Dictionary) -> void:
	var wanted: Dictionary = {}
	for building: BuildingInstance in planet.buildings:
		var options: Array[String] = []
		var recipe_ids: Array = _recipe_defs.keys()
		recipe_ids.sort()
		for key: Variant in recipe_ids:
			var recipe: Dictionary = _recipe_defs[key]
			if str(recipe["building_id"]) == building.building_id:
				options.append(str(recipe["id"]))
		var def: Dictionary = _building_defs.get(building.building_id, {})
		if building.recipe_id.is_empty() and str(def.get("default_recipe_id", "")).is_empty():
			continue
		if options.is_empty():
			continue
		wanted[building.id] = true

		if not _recipe_rows.has(building.id):
			var new_row: HBoxContainer = HBoxContainer.new()
			var caption: Label = Label.new()
			caption.name = "Caption"
			new_row.add_child(caption)
			var new_selector: OptionButton = OptionButton.new()
			new_selector.name = "RecipeSelector_%d" % building.id
			new_row.add_child(new_selector)
			new_selector.item_selected.connect(_on_recipe_selected.bind(building.id, new_selector))
			_production_box.add_child(new_row)
			_recipe_rows[building.id] = new_row

		var row: HBoxContainer = _recipe_rows[building.id] as HBoxContainer
		var label: Label = row.get_child(0) as Label
		label.text = "%s #%d recipe" % [_building_name(building.building_id), building.id]
		var selector: OptionButton = row.get_child(1) as OptionButton
		var selected: String = str(pending.get(building.id, building.recipe_id))
		_set_options(selector, options, options, selected)
		selector.disabled = _engine == null

	for key: Variant in _recipe_rows.keys():
		if not wanted.has(key):
			var old_row: HBoxContainer = _recipe_rows[key] as HBoxContainer
			_production_box.remove_child(old_row)
			old_row.queue_free()
			_recipe_rows.erase(key)
	_production_box.visible = not _recipe_rows.is_empty()


static func _set_options(selector: OptionButton, options: Array[String], captions: Array[String], selected: String) -> void:
	var same: bool = selector.item_count == options.size()
	if same:
		for i: int in options.size():
			if str(selector.get_item_metadata(i)) != options[i] or selector.get_item_text(i) != captions[i]:
				same = false
				break
	if not same:
		selector.clear()
		for i: int in options.size():
			selector.add_item(captions[i])
			selector.set_item_metadata(i, options[i])
	var index: int = options.find(selected)
	if index >= 0:
		selector.select(index)
	elif options.size() > 0:
		selector.select(0)


static func _format_cost(cost: Dictionary) -> String:
	var keys: Array = cost.keys()
	keys.sort()
	var parts: Array[String] = []
	for key: Variant in keys:
		parts.append("%d %s" % [int(cost[key]), str(key)])
	return "free" if parts.is_empty() else ", ".join(parts)


func _on_build_pressed() -> void:
	if _engine == null or _state == null or not _state.planets.has(_planet_id):
		return
	var planet: Planet = _state.planets[_planet_id] as Planet
	var index: int = _build_selector.selected
	if planet.owner_id != 1 or index < 0 or index >= _build_selector.item_count:
		return
	var building_id: String = str(_build_selector.get_item_metadata(index))
	_engine.enqueue_queue_building(_state.tick, planet.id, building_id)
	_after_order()


func _on_recipe_selected(index: int, instance_id: int, selector: OptionButton) -> void:
	if _engine == null or _state == null or not _state.planets.has(_planet_id):
		return
	if index < 0 or index >= selector.item_count:
		return
	var planet: Planet = _state.planets[_planet_id] as Planet
	if planet.owner_id != 1:
		return
	var recipe_id: String = str(selector.get_item_metadata(index))
	var pending: Dictionary = _pending_orders(planet.id)
	for building: BuildingInstance in planet.buildings:
		if building.id == instance_id:
			var effective: String = str(pending.get(instance_id, building.recipe_id))
			if recipe_id == effective:
				return
			_engine.enqueue_set_building_recipe(_state.tick, planet.id, instance_id, recipe_id)
			_after_order()
			return


func _after_order() -> void:
	if economy_command_queued.get_connections().is_empty():
		refresh(_state, _planet_id, _deposits_visible)
	else:
		economy_command_queued.emit()


func _on_back_pressed() -> void:
	if _parent_system_id != -1:
		open_system_requested.emit(_parent_system_id)


func _build_shipyard_controls() -> void:
	_ship_class_defs = ContentLoader.load_ship_classes()
	_shipyard_box = VBoxContainer.new()
	_shipyard_box.name = "ShipyardControls"
	add_child(_shipyard_box)

	var title: Label = Label.new()
	title.text = "Shipyard Queue"
	_shipyard_box.add_child(title)

	_shipyard_queue_label = Label.new()
	_shipyard_queue_label.name = "ShipyardQueueLabel"
	_shipyard_queue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shipyard_box.add_child(_shipyard_queue_label)

	var caption: Label = Label.new()
	caption.text = "Queue Ship"
	_shipyard_box.add_child(caption)

	var row: HBoxContainer = HBoxContainer.new()
	_shipyard_box.add_child(row)
	_ship_selector = OptionButton.new()
	_ship_selector.name = "QueueShipSelector"
	_ship_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_ship_selector)

	_ship_button = Button.new()
	_ship_button.name = "BuildShipButton"
	_ship_button.text = "Build Ship"
	_ship_button.pressed.connect(_on_build_ship_pressed)
	row.add_child(_ship_button)
	_shipyard_box.visible = false


func _refresh_shipyard_controls(state: WorldState, planet: Planet) -> void:
	var has_shipyard: bool = false
	var powered_shipyard: bool = false
	for building: BuildingInstance in planet.buildings:
		if building.building_id == "shipyard":
			has_shipyard = true
			if building.active and building.stalled_reason.is_empty():
				powered_shipyard = true
	_shipyard_box.visible = planet.owner_id == 1 and has_shipyard
	if not _shipyard_box.visible:
		return

	var lines: Array[String] = []
	for i: int in planet.ship_queue.size():
		var item: ShipConstructionItem = planet.ship_queue[i]
		var line: String = "%d. %s — %d/%dt remaining" % [i + 1, item.ship_class_id, item.ticks_remaining, item.total_ticks]
		if i > 0:
			line += " (waiting)"
		elif not powered_shipyard:
			line += " (paused)"
		lines.append(line)
	for cmd: Command in state.command_queue:
		if cmd.command_type != Command.TYPE_QUEUE_SHIP:
			continue
		var pid: Variant = cmd.payload.get("planet_id", null)
		if (pid is int or pid is float) and int(pid) == planet.id:
			lines.append("Pending: build ship %s" % str(cmd.payload.get("ship_class_id", "")))
	_shipyard_queue_label.text = "Empty" if lines.is_empty() else "\n".join(lines)

	var previous: String = ""
	if _ship_selector.selected >= 0 and _ship_selector.selected < _ship_selector.item_count:
		previous = str(_ship_selector.get_item_metadata(_ship_selector.selected))

	var options: Array[String] = []
	for preferred: String in ["TEST-scout", "TEST-hauler", "TEST-outpost", "TEST-colony"]:
		if _ship_class_defs.has(preferred):
			options.append(preferred)
	var keys: Array = _ship_class_defs.keys()
	keys.sort()
	for key: Variant in keys:
		if not options.has(str(key)):
			options.append(str(key))

	var captions: Array[String] = []
	for class_id: String in options:
		var def: Dictionary = _ship_class_defs[class_id] as Dictionary
		var burn: int = int(def["fuel_burn_per_jump"])
		var jumps: int = int(int(def["fuel_capacity"]) / burn) if burn > 0 else 0
		captions.append("%s — %s | %d ticks | %d jumps" % [
			str(def["name"]), _format_cost(def["build_cost"] as Dictionary), int(def["build_ticks"]), jumps
		])
	_set_options(_ship_selector, options, captions, previous)
	_ship_selector.disabled = options.is_empty()
	_ship_button.disabled = options.is_empty() or _engine == null


func _on_build_ship_pressed() -> void:
	if _engine == null or _state == null or not _state.planets.has(_planet_id):
		return
	var planet: Planet = _state.planets[_planet_id] as Planet
	var index: int = _ship_selector.selected
	if planet.owner_id != 1 or not _shipyard_box.visible or index < 0 or index >= _ship_selector.item_count:
		return
	var class_id: String = str(_ship_selector.get_item_metadata(index))
	_engine.enqueue_queue_ship(_state.tick, planet.id, class_id)
	_after_order()


func _add_number_input(parent: Control, caption: String, node_name: String, initial: int, minimum: int = 0) -> SpinBox:
	var label: Label = Label.new()
	label.text = caption
	parent.add_child(label)
	var input: SpinBox = SpinBox.new()
	input.name = node_name
	input.min_value = minimum
	input.max_value = 1000000
	input.step = 1
	input.value = initial
	input.custom_minimum_size = Vector2(90, 0)
	parent.add_child(input)
	return input


func _build_logistics_controls() -> void:
	_logistics_box = VBoxContainer.new()
	_logistics_box.name = "LogisticsControls"
	add_child(_logistics_box)
	var title: Label = Label.new()
	title.text = "Logistics"
	_logistics_box.add_child(title)
	_logistics_label = Label.new()
	_logistics_label.name = "LogisticsSummary"
	_logistics_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_logistics_box.add_child(_logistics_label)

	var resources: Array[Dictionary] = ContentLoader.load_all_resources()
	for resource: Dictionary in resources:
		_logistics_resource_ids.append(str(resource["id"]))
	_logistics_resource_ids.sort()

	var row: HFlowContainer = HFlowContainer.new()
	_logistics_box.add_child(row)
	_logistics_resource = OptionButton.new()
	_logistics_resource.name = "LogisticsResourceSelector"
	row.add_child(_logistics_resource)
	_logistics_resource.item_selected.connect(_on_logistics_resource_selected)
	_target_input = _add_number_input(row, "Target", "StockTargetInput", 0)
	_keep_input = _add_number_input(row, "Keep", "StockKeepInput", 0)
	_priority_input = _add_number_input(row, "Priority", "StockPriorityInput", 1)
	_logistics_apply = Button.new()
	_logistics_apply.name = "SetStockTargetButton"
	_logistics_apply.text = "Set Stock Levels"
	_logistics_apply.pressed.connect(_on_set_stock_pressed)
	row.add_child(_logistics_apply)

	var reserve_row: HFlowContainer = HFlowContainer.new()
	_logistics_box.add_child(reserve_row)
	_reserve_input = _add_number_input(reserve_row, "Refuel Reserve", "RefuelReserveInput", 0)
	_reserve_apply = Button.new()
	_reserve_apply.name = "SetRefuelReserveButton"
	_reserve_apply.text = "Set Refuel Reserve"
	_reserve_apply.pressed.connect(_on_set_reserve_pressed)
	reserve_row.add_child(_reserve_apply)

	_logistics_message = Label.new()
	_logistics_message.name = "LogisticsMessage"
	_logistics_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_logistics_box.add_child(_logistics_message)
	_logistics_box.visible = false


func _selected_logistics_resource() -> String:
	var index: int = _logistics_resource.selected
	if index < 0 or index >= _logistics_resource.item_count:
		return ""
	return str(_logistics_resource.get_item_metadata(index))


func _refresh_logistics_controls(state: WorldState, planet: Planet) -> void:
	_logistics_box.visible = planet.owner_id == 1
	if planet.owner_id != 1:
		_logistics_context = ""
		_reserve_context = ""
		return

	var configured: Array = planet.stock_targets.keys()
	for key: Variant in planet.stock_keep:
		if not planet.stock_targets.has(key):
			configured.append(key)
	configured.sort()
	var lines: Array[String] = []
	for key: Variant in configured:
		var resource_id: String = str(key)
		lines.append("%s — Target: %d | Keep: %d | Priority: %d" % [
			resource_id,
			int(planet.stock_targets.get(resource_id, 0)),
			planet.get_stock_keep(resource_id),
			int(planet.stock_priorities.get(resource_id, 1)),
		])
	if lines.is_empty():
		lines.append("No stock levels configured")
	lines.append("Refuel Reserve: %d fuel" % planet.refuel_reserve)
	for cmd: Command in state.command_queue:
		var pid: Variant = cmd.payload.get("planet_id", null)
		if not (pid is int or pid is float) or int(pid) != planet.id:
			continue
		if cmd.command_type == Command.TYPE_SET_STOCK_TARGET:
			var target: int = int(cmd.payload.get("target", 0))
			var keep: int = int(cmd.payload.get("keep", -1))
			lines.append("Pending: %s — Target: %d | Keep: %d | Priority: %d" % [
				str(cmd.payload.get("resource_id", "")), target,
				keep if keep >= 0 else target, int(cmd.payload.get("priority", 1)),
			])
		elif cmd.command_type == Command.TYPE_SET_REFUEL_RESERVE:
			lines.append("Pending: Refuel Reserve: %d fuel" % int(cmd.payload.get("amount", 0)))
	_logistics_label.text = "\n".join(lines)

	var options: Array[String] = _logistics_resource_ids.duplicate()
	for dictionary: Dictionary in [planet.stockpile, planet.stock_targets, planet.stock_keep]:
		for key: Variant in dictionary:
			if not options.has(str(key)):
				options.append(str(key))
	options.sort()
	var previous: String = _selected_logistics_resource()
	_set_options(_logistics_resource, options, options, previous)

	var selected: String = _selected_logistics_resource()
	var context: String = "%d:%d:%s:%d:%d:%d" % [
		state.get_instance_id(), planet.id, selected,
		int(planet.stock_targets.get(selected, 0)),
		planet.get_stock_keep(selected),
		int(planet.stock_priorities.get(selected, 1)),
	]
	if context != _logistics_context:
		_logistics_context = context
		_load_logistics_inputs()
	var reserve_context: String = "%d:%d:%d" % [state.get_instance_id(), planet.id, planet.refuel_reserve]
	if reserve_context != _reserve_context:
		_reserve_context = reserve_context
		_reserve_input.value = planet.refuel_reserve
		_logistics_message.text = ""

	_logistics_apply.disabled = _engine == null or selected.is_empty()
	_reserve_apply.disabled = _engine == null


func _load_logistics_inputs() -> void:
	_logistics_message.text = ""
	if _state == null or not _state.planets.has(_planet_id):
		return
	var planet: Planet = _state.planets[_planet_id] as Planet
	var resource_id: String = _selected_logistics_resource()
	_target_input.value = int(planet.stock_targets.get(resource_id, 0))
	_keep_input.value = planet.get_stock_keep(resource_id)
	_priority_input.value = int(planet.stock_priorities.get(resource_id, 1))


func _on_logistics_resource_selected(_index: int) -> void:
	if _state != null and _state.planets.has(_planet_id):
		_refresh_logistics_controls(_state, _state.planets[_planet_id] as Planet)


func _on_set_stock_pressed() -> void:
	if _engine == null or _state == null or not _state.planets.has(_planet_id):
		return
	var planet: Planet = _state.planets[_planet_id] as Planet
	var resource_id: String = _selected_logistics_resource()
	if planet.owner_id != 1 or resource_id.is_empty():
		return
	var target: int = int(_target_input.value)
	var keep: int = int(_keep_input.value)
	if keep < target:
		_logistics_message.text = "Keep level cannot be lower than stock target"
		return
	_logistics_message.text = ""
	_engine.enqueue_command(Command.set_stock_target(
		_state.tick, 0, planet.id, resource_id, target, int(_priority_input.value), keep
	))
	_after_order()


func _on_set_reserve_pressed() -> void:
	if _engine == null or _state == null or not _state.planets.has(_planet_id):
		return
	var planet: Planet = _state.planets[_planet_id] as Planet
	if planet.owner_id != 1:
		return
	_engine.enqueue_command(Command.set_refuel_reserve(_state.tick, 0, planet.id, int(_reserve_input.value)))
	_after_order()
