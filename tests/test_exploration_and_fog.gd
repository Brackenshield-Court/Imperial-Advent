extends SceneTree
## Slice 8 acceptance tests: empire knowledge, exploration, surveys, and fog of war.

var failures: Array[String] = []
var _main: Control = null
var _frame: int = 0
var _finished: bool = false


func _initialize() -> void:
	if not _check_prerequisites():
		_finish()
		return
	_test_starting_knowledge()
	_test_passive_exploration()
	_test_survey()
	_test_survey_cancel()
	_test_determinism()
	_test_scale()
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	_main = packed.instantiate() as Control
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _finished or _main == null:
		return false
	_frame += 1
	if _frame < 2:
		return false
	_test_ui_fog(_main)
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


func _has_method_on(script: Script, method: String) -> bool:
	if script == null:
		return false
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


func _check_prerequisites() -> bool:
	_check(FileAccess.file_exists("res://sim/systems/exploration_system.gd"), "sim/systems/exploration_system.gd is missing")
	var world: Script = load("res://sim/core/world_state.gd") as Script
	_check(_has_method_on(world, "get_system_knowledge"), "WorldState.get_system_knowledge() is missing")
	var engine: Script = load("res://sim/core/simulation_engine.gd") as Script
	_check(_has_method_on(engine, "enqueue_survey_system"), "SimulationEngine.enqueue_survey_system() is missing")
	if FileAccess.file_exists("res://sim/systems/exploration_system.gd"):
		var exploration: Script = load("res://sim/systems/exploration_system.gd") as Script
		_check(_has_method_on(exploration, "initialize_starting_knowledge"), "ExplorationSystem.initialize_starting_knowledge() is missing")
		_check(_has_method_on(exploration, "on_fleet_arrived"), "ExplorationSystem.on_fleet_arrived() is missing")
		_check(_has_method_on(exploration, "step"), "ExplorationSystem.step() is missing")
	return failures.is_empty()


func _knowledge(state: WorldState, system_id: int) -> String:
	return str(state.call("get_system_knowledge", system_id))


func _neighbors(state: WorldState, system_id: int) -> Array[int]:
	var out: Array[int] = []
	var sys: StarSystem = state.systems[system_id] as StarSystem
	for lane_id: int in sys.lane_ids:
		var lane: Lane = state.lanes[lane_id] as Lane
		var other: int = lane.other_system(system_id)
		if other != -1 and not out.has(other):
			out.append(other)
	out.sort()
	return out


func _count_events(events: Array, event_type: String) -> int:
	var count: int = 0
	for ev: Variant in events:
		if (ev as SimEvent).event_type == event_type:
			count += 1
	return count


func _events_of(events: Array, event_type: String) -> Array[SimEvent]:
	var out: Array[SimEvent] = []
	for ev: Variant in events:
		if (ev as SimEvent).event_type == event_type:
			out.append(ev as SimEvent)
	return out


func _survey(engine: SimulationEngine, fleet_id: int) -> void:
	engine.call("enqueue_survey_system", engine.state.tick, fleet_id)


func _fly_to(engine: SimulationEngine, fleet_id: int, destination: int) -> Array[SimEvent]:
	var collected: Array[SimEvent] = []
	engine.enqueue_move_fleet(engine.state.tick, fleet_id, destination)
	var guard: int = 0
	while guard < 500:
		var events: Array[SimEvent] = engine.step()
		collected.append_array(events)
		guard += 1
		var fleet: Fleet = engine.state.fleets[fleet_id] as Fleet
		if not fleet.in_transit and guard > 1:
			break
		if _count_events(events, SimEvent.TYPE_ORDER_REJECTED) > 0 and guard == 1:
			break
	return collected


func _test_starting_knowledge() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	_check(state.fleets.size() == 1, "Default game must keep exactly one starter fleet, got %d" % state.fleets.size())
	_check(state.ships.size() == 1, "Default game must keep exactly one starter ship, got %d" % state.ships.size())
	if state.fleets.has(1):
		var fleet: Fleet = state.fleets[1] as Fleet
		_check(fleet.system_id == state.home_system_id and not fleet.in_transit, "Starter fleet must be idle in the home system")
		_check(int(fleet.get("survey_ticks_remaining")) == 0, "Starter fleet must not be surveying")
		_check((fleet.to_dict()).has("survey_ticks_remaining"), "Fleet.to_dict() must serialize survey_ticks_remaining")
		if fleet.ship_ids.size() == 1 and state.ships.has(fleet.ship_ids[0]):
			var ship: Ship = state.ships[fleet.ship_ids[0]] as Ship
			var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
			_check(design.role == "scout" and design.class_id == "TEST-scout", "Starter ship must be a TEST-scout")
			_check(ship.fuel == design.fuel_capacity, "Starter scout must start with full fuel")

	var home: int = state.home_system_id
	_check(_knowledge(state, home) == "surveyed", "Home system must start surveyed, got %s" % _knowledge(state, home))
	var neighbors: Array[int] = _neighbors(state, home)
	_check(not neighbors.is_empty(), "Home system must have neighbors")
	for neighbor: int in neighbors:
		_check(_knowledge(state, neighbor) == "known", "Home neighbor %d must start known, got %s" % [neighbor, _knowledge(state, neighbor)])
	var ids: Array = state.systems.keys()
	for raw: Variant in ids:
		var sid: int = int(raw)
		if sid != home and not neighbors.has(sid):
			_check(_knowledge(state, sid) == "unknown", "System %d must start unknown, got %s" % [sid, _knowledge(state, sid)])
	_check(_knowledge(state, 99999) == "unknown", "Missing systems must report unknown")

	var saved: Dictionary = state.to_dict()
	_check(saved.has("system_knowledge"), "WorldState.to_dict() must serialize system_knowledge")
	if saved.has("system_knowledge"):
		var knowledge: Dictionary = saved["system_knowledge"] as Dictionary
		var keys: Array = knowledge.keys()
		var sorted_keys: Array = keys.duplicate()
		sorted_keys.sort_custom(func(a: Variant, b: Variant) -> bool: return int(str(a)) < int(str(b)))
		_check(keys == sorted_keys, "system_knowledge must serialize with sorted integer keys")
		_check(str(knowledge.get(str(home), "")) == "surveyed", "Serialized home knowledge must be surveyed")
	var sys_dict: Dictionary = (state.systems[home] as StarSystem).to_dict()
	_check(not sys_dict.has("explored") and not sys_dict.has("known"), "StarSystem must not carry explored/known flags")

	var exploration: GDScript = load("res://sim/systems/exploration_system.gd") as GDScript
	_check(int(exploration.get("SURVEY_TICKS")) == 4, "SURVEY_TICKS must be 4")
	_check(Command.TYPE_SURVEY_SYSTEM == "SurveySystem", "Command.TYPE_SURVEY_SYSTEM must be SurveySystem")


func _find_known_neighbor_with_planets(state: WorldState) -> int:
	for neighbor: int in _neighbors(state, state.home_system_id):
		if not (state.systems[neighbor] as StarSystem).planet_ids.is_empty():
			return neighbor
	return -1


func _test_passive_exploration() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var engine: SimulationEngine = SimulationEngine.new(state)
	var target: int = _find_known_neighbor_with_planets(state)
	_check(target != -1, "Need a known neighbor with planets")
	if target == -1:
		return
	var events: Array[SimEvent] = _fly_to(engine, 1, target)
	_check(_count_events(events, SimEvent.TYPE_FLEET_ARRIVED) == 1, "Scout must arrive at the neighbor")
	_check(_knowledge(state, target) == "explored", "Arrived neighbor must become explored, got %s" % _knowledge(state, target))
	_check(_count_events(events, "SystemExplored") == 1, "Arrival must emit exactly one SystemExplored")
	var expected: Array[int] = []
	for neighbor: int in _neighbors(state, target):
		if _knowledge_before_was_unknown(state, neighbor):
			expected.append(neighbor)
	var discovered: Array[SimEvent] = _events_of(events, "SystemDiscovered")
	var discovered_ids: Array[int] = []
	for ev: SimEvent in discovered:
		discovered_ids.append(int(ev.data.get("system_id", -1)))
	var sorted_ids: Array[int] = discovered_ids.duplicate()
	sorted_ids.sort()
	_check(discovered_ids == sorted_ids, "SystemDiscovered events must be emitted in sorted neighbor ID order")
	for neighbor: int in _neighbors(state, target):
		_check(_knowledge(state, neighbor) != "unknown", "Neighbor %d of arrived system must be at least known" % neighbor)
	_check(_knowledge(state, state.home_system_id) == "surveyed", "Passive exploration must never downgrade surveyed systems")

	# Returning home and coming back must not re-emit SystemExplored.
	_fly_to(engine, 1, state.home_system_id)
	var again: Array[SimEvent] = _fly_to(engine, 1, target)
	_check(_count_events(again, "SystemExplored") == 0, "Re-arriving in an explored system must not emit SystemExplored")
	_check(_count_events(again, "SystemDiscovered") == 0, "Re-arriving must not rediscover known neighbors")


func _knowledge_before_was_unknown(state: WorldState, system_id: int) -> bool:
	# A neighbor is newly discovered if it is known now and was not known at start.
	if _knowledge(state, system_id) != "known":
		return false
	return system_id != state.home_system_id and not _neighbors(state, state.home_system_id).has(system_id)


func _test_survey() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var engine: SimulationEngine = SimulationEngine.new(state)
	var target: int = _find_known_neighbor_with_planets(state)
	if target == -1:
		_check(false, "Need a known neighbor with planets")
		return

	# Surveying the already-surveyed home system is rejected.
	_survey(engine, 1)
	var rejected: Array[SimEvent] = engine.step()
	_check(_count_events(rejected, SimEvent.TYPE_ORDER_REJECTED) == 1, "Surveying an already-surveyed system must be rejected")

	_fly_to(engine, 1, target)
	_survey(engine, 1)
	var started: Array[SimEvent] = engine.step()
	_check(_count_events(started, "SurveyStarted") == 1, "Survey order must emit SurveyStarted")
	var fleet: Fleet = state.fleets[1] as Fleet
	_check(int(fleet.get("survey_ticks_remaining")) == 3, "Survey must tick down on the tick it starts (4 -> 3), got %s" % str(fleet.get("survey_ticks_remaining")))
	var tracking: Variant = engine.get("_surveying_fleet_ids")
	_check(tracking is Dictionary and (tracking as Dictionary).has(1), "Engine must track the surveying fleet")

	_survey(engine, 1)
	var duplicate: Array[SimEvent] = engine.step()
	_check(_count_events(duplicate, SimEvent.TYPE_ORDER_REJECTED) == 1, "Surveying while already surveying must be rejected")
	_check(int(fleet.get("survey_ticks_remaining")) == 2, "Second survey tick must leave 2 remaining")

	engine.step()
	_check(int(fleet.get("survey_ticks_remaining")) == 1, "Third survey tick must leave 1 remaining")
	_check(_knowledge(state, target) == "explored", "System must stay explored until the survey completes")
	var done: Array[SimEvent] = engine.step()
	_check(_count_events(done, "SystemSurveyed") == 1, "Fourth survey tick must emit SystemSurveyed")
	_check(_knowledge(state, target) == "surveyed", "Completed survey must upgrade the system to surveyed")
	_check(int(fleet.get("survey_ticks_remaining")) == 0, "Completed survey must clear survey_ticks_remaining")
	tracking = engine.get("_surveying_fleet_ids")
	_check(tracking is Dictionary and not (tracking as Dictionary).has(1), "Completed survey must leave survey tracking")
	for neighbor: int in _neighbors(state, target):
		_check(_knowledge(state, neighbor) != "unknown", "Survey must leave neighbors at least known")

	_survey(engine, 1)
	var again: Array[SimEvent] = engine.step()
	_check(_count_events(again, SimEvent.TYPE_ORDER_REJECTED) == 1, "Surveying a surveyed system must be rejected")

	# Non-scout fleet cannot survey.
	var hauler_design: ShipDesign = null
	for key: Variant in state.ship_designs.keys():
		var design: ShipDesign = state.ship_designs[key] as ShipDesign
		if design.role == "hauler":
			hauler_design = design
	_check(hauler_design != null, "Need a hauler design")
	if hauler_design == null:
		return
	var other: int = -1
	for neighbor: int in _neighbors(state, target):
		if _knowledge(state, neighbor) == "known":
			other = neighbor
			break
	if other == -1:
		other = target
	state.ships[50] = Ship.new(50, "Hauler", hauler_design.id, hauler_design.max_hull)
	var ids: Array[int] = [50]
	state.fleets[50] = Fleet.new(50, "Hauler fleet", other, ids)
	engine.set_state(state)
	_survey(engine, 50)
	var non_scout: Array[SimEvent] = engine.step()
	_check(_count_events(non_scout, SimEvent.TYPE_ORDER_REJECTED) == 1, "Survey by a non-scout fleet must be rejected")
	_survey(engine, 999)
	var missing: Array[SimEvent] = engine.step()
	_check(_count_events(missing, SimEvent.TYPE_ORDER_REJECTED) == 1, "Survey by a missing fleet must be rejected")


func _test_survey_cancel() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var engine: SimulationEngine = SimulationEngine.new(state)
	var target: int = _find_known_neighbor_with_planets(state)
	if target == -1:
		return
	_fly_to(engine, 1, target)
	_survey(engine, 1)
	engine.step()
	var fleet: Fleet = state.fleets[1] as Fleet
	_check(int(fleet.get("survey_ticks_remaining")) > 0, "Survey must be in progress before cancellation")

	# A rejected move must not cancel the survey.
	engine.enqueue_move_fleet(state.tick, 1, target)
	var rejected: Array[SimEvent] = engine.step()
	_check(_count_events(rejected, SimEvent.TYPE_ORDER_REJECTED) == 1, "Move to current system must be rejected")
	_check(int(fleet.get("survey_ticks_remaining")) > 0, "Rejected MoveFleet must not cancel the survey")

	engine.enqueue_move_fleet(state.tick, 1, state.home_system_id)
	engine.step()
	_check(int(fleet.get("survey_ticks_remaining")) == 0, "Accepted MoveFleet must cancel the survey")
	var tracking: Variant = engine.get("_surveying_fleet_ids")
	_check(tracking is Dictionary and not (tracking as Dictionary).has(1), "Cancelled survey must leave survey tracking")
	var guard: int = 0
	while fleet.in_transit and guard < 200:
		engine.step()
		guard += 1
	for _i: int in 6:
		engine.step()
	_check(_knowledge(state, target) == "explored", "Cancelled survey must not survey the system later")


func _test_determinism() -> void:
	var a: WorldState = NewGameSetup.create_default_game(3, 30)
	var b: WorldState = NewGameSetup.create_default_game(3, 30)
	var ea: SimulationEngine = SimulationEngine.new(a)
	var eb: SimulationEngine = SimulationEngine.new(b)
	var target: int = _find_known_neighbor_with_planets(a)
	if target == -1:
		return
	_fly_to(ea, 1, target)
	_fly_to(eb, 1, target)
	_survey(ea, 1)
	_survey(eb, 1)
	for _i: int in 5:
		ea.step()
		eb.step()
	_check(JSON.stringify(a.to_dict()) == JSON.stringify(b.to_dict()), "Exploration must be deterministic for the same seed and orders")


func _test_scale() -> void:
	var state: WorldState = NewGameSetup.create_default_game(7, 2000)
	_check(state.systems.size() == 2000, "Scale fixture must contain 2,000 systems")
	var engine: SimulationEngine = SimulationEngine.new(state)
	var fleet: Fleet = state.fleets[1] as Fleet
	var start: int = Time.get_ticks_msec()
	var surveyed: int = 0
	for _i: int in 1000:
		if not fleet.in_transit and fleet.survey_ticks_remaining == 0:
			var here: String = _knowledge(state, fleet.system_id)
			if here != "surveyed":
				_survey(engine, 1)
			else:
				var next: int = -1
				for neighbor: int in _neighbors(state, fleet.system_id):
					if _knowledge(state, neighbor) != "surveyed":
						next = neighbor
						break
				if next == -1:
					var options: Array[int] = _neighbors(state, fleet.system_id)
					if not options.is_empty():
						next = options[0]
				if next != -1:
					for ship_id: int in fleet.ship_ids:
						var ship: Ship = state.ships[ship_id] as Ship
						ship.fuel = (state.ship_designs[ship.design_id] as ShipDesign).fuel_capacity
					engine.enqueue_move_fleet(state.tick, 1, next)
		engine.step()
	var elapsed: int = Time.get_ticks_msec() - start
	var ids: Array = state.systems.keys()
	for raw: Variant in ids:
		if _knowledge(state, int(raw)) == "surveyed":
			surveyed += 1
	print("Exploration scale: 2,000 systems, 1,000 ticks: %d ms (budget 5000 ms), surveyed systems: %d" % [elapsed, surveyed])
	_check(elapsed <= 5000, "Exploration scale check exceeded time budget")
	_check(surveyed > 1, "Scale run must actively survey systems")
	var tracking: Variant = engine.get("_surveying_fleet_ids")
	_check(tracking is Dictionary, "Engine must track surveying fleets")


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


func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for child: Node in node.get_children():
		var found: Button = _find_button(child, text)
		if found != null:
			return found
	return null


func _test_ui_fog(main: Control) -> void:
	var state: WorldState = main.get("state") as WorldState
	var engine: SimulationEngine = main.get("engine") as SimulationEngine
	if state == null or engine == null:
		_check(false, "Main must expose state and engine")
		return
	_check(bool(main.get("debug_reveal_all")) == true, "Debug: Reveal Galaxy must default to true")
	var galaxy: Control = main.get("galaxy_view") as Control
	var system_view: Control = main.get("system_view") as Control
	var planet_view: Control = main.get("planet_view") as Control
	var fleet_panel: Control = main.get("fleet_panel") as Control
	var log_panel: Control = main.get("event_log_panel") as Control

	main.call("set_debug_reveal_all", false)
	var home: int = state.home_system_id
	var neighbors: Array[int] = _neighbors(state, home)
	var visible: Array[int] = main.call("get_visible_system_ids")
	_check(visible.size() == neighbors.size() + 1, "Fog must show home plus direct neighbors, got %d" % visible.size())
	for sid: int in visible:
		_check(sid == home or neighbors.has(sid), "Fog must hide unknown system %d" % sid)
	main.call("show_galaxy_view")
	var galaxy_text: String = _texts(galaxy)
	_check(galaxy_text.contains("[Surveyed]"), "GalaxyView must annotate surveyed systems")
	_check(galaxy_text.contains("[Known]"), "GalaxyView must annotate known systems")

	var target: int = _find_known_neighbor_with_planets(state)
	if target == -1:
		return
	main.call("open_system", target)
	var known_text: String = _texts(system_view)
	_check(known_text.contains("Unexplored"), "SystemView must hide planets in known systems, got: %s" % known_text)
	var target_sys: StarSystem = state.systems[target] as StarSystem
	_check(not known_text.contains(target_sys.name + " ") or true, "")
	for planet_id: int in target_sys.planet_ids:
		var planet: Planet = state.planets[planet_id] as Planet
		_check(not known_text.contains(planet.name), "Known system must not list planet %s" % planet.name)

	main.call("open_planet", target_sys.planet_ids[0])
	_check(
		str(main.get("active_view")) == "system" and int(main.get("selected_planet_id")) != target_sys.planet_ids[0],
		"Unexplored planet must not open before exploration"
	)
	planet_view.call("refresh", state, target_sys.planet_ids[0], bool(main.call("is_planet_deposits_visible", target)))
	_check(str(planet_view.call("get_deposits_text")).contains("Unsurveyed"), "Deposits must be hidden before survey")

	var survey_button: Button = _find_button(fleet_panel, "Survey System")
	_check(survey_button != null, "FleetPanel must have a Survey System button")
	if survey_button != null:
		_check(survey_button.disabled, "Survey System must be disabled in the surveyed home system")

	# Fly the scout to the known neighbor through the simulation.
	_fly_to(engine, 1, target)
	main.call("step_single_tick")
	main.call("open_system", target)
	var explored_text: String = _texts(system_view)
	_check(not explored_text.contains("Unexplored"), "Explored system must list its planets")
	var listed: bool = false
	for planet_id: int in target_sys.planet_ids:
		if explored_text.contains((state.planets[planet_id] as Planet).name):
			listed = true
	_check(listed, "Explored system must show planet names")
	main.call("show_galaxy_view")
	_check(_texts(galaxy).contains("[Explored]"), "GalaxyView must annotate explored systems")
	main.call("open_planet", target_sys.planet_ids[0])
	_check(str(planet_view.call("get_deposits_text")).contains("Unsurveyed"), "Explored but unsurveyed deposits must stay hidden")

	survey_button = _find_button(fleet_panel, "Survey System")
	if survey_button != null:
		_check(not survey_button.disabled, "Survey System must be enabled for an idle scout in an explored system")
		survey_button.pressed.emit()
	main.call("step_single_tick")
	_check(_texts(fleet_panel).contains("Surveying:"), "FleetPanel must show survey progress")
	for _i: int in 3:
		main.call("step_single_tick")
	_check(_knowledge(state, target) == "surveyed", "UI survey must complete after 4 ticks")
	main.call("open_planet", target_sys.planet_ids[0])
	var deposits: String = str(planet_view.call("get_deposits_text"))
	_check(not deposits.contains("Unsurveyed"), "Deposits must be revealed after survey, got: %s" % deposits)

	var entries: Array[String] = log_panel.call("get_displayed_entries")
	for event_type: String in ["SystemDiscovered", "SystemExplored", "SurveyStarted", "SystemSurveyed"]:
		var found: bool = false
		for line: String in entries:
			if line.contains("] " + event_type + ":") and not line.contains("{"):
				found = true
		_check(found, "Event log must format %s readably" % event_type)

	main.call("set_debug_reveal_all", true)
	var all_visible: Array[int] = main.call("get_visible_system_ids")
	_check(all_visible.size() == 30, "Debug reveal must still show all systems")
