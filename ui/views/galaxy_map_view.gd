class_name GalaxyMapView
extends Control
## Graphical galaxy map drawn with _draw(). Visibility is supplied by the main UI,
## so the map shows exactly the systems the text galaxy list shows.

signal system_selected(system_id: int)
signal open_system_requested(system_id: int)
signal move_order_requested(fleet_id: int, destination_system_id: int)
signal move_order_blocked(message: String)

const MIN_ZOOM: float = 0.2
const MAX_ZOOM: float = 6.0
const MARGIN: float = 28.0
const HIT_RADIUS: float = 12.0

const COLOR_LANE: Color = Color(0.25, 0.30, 0.42)
const COLOR_KNOWN: Color = Color(0.45, 0.50, 0.62)
const COLOR_EXPLORED: Color = Color(0.62, 0.70, 0.85)
const COLOR_SURVEYED: Color = Color(0.85, 0.90, 1.0)
const COLOR_HOME: Color = Color(1.0, 0.85, 0.30)
const COLOR_COLONY: Color = Color(0.30, 0.80, 0.45)
const COLOR_OUTPOST: Color = Color(0.20, 0.75, 0.72)
const COLOR_SELECTED: Color = Color(0.30, 0.72, 0.95)
const COLOR_ROUTE: Color = Color(1.0, 0.55, 0.20)
const COLOR_HAULER: Color = Color(0.95, 0.75, 0.30)
const COLOR_SCOUT: Color = Color(0.45, 0.85, 1.0)
const COLOR_OTHER: Color = Color(0.85, 0.55, 0.95)

var zoom: float = 1.0
var pan: Vector2 = Vector2.ZERO
var _centered_on_home: bool = true

var _state: WorldState
var _visible: Dictionary = {}
var _selected_system_id: int = -1
var _selected_fleet_id: int = -1
var _reveal_all: bool = true
var _hover_id: int = -1
var _dragging: bool = false
var _draw_list: Dictionary = {}
var _pos_cache: Dictionary = {}
var _pos_cache_key: String = ""
var _lane_ends: Array[PackedInt32Array] = []
var _lane_cache_state: WorldState = null
var _lane_cache_count: int = -1
var _system_ids: Array[int] = []
var _system_cache_state: WorldState = null
var _owned_cache: Dictionary = {}
var _owned_cache_key: String = ""
var _owned_cache_state: WorldState = null
var _tooltip: Label
var _preview: Label


func _init() -> void:
	name = "GalaxyMapView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(320, 240)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP

	_tooltip = Label.new()
	_tooltip.name = "MapTooltip"
	_tooltip.visible = false
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tooltip)

	_preview = Label.new()
	_preview.name = "MapMovePreview"
	_preview.visible = false
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	add_child(_preview)


func refresh(state: WorldState, visible_system_ids: Array[int], selected_system_id: int, selected_fleet_id: int, reveal_all: bool) -> void:
	_state = state
	_visible.clear()
	for id: int in visible_system_ids:
		_visible[id] = true
	_selected_system_id = selected_system_id
	_selected_fleet_id = selected_fleet_id
	_reveal_all = reveal_all
	if _hover_id != -1 and not _visible.has(_hover_id):
		_hover_id = -1
		_tooltip.visible = false
	queue_redraw()


func set_zoom(value: float) -> void:
	zoom = clampf(value, MIN_ZOOM, MAX_ZOOM)
	_centered_on_home = false
	queue_redraw()


func center_on_home() -> void:
	zoom = 1.0
	pan = Vector2.ZERO
	if _state != null and _state.systems.has(_state.home_system_id) and size.x > 0.0:
		var fit: Dictionary = _fit()
		var home: Vector2 = (_state.systems[_state.home_system_id] as StarSystem).position
		pan = size * 0.5 - _project(home, fit)
	_centered_on_home = true
	queue_redraw()


func is_centered_on_home() -> bool:
	return _centered_on_home


func _fit() -> Dictionary:
	var min_p: Vector2 = Vector2(INF, INF)
	var max_p: Vector2 = Vector2(-INF, -INF)
	if _state != null:
		for key: Variant in _state.systems.keys():
			var p: Vector2 = (_state.systems[key] as StarSystem).position
			min_p = min_p.min(p)
			max_p = max_p.max(p)
	if min_p.x == INF:
		min_p = Vector2.ZERO
		max_p = Vector2.ONE
	var span: Vector2 = max_p - min_p
	var area: Vector2 = size - Vector2(MARGIN, MARGIN) * 2.0
	if area.x <= 1.0 or area.y <= 1.0:
		area = Vector2(640, 400)
	var scale: float = minf(area.x / maxf(span.x, 0.001), area.y / maxf(span.y, 0.001))
	var center: Vector2 = (min_p + max_p) * 0.5
	return {"scale": scale, "center": center, "view": size * 0.5 if size.x > 0.0 else Vector2(320, 200)}


func _project(p: Vector2, fit: Dictionary) -> Vector2:
	var scale: float = float(fit["scale"]) * zoom
	return (fit["view"] as Vector2) + (p - (fit["center"] as Vector2)) * scale + pan


func _knowledge(system_id: int) -> String:
	if _state == null:
		return "unknown"
	return _state.get_system_knowledge(system_id)


## Builds the list of primitives to draw. Only visible systems are included, and
## only systems inside the viewport rect (plus a margin) are kept.
func _ensure_system_ids() -> void:
	if _system_cache_state == _state and _system_ids.size() == _state.systems.size():
		return
	_system_ids.clear()
	for raw: Variant in _state.systems.keys():
		_system_ids.append(int(raw))
	_system_ids.sort()
	_system_cache_state = _state


func _owned_badges() -> Dictionary:
	var key: String = "%d|%d|%d" % [_state.tick, _state.planets.size(), _state.seed]
	if key == _owned_cache_key and _owned_cache_state == _state:
		return _owned_cache
	var out: Dictionary = {}
	for raw: Variant in _state.systems.keys():
		var sys: StarSystem = _state.systems[raw] as StarSystem
		var owned: String = ""
		for planet_id: int in sys.planet_ids:
			if _state.planets.has(planet_id):
				var planet: Planet = _state.planets[planet_id] as Planet
				if planet.owner_id == 1:
					if planet.settlement_type == "outpost" and owned == "":
						owned = "outpost"
					elif planet.settlement_type != "outpost":
						owned = "colony"
		if owned != "":
			out[int(raw)] = owned
	_owned_cache = out
	_owned_cache_key = key
	_owned_cache_state = _state
	return out


func _positions(fit: Dictionary) -> Dictionary:
	var key: String = "%d|%.4f|%.2f|%.2f|%.1f|%.1f|%d" % [_state.systems.size(), zoom, pan.x, pan.y, size.x, size.y, _state.seed]
	if key == _pos_cache_key and _pos_cache.size() == _state.systems.size():
		return _pos_cache
	var out: Dictionary = {}
	for raw: Variant in _state.systems.keys():
		var sys: StarSystem = _state.systems[raw] as StarSystem
		out[int(raw)] = _project(sys.position, fit)
	_pos_cache = out
	_pos_cache_key = key
	return out


func _ensure_lanes() -> void:
	if _lane_cache_state == _state and _lane_cache_count == _state.lanes.size():
		return
	_lane_ends.clear()
	var lane_ids: Array = _state.lanes.keys()
	lane_ids.sort()
	for raw: Variant in lane_ids:
		var lane: Lane = _state.lanes[raw] as Lane
		_lane_ends.append(PackedInt32Array([lane.id, lane.system_a_id, lane.system_b_id]))
	_lane_cache_state = _state
	_lane_cache_count = _state.lanes.size()


func build_draw_list(state: WorldState, visible_system_ids: Array[int], selected_system_id: int, selected_fleet_id: int, reveal_all: bool) -> Dictionary:
	_state = state
	_visible.clear()
	for id: int in visible_system_ids:
		_visible[id] = true
	_selected_system_id = selected_system_id
	_selected_fleet_id = selected_fleet_id
	_reveal_all = reveal_all
	return _build()


func _build() -> Dictionary:
	var systems: Array[Dictionary] = []
	var lanes: Array[Dictionary] = []
	var fleets: Array[Dictionary] = []
	var route: PackedVector2Array = PackedVector2Array()
	if _state == null:
		return {"systems": systems, "lanes": lanes, "fleets": fleets, "route": route}
	var fit: Dictionary = _fit()
	var rect: Rect2 = Rect2(Vector2.ZERO, size if size.x > 0.0 else Vector2(640, 400)).grow(MARGIN)
	var positions: Dictionary = _positions(fit)

	_ensure_system_ids()
	var ids: Array[int] = _system_ids
	for raw: Variant in ids:
		var id: int = int(raw)
		if not _visible.has(id) or not _state.systems.has(id):
			continue
		var sys: StarSystem = _state.systems[id] as StarSystem
		var screen: Vector2 = positions[id]
		if not rect.has_point(screen):
			continue
		var knowledge: String = _state.get_system_knowledge(id)
		var style: String = "surveyed"
		if not _reveal_all:
			if knowledge == ExplorationSystem.KNOWLEDGE_KNOWN:
				style = "known"
			elif knowledge == ExplorationSystem.KNOWLEDGE_EXPLORED:
				style = "explored"
		var owned: String = str(_owned_badges().get(id, ""))
		systems.append({
			"id": id,
			"pos": screen,
			"style": style,
			"home": id == _state.home_system_id,
			"owned": owned,
			"selected": id == _selected_system_id,
			"show_details": _reveal_all or knowledge == ExplorationSystem.KNOWLEDGE_SURVEYED,
		})

	_ensure_lanes()
	for ends: PackedInt32Array in _lane_ends:
		var lane_id: int = ends[0]
		var lane: Lane = _state.lanes[lane_id] as Lane
		if not _visible.has(lane.system_a_id) or not _visible.has(lane.system_b_id):
			continue
		if not positions.has(lane.system_a_id) or not positions.has(lane.system_b_id):
			continue
		var a: Vector2 = positions[lane.system_a_id]
		var b: Vector2 = positions[lane.system_b_id]
		if not rect.has_point(a) and not rect.has_point(b):
			continue
		lanes.append({"id": lane_id, "a": lane.system_a_id, "b": lane.system_b_id, "from": a, "to": b})

	var fleet_ids: Array = _state.fleets.keys()
	fleet_ids.sort()
	for raw: Variant in fleet_ids:
		var fleet: Fleet = _state.fleets[raw] as Fleet
		if fleet.ship_ids.is_empty():
			continue
		var pos: Vector2 = Vector2.ZERO
		var anchor: int = fleet.system_id
		if fleet.in_transit:
			if not _state.systems.has(fleet.system_id) or not _state.systems.has(fleet.destination_system_id):
				continue
			var from_visible: bool = _visible.has(fleet.system_id)
			var to_visible: bool = _visible.has(fleet.destination_system_id)
			if not from_visible and not to_visible:
				continue
			# The departure tick is not stored, so in-transit fleets sit at the lane midpoint.
			pos = (_project((_state.systems[fleet.system_id] as StarSystem).position, fit) + _project((_state.systems[fleet.destination_system_id] as StarSystem).position, fit)) * 0.5
			anchor = fleet.system_id if from_visible else fleet.destination_system_id
		else:
			if not _visible.has(fleet.system_id) or not positions.has(fleet.system_id):
				continue
			pos = positions[fleet.system_id] + Vector2(8, -8)
		if not rect.has_point(pos):
			continue
		fleets.append({
			"id": fleet.id,
			"pos": pos,
			"kind": _fleet_kind(_state, fleet),
			"system_id": anchor,
			"destination_system_id": fleet.destination_system_id,
			"in_transit": fleet.in_transit,
			"selected": fleet.id == _selected_fleet_id,
		})

	if _selected_fleet_id != -1 and _state.fleets.has(_selected_fleet_id):
		var selected: Fleet = _state.fleets[_selected_fleet_id] as Fleet
		var start: int = selected.destination_system_id if selected.in_transit else selected.system_id
		if _visible.has(start) and _state.systems.has(start):
			route.append(_project((_state.systems[start] as StarSystem).position, fit))
		for hop: Dictionary in selected.remaining_route:
			var to_id: int = int(hop.get("to_system_id", -1))
			if _visible.has(to_id) and _state.systems.has(to_id):
				route.append(_project((_state.systems[to_id] as StarSystem).position, fit))
		if selected.in_transit and _state.systems.has(selected.system_id) and _visible.has(selected.system_id):
			route.insert(0, _project((_state.systems[selected.system_id] as StarSystem).position, fit))

	return {"systems": systems, "lanes": lanes, "fleets": fleets, "route": route}


static func _fleet_kind(state: WorldState, fleet: Fleet) -> String:
	if fleet.auto_haul:
		return "hauler"
	for ship_id: int in fleet.ship_ids:
		if state.ships.has(ship_id):
			var ship: Ship = state.ships[ship_id] as Ship
			if state.ship_designs.has(ship.design_id) and (state.ship_designs[ship.design_id] as ShipDesign).role == "scout":
				return "scout"
	return "other"


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.05, 0.08))
	_draw_list = _build()
	for lane: Dictionary in _draw_list["lanes"]:
		draw_line(lane["from"], lane["to"], COLOR_LANE, 1.0)
	var route: PackedVector2Array = _draw_list["route"]
	if route.size() >= 2:
		draw_polyline(route, COLOR_ROUTE, 2.5)
	for item: Dictionary in _draw_list["systems"]:
		var pos: Vector2 = item["pos"]
		var style: String = item["style"]
		if style == "known":
			draw_arc(pos, 5.0, 0.0, TAU, 20, COLOR_KNOWN, 1.5)
		elif style == "explored":
			draw_circle(pos, 5.0, COLOR_EXPLORED)
		else:
			draw_circle(pos, 5.0, COLOR_SURVEYED)
			draw_arc(pos, 8.0, 0.0, TAU, 24, COLOR_SURVEYED, 1.0)
		if bool(item["home"]):
			var d: float = 11.0
			draw_polyline(PackedVector2Array([pos + Vector2(0, -d), pos + Vector2(d, 0), pos + Vector2(0, d), pos + Vector2(-d, 0), pos + Vector2(0, -d)]), COLOR_HOME, 1.5)
		var owned: String = item["owned"]
		if owned != "":
			draw_circle(pos + Vector2(7, 7), 3.0, COLOR_COLONY if owned == "colony" else COLOR_OUTPOST)
		if bool(item["selected"]):
			draw_arc(pos, 13.0, 0.0, TAU, 28, COLOR_SELECTED, 1.5)
	for fleet: Dictionary in _draw_list["fleets"]:
		var p: Vector2 = fleet["pos"]
		var color: Color = COLOR_OTHER
		if fleet["kind"] == "hauler":
			color = COLOR_HAULER
		elif fleet["kind"] == "scout":
			color = COLOR_SCOUT
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -5), p + Vector2(4, 4), p + Vector2(-4, 4)]), color)
		if bool(fleet["selected"]):
			draw_arc(p, 8.0, 0.0, TAU, 16, COLOR_SELECTED, 1.0)


func system_at(screen_pos: Vector2) -> int:
	var list: Dictionary = _build()
	var best: int = -1
	var best_dist: float = HIT_RADIUS
	for item: Dictionary in list["systems"]:
		var dist: float = (item["pos"] as Vector2).distance_to(screen_pos)
		if dist <= best_dist:
			best_dist = dist
			best = int(item["id"])
	return best


func screen_position_of(system_id: int) -> Vector2:
	if _state == null or not _state.systems.has(system_id):
		return Vector2.ZERO
	return _project((_state.systems[system_id] as StarSystem).position, _fit())


func tooltip_for(state: WorldState, system_id: int, reveal_all: bool) -> String:
	if state == null or not state.systems.has(system_id):
		return ""
	var knowledge: String = state.get_system_knowledge(system_id)
	if not reveal_all and knowledge == ExplorationSystem.KNOWLEDGE_UNKNOWN:
		return ""
	return "%s [%s]" % [(state.systems[system_id] as StarSystem).name, knowledge.capitalize()]


func click_system(system_id: int) -> void:
	if _visible.has(system_id) or (_state != null and _visible.is_empty()):
		system_selected.emit(system_id)


func double_click_system(system_id: int) -> void:
	open_system_requested.emit(system_id)


## Same fuel preview and guard as FleetPanel: unreachable or out-of-range routes enqueue nothing.
func right_click_system(system_id: int) -> void:
	if _state == null or _selected_fleet_id == -1 or not _state.fleets.has(_selected_fleet_id):
		return
	if not _visible.has(system_id):
		return
	var fleet: Fleet = _state.fleets[_selected_fleet_id] as Fleet
	var origin_id: int = fleet.destination_system_id if fleet.in_transit else fleet.system_id
	var preview: String = ""
	var allowed: bool = true
	if fleet.in_transit and system_id == fleet.destination_system_id:
		preview = "Reroute: stop after current jump"
	else:
		var route: Array[Dictionary] = Pathfinder.find_route(_state, origin_id, system_id)
		if route.is_empty():
			preview = "Unreachable"
			allowed = false
		else:
			var max_jumps: int = MovementSystem.fleet_max_jumps(_state, fleet)
			if max_jumps >= 0 and route.size() > max_jumps:
				preview = "Insufficient fuel: route needs %d hops; weakest ship has range of %d jumps" % [route.size(), max_jumps]
				allowed = false
			else:
				preview = "Route: %d hops. Fuel sufficient." % route.size() if max_jumps >= 0 else "Route: %d hops." % route.size()
	_preview.text = preview
	_preview.visible = true
	if allowed:
		move_order_requested.emit(_selected_fleet_id, system_id)
	else:
		move_order_blocked.emit(preview)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom = clampf(zoom * 1.15, MIN_ZOOM, MAX_ZOOM)
			_centered_on_home = false
			queue_redraw()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom = clampf(zoom / 1.15, MIN_ZOOM, MAX_ZOOM)
			_centered_on_home = false
			queue_redraw()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.button_index == MOUSE_BUTTON_MIDDLE:
				_dragging = mb.pressed
			elif mb.pressed:
				var hit: int = system_at(mb.position)
				if hit != -1:
					right_click_system(hit)
				else:
					_dragging = true
			else:
				_dragging = false
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var hit_left: int = system_at(mb.position)
			if hit_left != -1:
				if mb.double_click:
					double_click_system(hit_left)
				else:
					click_system(hit_left)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if _dragging:
			pan += mm.relative
			_centered_on_home = false
			queue_redraw()
			return
		var hover: int = system_at(mm.position)
		if hover != _hover_id:
			_hover_id = hover
			var text: String = tooltip_for(_state, hover, _reveal_all) if hover != -1 else ""
			_tooltip.text = text
			_tooltip.visible = text != ""
		if _tooltip.visible:
			_tooltip.position = mm.position + Vector2(14, 14)
