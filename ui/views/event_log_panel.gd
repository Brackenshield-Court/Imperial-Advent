class_name EventLogPanel
extends VBoxContainer
## Displays WorldState.event_log with a non-destructive UI filter for pass-through events.

var show_pass_through: bool = true

var _filter_checkbox: CheckBox
var _log_list: ItemList
var _displayed_entries: Array[String] = []
var _last_state: WorldState = null
var _building_defs: Dictionary = {}
var _reveal_all: bool = true


func _init() -> void:
	name = "EventLogPanel"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var header_bar: HBoxContainer = HBoxContainer.new()
	header_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(header_bar)

	var title: Label = Label.new()
	title.text = "Event Log"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_bar.add_child(title)

	_filter_checkbox = CheckBox.new()
	_filter_checkbox.text = "Show pass-through events"
	_filter_checkbox.button_pressed = show_pass_through
	_filter_checkbox.toggled.connect(_on_filter_toggled)
	header_bar.add_child(_filter_checkbox)

	_log_list = ItemList.new()
	_log_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_log_list)


func set_show_pass_through(enabled: bool) -> void:
	show_pass_through = enabled
	if _filter_checkbox.button_pressed != enabled:
		_filter_checkbox.button_pressed = enabled
	if _last_state != null:
		refresh(_last_state, _reveal_all)


func get_displayed_entries() -> Array[String]:
	return _displayed_entries.duplicate()


func refresh(state: WorldState, reveal_all: bool = true) -> void:
	_last_state = state
	_reveal_all = reveal_all
	_displayed_entries.clear()
	_log_list.clear()

	# Display newest-first so latest events are immediately visible without scrolling.
	for i: int in range(state.event_log.size() - 1, -1, -1):
		var ev: SimEvent = state.event_log[i]
		if not show_pass_through and ev.event_type == SimEvent.TYPE_FLEET_PASSED_THROUGH:
			continue
		var line: String = _format_event(state, ev)
		_displayed_entries.append(line)
		_log_list.add_item(line)


func _format_event(state: WorldState, ev: SimEvent) -> String:
	var d: Dictionary = ev.data
	if ev.event_type == SimEvent.TYPE_FLEET_DEPARTED:
		var f_id: int = int(d.get("fleet_id", -1))
		var from_id: int = int(d.get("from_system_id", -1))
		var to_id: int = int(d.get("to_system_id", -1))
		var arrival: int = int(d.get("arrival_tick", -1))
		return "[Tick %d] %s: Fleet %d (%s -> %s, arrives tick %d)" % [
			ev.tick,
			ev.event_type,
			f_id,
			_sys_name(state, from_id),
			_sys_name(state, to_id),
			arrival,
		]
	if ev.event_type == SimEvent.TYPE_FLEET_PASSED_THROUGH:
		var f_id: int = int(d.get("fleet_id", -1))
		var sys_id: int = int(d.get("system_id", -1))
		var next_id: int = int(d.get("next_system_id", -1))
		var arrival: int = int(d.get("arrival_tick", -1))
		return "[Tick %d] %s: Fleet %d passed %s -> %s (arrives tick %d)" % [
			ev.tick,
			ev.event_type,
			f_id,
			_sys_name(state, sys_id),
			_sys_name(state, next_id),
			arrival,
		]
	if ev.event_type == SimEvent.TYPE_FLEET_ARRIVED:
		var f_id: int = int(d.get("fleet_id", -1))
		var sys_id: int = int(d.get("system_id", -1))
		return "[Tick %d] %s: Fleet %d arrived at %s" % [
			ev.tick,
			ev.event_type,
			f_id,
			_sys_name(state, sys_id),
		]
	if ev.event_type == SimEvent.TYPE_FLEET_REDIRECTED:
		var f_id: int = int(d.get("fleet_id", -1))
		var after_id: int = int(d.get("after_system_id", -1))
		var dest_id: int = int(d.get("destination_system_id", -1))
		return "[Tick %d] %s: Fleet %d rerouted after %s -> %s" % [
			ev.tick,
			ev.event_type,
			f_id,
			_sys_name(state, after_id),
			_sys_name(state, dest_id),
		]
	if ev.event_type in [SimEvent.TYPE_BUILDING_PLACED, SimEvent.TYPE_BUILDING_STALLED, SimEvent.TYPE_BUILDING_RESUMED]:
		if _building_defs.is_empty():
			_building_defs = ContentLoader.load_buildings()
		var planet_id: int = int(d.get("planet_id", -1))
		var planet_name: String = "Planet %d" % planet_id
		if state.planets.has(planet_id):
			planet_name = (state.planets[planet_id] as Planet).name
		var building_id: String = str(d.get("building_id", ""))
		var def: Dictionary = _building_defs.get(building_id, {})
		var building_name: String = str(def.get("name", building_id))
		var instance_id: int = int(d.get("building_instance_id", -1))
		var action: String = "placed"
		if ev.event_type == SimEvent.TYPE_BUILDING_STALLED:
			action = "stalled (%s)" % str(d.get("reason", "unknown reason"))
		elif ev.event_type == SimEvent.TYPE_BUILDING_RESUMED:
			action = "resumed"
		return "[Tick %d] %s: %s #%d %s on %s" % [
			ev.tick,
			ev.event_type,
			building_name,
			instance_id,
			action,
			planet_name,
		]
	if ev.event_type in [SimEvent.TYPE_CONSTRUCTION_QUEUED, SimEvent.TYPE_CONSTRUCTION_COMPLETED, SimEvent.TYPE_RECIPE_CHANGED]:
		if _building_defs.is_empty():
			_building_defs = ContentLoader.load_buildings()
		var planet_id: int = int(d.get("planet_id", -1))
		var planet_name: String = "Planet %d" % planet_id
		if state.planets.has(planet_id):
			planet_name = (state.planets[planet_id] as Planet).name
		var building_id: String = str(d.get("building_id", ""))
		var def: Dictionary = _building_defs.get(building_id, {})
		var building_name: String = str(def.get("name", building_id))
		var action: String = ""
		if ev.event_type == SimEvent.TYPE_CONSTRUCTION_QUEUED:
			action = "%s [%s] queued for construction (%dt)" % [
				building_name, str(d.get("slot_type", "")), int(d.get("total_ticks", 0))
			]
		elif ev.event_type == SimEvent.TYPE_CONSTRUCTION_COMPLETED:
			action = "%s #%d construction completed" % [building_name, int(d.get("building_instance_id", -1))]
		else:
			action = "%s #%d switched from %s to %s" % [
				building_name,
				int(d.get("building_instance_id", -1)),
				str(d.get("previous_recipe_id", "")),
				str(d.get("recipe_id", "")),
			]
		return "[Tick %d] %s: %s on %s" % [ev.tick, ev.event_type, action, planet_name]
	if ev.event_type in [
		SimEvent.TYPE_STOCK_TARGET_SET,
		SimEvent.TYPE_REFUEL_RESERVE_SET,
		SimEvent.TYPE_AUTO_HAUL_CHANGED,
		SimEvent.TYPE_HAUL_ASSIGNED,
		SimEvent.TYPE_HAUL_LOADED,
		SimEvent.TYPE_HAUL_DELIVERED,
		SimEvent.TYPE_HAUL_SKIPPED,
	]:
		var planet_id: int = int(d.get("planet_id", -1))
		var planet_name: String = _hauling_planet_name(state, planet_id)
		var fleet_id: int = int(d.get("fleet_id", -1))
		var fleet_name: String = "Fleet %d" % fleet_id
		if state.fleets.has(fleet_id):
			fleet_name = "Fleet %d (%s)" % [fleet_id, (state.fleets[fleet_id] as Fleet).name]
		var goods: String = "%d %s" % [int(d.get("amount", 0)), str(d.get("resource_id", ""))]
		var detail: String = ""
		match ev.event_type:
			SimEvent.TYPE_STOCK_TARGET_SET:
				detail = "%s stock target for %s set to %d (keep %d, priority %d)" % [
					planet_name, str(d.get("resource_id", "")),
					int(d.get("target", 0)), int(d.get("keep", d.get("target", 0))), int(d.get("priority", 1)),
				]
			SimEvent.TYPE_REFUEL_RESERVE_SET:
				detail = "%s refuel reserve set to %d fuel" % [planet_name, int(d.get("amount", 0))]
			SimEvent.TYPE_AUTO_HAUL_CHANGED:
				detail = "%s auto-haul %s" % [fleet_name, "ON" if bool(d.get("enabled", false)) else "OFF"]
			SimEvent.TYPE_HAUL_ASSIGNED:
				detail = "%s assigned %s from %s -> %s: %s" % [
					fleet_name, goods,
					_hauling_planet_name(state, int(d.get("source_planet_id", -1))),
					_hauling_planet_name(state, int(d.get("dest_planet_id", -1))),
					str(d.get("reason", "")),
				]
			SimEvent.TYPE_HAUL_LOADED:
				detail = "%s loaded %s at %s" % [fleet_name, goods, planet_name]
			SimEvent.TYPE_HAUL_DELIVERED:
				if int(d.get("source_planet_id", 0)) == -1:
					detail = "%s manually unloaded %s to %s" % [fleet_name, goods, planet_name]
				else:
					detail = "%s delivered %s to %s" % [fleet_name, goods, planet_name]
			SimEvent.TYPE_HAUL_SKIPPED:
				detail = "%s: %s" % [fleet_name, str(d.get("reason", ""))]
		return "[Tick %d] %s: %s" % [ev.tick, ev.event_type, detail]
	if ev.event_type in [SimEvent.TYPE_SHIP_QUEUED, SimEvent.TYPE_SHIP_COMPLETED, SimEvent.TYPE_SHIP_REFUELED]:
		var planet_name: String = _hauling_planet_name(state, int(d.get("planet_id", -1)))
		var detail: String = ""
		match ev.event_type:
			SimEvent.TYPE_SHIP_QUEUED:
				detail = "%s queued for construction on %s (%dt)" % [
					str(d.get("ship_class_id", "")), planet_name, int(d.get("total_ticks", 0))
				]
			SimEvent.TYPE_SHIP_COMPLETED:
				detail = "%s built on %s and joined Fleet #%d with %d fuel" % [
					str(d.get("ship_name", "")), planet_name, int(d.get("fleet_id", -1)), int(d.get("fuel", 0))
				]
			SimEvent.TYPE_SHIP_REFUELED:
				detail = "%s received %d fuel from %s (%d/%d)" % [
					str(d.get("ship_name", "")), int(d.get("amount", 0)), planet_name,
					int(d.get("fuel", 0)), int(d.get("fuel_capacity", 0))
				]
		return "[Tick %d] %s: %s" % [ev.tick, ev.event_type, detail]
	if ev.event_type in [
		SimEvent.TYPE_SYSTEM_DISCOVERED,
		SimEvent.TYPE_SYSTEM_EXPLORED,
		SimEvent.TYPE_SURVEY_STARTED,
		SimEvent.TYPE_SYSTEM_SURVEYED,
	]:
		var sys_name: String = _sys_name(state, int(d.get("system_id", -1)))
		var detail: String = ""
		match ev.event_type:
			SimEvent.TYPE_SYSTEM_DISCOVERED:
				detail = "%s discovered from %s" % [sys_name, _sys_name(state, int(d.get("from_system_id", -1)))]
			SimEvent.TYPE_SYSTEM_EXPLORED:
				detail = "%s explored by Fleet #%d" % [sys_name, int(d.get("fleet_id", -1))]
			SimEvent.TYPE_SURVEY_STARTED:
				detail = "Fleet #%d began surveying %s (%d ticks)" % [
					int(d.get("fleet_id", -1)), sys_name, int(d.get("survey_ticks", 0))
				]
			SimEvent.TYPE_SYSTEM_SURVEYED:
				detail = "%s surveyed by Fleet #%d; deposits revealed" % [sys_name, int(d.get("fleet_id", -1))]
		return "[Tick %d] %s: %s" % [ev.tick, ev.event_type, detail]
	if ev.event_type in [SimEvent.TYPE_PLANET_COLONIZED, SimEvent.TYPE_BUILDING_PAUSED_CHANGED, SimEvent.TYPE_BUILDING_DEMOLISHED]:
		var planet_id: int = int(d.get("planet_id", -1))
		var planet_name: String = _hauling_planet_name(state, planet_id)
		var detail: String = ""
		if ev.event_type == SimEvent.TYPE_PLANET_COLONIZED:
			var tier: String = str(d.get("settlement_type", ""))
			detail = "%s settled as %s by Fleet #%d (ship #%d)" % [
				planet_name, "an outpost" if tier == "outpost" else "a colony",
				int(d.get("fleet_id", -1)), int(d.get("ship_id", -1)),
			]
		else:
			if _building_defs.is_empty():
				_building_defs = ContentLoader.load_buildings()
			var building_id: String = str(d.get("building_id", ""))
			var building_name: String = str((_building_defs.get(building_id, {}) as Dictionary).get("name", building_id))
			var instance_id: int = int(d.get("building_instance_id", -1))
			if ev.event_type == SimEvent.TYPE_BUILDING_DEMOLISHED:
				detail = "%s #%d demolished on %s" % [building_name, instance_id, planet_name]
			else:
				detail = "%s #%d %s on %s" % [
					building_name, instance_id, "paused" if bool(d.get("paused", false)) else "resumed", planet_name
				]
		return "[Tick %d] %s: %s" % [ev.tick, ev.event_type, detail]
	if ev.event_type == SimEvent.TYPE_HAULER_STUCK:
		return "[Tick %d] %s: Fleet #%d stuck in %s for %d ticks (%s)" % [
			ev.tick, ev.event_type, int(d.get("fleet_id", -1)), _sys_name(state, int(d.get("system_id", -1))),
			int(d.get("idle_ticks", 0)), str(d.get("reason", "")),
		]
	if ev.event_type == SimEvent.TYPE_SHIPYARD_UPGRADED:
		var upgrade: String = "slipway" if str(d.get("upgrade_type", "")) == "slipway" else "hull scale tier"
		return "[Tick %d] %s: Shipyard #%d on %s gained a %s (slipways %d, max hull scale %d)" % [
			ev.tick, ev.event_type, int(d.get("building_instance_id", -1)),
			_hauling_planet_name(state, int(d.get("planet_id", -1))), upgrade,
			int(d.get("slipways", 0)), int(d.get("max_hull_scale", 0)),
		]
	if ev.event_type == SimEvent.TYPE_FLEET_TEMPLATE_SET:
		return "[Tick %d] %s: Fleet #%d template %s = %d" % [
			ev.tick, ev.event_type, int(d.get("fleet_id", -1)), str(d.get("class_id", "")), int(d.get("target_count", 0)),
		]
	if ev.event_type == SimEvent.TYPE_AUTO_REINFORCE_CHANGED:
		return "[Tick %d] %s: Fleet #%d auto-reinforce %s" % [
			ev.tick, ev.event_type, int(d.get("fleet_id", -1)), "enabled" if bool(d.get("enabled", false)) else "disabled",
		]
	if ev.event_type == SimEvent.TYPE_REINFORCEMENT_STRANDED:
		return "[Tick %d] %s: Fleet #%d stranded in %s (%s)" % [
			ev.tick, ev.event_type, int(d.get("fleet_id", -1)),
			_sys_name(state, int(d.get("system_id", -1))), str(d.get("reason", "")),
		]
	if ev.event_type == SimEvent.TYPE_FLEETS_MERGED:
		return "[Tick %d] %s: Fleet #%d merged into Fleet #%d in %s (%d ships moved, %d ships now)" % [
			ev.tick, ev.event_type, int(d.get("source_fleet_id", -1)), int(d.get("target_fleet_id", -1)),
			_sys_name(state, int(d.get("system_id", -1))), int(d.get("ships_moved", 0)), int(d.get("target_ship_count", 0)),
		]
	if ev.event_type == SimEvent.TYPE_ORDER_REJECTED:
		var reason: String = str(d.get("reason", "Unknown reason"))
		return "[Tick %d] %s: %s" % [ev.tick, ev.event_type, reason]
	return "[Tick %d] %s: %s" % [ev.tick, ev.event_type, str(d)]


func _hauling_planet_name(state: WorldState, planet_id: int) -> String:
	if state.planets.has(planet_id):
		return (state.planets[planet_id] as Planet).name
	return "Planet %d" % planet_id


func _sys_name(state: WorldState, sys_id: int) -> String:
	if state.systems.has(sys_id):
		if not _reveal_all and not state.system_knowledge.is_empty() and state.get_system_knowledge(sys_id) == ExplorationSystem.KNOWLEDGE_UNKNOWN:
			return "Unknown system"
		return (state.systems[sys_id] as StarSystem).name
	return "System %d" % sys_id


func _on_filter_toggled(pressed: bool) -> void:
	show_pass_through = pressed
	if _last_state != null:
		refresh(_last_state, _reveal_all)
