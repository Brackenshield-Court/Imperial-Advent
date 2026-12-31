class_name SystemView
extends VBoxContainer
## Displays one star system: header, clickable hyperlanes, planets, and fleets.

signal open_system_requested(system_id: int)
signal open_planet_requested(planet_id: int)
signal back_to_galaxy_requested()
signal fleet_selected(fleet_id: int)

var _header_label: Label
var _lanes_box: VBoxContainer
var _planets_box: VBoxContainer
var _fleets_label: Label


func _init() -> void:
	name = "SystemView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(top_row)

	var back_btn: Button = Button.new()
	back_btn.text = "< Galaxy"
	back_btn.pressed.connect(func() -> void: back_to_galaxy_requested.emit())
	top_row.add_child(back_btn)

	_header_label = Label.new()
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_label.text = "System View"
	top_row.add_child(_header_label)

	_orbit = OrbitDiagram.new()
	_orbit.planet_clicked.connect(func(planet_id: int) -> void: open_planet_requested.emit(planet_id))
	add_child(_orbit)
	_fleet_chips = HBoxContainer.new()
	_fleet_chips.name = "FleetChips"
	add_child(_fleet_chips)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)

	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

	var lanes_title: Label = Label.new()
	lanes_title.text = "Connected Hyperlanes"
	body.add_child(lanes_title)

	_lanes_box = VBoxContainer.new()
	body.add_child(_lanes_box)

	var planets_title: Label = Label.new()
	planets_title.text = "Planets"
	body.add_child(planets_title)

	_planets_box = VBoxContainer.new()
	body.add_child(_planets_box)

	var fleets_title: Label = Label.new()
	fleets_title.text = "Fleets (Present / Arriving)"
	body.add_child(fleets_title)

	_fleets_label = Label.new()
	_fleets_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_fleets_label)


func _clear_children(container: Node) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()


func refresh(
	state: WorldState,
	system_id: int,
	visible_system_set: Dictionary,
	deposits_visible: bool,
	reveal_all: bool = true
) -> void:
	_clear_children(_lanes_box)
	_clear_children(_planets_box)

	if not state.systems.has(system_id):
		_header_label.text = "No system selected"
		_fleets_label.text = "None"
		return

	var sys: StarSystem = state.systems[system_id]
	var home_badge: String = " [HOME]" if sys.id == state.home_system_id else ""
	_header_label.text = "%s%s — ID %d — Pos (%.1f, %.1f)" % [
		sys.name,
		home_badge,
		sys.id,
		sys.position.x,
		sys.position.y,
	]

	var sorted_lanes: Array[int] = sys.lane_ids.duplicate()
	sorted_lanes.sort()
	for lane_id: int in sorted_lanes:
		if not state.lanes.has(lane_id):
			continue
		var lane: Lane = state.lanes[lane_id]
		var other_id: int = lane.other_system(sys.id)
		var btn: Button = Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if visible_system_set.has(other_id) and state.systems.has(other_id):
			var other_sys: StarSystem = state.systems[other_id]
			btn.text = "-> %s [%d] (%d ticks)" % [other_sys.name, other_sys.id, lane.travel_ticks]
			btn.pressed.connect(func() -> void: open_system_requested.emit(other_id))
		else:
			btn.text = "-> Unknown system (%d ticks)" % lane.travel_ticks
			btn.disabled = true
		_lanes_box.add_child(btn)

	var knowledge: String = state.get_system_knowledge(system_id)
	_header_label.text += " [%s]" % knowledge.capitalize()
	var planets_known: bool = reveal_all or ExplorationSystem.knowledge_rank(knowledge) >= ExplorationSystem.knowledge_rank(ExplorationSystem.KNOWLEDGE_EXPLORED)
	if not planets_known:
		var hidden_lbl: Label = Label.new()
		hidden_lbl.text = "Unexplored — send a fleet to explore"
		_planets_box.add_child(hidden_lbl)

	var sorted_planets: Array[int] = sys.planet_ids.duplicate()
	sorted_planets.sort()
	if not planets_known:
		sorted_planets = []
	for planet_id: int in sorted_planets:
		if not state.planets.has(planet_id):
			continue
		var planet: Planet = state.planets[planet_id]
		var p_btn: Button = Button.new()
		p_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if deposits_visible:
			p_btn.text = "Orbit %d: %s — %s, size %d (%d deposits)" % [
				planet.orbit_index,
				planet.name,
				planet.planet_type,
				planet.size,
				planet.deposits.size(),
			]
		else:
			p_btn.text = "Orbit %d: %s — %s (Unsurveyed — send a scout to survey size, slots, and deposits)" % [
				planet.orbit_index,
				planet.name,
				planet.planet_type,
			]
		if planet.owner_id == 1:
			p_btn.text += " [%s]" % ("Outpost" if planet.settlement_type == "outpost" else "Colony")
		p_btn.pressed.connect(func() -> void: open_planet_requested.emit(planet_id))
		_planets_box.add_child(p_btn)

	if planets_known and sorted_planets.is_empty():
		var none_lbl: Label = Label.new()
		none_lbl.text = "No planets in this system."
		_planets_box.add_child(none_lbl)

	var fleet_lines: Array[String] = []
	var fleet_keys: Array = state.fleets.keys()
	fleet_keys.sort()
	for fleet_key: Variant in fleet_keys:
		var fleet: Fleet = state.fleets[fleet_key]
		if not fleet.in_transit and fleet.system_id == sys.id:
			fleet_lines.append("%s (Stationed)" % fleet.name)
		elif fleet.in_transit and fleet.destination_system_id == sys.id:
			fleet_lines.append("%s (Arriving tick %d)" % [fleet.name, fleet.arrival_tick])

	_fleets_label.text = "\n".join(fleet_lines) if not fleet_lines.is_empty() else "None"

	var diagram: Dictionary = build_orbit_diagram(state, system_id, visible_system_set, deposits_visible, reveal_all)
	_orbit.planets.assign(diagram["planets"])
	_orbit.queue_redraw()
	for child: Node in _fleet_chips.get_children():
		_fleet_chips.remove_child(child)
		child.queue_free()
	for fleet_key: Variant in fleet_keys:
		var fleet: Fleet = state.fleets[fleet_key]
		if not fleet.in_transit and fleet.system_id == sys.id:
			var chip: Button = Button.new()
			chip.text = fleet.name
			chip.name = "FleetChip_%d" % fleet.id
			chip.pressed.connect(func() -> void: fleet_selected.emit(fleet.id))
			_fleet_chips.add_child(chip)


var _orbit: OrbitDiagram
var _fleet_chips: HBoxContainer


class OrbitDiagram extends Control:
	signal planet_clicked(planet_id: int)

	var planets: Array[Dictionary] = []
	var star_name: String = ""

	func _init() -> void:
		name = "OrbitDiagram"
		custom_minimum_size = Vector2(320, 260)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		var center: Vector2 = size * 0.5
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.05, 0.08))
		draw_circle(center, 12.0, Color(1.0, 0.85, 0.35))
		for p: Dictionary in planets:
			var radius: float = _orbit_radius(p)
			var color: Color = p["color"]
			if str(p["type"]) == "asteroid_belt":
				var steps: int = 48
				for i: int in steps:
					if i % 2 == 0:
						draw_arc(center, radius, TAU * float(i) / steps, TAU * float(i + 1) / steps, 4, color, 2.0)
			else:
				draw_arc(center, radius, 0.0, TAU, 64, Color(0.25, 0.3, 0.42), 1.0)
			var pos: Vector2 = _planet_position(p)
			var pr: float = float(p["radius"])
			draw_circle(pos, pr, color)
			var badge: String = str(p["badge"])
			if badge != "":
				draw_circle(pos + Vector2(pr, -pr), 3.5, Color(0.3, 0.8, 0.45) if badge == "colony" else Color(0.2, 0.75, 0.72))
			if bool(p["shipyard"]):
				draw_rect(Rect2(pos + Vector2(-pr - 6, pr), Vector2(5, 5)), Color(0.3, 0.72, 0.95))
			draw_string(get_theme_default_font(), pos + Vector2(pr + 3, 4), str(p["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.86, 0.89, 0.94))


	func _orbit_radius(p: Dictionary) -> float:
		var max_orbit: int = 1
		for other: Dictionary in planets:
			max_orbit = maxi(max_orbit, int(other["orbit"]))
		var max_r: float = maxf(20.0, minf(size.x, size.y) * 0.5 - 18.0)
		return 24.0 + (max_r - 24.0) * float(int(p["orbit"])) / float(max_orbit)


	func _planet_position(p: Dictionary) -> Vector2:
		var angle: float = -PI * 0.5 + float(int(p["orbit"])) * 0.9
		return size * 0.5 + Vector2(cos(angle), sin(angle)) * _orbit_radius(p)


	func planet_screen_position(planet_id: int) -> Vector2:
		for p: Dictionary in planets:
			if int(p["id"]) == planet_id:
				return _planet_position(p)
		return Vector2(-1, -1)


	## Returns the planet under a point, or -1. The hit area is the drawn disc plus a small margin.
	func planet_at(point: Vector2) -> int:
		var best: int = -1
		var best_distance: float = INF
		for p: Dictionary in planets:
			var distance: float = point.distance_to(_planet_position(p))
			if distance <= maxf(float(p["radius"]) + 4.0, 10.0) and distance < best_distance:
				best = int(p["id"])
				best_distance = distance
		return best


	func click_at(point: Vector2) -> void:
		var planet_id: int = planet_at(point)
		if planet_id != -1:
			planet_clicked.emit(planet_id)


	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mouse: InputEventMouseButton = event
			if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
				click_at(mouse.position)
				accept_event()


static func planet_color(planet_type: String) -> Color:
	match planet_type:
		"terran":
			return Color(0.35, 0.7, 0.65)
		"rocky":
			return Color(0.76, 0.64, 0.45)
		"icy":
			return Color(0.75, 0.88, 0.98)
		"gas_giant":
			return Color(0.95, 0.6, 0.25)
		"asteroid_belt":
			return Color(0.6, 0.58, 0.55)
	return Color(0.7, 0.7, 0.7)


## Draw-list data for the orbit diagram. Planets appear only when the system is
## explored, and sizes only when it is surveyed, matching the text lists.
func build_orbit_diagram(state: WorldState, system_id: int, _visible_system_set: Dictionary, deposits_visible: bool, reveal_all: bool = true) -> Dictionary:
	var out: Array[Dictionary] = []
	if not state.systems.has(system_id):
		return {"planets": out}
	var knowledge: String = state.get_system_knowledge(system_id)
	var planets_known: bool = reveal_all or ExplorationSystem.knowledge_rank(knowledge) >= ExplorationSystem.knowledge_rank(ExplorationSystem.KNOWLEDGE_EXPLORED)
	if not planets_known:
		return {"planets": out}
	var sys: StarSystem = state.systems[system_id] as StarSystem
	var ids: Array[int] = sys.planet_ids.duplicate()
	ids.sort()
	for planet_id: int in ids:
		if not state.planets.has(planet_id):
			continue
		var planet: Planet = state.planets[planet_id] as Planet
		var shipyard: bool = false
		if planet.owner_id == 1:
			for b: BuildingInstance in planet.buildings:
				if b.building_id == "shipyard":
					shipyard = true
		var badge: String = ""
		if planet.owner_id == 1:
			badge = "outpost" if planet.settlement_type == "outpost" else "colony"
		out.append({
			"id": planet.id,
			"name": planet.name,
			"type": planet.planet_type,
			"orbit": planet.orbit_index,
			"radius": (4.0 + float(planet.size) * 1.5) if deposits_visible else 6.0,
			"color": planet_color(planet.planet_type),
			"badge": badge,
			"shipyard": shipyard,
		})
	return {"planets": out}

