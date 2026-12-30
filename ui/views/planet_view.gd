class_name PlanetView
extends VBoxContainer
## Displays one planet's metadata, resource deposits (subject to visibility), and local economy.

signal open_system_requested(system_id: int)

var _back_button: Button
var _header_label: Label
var _deposits_label: Label
var _overview_label: Label
var _stockpile_label: Label
var _buildings_label: Label
var _building_defs: Dictionary = {}
var _parent_system_id: int = -1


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

	if not deposits_visible:
		_deposits_label.text = "Unrevealed — enable Debug Reveal"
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
		building_lines.append("%s [%s] — %s" % [building_name, building.slot_type, status])
	_buildings_label.text = "None" if building_lines.is_empty() else "\n".join(building_lines)


func _on_back_pressed() -> void:
	if _parent_system_id != -1:
		open_system_requested.emit(_parent_system_id)
