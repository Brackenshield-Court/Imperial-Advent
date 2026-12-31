class_name EconomySystem
extends RefCounted
## Planetary construction, upkeep, instantaneous energy balance, extraction, and production.

const UPKEEP_INTERVAL_TICKS: int = 24
const REFUEL_PER_TICK: int = 20
const REASON_MISSING_UPKEEP: String = "missing_upkeep"
const REASON_INSUFFICIENT_ENERGY: String = "insufficient_energy"
const REASON_MISSING_INPUTS: String = "missing_inputs"
const RECIPE_SWITCH_GRACE_TICKS: int = 2
const OUTPOST_INDUSTRY_REASON: String = "Outpost cannot support heavy planetary industry; upgrade to a colony"
const STARTER_SUPPLIES_OUTPOST: Dictionary = {"titanium": 20, "fuel": 10}
const STARTER_SUPPLIES_COLONY: Dictionary = {"titanium": 40, "tungsten": 15, "fuel": 20}

var _building_defs: Dictionary = {}
var _loaded: bool = false
var _recipe_defs: Dictionary = {}
var _recipes_loaded: bool = false
var _ship_class_defs: Dictionary = {}
var _ship_classes_loaded: bool = false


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
	var refunded: bool = false
	if target.inputs_reserved and previous != recipe_id and target.recipe_started_tick >= 0:
		if state.tick - target.recipe_started_tick <= RECIPE_SWITCH_GRACE_TICKS:
			var recipes_all: Dictionary = recipes
			if recipes_all.has(previous):
				var old_inputs: Dictionary = (recipes_all[previous] as Dictionary)["inputs"]
				var old_keys: Array = old_inputs.keys()
				old_keys.sort()
				for key: Variant in old_keys:
					planet.add_stockpile(str(key), int(old_inputs[key]))
				refunded = true
	target.recipe_id = recipe_id
	target.production_progress = 0
	target.inputs_reserved = false
	target.recipe_started_tick = -1
	if target.stalled_reason == REASON_MISSING_INPUTS:
		target.stalled_reason = ""
		target.active = true
	var data: Dictionary = _event_data(planet, target)
	data["recipe_id"] = recipe_id
	data["previous_recipe_id"] = previous
	data["refunded"] = refunded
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


static func _outpost_blocks(planet: Planet, def: Dictionary) -> bool:
	if planet.settlement_type != "outpost":
		return false
	if str(def["slot_type"]) == "orbital":
		return false
	return str(def["extracts_resource"]).is_empty()


static func _placement_error(planet: Planet, def: Dictionary) -> String:
	var building_id: String = def["id"]
	if _outpost_blocks(planet, def):
		return OUTPOST_INDUSTRY_REASON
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
		building.recipe_started_tick = state.tick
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
		building.recipe_started_tick = -1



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
	if _outpost_blocks(planet, def):
		return _rejected(state, cmd, OUTPOST_INDUSTRY_REASON)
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
		if building.paused or building.stalled_reason == REASON_MISSING_UPKEEP:
			continue
		var def: Dictionary = defs.get(building.building_id, {})
		produced += int(def.get("energy_output", 0))
		consumed += int(def.get("energy_use", 0))
	planet.energy_produced = produced
	planet.energy_consumed = consumed


func step(
	state: WorldState,
	active_planet_ids: Dictionary,
	auto_hauler_fleet_ids: Dictionary = {},
	idle_fleet_ids: Dictionary = {}
) -> Array[SimEvent]:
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
			if building.paused:
				continue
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
			if building.paused or building.stalled_reason == REASON_MISSING_UPKEEP:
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
		# 5. Ship construction uses the updated energy and building states.
		if not planet.ship_queue.is_empty():
			_step_shipyard(state, planet, events, auto_hauler_fleet_ids, idle_fleet_ids)
	return events


func get_ship_class_defs() -> Dictionary:
	if not _ship_classes_loaded:
		_ship_class_defs = ContentLoader.load_ship_classes()
		_ship_classes_loaded = true
	return _ship_class_defs


func apply_queue_ship(state: WorldState, cmd: Command, active_planet_ids: Dictionary) -> SimEvent:
	var planet: Planet = _owned_planet(state, cmd)
	if planet == null:
		return _rejected(state, cmd, _planet_error(state, cmd))
	var has_shipyard: bool = false
	for building: BuildingInstance in planet.buildings:
		if building.building_id == "shipyard":
			has_shipyard = true
			break
	if not has_shipyard:
		return _rejected(state, cmd, "Planet %d has no shipyard" % planet.id)
	var class_var: Variant = cmd.payload.get("ship_class_id", "")
	if not (class_var is String):
		return _rejected(state, cmd, "Missing or invalid ship class id")
	var class_id: String = class_var
	var classes: Dictionary = get_ship_class_defs()
	if not classes.has(class_id):
		return _rejected(state, cmd, "Unknown ship class: %s" % class_id)
	var hull_scale: int = int((classes[class_id] as Dictionary).get("hull_scale", 1))
	var scale_ok: bool = false
	for building: BuildingInstance in planet.buildings:
		if building.building_id == "shipyard" and building.max_hull_scale >= hull_scale:
			scale_ok = true
			break
	if not scale_ok:
		return _rejected(state, cmd, "No shipyard on planet %d can build hull scale %d (%s)" % [planet.id, hull_scale, class_id])
	var reinforce_fleet_id: int = -1
	if cmd.payload.has("reinforce_fleet_id"):
		var reinforce_var: Variant = cmd.payload["reinforce_fleet_id"]
		if not (reinforce_var is int or reinforce_var is float):
			return _rejected(state, cmd, "Invalid reinforcement fleet id")
		reinforce_fleet_id = int(reinforce_var)
		if reinforce_fleet_id > 0 and not state.fleets.has(reinforce_fleet_id):
			return _rejected(state, cmd, "Reinforcement fleet not found: %d" % reinforce_fleet_id)
	if not state.systems.has(planet.system_id):
		return _rejected(state, cmd, "Planet %d system not found" % planet.id)

	var def: Dictionary = classes[class_id] as Dictionary
	var costs: Dictionary = def["build_cost"] as Dictionary
	var cost_keys: Array = costs.keys()
	cost_keys.sort()
	for key: Variant in cost_keys:
		var required: int = int(costs[key])
		if planet.get_stockpile(str(key)) < required:
			return _rejected(
				state, cmd,
				"Planet %d needs %d %s to build %s" % [planet.id, required, str(key), class_id]
			)
	for key: Variant in cost_keys:
		planet.consume_stockpile(str(key), int(costs[key]))

	var active_ids: Array = active_planet_ids.keys()
	active_ids.sort()
	for key: Variant in active_ids:
		if state.planets.has(key):
			state.sync_planet_ship_construction_ids(state.planets[key] as Planet)
	state.sync_planet_ship_construction_ids(planet)

	var item: ShipConstructionItem = ShipConstructionItem.new(
		state.next_ship_construction_id, class_id, int(def["build_ticks"])
	)
	state.next_ship_construction_id += 1
	item.reinforce_fleet_id = reinforce_fleet_id if reinforce_fleet_id > 0 else -1
	planet.ship_queue.append(item)
	active_planet_ids[planet.id] = true
	return SimEvent.new(state.tick, SimEvent.TYPE_SHIP_QUEUED, {
		"planet_id": planet.id,
		"construction_id": item.id,
		"ship_class_id": class_id,
		"total_ticks": item.total_ticks,
		"reinforce_fleet_id": item.reinforce_fleet_id,
	})


func _hull_scale_of(class_id: String) -> int:
	var classes: Dictionary = get_ship_class_defs()
	if classes.has(class_id):
		return int((classes[class_id] as Dictionary).get("hull_scale", 1))
	return 1


## Each active, powered, unpaused shipyard offers its slipways as parallel slots.
## Slots are assigned greedily from the front of the queue, at most one slot
## per queued ship per tick, and only to ships within the yard's hull scale.
func _step_shipyard(
	state: WorldState,
	planet: Planet,
	events: Array[SimEvent],
	auto_hauler_fleet_ids: Dictionary,
	idle_fleet_ids: Dictionary
) -> void:
	if planet.owner_id != 1 or planet.energy_produced < planet.energy_consumed:
		return
	var yards: Array[BuildingInstance] = []
	for building: BuildingInstance in planet.buildings:
		if building.building_id == "shipyard" and building.active and building.stalled_reason.is_empty() and not building.paused:
			yards.append(building)
	if yards.is_empty():
		return
	yards.sort_custom(func(a: BuildingInstance, b: BuildingInstance) -> bool:
		# Smallest capable yard first, so larger yards stay free for larger hulls.
		if a.max_hull_scale != b.max_hull_scale:
			return a.max_hull_scale < b.max_hull_scale
		return a.id < b.id
	)

	var assigned: Dictionary = {}
	for yard: BuildingInstance in yards:
		var slots: int = maxi(1, yard.slipways)
		for item: ShipConstructionItem in planet.ship_queue:
			if slots <= 0:
				break
			if assigned.has(item.id):
				continue
			if _hull_scale_of(item.ship_class_id) > yard.max_hull_scale:
				continue
			assigned[item.id] = true
			slots -= 1

	var finished: Array[ShipConstructionItem] = []
	for item: ShipConstructionItem in planet.ship_queue:
		if not assigned.has(item.id):
			continue
		item.ticks_remaining -= 1
		if item.ticks_remaining <= 0:
			finished.append(item)
	for item: ShipConstructionItem in finished:
		_complete_ship(state, planet, item, events, auto_hauler_fleet_ids, idle_fleet_ids)


func _complete_ship(
	state: WorldState,
	planet: Planet,
	item: ShipConstructionItem,
	events: Array[SimEvent],
	auto_hauler_fleet_ids: Dictionary,
	idle_fleet_ids: Dictionary
) -> void:
	var design: ShipDesign = null
	var design_ids: Array = state.ship_designs.keys()
	design_ids.sort()
	var next_design_id: int = 1
	for key: Variant in design_ids:
		next_design_id = maxi(next_design_id, int(key) + 1)
		var candidate: ShipDesign = state.ship_designs[key] as ShipDesign
		next_design_id = maxi(next_design_id, candidate.id + 1)
		if candidate.class_id == item.ship_class_id:
			design = candidate
			break
	if design == null:
		var classes: Dictionary = get_ship_class_defs()
		if not classes.has(item.ship_class_id):
			item.ticks_remaining = 1
			push_error("EconomySystem: unknown ship class '%s'" % item.ship_class_id)
			return
		design = ShipDesign.from_class_def(next_design_id, classes[item.ship_class_id] as Dictionary)
		state.ship_designs[design.id] = design
	planet.ship_queue.erase(item)

	state.sync_ship_ids()
	var ship_id: int = state.next_ship_id
	var fleet_id: int = state.next_fleet_id
	state.next_ship_id += 1
	state.next_fleet_id += 1

	var ship: Ship = Ship.new(ship_id, "%s #%d" % [item.ship_class_id, ship_id], design.id, design.max_hull)
	ship.fuel = design.fuel_capacity
	state.ships[ship_id] = ship
	var ship_ids: Array[int] = [ship_id]
	var fleet: Fleet = Fleet.new(fleet_id, "Fleet #%d" % fleet_id, planet.system_id, ship_ids)
	var reinforcing: bool = item.reinforce_fleet_id > 0
	fleet.auto_haul = design.role == "hauler" and not reinforcing
	if reinforcing:
		fleet.reinforce_target_fleet_id = item.reinforce_fleet_id
	state.fleets[fleet_id] = fleet
	if fleet.auto_haul:
		auto_hauler_fleet_ids[fleet_id] = true
	idle_fleet_ids[fleet_id] = true

	events.append(SimEvent.new(state.tick, SimEvent.TYPE_SHIP_COMPLETED, {
		"planet_id": planet.id,
		"system_id": planet.system_id,
		"construction_id": item.id,
		"ship_class_id": item.ship_class_id,
		"ship_id": ship_id,
		"fleet_id": fleet_id,
		"ship_name": ship.name,
		"fuel": ship.fuel,
		"auto_haul": fleet.auto_haul,
		"reinforce_fleet_id": fleet.reinforce_target_fleet_id,
	}))


const MAX_SLIPWAYS: int = 4
const MAX_SHIPYARD_HULL_SCALE: int = 4


func apply_upgrade_shipyard(state: WorldState, cmd: Command) -> SimEvent:
	var planet: Planet = _owned_planet(state, cmd)
	if planet == null:
		return _rejected(state, cmd, _planet_error(state, cmd))
	var target: Array = _building_command_target(state, cmd)
	if not str(target[2]).is_empty():
		return _rejected(state, cmd, str(target[2]))
	var building: BuildingInstance = target[1] as BuildingInstance
	if building.building_id != "shipyard":
		return _rejected(state, cmd, "Building %d is not a shipyard" % building.id)
	if building.paused:
		return _rejected(state, cmd, "Paused shipyards cannot be upgraded")
	var type_var: Variant = cmd.payload.get("upgrade_type", "")
	if not (type_var is String) or not (str(type_var) in ["slipway", "hull_scale"]):
		return _rejected(state, cmd, "Unknown shipyard upgrade type")
	var upgrade_type: String = type_var
	var cost: Dictionary = {}
	if upgrade_type == "slipway":
		if building.slipways >= MAX_SLIPWAYS:
			return _rejected(state, cmd, "Shipyard %d already has the maximum %d slipways" % [building.id, MAX_SLIPWAYS])
		cost = {"titanium": 40 * building.slipways, "tungsten": 15 * building.slipways, "hull_parts": 2 * building.slipways}
	else:
		if building.max_hull_scale >= MAX_SHIPYARD_HULL_SCALE:
			return _rejected(state, cmd, "Shipyard %d already builds the maximum hull scale %d" % [building.id, MAX_SHIPYARD_HULL_SCALE])
		cost = {"titanium": 60 * building.max_hull_scale, "tungsten": 25 * building.max_hull_scale, "hull_parts": 4 * building.max_hull_scale}
	var cost_keys: Array = cost.keys()
	cost_keys.sort()
	for key: Variant in cost_keys:
		if planet.get_stockpile(str(key)) < int(cost[key]):
			return _rejected(state, cmd, "Planet %d needs %d %s to upgrade shipyard %d" % [planet.id, int(cost[key]), str(key), building.id])
	for key: Variant in cost_keys:
		planet.consume_stockpile(str(key), int(cost[key]))
	if upgrade_type == "slipway":
		building.slipways += 1
	else:
		building.max_hull_scale += 1
	return SimEvent.new(state.tick, SimEvent.TYPE_SHIPYARD_UPGRADED, {
		"planet_id": planet.id,
		"building_instance_id": building.id,
		"upgrade_type": upgrade_type,
		"slipways": building.slipways,
		"max_hull_scale": building.max_hull_scale,
		"cost": cost,
	})


## Refuelling may use every unit of local fuel, including the refuel reserve,
## which only protects fuel from commercial hauling.
func step_refuelling(
	state: WorldState,
	idle_fleet_ids: Dictionary = {},
	tracked_only: bool = false
) -> Array[SimEvent]:
	var events: Array[SimEvent] = []
	var fleet_ids: Array = idle_fleet_ids.keys() if tracked_only else state.fleets.keys()
	if fleet_ids.is_empty():
		return events
	fleet_ids.sort()
	for key: Variant in fleet_ids:
		var fleet_id: int = int(key)
		if not state.fleets.has(fleet_id):
			continue
		var fleet: Fleet = state.fleets[fleet_id] as Fleet
		if fleet.in_transit or fleet.ship_ids.is_empty():
			continue
		var planets: Array[Planet] = []
		var planets_loaded: bool = false
		for ship_id: int in fleet.ship_ids:
			if not state.ships.has(ship_id):
				continue
			var ship: Ship = state.ships[ship_id] as Ship
			if not state.ship_designs.has(ship.design_id):
				continue
			var design: ShipDesign = state.ship_designs[ship.design_id] as ShipDesign
			var remaining: int = mini(design.fuel_capacity - ship.fuel, REFUEL_PER_TICK)
			if remaining <= 0:
				continue
			if not planets_loaded:
				planets_loaded = true
				if state.systems.has(fleet.system_id):
					var system: StarSystem = state.systems[fleet.system_id] as StarSystem
					var planet_ids: Array[int] = system.planet_ids.duplicate()
					planet_ids.sort()
					for planet_id: int in planet_ids:
						if state.planets.has(planet_id):
							var candidate: Planet = state.planets[planet_id] as Planet
							if candidate.owner_id == 1 and candidate.system_id == fleet.system_id:
								planets.append(candidate)
			for planet: Planet in planets:
				var available: int = planet.get_stockpile("fuel")
				if available <= 0:
					continue
				var amount: int = mini(remaining, available)
				planet.consume_stockpile("fuel", amount)
				ship.fuel += amount
				remaining -= amount
				events.append(SimEvent.new(state.tick, SimEvent.TYPE_SHIP_REFUELED, {
					"planet_id": planet.id,
					"system_id": fleet.system_id,
					"fleet_id": fleet.id,
					"ship_id": ship.id,
					"ship_name": ship.name,
					"amount": amount,
					"fuel": ship.fuel,
					"fuel_capacity": design.fuel_capacity,
				}))
				if remaining <= 0:
					break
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


static func _find_building(planet: Planet, instance_id: int) -> BuildingInstance:
	for building: BuildingInstance in planet.buildings:
		if building.id == instance_id:
			return building
	return null


static func _building_command_target(state: WorldState, cmd: Command) -> Array:
	var planet: Planet = _owned_planet(state, cmd)
	if planet == null:
		return [null, null, _planet_error(state, cmd)]
	var instance_var: Variant = cmd.payload.get("building_instance_id", null)
	if not _valid_id(instance_var):
		return [null, null, "Missing or invalid building instance id"]
	var instance_id: int = int(instance_var)
	var building: BuildingInstance = _find_building(planet, instance_id)
	if building == null:
		return [null, null, "Building %d not found on planet %d" % [instance_id, planet.id]]
	return [planet, building, ""]


func apply_set_building_paused(state: WorldState, cmd: Command) -> SimEvent:
	var found: Array = _building_command_target(state, cmd)
	if found[0] == null:
		return _rejected(state, cmd, str(found[2]))
	var paused_var: Variant = cmd.payload.get("paused", null)
	if not (paused_var is bool):
		return _rejected(state, cmd, "Missing or invalid paused flag")
	var planet: Planet = found[0]
	var building: BuildingInstance = found[1]
	var paused: bool = paused_var
	building.paused = paused
	update_energy(planet, get_building_defs())
	var data: Dictionary = _event_data(planet, building)
	data["paused"] = paused
	return SimEvent.new(state.tick, SimEvent.TYPE_BUILDING_PAUSED_CHANGED, data)


func apply_demolish_building(
	state: WorldState,
	cmd: Command,
	active_planet_ids: Dictionary
) -> SimEvent:
	var found: Array = _building_command_target(state, cmd)
	if found[0] == null:
		return _rejected(state, cmd, str(found[2]))
	var planet: Planet = found[0]
	var building: BuildingInstance = found[1]
	var data: Dictionary = _event_data(planet, building)
	planet.buildings.erase(building)
	update_energy(planet, get_building_defs())
	if planet.buildings.is_empty() and planet.construction_queue.is_empty() and planet.ship_queue.is_empty():
		active_planet_ids.erase(planet.id)
	return SimEvent.new(state.tick, SimEvent.TYPE_BUILDING_DEMOLISHED, data)


static func _colonize_rejected(state: WorldState, cmd: Command, reason: String) -> SimEvent:
	return SimEvent.new(state.tick, SimEvent.TYPE_ORDER_REJECTED, {
		"reason": reason,
		"command_type": cmd.command_type,
		"fleet_id": int(cmd.payload["fleet_id"]) if _valid_id(cmd.payload.get("fleet_id", null)) else -1,
		"planet_id": int(cmd.payload["planet_id"]) if _valid_id(cmd.payload.get("planet_id", null)) else -1,
	})


static func _fleet_role_ship(state: WorldState, fleet: Fleet, role: String) -> int:
	for ship_id: int in fleet.ship_ids:
		if not state.ships.has(ship_id):
			continue
		var ship: Ship = state.ships[ship_id] as Ship
		if not state.ship_designs.has(ship.design_id):
			continue
		if (state.ship_designs[ship.design_id] as ShipDesign).role == role:
			return ship_id
	return -1


## Claims a surveyed planet as an outpost or colony, consuming one matching ship.
func apply_colonize_planet(
	state: WorldState,
	cmd: Command,
	active_planet_ids: Dictionary,
	owned_planet_ids: Dictionary,
	active_fleet_ids: Dictionary,
	idle_fleet_ids: Dictionary,
	auto_hauler_fleet_ids: Dictionary,
	surveying_fleet_ids: Dictionary
) -> SimEvent:
	if not _valid_id(cmd.payload.get("fleet_id", null)):
		return _colonize_rejected(state, cmd, "Missing or invalid fleet id")
	var fleet_id: int = int(cmd.payload["fleet_id"])
	if not state.fleets.has(fleet_id):
		return _colonize_rejected(state, cmd, "Fleet not found: %d" % fleet_id)
	var fleet: Fleet = state.fleets[fleet_id] as Fleet
	if fleet.in_transit:
		return _colonize_rejected(state, cmd, "Fleet is in transit")
	if not _valid_id(cmd.payload.get("planet_id", null)):
		return _colonize_rejected(state, cmd, "Missing or invalid planet id")
	var planet_id: int = int(cmd.payload["planet_id"])
	if not state.planets.has(planet_id):
		return _colonize_rejected(state, cmd, "Planet not found: %d" % planet_id)
	var planet: Planet = state.planets[planet_id] as Planet
	if fleet.system_id != planet.system_id:
		return _colonize_rejected(state, cmd, "Fleet %d is not in the planet's system" % fleet_id)
	if not state.system_knowledge.is_empty():
		if state.get_system_knowledge(planet.system_id) != ExplorationSystem.KNOWLEDGE_SURVEYED:
			return _colonize_rejected(state, cmd, "Planet %d must be surveyed before colonization" % planet_id)
	var mode_var: Variant = cmd.payload.get("mode", "auto")
	if not (mode_var is String):
		return _colonize_rejected(state, cmd, "Missing or invalid colonization mode")
	var mode: String = mode_var
	if not mode in ["auto", "outpost", "colony"]:
		return _colonize_rejected(state, cmd, "Unknown colonization mode: %s" % mode)

	var colony_ship: int = _fleet_role_ship(state, fleet, "colony")
	var outpost_ship: int = _fleet_role_ship(state, fleet, "outpost")
	var upgradeable: bool = planet.owner_id == 0 or (planet.owner_id == 1 and planet.settlement_type == "outpost")
	var colony_ok: bool = colony_ship != -1 and planet.is_surface() and upgradeable
	var outpost_ok: bool = outpost_ship != -1 and planet.owner_id == 0
	var resolved: String = ""
	if mode == "auto":
		if colony_ok:
			resolved = "colony"
		elif outpost_ok:
			resolved = "outpost"
	elif mode == "colony" and colony_ok:
		resolved = "colony"
	elif mode == "outpost" and outpost_ok:
		resolved = "outpost"
	if resolved.is_empty():
		if planet.owner_id == 1 and planet.settlement_type != "outpost":
			return _colonize_rejected(state, cmd, "Planet %d is already an owned colony" % planet_id)
		if planet.owner_id != 0 and planet.owner_id != 1:
			return _colonize_rejected(state, cmd, "Planet %d is owned by another empire" % planet_id)
		if mode == "colony" and not planet.is_surface():
			return _colonize_rejected(state, cmd, "A colony requires a surface planet")
		return _colonize_rejected(state, cmd, "Fleet %d has no ship that can settle planet %d as %s" % [fleet_id, planet_id, mode])

	planet.owner_id = 1
	planet.settlement_type = resolved
	var supplies: Dictionary = STARTER_SUPPLIES_OUTPOST if resolved == "outpost" else STARTER_SUPPLIES_COLONY
	var supply_keys: Array = supplies.keys()
	supply_keys.sort()
	for key: Variant in supply_keys:
		planet.add_stockpile(str(key), int(supplies[key]))
	var cargo_keys: Array = fleet.cargo.keys()
	cargo_keys.sort()
	for key: Variant in cargo_keys:
		planet.add_stockpile(str(key), int(fleet.cargo[key]))
	fleet.cargo.clear()

	var defs: Dictionary = get_building_defs()
	var has_solar: bool = false
	for building: BuildingInstance in planet.buildings:
		if building.building_id == "solar_array":
			has_solar = true
			break
	if not has_solar and defs.has("solar_array") and planet.used_slots("orbital") < planet.orbital_slots:
		create_building(state, planet, defs["solar_array"] as Dictionary)
	update_energy(planet, defs)

	var ship_id: int = colony_ship if resolved == "colony" else outpost_ship
	fleet.ship_ids.erase(ship_id)
	state.ships.erase(ship_id)
	if fleet.ship_ids.is_empty():
		state.fleets.erase(fleet_id)
		active_fleet_ids.erase(fleet_id)
		idle_fleet_ids.erase(fleet_id)
		auto_hauler_fleet_ids.erase(fleet_id)
		surveying_fleet_ids.erase(fleet_id)
	owned_planet_ids[planet.id] = true
	active_planet_ids[planet.id] = true

	var sorted_supplies: Dictionary = {}
	for key: Variant in supply_keys:
		sorted_supplies[str(key)] = int(supplies[key])
	return SimEvent.new(state.tick, SimEvent.TYPE_PLANET_COLONIZED, {
		"planet_id": planet.id,
		"system_id": planet.system_id,
		"fleet_id": fleet_id,
		"ship_id": ship_id,
		"settlement_type": resolved,
		"starter_supplies": sorted_supplies,
	})


func to_dict() -> Dictionary:
	# Content definitions are derived data; economy state lives on Planet.
	return {}
