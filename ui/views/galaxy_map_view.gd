class_name GalaxyMapView
extends Control
## Graphical galaxy map drawn with _draw(). Visibility is supplied by the main UI,
## so the map shows exactly the systems the text galaxy list shows.
##
## The map is split into two child layers. The static layer holds systems, lanes,
## knowledge rings, and ownership badges, all in world coordinates, and is rebuilt
## only when knowledge, ownership, visibility, or the galaxy itself changes. The
## dynamic layer holds fleets, the selected route, selection, and hover. Pan and
## zoom are applied with draw_set_transform, so they never rebuild either list.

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
var _tooltip: Label
var _preview: Label

var _static_layer: MapLayer
var _dynamic_layer: MapLayer

# Static cache. Positions are world coordinates.
var _static_systems: Array[Dictionary] = []
var _static_lanes: Array[Dictionary] = []
var _static_state: WorldState = null
var _static_reveal: bool = true
var _static_system_count: int = -1
var _static_lane_count: int = -1
var _static_visible_sig: int = 0
var _static_knowledge_sig: int = 0
var _static_owned_sig: int = 0
var _static_builds: int = 0

var _world: Dictionary = {}
var _world_state: WorldState = null
var _world_count: int = -1
var _system_ids: Array[int] = []
var _lane_ends: Array[PackedInt32Array] = []

var _fit_cache: Dictionary = {}
var _fit_state: WorldState = null
var _fit_size: Vector2 = Vector2.ZERO
var _fit_count: int = -1

var _dynamic: Dictionary = {}


class MapLayer extends Control:
	var owner_map: GalaxyMapView
	var static_layer: bool = true

	func _init(p_owner: GalaxyMapView, p_static: bool) -> void:
		owner_map = p_owner
		static_layer = p_static
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		name = "GalaxyMapStaticLayer" if p_static else "GalaxyMapDynamicLayer"

	func _draw() -> void:
		if owner_map == null:
			return
		if static_layer:
			owner_map._draw_static(self)
		else:
			owner_map._draw_dynamic(self)


func _init() -> void:
	name = "GalaxyMapView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(320, 240)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP

	_static_layer = MapLayer.new(self, true)
	_static_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_static_layer)
	_dynamic_layer = MapLayer.new(self, false)
	_dynamic_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dynamic_layer)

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


func _ready() -> void:
	resized.connect(_on_resized)


func _on_resized() -> void:
	_queue_layers()


func _queue_layers() -> void:
	queue_redraw()
	if _static_layer != null:
		_static_layer.queue_redraw()
	if _dynamic_layer != null:
		_dynamic_layer.queue_redraw()


func refresh(state: WorldState, visible_system_ids: Array[int], selected_system_id: int, selected_fleet_id: int, reveal_all: bool) -> void:
	_set_inputs(state, visible_system_ids, selected_system_id, selected_fleet_id, reveal_all)
	if _hover_id != -1 and not _visible.has(_hover_id):
		_hover_id = -1
		_tooltip.visible = false
	_queue_layers()


func _set_inputs(state: WorldState, visible_system_ids: Array[int], selected_system_id: int, selected_fleet_id: int, reveal_all: bool) -> void:
	_state = state
	_visible.clear()
	for id: int in visible_system_ids:
		_visible[id] = true
	_selected_system_id = selected_system_id
	_selected_fleet_id = selected_fleet_id
	_reveal_all = reveal_all


func set_zoom(value: float) -> void:
	zoom = clampf(value, MIN_ZOOM, MAX_ZOOM)
	_centered_on_home = false
	_queue_layers()


func pan_by(delta: Vector2) -> void:
	pan += delta
	_centered_on_home = false
	_queue_layers()


func center_on_home() -> void:
	zoom = 1.0
	pan = Vector2.ZERO
	if _state != null and _state.systems.has(_state.home_system_id) and size.x > 0.0:
		var fit: Dictionary = _fit()
		var home: Vector2 = (_state.systems[_state.home_system_id] as StarSystem).position
		pan = size * 0.5 - _project(home, fit)
	_centered_on_home = true
	_queue_layers()


func is_centered_on_home() -> bool:
	return _centered_on_home


func static_build_count() -> int:
	return _static_builds


func _fit() -> Dictionary:
	if _state == null:
		return {"scale": 1.0, "center": Vector2.ZERO, "view": Vector2(320, 200)}
	if _fit_state == _state and _fit_size == size and _fit_count == _state.systems.size():
		return _fit_cache
	var min_p: Vector2 = Vector2(INF, INF)
	var max_p: Vector2 = Vector2(-INF, -INF)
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
	_fit_cache = {"scale": scale, "center": center, "view": size * 0.5 if size.x > 0.0 else Vector2(320, 200)}
	_fit_state = _state
	_fit_size = size
	_fit_count = _state.systems.size()
	return _fit_cache


func _project(p: Vector2, fit: Dictionary) -> Vector2:
	var scale: float = float(fit["scale"]) * zoom
	return (fit["view"] as Vector2) + (p - (fit["center"] as Vector2)) * scale + pan


func _unproject(screen: Vector2) -> Vector2:
	var fit: Dictionary = _fit()
	var scale: float = float(fit["scale"]) * zoom
	if scale == 0.0:
		return Vector2.ZERO
	return (screen - (fit["view"] as Vector2) - pan) / scale + (fit["center"] as Vector2)


## World-space transform matching _project.
func _apply_transform(canvas: CanvasItem) -> void:
	var fit: Dictionary = _fit()
	var scale: float = float(fit["scale"]) * zoom
	var origin: Vector2 = (fit["view"] as Vector2) + pan - (fit["center"] as Vector2) * scale
	canvas.draw_set_transform(origin, 0.0, Vector2(scale, scale))


func _ensure_world() -> void:
	if _world_state == _state and _world_count == _state.systems.size() and _lane_ends.size() == _state.lanes.size():
		return
	_world.clear()
	_system_ids.clear()
	for raw: Variant in _state.systems.keys():
		var id: int = int(raw)
		_system_ids.append(id)
		_world[id] = (_state.systems[raw] as StarSystem).position
	_system_ids.sort()
	_lane_ends.clear()
	var lane_ids: Array = _state.lanes.keys()
	lane_ids.sort()
	for raw: Variant in lane_ids:
		var lane: Lane = _state.lanes[raw] as Lane
		_lane_ends.append(PackedInt32Array([lane.id, lane.system_a_id, lane.system_b_id]))
	_world_state = _state
	_world_count = _state.systems.size()


## Cheap signatures. Neither depends on the tick, pan, or zoom.
func _visible_signature() -> int:
	var sig: int = _visible.size()
	for raw: Variant in _visible.keys():
		sig = (sig * 31 + int(raw)) & 0x7fffffff
	return sig


func _knowledge_signature() -> int:
	var sig: int = 17
	for id: int in _system_ids:
		sig = (sig * 31 + _state.get_system_knowledge(id).hash()) & 0x7fffffff
	return sig


func _owned_signature() -> int:
	var sig: int = 23
	for raw: Variant in _state.planets.keys():
		var planet: Planet = _state.planets[raw] as Planet
		if planet.owner_id == 1:
			sig = (sig * 31 + planet.id * 7 + planet.system_id * 3 + planet.settlement_type.hash()) & 0x7fffffff
	return sig


func _ensure_static() -> void:
	if _state == null:
		_static_systems = []
		_static_lanes = []
		return
	_ensure_world()
	var visible_sig: int = _visible_signature()
	var knowledge_sig: int = _knowledge_signature()
	var owned_sig: int = _owned_signature()
	if (
		_static_state == _state
		and _static_reveal == _reveal_all
		and _static_system_count == _state.systems.size()
		and _static_lane_count == _state.lanes.size()
		and _static_visible_sig == visible_sig
		and _static_knowledge_sig == knowledge_sig
		and _static_owned_sig == owned_sig
	):
		return

	var owned: Dictionary = {}
	for raw: Variant in _state.planets.keys():
		var planet: Planet = _state.planets[raw] as Planet
		if planet.owner_id != 1:
			continue
		var current: String = str(owned.get(planet.system_id, ""))
		if planet.settlement_type == "outpost":
			if current == "":
				owned[planet.system_id] = "outpost"
		else:
			owned[planet.system_id] = "colony"

	var systems: Array[Dictionary] = []
	for id: int in _system_ids:
		if not _visible.has(id):
			continue
		var knowledge: String = _state.get_system_knowledge(id)
		var style: String = "surveyed"
		if not _reveal_all:
			if knowledge == ExplorationSystem.KNOWLEDGE_KNOWN:
				style = "known"
			elif knowledge == ExplorationSystem.KNOWLEDGE_EXPLORED:
				style = "explored"
		systems.append({
			"id": id,
			"pos": _world[id],
			"style": style,
			"home": id == _state.home_system_id,
			"owned": str(owned.get(id, "")),
			"show_details": _reveal_all or knowledge == ExplorationSystem.KNOWLEDGE_SURVEYED,
		})

	var lanes: Array[Dictionary] = []
	for ends: PackedInt32Array in _lane_ends:
		if not _visible.has(ends[1]) or not _visible.has(ends[2]):
			continue
		if not _world.has(ends[1]) or not _world.has(ends[2]):
			continue
		lanes.append({"id": ends[0], "a": ends[1], "b": ends[2], "from": _world[ends[1]], "to": _world[ends[2]]})

	_static_systems = systems
	_static_lanes = lanes
	_static_state = _state
	_static_reveal = _reveal_all
	_static_system_count = _state.systems.size()
	_static_lane_count = _state.lanes.size()
	_static_visible_sig = visible_sig
	_static_knowledge_sig = knowledge_sig
	_static_owned_sig = owned_sig
	_static_builds += 1
	if _static_layer != null:
		_static_layer.queue_redraw()


func _build_dynamic() -> Dictionary:
	var fleets: Array[Dictionary] = []
	var route: PackedVector2Array = PackedVector2Array()
	if _state == null:
		return {"fleets": fleets, "route": route}
	_ensure_world()
	var fleet_ids: Array = _state.fleets.keys()
	fleet_ids.sort()
	for raw: Variant in fleet_ids:
		var fleet: Fleet = _state.fleets[raw] as Fleet
		if fleet.ship_ids.is_empty():
			continue
		var pos: Vector2 = Vector2.ZERO
		var anchor: int = fleet.system_id
		if fleet.in_transit:
			if not _world.has(fleet.system_id) or not _world.has(fleet.destination_system_id):
				continue
			var from_visible: bool = _visible.has(fleet.system_id)
			var to_visible: bool = _visible.has(fleet.destination_system_id)
			if not from_visible and not to_visible:
				continue
			# The departure tick is not stored, so in-transit fleets sit at the lane midpoint.
			if from_visible and to_visible:
				pos = ((_world[fleet.system_id] as Vector2) + (_world[fleet.destination_system_id] as Vector2)) * 0.5
			else:
				# One end is unknown: stay on the visible end so the midpoint does not
				# reveal the unknown system's direction and distance.
				pos = _world[fleet.system_id] if from_visible else _world[fleet.destination_system_id]
			anchor = fleet.system_id if from_visible else fleet.destination_system_id
		else:
			if not _visible.has(fleet.system_id) or not _world.has(fleet.system_id):
				continue
			pos = _world[fleet.system_id]
		fleets.append({
			"id": fleet.id,
			"pos": pos,
			"offset": Vector2.ZERO if fleet.in_transit else Vector2(8, -8),
			"kind": _fleet_kind(_state, fleet),
			"system_id": anchor,
			"destination_system_id": fleet.destination_system_id,
			"in_transit": fleet.in_transit,
			"selected": fleet.id == _selected_fleet_id,
		})

	if _selected_fleet_id != -1 and _state.fleets.has(_selected_fleet_id):
		var selected: Fleet = _state.fleets[_selected_fleet_id] as Fleet
		if selected.in_transit and _world.has(selected.system_id) and _visible.has(selected.system_id):
			route.append(_world[selected.system_id])
		var start: int = selected.destination_system_id if selected.in_transit else selected.system_id
		if _visible.has(start) and _world.has(start):
			route.append(_world[start])
		for hop: Dictionary in selected.remaining_route:
			var to_id: int = int(hop.get("to_system_id", -1))
			if _visible.has(to_id) and _world.has(to_id):
				route.append(_world[to_id])
	return {"fleets": fleets, "route": route}


## Builds the list of primitives to draw. Only visible systems are included.
## Positions are world coordinates; pan and zoom are applied when drawing.
## The static part is reused unless knowledge, ownership, visibility, or the galaxy changed.
func build_draw_list(state: WorldState, visible_system_ids: Array[int], selected_system_id: int, selected_fleet_id: int, reveal_all: bool) -> Dictionary:
	_set_inputs(state, visible_system_ids, selected_system_id, selected_fleet_id, reveal_all)
	_ensure_static()
	_dynamic = _build_dynamic()
	if _dynamic_layer != null:
		_dynamic_layer.queue_redraw()
	return {
		"systems": _static_systems,
		"lanes": _static_lanes,
		"fleets": _dynamic["fleets"],
		"route": _dynamic["route"],
	}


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
	if _state == null:
		return
	_ensure_static()
	_dynamic = _build_dynamic()


func _draw_static(canvas: CanvasItem) -> void:
	if _state == null:
		return
	_ensure_static()
	var fit: Dictionary = _fit()
	var scale: float = maxf(float(fit["scale"]) * zoom, 0.0001)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_apply_transform(canvas)
	for lane: Dictionary in _static_lanes:
		canvas.draw_line(lane["from"], lane["to"], COLOR_LANE, 1.0 / scale)
	for item: Dictionary in _static_systems:
		var pos: Vector2 = item["pos"]
		var style: String = item["style"]
		if style == "known":
			canvas.draw_arc(pos, 5.0 / scale, 0.0, TAU, 20, COLOR_KNOWN, 1.5 / scale)
		elif style == "explored":
			canvas.draw_circle(pos, 5.0 / scale, COLOR_EXPLORED)
		else:
			canvas.draw_circle(pos, 5.0 / scale, COLOR_SURVEYED)
			canvas.draw_arc(pos, 8.0 / scale, 0.0, TAU, 24, COLOR_SURVEYED, 1.0 / scale)
		if bool(item["home"]):
			var d: float = 11.0 / scale
			canvas.draw_polyline(PackedVector2Array([pos + Vector2(0, -d), pos + Vector2(d, 0), pos + Vector2(0, d), pos + Vector2(-d, 0), pos + Vector2(0, -d)]), COLOR_HOME, 1.5 / scale)
		var owned: String = item["owned"]
		if owned != "":
			canvas.draw_circle(pos + Vector2(7, 7) / scale, 3.0 / scale, COLOR_COLONY if owned == "colony" else COLOR_OUTPOST)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_dynamic(canvas: CanvasItem) -> void:
	if _state == null:
		return
	var fit: Dictionary = _fit()
	var scale: float = maxf(float(fit["scale"]) * zoom, 0.0001)
	_apply_transform(canvas)
	var route: PackedVector2Array = _dynamic.get("route", PackedVector2Array())
	if route.size() >= 2:
		canvas.draw_polyline(route, COLOR_ROUTE, 2.5 / scale)
	if _selected_system_id != -1 and _visible.has(_selected_system_id) and _world.has(_selected_system_id):
		canvas.draw_arc(_world[_selected_system_id], 13.0 / scale, 0.0, TAU, 28, COLOR_SELECTED, 1.5 / scale)
	if _hover_id != -1 and _visible.has(_hover_id) and _world.has(_hover_id):
		canvas.draw_arc(_world[_hover_id], 10.0 / scale, 0.0, TAU, 24, Color(1, 1, 1, 0.45), 1.0 / scale)
	for fleet: Dictionary in _dynamic.get("fleets", []):
		var p: Vector2 = (fleet["pos"] as Vector2) + (fleet["offset"] as Vector2) / scale
		var color: Color = COLOR_OTHER
		if fleet["kind"] == "hauler":
			color = COLOR_HAULER
		elif fleet["kind"] == "scout":
			color = COLOR_SCOUT
		canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -5) / scale, p + Vector2(4, 4) / scale, p + Vector2(-4, 4) / scale]), color)
		if bool(fleet["selected"]):
			canvas.draw_arc(p, 8.0 / scale, 0.0, TAU, 16, COLOR_SELECTED, 1.0 / scale)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func system_at(screen_pos: Vector2) -> int:
	if _state == null:
		return -1
	_ensure_static()
	var fit: Dictionary = _fit()
	var scale: float = maxf(float(fit["scale"]) * zoom, 0.0001)
	var world: Vector2 = _unproject(screen_pos)
	var best: int = -1
	var best_dist: float = HIT_RADIUS / scale
	for item: Dictionary in _static_systems:
		var dist: float = (item["pos"] as Vector2).distance_to(world)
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
			set_zoom(zoom * 1.15)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			set_zoom(zoom / 1.15)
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
			pan_by(mm.relative)
			return
		var hover: int = system_at(mm.position)
		if hover != _hover_id:
			_hover_id = hover
			var text: String = tooltip_for(_state, hover, _reveal_all) if hover != -1 else ""
			_tooltip.text = text
			_tooltip.visible = text != ""
			if _dynamic_layer != null:
				_dynamic_layer.queue_redraw()
		if _tooltip.visible:
			_tooltip.position = mm.position + Vector2(14, 14)
