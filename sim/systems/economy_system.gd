class_name EconomySystem
extends RefCounted
## Planetary upkeep, instantaneous energy balance, and extraction.

const UPKEEP_INTERVAL_TICKS: int = 24
const REASON_MISSING_UPKEEP: String = "missing_upkeep"
const REASON_INSUFFICIENT_ENERGY: String = "insufficient_energy"

var _building_defs: Dictionary = {}
var _loaded: bool = false


func get_building_defs() -> Dictionary:
	if not _loaded:
		_building_defs = ContentLoader.load_buildings()
		_loaded = true
	return _building_defs


func apply_place_building(state: WorldState, cmd: Command, active_planet_ids: Dictionary) -> SimEvent:
	var planet_id: int = -1
	if not cmd.payload.has("planet_id") or not (cmd.payload["planet_id"] is int or cmd.payload["planet_id"] is float):
		return _rejected(state, cmd, "Missing or invalid planet id")
	planet_id = int(cmd.payload["planet_id"])
	if not state.planets.has(planet_id):
		return _rejected(state, cmd, "Planet not found: %d" % planet_id)

	var planet: Planet = state.planets[planet_id]
	if planet.owner_id != 1:
		return _rejected(state, cmd, "Planet %d is not owned by the player" % planet_id)

	var building_var: Variant = cmd.payload.get("building_id", "")
	if not (building_var is String):
		return _rejected(state, cmd, "Missing or invalid building id")
	var building_id: String = building_var
	var defs: Dictionary = get_building_defs()
	if not defs.has(building_id):
		return _rejected(state, cmd, "Unknown building: %s" % building_id)

	var def: Dictionary = defs[building_id]
	var allowed: Array = def["allowed_planet_types"]
	if not allowed.has(planet.planet_type):
		return _rejected(state, cmd, "%s cannot be placed on a %s planet" % [building_id, planet.planet_type])

	var slot_type: String = def["slot_type"]
	var capacity: int = planet.planetary_slots if slot_type == "planetary" else planet.orbital_slots
	if planet.used_slots(slot_type) >= capacity:
		return _rejected(state, cmd, "No free %s slot on planet %d" % [slot_type, planet_id])

	var extracts: String = def["extracts_resource"]
	if not extracts.is_empty() and int(planet.deposits.get(extracts, 0)) <= 0:
		return _rejected(state, cmd, "Planet %d has no %s deposit" % [planet_id, extracts])

	var instance: BuildingInstance = create_building(state, planet, def)
	active_planet_ids[planet.id] = true
	return SimEvent.new(
		state.tick,
		SimEvent.TYPE_BUILDING_PLACED,
		_event_data(planet, instance)
	)


# Also used by NewGameSetup for initial buildings before play starts.
static func create_building(state: WorldState, planet: Planet, def: Dictionary) -> BuildingInstance:
	var instance: BuildingInstance = BuildingInstance.new(
		state.next_building_id,
		str(def["id"]),
		str(def["slot_type"])
	)
	state.next_building_id += 1
	planet.buildings.append(instance)
	return instance


static func extraction_rate(planet: Planet, def: Dictionary) -> int:
	var extracts: String = str(def.get("extracts_resource", ""))
	if extracts.is_empty():
		return 0
	return int(def.get("base_output_per_tick", 0)) * int(planet.deposits.get(extracts, 0))


static func update_energy(planet: Planet, defs: Dictionary) -> void:
	var produced: int = 0
	var consumed: int = 0
	for building: BuildingInstance in planet.buildings:
		if building.stalled_reason == REASON_MISSING_UPKEEP:
			continue
		var def: Dictionary = defs.get(building.building_id, {})
		produced += int(def.get("energy_output", 0))
		consumed += int(def.get("energy_use", 0))
	planet.energy_produced = produced
	planet.energy_consumed = consumed


func step(state: WorldState, active_planet_ids: Dictionary) -> Array[SimEvent]:
	var events: Array[SimEvent] = []
	if active_planet_ids.is_empty():
		return events

	var defs: Dictionary = get_building_defs()
	# This step completes elapsed tick state.tick + 1; upkeep is due at each full day.
	var completed_tick: int = state.tick + 1
	var upkeep_due: bool = completed_tick > 0 and completed_tick % UPKEEP_INTERVAL_TICKS == 0

	var planet_ids: Array = active_planet_ids.keys()
	planet_ids.sort()
	for key: Variant in planet_ids:
		var planet_id: int = int(key)
		if not state.planets.has(planet_id):
			continue
		var planet: Planet = state.planets[planet_id]

		# 1. Upkeep. Stalled buildings retry every tick.
		var recovered_upkeep: Dictionary = {}
		for building: BuildingInstance in planet.buildings:
			var def: Dictionary = defs.get(building.building_id, {})
			var upkeep: Dictionary = def.get("upkeep", {})
			if upkeep.is_empty():
				continue
			if not upkeep_due and building.stalled_reason != REASON_MISSING_UPKEEP:
				continue

			var upkeep_keys: Array = upkeep.keys()
			upkeep_keys.sort()
			var can_pay: bool = true
			for res_key: Variant in upkeep_keys:
				if planet.get_stockpile(str(res_key)) < int(upkeep[res_key]):
					can_pay = false
					break
			if can_pay:
				for res_key: Variant in upkeep_keys:
					planet.consume_stockpile(str(res_key), int(upkeep[res_key]))
				if building.stalled_reason == REASON_MISSING_UPKEEP:
					building.stalled_reason = ""
					building.active = true
					recovered_upkeep[building.id] = true
			elif building.stalled_reason != REASON_MISSING_UPKEEP:
				building.active = false
				building.stalled_reason = REASON_MISSING_UPKEEP
				events.append(_reason_event(state, SimEvent.TYPE_BUILDING_STALLED, planet, building, REASON_MISSING_UPKEEP))

		# 2. Energy balance. Consumption records total demand, including brownout demand.
		update_energy(planet, defs)
		var powered: bool = planet.energy_produced >= planet.energy_consumed

		# 3. Extraction and energy transitions.
		for building: BuildingInstance in planet.buildings:
			if building.stalled_reason == REASON_MISSING_UPKEEP:
				continue
			var def: Dictionary = defs.get(building.building_id, {})
			var energy_use: int = int(def.get("energy_use", 0))
			var emits_stall: bool = false
			if not powered and energy_use > 0:
				if building.stalled_reason != REASON_INSUFFICIENT_ENERGY:
					building.active = false
					building.stalled_reason = REASON_INSUFFICIENT_ENERGY
					events.append(_reason_event(state, SimEvent.TYPE_BUILDING_STALLED, planet, building, REASON_INSUFFICIENT_ENERGY))
					emits_stall = true
				continue

			if building.stalled_reason == REASON_INSUFFICIENT_ENERGY:
				building.active = true
				building.stalled_reason = ""
				events.append(_reason_event(state, SimEvent.TYPE_BUILDING_RESUMED, planet, building, REASON_INSUFFICIENT_ENERGY))
			elif recovered_upkeep.has(building.id) and not emits_stall:
				events.append(_reason_event(state, SimEvent.TYPE_BUILDING_RESUMED, planet, building, REASON_MISSING_UPKEEP))

			var extracts: String = str(def.get("extracts_resource", ""))
			if not extracts.is_empty():
				planet.add_stockpile(extracts, extraction_rate(planet, def))
	return events


static func _event_data(planet: Planet, building: BuildingInstance) -> Dictionary:
	return {
		"planet_id": planet.id,
		"building_instance_id": building.id,
		"building_id": building.building_id,
		"slot_type": building.slot_type,
	}


static func _reason_event(
	state: WorldState,
	event_type: String,
	planet: Planet,
	building: BuildingInstance,
	reason: String
) -> SimEvent:
	var data: Dictionary = _event_data(planet, building)
	data["reason"] = reason
	return SimEvent.new(state.tick, event_type, data)


static func _rejected(state: WorldState, cmd: Command, reason: String) -> SimEvent:
	return SimEvent.new(
		state.tick,
		SimEvent.TYPE_ORDER_REJECTED,
		{
			"reason": reason,
			"command_type": cmd.command_type,
			"planet_id": int(cmd.payload["planet_id"]) if _valid_planet_payload(cmd) else -1,
			"building_id": str(cmd.payload.get("building_id", "")),
		}
	)


static func _valid_planet_payload(cmd: Command) -> bool:
	var value: Variant = cmd.payload.get("planet_id", null)
	return value is int or value is float


func to_dict() -> Dictionary:
	# Content definitions are derived data; economy state lives on Planet.
	return {}
