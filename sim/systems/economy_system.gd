class_name EconomySystem
extends RefCounted
## Planetary construction, upkeep, instantaneous energy balance, extraction, and production.

const UPKEEP_INTERVAL_TICKS: int = 24
const REASON_MISSING_UPKEEP: String = "missing_upkeep"
const REASON_INSUFFICIENT_ENERGY: String = "insufficient_energy"
const REASON_MISSING_INPUTS: String = "missing_inputs"

var _building_defs: Dictionary = {}
var _loaded: bool = false
var _recipe_defs: Dictionary = {}
var _recipes_loaded: bool = false


func get_building_defs() -> Dictionary:
	if not _loaded:
		_building_defs = ContentLoader.load_buildings()
		_loaded = true
	return _building_defs


func get_recipe_defs() -> Dictionary:
	if not _recipes_loaded:
		_recipe_defs = ContentLoader.load_recipes()
		_recipes_loaded = true
	return _recipe_defs


func apply_queue_building(state: WorldState, cmd: Command, active_planet_ids: Dictionary) -> SimEvent:
	var planet: Planet = _owned_planet(state, cmd)
	if planet == null:
		return _rejected(state, cmd, _planet_error(state, cmd))
	var building_var: Variant = cmd.payload.get("building_id", "")
	if not (building_var is String):
		return _rejected(state, cmd, "Missing or invalid building id")
	var building_id: String = building_var
	var defs: Dictionary = get_building_defs()
	if not defs.has(building_id):
		return _rejected(state, cmd, "Unknown building: %s" % building_id)
	var def: Dictionary = defs[building_id]
	var error: String = _placement_error(planet, def)
	if not error.is_empty():
		return _rejected(state, cmd, error)

	var costs: Dictionary = def["build_cost"]
	var cost_keys: Array = costs.keys()
	cost_keys.sort()
	for key: Variant in cost_keys:
		var required: int = int(costs[key])
		if planet.get_stockpile(str(key)) < required:
			return _rejected(
				state,
				cmd,
				"Planet %d needs %d %s to build %s" % [planet.id, required, str(key), building_id]
			)
	for key: Variant in cost_keys:
		planet.consume_stockpile(str(key), int(costs[key]))

	var item: ConstructionItem = ConstructionItem.new(
		state.next_construction_id,
		building_id,
		str(def["slot_type"]),
		int(def["build_ticks"])
	)
	state.next_construction_id += 1
	planet.construction_queue.append(item)
	active_planet_ids[planet.id] = true
	return SimEvent.new(
		state.tick,
		SimEvent.TYPE_CONSTRUCTION_QUEUED,
		{
			"planet_id": planet.id,
			"construction_id": item.id,
			"building_id": item.building_id,
			"slot_type": item.slot_type,
			"total_ticks": item.total_ticks,
		}
	)


func apply_set_building_recipe(state: WorldState, cmd: Command) -> SimEvent:
	var planet: Planet = _owned_planet(state, cmd)
	if planet == null:
		return _rejected(state, cmd, _planet_error(state, cmd))
	var instance_var: Variant = cmd.payload.get("building_instance_id", null)
	if not (instance_var is int or instance_var is float):
		return _rejected(state, cmd, "Missing or invalid building instance id")
	if instance_var is float:
		var number: float = instance_var
		if not is_finite(number) or number != floor(number):
			return _rejected(state, cmd, "Missing or invalid building instance id")
	var instance_id: int = int(instance_var)
	var target: BuildingInstance = null
	for building: BuildingInstance in planet.buildings:
		if building.id == instance_id:
			target = building
			break
	if target == null:
		return _rejected(state, cmd, "Building %d not found on planet %d" % [instance_id, planet.id])

	var recipe_var: Variant = cmd.payload.get("recipe_id", "")
	if not (recipe_var is String):
		return _rejected(state, cmd, "Missing or invalid recipe id")
	var recipe_id: String = recipe_var
	var recipes: Dictionary = get_recipe_defs()
	if not recipes.has(recipe_id):
		return _rejected(state, cmd, "Unknown recipe: %s" % recipe_id)
	var recipe: Dictionary = recipes[recipe_id]
	if str(recipe["building_id"]) != target.building_id:
		return _rejected(state, cmd, "Recipe %s cannot run in %s" % [recipe_id, target.building_id])

	var previous: String = target.recipe_id
	target.recipe_id = recipe_id
	target.production_progress = 0
	target.inputs_reserved = false
	if target.stalled_reason == REASON_MISSING_INPUTS:
		target.stalled_reason = ""
		target.active = true
	var data: Dictionary = _event_data(planet, target)
	data["recipe_id"] = recipe_id
	data["previous_recipe_id"] = previous
	return SimEvent.new(state.tick, SimEvent.TYPE_RECIPE_CHANGED, data)


static func _valid_id(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var number: float = value
		return is_finite(number) and number == floor(number)
	return false


static func _owned_planet(state: WorldState, cmd: Command) -> Planet:
	var value: Variant = cmd.payload.get("planet_id", null)
	if not _valid_id(value):
		return null
	var planet_id: int = int(value)
	if not state.planets.has(planet_id):
		return null
	var planet: Planet = state.planets[planet_id]
	if planet.owner_id != 1:
		return null
	return planet


static func _planet_error(state: WorldState, cmd: Command) -> String:
	var value: Variant = cmd.payload.get("planet_id", null)
	if not _valid_id(value):
		return "Missing or invalid planet id"
	var planet_id: int = int(value)
	if not state.planets.has(planet_id):
		return "Planet not found: %d" % planet_id
	return "Planet %d is not owned by the player" % planet_id


static func _placement_error(planet: Planet, def: Dictionary) -> String:
	var building_id: String = def["id"]
	var allowed: Array = def["allowed_planet_types"]
	if not allowed.has(planet.planet_type):
		return "%s cannot be placed on a %s planet" % [building_id, planet.planet_type]
	var slot_type: String = def["slot_type"]
	var capacity: int = planet.planetary_slots if slot_type == "planetary" else planet.orbital_slots
	if planet.used_slots(slot_type) >= capacity:
		return "No free %s slot on planet %d" % [slot_type, planet.id]
	var extracts: String = def["extracts_resource"]
	if not extracts.is_empty() and int(planet.deposits.get(extracts, 0)) <= 0:
		return "Planet %d has no %s deposit" % [planet.id, extracts]
	return ""


func _step_production(state: WorldState, planet: Planet, building: BuildingInstance, events: Array[SimEvent]) -> void:
	if building.recipe_id.is_empty():
		return
	var recipes: Dictionary = get_recipe_defs()
	if not recipes.has(building.recipe_id):
		return
	var recipe: Dictionary = recipes[building.recipe_id]
	if str(recipe["building_id"]) != building.building_id:
		return

	if not building.inputs_reserved:
		var inputs: Dictionary = recipe["inputs"]
		var input_keys: Array = inputs.keys()
		input_keys.sort()
		var has_inputs: bool = true
		for key: Variant in input_keys:
			if planet.get_stockpile(str(key)) < int(inputs[key]):
				has_inputs = false
				break
		if not has_inputs:
			if building.stalled_reason != REASON_MISSING_INPUTS:
				building.active = false
				building.stalled_reason = REASON_MISSING_INPUTS
				events.append(_reason_event(state, SimEvent.TYPE_BUILDING_STALLED, planet, building, REASON_MISSING_INPUTS))
			return
		for key: Variant in input_keys:
			planet.consume_stockpile(str(key), int(inputs[key]))
		building.inputs_reserved = true
		building.production_progress = 0
		if building.stalled_reason == REASON_MISSING_INPUTS:
			building.active = true
			building.stalled_reason = ""
			events.append(_reason_event(state, SimEvent.TYPE_BUILDING_RESUMED, planet, building, REASON_MISSING_INPUTS))

	building.production_progress += 1
	if building.production_progress >= int(recipe["ticks"]):
		var outputs: Dictionary = recipe["outputs"]
		var output_keys: Array = outputs.keys()
		output_keys.sort()
		for key: Variant in output_keys:
			planet.add_stockpile(str(key), int(outputs[key]))
		building.production_progress = 0
		building.inputs_reserved = false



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
	instance.recipe_id = str(def.get("default_recipe_id", ""))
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

		# 1. Construction. Only the front item advances.
		if not planet.construction_queue.is_empty():
			var item: ConstructionItem = planet.construction_queue[0]
			item.ticks_remaining -= 1
			if item.ticks_remaining <= 0 and defs.has(item.building_id):
				planet.construction_queue.pop_front()
				var built: BuildingInstance = create_building(state, planet, defs[item.building_id] as Dictionary)
				var built_data: Dictionary = _event_data(planet, built)
				built_data["construction_id"] = item.id
				built_data["recipe_id"] = built.recipe_id
				events.append(SimEvent.new(state.tick, SimEvent.TYPE_CONSTRUCTION_COMPLETED, built_data))

		# 2. Upkeep. Stalled buildings retry every tick.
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

		# 3. Energy balance. Consumption records total demand, including brownout demand.
		update_energy(planet, defs)
		var powered: bool = planet.energy_produced >= planet.energy_consumed

		# 4. Extraction, production, and energy transitions.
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
			elif not building.recipe_id.is_empty():
				_step_production(state, planet, building, events)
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
