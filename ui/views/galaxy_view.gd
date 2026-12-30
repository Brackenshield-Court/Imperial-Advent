class_name GalaxyView
extends VBoxContainer
## Scrollable list of visible star systems with compact summary and Open System action.

signal system_selected(system_id: int)
signal open_system_requested(system_id: int)

var _header_label: Label
var _system_list: ItemList
var _summary_label: Label
var _open_button: Button

var _listed_system_ids: Array[int] = []
var _selected_system_id: int = -1
var _reveal_all: bool = true


func _init() -> void:
	name = "GalaxyView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_header_label = Label.new()
	_header_label.text = "Galaxy Systems"
	add_child(_header_label)

	_system_list = ItemList.new()
	_system_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_system_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_system_list.item_selected.connect(_on_item_selected)
	_system_list.item_activated.connect(_on_item_activated)
	add_child(_system_list)

	var summary_bar: HBoxContainer = HBoxContainer.new()
	summary_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(summary_bar)

	_summary_label = Label.new()
	_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_label.text = "Select a system to inspect."
	summary_bar.add_child(_summary_label)

	_open_button = Button.new()
	_open_button.text = "Open System"
	_open_button.disabled = true
	_open_button.pressed.connect(_on_open_pressed)
	summary_bar.add_child(_open_button)


func refresh(
	state: WorldState,
	visible_system_ids: Array[int],
	selected_id: int,
	reveal_all: bool = true
) -> void:
	_reveal_all = reveal_all
	_listed_system_ids = visible_system_ids.duplicate()
	_listed_system_ids.sort()
	_selected_system_id = selected_id

	if _reveal_all:
		_header_label.text = "Galaxy Systems (%d visible / %d total)" % [
			_listed_system_ids.size(),
			state.systems.size(),
		]
	else:
		_header_label.text = "Galaxy (%d visible)" % _listed_system_ids.size()

	var fleet_counts: Dictionary = {}
	for fleet_key: Variant in state.fleets.keys():
		var fleet: Fleet = state.fleets[fleet_key]
		if not fleet.in_transit:
			fleet_counts[fleet.system_id] = int(fleet_counts.get(fleet.system_id, 0)) + 1

	_system_list.clear()
	var selected_index: int = -1
	for i: int in _listed_system_ids.size():
		var sys_id: int = _listed_system_ids[i]
		if not state.systems.has(sys_id):
			continue
		var sys: StarSystem = state.systems[sys_id]
		var badge: String = " [HOME]" if sys_id == state.home_system_id else ""
		var f_count: int = int(fleet_counts.get(sys_id, 0))
		var knowledge: String = state.get_system_knowledge(sys_id)
		var planets_text: String = str(sys.planet_ids.size())
		if not _reveal_all and knowledge == ExplorationSystem.KNOWLEDGE_KNOWN:
			planets_text = "?"
		var line: String = "[%d] %s%s [%s] — Planets: %s | Lanes: %d | Fleets: %d" % [
			sys.id,
			sys.name,
			badge,
			knowledge.capitalize(),
			planets_text,
			sys.lane_ids.size(),
			f_count,
		]
		_system_list.add_item(line)
		if sys_id == _selected_system_id:
			selected_index = i

	if selected_index != -1:
		_system_list.select(selected_index)
	elif not _listed_system_ids.is_empty():
		_selected_system_id = _listed_system_ids[0]
		_system_list.select(0)
	else:
		_selected_system_id = -1

	_update_summary(state)


func _update_summary(state: WorldState) -> void:
	if _selected_system_id == -1 or not state.systems.has(_selected_system_id):
		_summary_label.text = "Select a system to inspect."
		_open_button.disabled = true
		return

	var sys: StarSystem = state.systems[_selected_system_id]
	var lane_parts: Array[String] = []
	var sorted_lanes: Array[int] = sys.lane_ids.duplicate()
	sorted_lanes.sort()
	for lane_id: int in sorted_lanes:
		if not state.lanes.has(lane_id):
			continue
		var lane: Lane = state.lanes[lane_id]
		var other_id: int = lane.other_system(sys.id)
		var other_name: String = (
			(state.systems[other_id] as StarSystem).name
			if state.systems.has(other_id)
			else "System %d" % other_id
		)
		if not _reveal_all and state.get_system_knowledge(other_id) == ExplorationSystem.KNOWLEDGE_UNKNOWN:
			other_name = "Unknown system"
		lane_parts.append("%s (%dt)" % [other_name, lane.travel_ticks])

	var fleet_parts: Array[String] = []
	var fleet_keys: Array = state.fleets.keys()
	fleet_keys.sort()
	for fleet_key: Variant in fleet_keys:
		var fleet: Fleet = state.fleets[fleet_key]
		if not fleet.in_transit and fleet.system_id == sys.id:
			fleet_parts.append(fleet.name)

	var lanes_text: String = ", ".join(lane_parts) if not lane_parts.is_empty() else "None"
	var fleets_text: String = ", ".join(fleet_parts) if not fleet_parts.is_empty() else "None"
	_summary_label.text = "%s [ID %d] | Lanes: %s | Fleets: %s" % [
		sys.name,
		sys.id,
		lanes_text,
		fleets_text,
	]
	_open_button.disabled = false


func _on_item_selected(index: int) -> void:
	if index < 0 or index >= _listed_system_ids.size():
		return
	_selected_system_id = _listed_system_ids[index]
	system_selected.emit(_selected_system_id)


func _on_item_activated(index: int) -> void:
	if index < 0 or index >= _listed_system_ids.size():
		return
	_selected_system_id = _listed_system_ids[index]
	open_system_requested.emit(_selected_system_id)


func _on_open_pressed() -> void:
	if _selected_system_id != -1:
		open_system_requested.emit(_selected_system_id)
