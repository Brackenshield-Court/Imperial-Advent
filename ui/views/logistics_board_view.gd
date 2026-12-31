class_name LogisticsBoardView
extends VBoxContainer
## Read-only logistics status board: shortages with starvation reasons,
## active haul assignments, and auto-hauler health.

var _summary_label: Label
var _shortages_label: Label
var _assignments_label: Label
var _haulers_label: Label
var _hauling: HaulingSystem = HaulingSystem.new()


func _init() -> void:
	name = "LogisticsBoardView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var title: Label = Label.new()
	title.text = "Logistics Status Board"
	add_child(title)

	_summary_label = _add_label("LogisticsBoardSummary")
	add_child(HSeparator.new())
	_add_heading("Shortages")
	_shortages_label = _add_label("LogisticsBoardShortages")
	add_child(HSeparator.new())
	_add_heading("Active Assignments")
	_assignments_label = _add_label("LogisticsBoardAssignments")
	add_child(HSeparator.new())
	_add_heading("Auto-Hauler Health")
	_haulers_label = _add_label("LogisticsBoardHaulers")


func _add_heading(text: String) -> void:
	var label: Label = Label.new()
	label.text = text
	add_child(label)


func _add_label(node_name: String) -> Label:
	var label: Label = Label.new()
	label.name = node_name
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(label)
	return label


static func _planet_name(state: WorldState, planet_id: int, reveal_all: bool = true) -> String:
	if state.planets.has(planet_id):
		var planet: Planet = state.planets[planet_id] as Planet
		if not _system_visible(state, planet.system_id, reveal_all):
			return "Unknown planet"
		return planet.name
	return "planet %d" % planet_id


static func _system_visible(state: WorldState, system_id: int, reveal_all: bool) -> bool:
	return reveal_all or state.get_system_knowledge(system_id) != ExplorationSystem.KNOWLEDGE_UNKNOWN


static func _system_name(state: WorldState, system_id: int, reveal_all: bool = true) -> String:
	if not _system_visible(state, system_id, reveal_all):
		return "Unknown system"
	if state.systems.has(system_id):
		return (state.systems[system_id] as StarSystem).name
	return "system %d" % system_id


func refresh(state: WorldState, engine: SimulationEngine, reveal_all: bool = true) -> void:
	if state == null or engine == null:
		_summary_label.text = "No game loaded"
		return
	var owned: Dictionary = engine.get("_owned_planet_ids") as Dictionary
	var hauler_ids: Dictionary = engine.get("_auto_hauler_fleet_ids") as Dictionary
	var board: Dictionary = _hauling.build_status_board(state, Callable(engine, "find_route"), owned, hauler_ids)

	var shortage_lines: Array[String] = []
	for entry: Variant in board.get("shortages", []):
		var d: Dictionary = entry
		var limit: int = int(d.get("max_jumps", 0))
		shortage_lines.append("%s (%s) — %s: %d/%d | priority %d | max jumps %s | inbound %d | unmet %d\n    %s" % [
			(_planet_name(state, int(d.get("planet_id", -1)), reveal_all) if not reveal_all else str(d.get("planet_name", ""))), _system_name(state, int(d.get("system_id", -1)), reveal_all),
			str(d.get("resource_id", "")), int(d.get("stock", 0)), int(d.get("target", 0)),
			int(d.get("priority", 1)), "unlimited" if limit <= 0 else str(limit),
			int(d.get("in_transit_in", 0)), int(d.get("unmet_deficit", 0)),
			str(d.get("starvation_reason", "")),
		])
	_shortages_label.text = "None" if shortage_lines.is_empty() else "\n".join(shortage_lines)

	var assignment_lines: Array[String] = []
	for entry: Variant in board.get("assignments", []):
		var d: Dictionary = entry
		assignment_lines.append("%s: %d %s from %s to %s (%s)" % [
			str(d.get("fleet_name", "")), int(d.get("amount", 0)), str(d.get("resource_id", "")),
			_planet_name(state, int(d.get("source_planet_id", -1)), reveal_all),
			_planet_name(state, int(d.get("dest_planet_id", -1)), reveal_all),
			str(d.get("phase", "")),
		])
	_assignments_label.text = "None" if assignment_lines.is_empty() else "\n".join(assignment_lines)

	var hauler_lines: Array[String] = []
	var counts: Dictionary = {"active": 0, "idle": 0, "stuck": 0}
	for entry: Variant in board.get("haulers", []):
		var d: Dictionary = entry
		var status: String = str(d.get("status", "idle"))
		counts[status] = int(counts.get(status, 0)) + 1
		var line: String = "%s (%s): %s | idle %d ticks | %s" % [
			str(d.get("fleet_name", "")), _system_name(state, int(d.get("system_id", -1)), reveal_all),
			status.capitalize(), int(d.get("idle_ticks", 0)), str(d.get("last_decision", "")),
		]
		if not str(d.get("stuck_reason", "")).is_empty():
			line += " | stuck: %s" % str(d.get("stuck_reason", ""))
		hauler_lines.append(line)
	_haulers_label.text = "No auto-haulers" if hauler_lines.is_empty() else "\n".join(hauler_lines)
	_summary_label.text = "Shortages: %d | Assignments: %d | Haulers: %d active, %d idle, %d stuck" % [
		shortage_lines.size(), assignment_lines.size(),
		int(counts["active"]), int(counts["idle"]), int(counts["stuck"]),
	]
