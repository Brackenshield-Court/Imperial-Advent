extends SceneTree
## Slice 13 acceptance and smoke tests: graphical views, menus, toasts, and charts.

const MAP_PATH: String = "res://ui/views/galaxy_map_view.gd"
const CHARTS_PATH: String = "res://ui/views/charts_view.gd"
const HISTORY_PATH: String = "res://ui/history_recorder.gd"
const THEME_PATH: String = "res://ui/theme/game_theme.gd"
const QUICKSAVE: String = "user://saves/quicksave.json"

var failures: Array[String] = []
var _main: Control = null
var _frame: int = 0
var _finished: bool = false


func _initialize() -> void:
	if _check_prerequisites():
		_test_map_draw_list_and_fog()
		_test_map_performance()
		_test_system_diagram()
		_test_history_and_charts()
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	if packed != null:
		_main = packed.instantiate() as Control
		root.add_child(_main)


func _process(_delta: float) -> bool:
	if _finished:
		return true
	_frame += 1
	if _frame < 3:
		return false
	if _main != null:
		_test_ui_shell()
		root.remove_child(_main)
		_main.free()
	_finished = true
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
	return true


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _exists(path: String) -> bool:
	return FileAccess.file_exists(path)


func _has_method(path: String, method: String) -> bool:
	if not _exists(path):
		return false
	var script: Script = load(path) as Script
	if script == null:
		return false
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


func _check_prerequisites() -> bool:
	_check(_exists(MAP_PATH), "ui/views/galaxy_map_view.gd is missing")
	_check(_exists(CHARTS_PATH), "ui/views/charts_view.gd is missing")
	_check(_exists(HISTORY_PATH), "ui/history_recorder.gd is missing")
	_check(_exists(THEME_PATH), "ui/theme/game_theme.gd is missing")
	_check(_has_method(MAP_PATH, "build_draw_list"), "GalaxyMapView.build_draw_list is missing")
	_check(_has_method(HISTORY_PATH, "sample"), "HistoryRecorder.sample is missing")
	return failures.is_empty()


func _new(path: String) -> Control:
	var script: Script = load(path) as Script
	var node: Control = script.new() as Control
	root.add_child(node)
	return node


func _visible_ids(state: WorldState, reveal: bool) -> Array[int]:
	var out: Array[int] = []
	var keys: Array = state.systems.keys()
	keys.sort()
	for key: Variant in keys:
		var id: int = int(key)
		if reveal or state.get_system_knowledge(id) != "unknown":
			out.append(id)
	return out


func _test_map_draw_list_and_fog() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var map: Control = _new(MAP_PATH)
	map.size = Vector2(900, 600)
	var revealed: Array[int] = _visible_ids(state, true)
	var full: Dictionary = map.call("build_draw_list", state, revealed, -1, -1, true)
	var systems: Array = full.get("systems", [])
	_check(systems.size() == revealed.size(), "Revealed map draws every system, got %d of %d" % [systems.size(), revealed.size()])
	var home_marked: bool = false
	for item: Dictionary in systems:
		if int(item.get("id", -1)) == state.home_system_id and bool(item.get("home", false)):
			home_marked = true
	_check(home_marked, "Home system has a marker")

	var fog_ids: Array[int] = _visible_ids(state, false)
	var fog: Dictionary = map.call("build_draw_list", state, fog_ids, -1, -1, false)
	var drawn: Dictionary = {}
	for item: Dictionary in fog.get("systems", []):
		var id: int = int(item.get("id", -1))
		drawn[id] = true
		_check(fog_ids.has(id), "Fog map drew unknown system %d" % id)
		var knowledge: String = state.get_system_knowledge(id)
		var style: String = str(item.get("style", ""))
		if knowledge == "known":
			_check(style == "known", "Known system %d is drawn hollow, got %s" % [id, style])
		elif knowledge == "explored":
			_check(style == "explored", "Explored system %d is filled, got %s" % [id, style])
		elif knowledge == "surveyed":
			_check(style == "surveyed", "Surveyed system %d is filled with a ring, got %s" % [id, style])
	_check(drawn.size() == fog_ids.size(), "Fog map draws exactly the visible systems: %d vs %d" % [drawn.size(), fog_ids.size()])
	_check(fog_ids.size() < state.systems.size(), "Fixture has unknown systems")
	for lane: Dictionary in fog.get("lanes", []):
		var a: int = int(lane.get("a", -1))
		var b: int = int(lane.get("b", -1))
		_check(fog_ids.has(a) and fog_ids.has(b), "Fog map drew a lane touching an unknown system (%d-%d)" % [a, b])
	for fleet: Dictionary in fog.get("fleets", []):
		var sid: int = int(fleet.get("system_id", -1))
		_check(fog_ids.has(sid) or bool(fleet.get("in_transit", false)), "Fog map drew a fleet in unknown system %d" % sid)
		if bool(fleet.get("in_transit", false)):
			_check(fog_ids.has(sid) or fog_ids.has(int(fleet.get("destination_system_id", -1))), "Fog map drew an in-transit fleet between unknown systems")
	for item: Dictionary in fog.get("systems", []):
		if str(item.get("style", "")) != "surveyed" and int(item.get("id", -1)) != state.home_system_id:
			_check(not bool(item.get("show_details", false)), "Unsurveyed system %d exposes details" % int(item.get("id", -1)))
	var tip: String = str(map.call("tooltip_for", state, _first_unknown(state), false)) if map.has_method("tooltip_for") else ""
	var unknown: int = _first_unknown(state)
	if unknown >= 0:
		_check(not tip.contains((state.systems[unknown] as StarSystem).name), "Tooltip leaks unknown system name")
	map.queue_free()


func _first_unknown(state: WorldState) -> int:
	for key: Variant in state.systems:
		if state.get_system_knowledge(int(key)) == "unknown":
			return int(key)
	return -1


func _time_build(map: Control, state: WorldState, ids: Array[int]) -> float:
	var start: int = Time.get_ticks_usec()
	map.call("build_draw_list", state, ids, -1, -1, true)
	return float(Time.get_ticks_usec() - start) / 1000.0


func _test_map_performance() -> void:
	var state: WorldState = NewGameSetup.create_default_game(7, 2000)
	var engine: SimulationEngine = SimulationEngine.new(state)
	var map: Control = _new(MAP_PATH)
	map.size = Vector2(1280, 720)
	var ids: Array[int] = _visible_ids(state, true)
	map.call("build_draw_list", state, ids, -1, -1, true)
	var warm: float = _time_build(map, state, ids)
	print("Slice 13 draw list: warm rebuild %.2f ms (not counted toward the budget)" % warm)

	for zoom_case: String in ["default zoom", "fully zoomed out"]:
		var budget: float = 16.0 if zoom_case == "default zoom" else 50.0
		if zoom_case == "fully zoomed out":
			map.call("set_zoom", 0.05)
		else:
			map.call("set_zoom", 1.0)
		var tick_times: Array[float] = []
		var pan_times: Array[float] = []
		var zoom_times: Array[float] = []
		for i: int in 10:
			engine.step()
			tick_times.append(_time_build(map, state, ids))
			if map.has_method("pan_by"):
				map.call("pan_by", Vector2(12, -7))
			pan_times.append(_time_build(map, state, ids))
			var z: float = float(map.get("zoom"))
			map.call("set_zoom", z * (1.1 if i % 2 == 0 else 0.9))
			zoom_times.append(_time_build(map, state, ids))
		for case: Array in [["tick advance", tick_times], ["pan", pan_times], ["zoom", zoom_times]]:
			var times: Array[float] = case[1]
			var total: float = 0.0
			var worst: float = 0.0
			for t: float in times:
				total += t
				worst = maxf(worst, t)
			var avg: float = total / float(times.size())
			print("Slice 13 draw list: 2,000 systems, %s, %s: avg %.2f ms, worst %.2f ms (budget %.0f ms)" % [zoom_case, str(case[0]), avg, worst, budget])
			_check(worst < budget, "2,000-system %s after %s stays under %.0f ms (worst %.2f ms)" % [zoom_case, str(case[0]), budget, worst])
	var drawn: Dictionary = map.call("build_draw_list", state, ids, -1, -1, true)
	_check((drawn.get("systems", []) as Array).size() == ids.size(), "Performance map still draws every visible system")
	map.queue_free()


func _test_system_diagram() -> void:
	var script: Script = load("res://ui/views/system_view.gd") as Script
	var found: bool = false
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == "build_orbit_diagram":
			found = true
	_check(found, "SystemView.build_orbit_diagram is missing")
	if not found:
		return
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var view: Control = script.new() as Control
	root.add_child(view)
	var visible: Dictionary = {}
	for id: int in _visible_ids(state, true):
		visible[id] = true
	var diagram: Dictionary = view.call("build_orbit_diagram", state, state.home_system_id, visible, true, true)
	var home: StarSystem = state.systems[state.home_system_id]
	_check((diagram.get("planets", []) as Array).size() == home.planet_ids.size(), "Orbit diagram lists the home planets")
	var known: int = -1
	for key: Variant in state.systems:
		if state.get_system_knowledge(int(key)) == "known":
			known = int(key)
			break
	if known >= 0:
		var hidden: Dictionary = view.call("build_orbit_diagram", state, known, visible, false, false)
		_check((hidden.get("planets", []) as Array).is_empty(), "Known-only system shows no planets in the orbit diagram")
	view.queue_free()


func _test_history_and_charts() -> void:
	var recorder: RefCounted = (load(HISTORY_PATH) as Script).new() as RefCounted
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var e: SimulationEngine = SimulationEngine.new(state)
	for _i: int in 120:
		e.step()
		recorder.call("sample", state, true)
	var samples: Array = recorder.get("samples") as Array
	_check(samples.size() == 20, "HistoryRecorder holds 20 samples after 120 ticks, got %d" % samples.size())
	var charts: Control = _new(CHARTS_PATH)
	if charts.has_method("set_recorder"):
		charts.call("set_recorder", recorder)
		charts.call("refresh")
		var counts: Dictionary = charts.call("point_counts") if charts.has_method("point_counts") else {}
		_check(int(counts.get("stockpile", -1)) == samples.size(), "Stockpile chart point count matches samples")
		_check(int(counts.get("energy", -1)) == samples.size(), "Energy chart point count matches samples")
		_check(int(counts.get("counts", -1)) == samples.size(), "Colony and fleet chart point count matches samples")
	else:
		_check(false, "ChartsView.set_recorder is missing")
	for _i: int in 1300:
		e.step()
		recorder.call("sample", state, true)
	_check((recorder.get("samples") as Array).size() <= 200, "HistoryRecorder keeps at most 200 samples")
	recorder.call("clear")
	_check((recorder.get("samples") as Array).is_empty(), "HistoryRecorder.clear empties the samples")
	charts.queue_free()
	for path: String in ["res://sim"]:
		pass
	var sim_mentions: bool = false
	var files: Array[String] = []
	_collect("res://sim", files)
	for f: String in files:
		if FileAccess.get_file_as_string(f).contains("HistoryRecorder"):
			sim_mentions = true
	_check(not sim_mentions, "HistoryRecorder is not referenced from sim/")


func _collect(dir_path: String, out: Array[String]) -> void:
	for file_name: String in DirAccess.get_files_at(dir_path):
		if file_name.ends_with(".gd"):
			out.append(dir_path.path_join(file_name))
	for sub: String in DirAccess.get_directories_at(dir_path):
		_collect(dir_path.path_join(sub) + "/", out)


func _menu(text: String) -> MenuButton:
	return _find_menu(_main, text)


func _find_menu(node: Node, text: String) -> MenuButton:
	if node is MenuButton and (node as MenuButton).text == text:
		return node as MenuButton
	for child: Node in node.get_children():
		var found: MenuButton = _find_menu(child, text)
		if found != null:
			return found
	return null


func _key(code: Key) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	_main.get_viewport().push_input(ev)
	var up: InputEventKey = InputEventKey.new()
	up.keycode = code
	up.pressed = false
	_main.get_viewport().push_input(up)


func _assert_reset(label: String) -> void:
	_check(str(_main.get("active_view")) == "galaxy", "%s returns to the galaxy map, got %s" % [label, str(_main.get("active_view"))])
	_check(int(_main.get("selected_system_id")) == -1 and int(_main.get("selected_planet_id")) == -1 and int(_main.get("selected_fleet_id")) == -1, "%s clears the selection" % label)
	var crumb: String = str(_main.call("breadcrumb_text")) if _main.has_method("breadcrumb_text") else "<missing>"
	_check(crumb.strip_edges() == "Galaxy", "%s resets the breadcrumb, got '%s'" % [label, crumb])
	var recorder: Variant = _main.get("history")
	_check(recorder != null and (recorder.get("samples") as Array).is_empty(), "%s clears the history" % label)
	var map: Variant = _main.get("galaxy_map")
	_check(map != null and bool(map.call("is_centered_on_home")), "%s centers the galaxy map on home" % label)


func _test_ui_shell() -> void:
	_check(_menu("Game") != null and _menu("View") != null and _menu("Debug") != null, "Menu bar has Game, View, and Debug")
	_check(_main.theme != null, "Root uses a Theme built in code")
	var map: Variant = _main.get("galaxy_map")
	_check(map is Control and (map as Control).visible, "Galaxy map is the default galaxy view")
	var list: Variant = _main.get("galaxy_view")
	_check(list is Control, "Text galaxy list is still reachable")
	_check(_main.find_child("GalaxyListToggle", true, false) != null, "List toggle exists")
	_check(_main.find_child("BreadcrumbBar", true, false) != null, "Breadcrumb bar exists")
	_check(_main.find_child("ToastStrip", true, false) != null, "Toast strip exists")
	_check(_main.find_child("SlotGrid", true, false) != null or (_main.get("planet_view") as Node).find_child("SlotGrid", true, false) != null, "Planet view has a slot grid")
	if map == null or not (map is Control):
		return

	var state: WorldState = _main.get("state") as WorldState
	var target: int = -1
	for id: int in _main.call("get_visible_system_ids"):
		if id != state.home_system_id:
			target = id
			break
	(map as Control).call("click_system", target)
	_check(int(_main.get("selected_system_id")) == target, "Clicking a system selects it")
	(map as Control).call("double_click_system", target)
	_check(str(_main.get("active_view")) == "system", "Double-clicking a system opens SystemView")

	_main.call("show_galaxy_view")
	var fleet_id: int = int(_main.get("selected_fleet_id"))
	if fleet_id == -1:
		_main.set("selected_fleet_id", 1)
		fleet_id = 1
	var before: int = state.command_queue.size()
	var dest: int = -1
	var home: StarSystem = state.systems[state.home_system_id]
	for lane_id: int in home.lane_ids:
		var lane: Lane = state.lanes[lane_id]
		dest = lane.other_system(home.id)
		break
	(map as Control).call("right_click_system", dest)
	var added: int = state.command_queue.size() - before
	_check(added == 1 or added == 0, "Right-click enqueues at most one MoveFleet")
	if added == 1:
		_check(state.command_queue[before].command_type == Command.TYPE_MOVE_FLEET, "Right-click enqueues MoveFleet")

	# Planet slot actions.
	var planet_view: Node = _main.get("planet_view") as Node
	var home_planet: int = -1
	for pid: int in home.planet_ids:
		if (state.planets[pid] as Planet).owner_id == 1:
			home_planet = pid
	_main.call("open_planet", home_planet)
	var build: MenuButton = planet_view.find_child("SlotBuild_planetary_0", true, false) as MenuButton
	if build == null:
		for node: Node in planet_view.find_children("SlotBuild_*", "MenuButton", true, false):
			build = node as MenuButton
			break
	_check(build != null, "Empty slot has a Build menu")
	if build != null and build.get_popup().item_count > 0:
		var q0: int = state.command_queue.size()
		build.get_popup().id_pressed.emit(build.get_popup().get_item_id(0))
		_check(state.command_queue.size() == q0 + 1 and state.command_queue[-1].command_type == Command.TYPE_QUEUE_BUILDING, "Build menu enqueues QueueBuilding")
	var pause: Button = null
	for node: Node in planet_view.find_children("SlotPause_*", "Button", true, false):
		pause = node as Button
		break
	_check(pause != null, "Filled slot has Pause")
	if pause != null:
		var q1: int = state.command_queue.size()
		pause.pressed.emit()
		_check(state.command_queue.size() == q1 + 1 and state.command_queue[-1].command_type == Command.TYPE_SET_BUILDING_PAUSED, "Slot Pause enqueues SetBuildingPaused")
	var demolish: Button = null
	for node: Node in planet_view.find_children("SlotDemolish_*", "Button", true, false):
		demolish = node as Button
		break
	_check(demolish != null, "Filled slot has Demolish")
	if demolish != null:
		var q2: int = state.command_queue.size()
		demolish.pressed.emit()
		_check(state.command_queue.size() == q2 + 1 and state.command_queue[-1].command_type == Command.TYPE_DEMOLISH_BUILDING, "Slot Demolish enqueues DemolishBuilding")

	# Fleet chips in the system view select the fleet.
	_main.call("open_system", state.home_system_id)
	var chip: Button = (_main.get("system_view") as Node).find_child("FleetChip_1", true, false) as Button
	_check(chip != null, "System view shows a chip for the stationed fleet")
	if chip != null:
		_main.set("selected_fleet_id", -1)
		chip.pressed.emit()
		_check(int(_main.get("selected_fleet_id")) == 1, "Clicking a fleet chip selects that fleet, got %d" % int(_main.get("selected_fleet_id")))
		var panel: Control = _main.get("fleet_panel") as Control
		_check(panel != null and panel.is_visible_in_tree(), "Fleet panel stays open after selecting a fleet chip")

	# Shortcuts and reset after load.
	for _i: int in 12:
		_main.call("step_single_tick")
	var recorder: Variant = _main.get("history")
	_check(recorder != null and not (recorder.get("samples") as Array).is_empty(), "History records samples while stepping")
	_key(KEY_F5)
	_check(FileAccess.file_exists(QUICKSAVE), "F5 quick-saves")
	_main.call("open_planet", home_planet)
	_key(KEY_F9)
	_assert_reset("F9 quick-load")

	_main.call("open_system", state.home_system_id)
	_main.call("quick_load")
	_assert_reset("Load button")

	_key(KEY_C)
	_check(str(_main.get("active_view")) == "charts", "C opens charts")
	_key(KEY_L)
	_check(str(_main.get("active_view")) == "logistics", "L opens logistics")
	_key(KEY_G)
	_check(str(_main.get("active_view")) == "galaxy", "G opens the galaxy")
	var was_paused: bool = bool(_main.get("paused"))
	_key(KEY_SPACE)
	_check(bool(_main.get("paused")) != was_paused, "Space toggles pause")
	_key(KEY_2)
	_check(int(_main.get("speed_multiplier")) == 2, "2 sets speed 2x")

	if _main.has_method("new_game"):
		_main.call("open_planet", home_planet)
		_main.call("new_game", 3)
		_assert_reset("New Game")
		_check((_main.get("state") as WorldState).seed == 3, "New Game uses the seed field")
	else:
		_check(false, "Main UI has new_game")

	var toasts: Variant = _main.get("toast_strip")
	if toasts != null and (toasts as Node).has_method("push_events"):
		var fake: Array[SimEvent] = [
			SimEvent.new(1, "ShipCompleted", {"planet_id": home_planet}),
			SimEvent.new(1, "FleetOverTemplate", {"fleet_id": 1, "class_id": "TEST-scout"}),
			SimEvent.new(1, "OrderRejected", {"reason": "nope"}),
		]
		(toasts as Node).call("push_events", fake, state, false)
		_check(int((toasts as Node).call("toast_count")) >= 3, "Toasts include ship completed, fleet over template, and rejected orders")
	else:
		_check(false, "Toast strip consumes step events")
