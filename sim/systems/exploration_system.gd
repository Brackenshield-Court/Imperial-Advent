class_name ExplorationSystem
extends RefCounted
## Empire knowledge: unknown -> known -> explored -> surveyed.
## Knowledge lives in WorldState.system_knowledge, never on StarSystem.

const KNOWLEDGE_UNKNOWN: String = "unknown"
const KNOWLEDGE_KNOWN: String = "known"
const KNOWLEDGE_EXPLORED: String = "explored"
const KNOWLEDGE_SURVEYED: String = "surveyed"

## MVP default survey duration in ticks; flagged for project-owner review after Slice 8.
const SURVEY_TICKS: int = 4


static func knowledge_rank(level: String) -> int:
	match level:
		KNOWLEDGE_KNOWN:
			return 1
		KNOWLEDGE_EXPLORED:
			return 2
		KNOWLEDGE_SURVEYED:
			return 3
	return 0


static func neighbor_ids(state: WorldState, system_id: int) -> Array[int]:
	var out: Array[int] = []
	if state == null or not state.systems.has(system_id):
		return out
	var sys: StarSystem = state.systems[system_id] as StarSystem
	for lane_id: int in sys.lane_ids:
		if not state.lanes.has(lane_id):
			continue
		var lane: Lane = state.lanes[lane_id] as Lane
		var other: int = lane.other_system(system_id)
		if other != -1 and state.systems.has(other) and not out.has(other):
			out.append(other)
	out.sort()
	return out


## Raises system_id to at least level. Returns true when the level increased.
static func _upgrade(state: WorldState, system_id: int, level: String) -> bool:
	if not state.systems.has(system_id):
		return false
	if knowledge_rank(state.get_system_knowledge(system_id)) >= knowledge_rank(level):
		return false
	state.system_knowledge[system_id] = level
	return true


static func _discover_neighbors(state: WorldState, system_id: int, events: Array[SimEvent]) -> void:
	for neighbor: int in neighbor_ids(state, system_id):
		if _upgrade(state, neighbor, KNOWLEDGE_KNOWN):
			events.append(SimEvent.new(state.tick, SimEvent.TYPE_SYSTEM_DISCOVERED, {
				"system_id": neighbor,
				"from_system_id": system_id,
			}))


static func initialize_starting_knowledge(state: WorldState, home_system_id: int) -> void:
	if state == null:
		return
	state.system_knowledge.clear()
	if not state.systems.has(home_system_id):
		return
	state.system_knowledge[home_system_id] = KNOWLEDGE_SURVEYED
	for neighbor: int in neighbor_ids(state, home_system_id):
		state.system_knowledge[neighbor] = KNOWLEDGE_KNOWN


static func on_fleet_arrived(state: WorldState, system_id: int, events: Array[SimEvent], fleet_id: int = -1) -> void:
	if state == null or not state.systems.has(system_id):
		return
	# Worlds that never initialized empire knowledge (legacy fixtures) stay unchanged.
	if state.system_knowledge.is_empty():
		return
	if _upgrade(state, system_id, KNOWLEDGE_EXPLORED):
		events.append(SimEvent.new(state.tick, SimEvent.TYPE_SYSTEM_EXPLORED, {
			"system_id": system_id,
			"fleet_id": fleet_id,
		}))
	_discover_neighbors(state, system_id, events)


static func fleet_has_scout(state: WorldState, fleet: Fleet) -> bool:
	for ship_id: int in fleet.ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id] as Ship
		if not state.ship_designs.has(ship.design_id):
			continue
		var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
		if design.role == "scout":
			return true
	return false


static func _reject(state: WorldState, fleet_id: int, reason: String) -> SimEvent:
	return SimEvent.new(state.tick, SimEvent.TYPE_ORDER_REJECTED, {
		"reason": reason,
		"fleet_id": fleet_id,
		"command_type": Command.TYPE_SURVEY_SYSTEM,
	})


static func apply_survey_system(state: WorldState, cmd: Command, surveying_fleet_ids: Dictionary) -> SimEvent:
	var fleet_id: int = int(cmd.payload.get("fleet_id", -1))
	if not state.fleets.has(fleet_id):
		return _reject(state, fleet_id, "Fleet not found")
	var fleet: Fleet = state.fleets[fleet_id] as Fleet
	if fleet.in_transit:
		return _reject(state, fleet_id, "Fleet is in transit")
	if fleet.survey_ticks_remaining > 0:
		return _reject(state, fleet_id, "Fleet is already surveying")
	if not fleet_has_scout(state, fleet):
		return _reject(state, fleet_id, "Fleet has no scout ship")
	if not state.systems.has(fleet.system_id):
		return _reject(state, fleet_id, "Fleet current system not found")
	if knowledge_rank(state.get_system_knowledge(fleet.system_id)) >= knowledge_rank(KNOWLEDGE_SURVEYED):
		return _reject(state, fleet_id, "System is already surveyed")
	fleet.survey_ticks_remaining = SURVEY_TICKS
	surveying_fleet_ids[fleet.id] = true
	return SimEvent.new(state.tick, SimEvent.TYPE_SURVEY_STARTED, {
		"fleet_id": fleet.id,
		"system_id": fleet.system_id,
		"survey_ticks": SURVEY_TICKS,
	})


static func cancel_survey(fleet: Fleet, surveying_fleet_ids: Dictionary) -> void:
	fleet.survey_ticks_remaining = 0
	surveying_fleet_ids.erase(fleet.id)


static func step(state: WorldState, surveying_fleet_ids: Dictionary) -> Array[SimEvent]:
	var events: Array[SimEvent] = []
	var ids: Array = surveying_fleet_ids.keys()
	ids.sort()
	for raw: Variant in ids:
		var fleet_id: int = int(raw)
		if not state.fleets.has(fleet_id):
			surveying_fleet_ids.erase(fleet_id)
			continue
		var fleet: Fleet = state.fleets[fleet_id] as Fleet
		if fleet.survey_ticks_remaining <= 0 or fleet.in_transit:
			cancel_survey(fleet, surveying_fleet_ids)
			continue
		fleet.survey_ticks_remaining -= 1
		if fleet.survey_ticks_remaining > 0:
			continue
		surveying_fleet_ids.erase(fleet_id)
		if _upgrade(state, fleet.system_id, KNOWLEDGE_SURVEYED):
			events.append(SimEvent.new(state.tick, SimEvent.TYPE_SYSTEM_SURVEYED, {
				"system_id": fleet.system_id,
				"fleet_id": fleet.id,
			}))
		_discover_neighbors(state, fleet.system_id, events)
	return events


func to_dict() -> Dictionary:
	return {
		"survey_ticks": SURVEY_TICKS,
	}
