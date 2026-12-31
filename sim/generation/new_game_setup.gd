class_name NewGameSetup
extends RefCounted
## Deterministic starter sandbox factory for playable sessions and tests.


static func create_default_game(p_seed: int = 1, system_count: int = 30) -> WorldState:
	var state: WorldState = create_sandbox(p_seed, system_count)
	var starter: Ship = state.ships.get(1) as Ship
	var previous: ShipDesign = null
	if starter != null:
		previous = state.ship_designs.get(starter.design_id) as ShipDesign
		state.ship_designs.erase(starter.design_id)

	var registered: Dictionary = register_test_ship_classes(state)
	if starter != null:
		if registered.has("TEST-scout"):
			var scout_id: int = registered["TEST-scout"]
			var scout: ShipDesign = state.ship_designs[scout_id] as ShipDesign
			starter.design_id = scout_id
			starter.current_hull = scout.max_hull
			starter.fuel = scout.fuel_capacity
		elif previous != null:
			state.ship_designs[previous.id] = previous
	state.sync_ship_ids()
	ExplorationSystem.initialize_starting_knowledge(state, state.home_system_id)
	_upgrade_default_homeworld(state, p_seed, system_count)
	return state


static func register_test_ship_classes(state: WorldState) -> Dictionary:
	if state == null:
		push_error("NewGameSetup: cannot register ship classes without a world state")
		return {}
	var definitions: Dictionary = ContentLoader.load_ship_classes()
	for required: String in ["TEST-scout", "TEST-hauler", "TEST-outpost", "TEST-colony"]:
		if not definitions.has(required):
			push_error("NewGameSetup: missing required ship class '%s'" % required)
			return {}

	var existing: Dictionary = {}
	var design_ids: Array = state.ship_designs.keys()
	design_ids.sort()
	for design_key: Variant in design_ids:
		var design: ShipDesign = state.ship_designs[design_key] as ShipDesign
		if not design.class_id.is_empty() and not existing.has(design.class_id):
			existing[design.class_id] = design.id

	var result: Dictionary = {}
	var class_ids: Array = definitions.keys()
	class_ids.sort()
	for class_key: Variant in class_ids:
		var class_id: String = class_key
		if existing.has(class_id):
			result[class_id] = int(existing[class_id])
			continue
		var design_id: int = _next_id(state.ship_designs)
		var definition: Dictionary = definitions[class_id] as Dictionary
		state.ship_designs[design_id] = ShipDesign.from_class_def(design_id, definition)
		result[class_id] = design_id
	return result


static func create_sandbox(p_seed: int = 1, system_count: int = 30) -> WorldState:
	var state: WorldState = WorldState.new(p_seed)
	GalaxyGenerator.generate(state, system_count)

	var scout_design: ShipDesign = ShipDesign.new(1, "TEST-scout")
	state.ship_designs[scout_design.id] = scout_design

	var starter_ship: Ship = Ship.new(1, "ISS Pioneer", scout_design.id)
	state.ships[starter_ship.id] = starter_ship

	var ship_ids: Array[int] = [starter_ship.id]
	var starter_fleet: Fleet = Fleet.new(1, "1st Scout Flotilla", state.home_system_id, ship_ids)
	state.fleets[starter_fleet.id] = starter_fleet

	_setup_home_planet(state)
	return state


static func _setup_home_planet(state: WorldState) -> void:
	if not state.systems.has(state.home_system_id):
		return
	var home: StarSystem = state.systems[state.home_system_id]
	if home.planet_ids.is_empty():
		return

	var home_planet: Planet = _select_home_planet(state, home)
	if not _is_surface(home_planet) or home_planet.size < 2:
		home_planet.size = maxi(home_planet.size, 2)
		home_planet.planet_type = "rocky"
		home_planet.planetary_slots = home_planet.size + 2
		home_planet.orbital_slots = home_planet.size + 1
	if int(home_planet.deposits.get("titanium_ore", 0)) < 1:
		home_planet.deposits["titanium_ore"] = 1

	home_planet.owner_id = 1
	home_planet.settlement_type = "colony"
	home_planet.stockpile = {"fuel": 80, "titanium": 100, "tungsten": 80, "uranium": 10}

	var defs: Dictionary = ContentLoader.load_buildings()
	if defs.is_empty():
		push_error("NewGameSetup: cannot create starter buildings without building definitions")
		return

	var starter_ids: Array[String] = ["solar_array"]
	if _is_surface(home_planet):
		starter_ids.append("titanium_mine")
	elif home_planet.planet_type == "asteroid_belt":
		starter_ids.append("orbital_titanium_rig")

	for building_id: String in starter_ids:
		if not defs.has(building_id):
			push_error("NewGameSetup: missing starter building '%s'" % building_id)
			continue
		var def: Dictionary = defs[building_id]
		var extracts: String = def["extracts_resource"]
		if not extracts.is_empty() and int(home_planet.deposits.get(extracts, 0)) <= 0:
			continue
		EconomySystem.create_building(state, home_planet, def)
	EconomySystem.update_energy(home_planet, defs)


static func _is_surface(planet: Planet) -> bool:
	return planet.planet_type == "rocky" or planet.planet_type == "icy"


static func _select_home_planet(state: WorldState, home: StarSystem) -> Planet:
	var first_rocky: Planet = null
	var first_icy: Planet = null
	var largest_surface: Planet = null
	for planet_id: int in home.planet_ids:
		var candidate: Planet = state.planets[planet_id]
		if not _is_surface(candidate):
			continue
		if largest_surface == null or candidate.size > largest_surface.size:
			largest_surface = candidate
		if candidate.size < 2:
			continue
		if candidate.planet_type == "rocky":
			# Keep the previous preference for existing titanium within viable planets.
			if int(candidate.deposits.get("titanium_ore", 0)) > 0:
				return candidate
			if first_rocky == null:
				first_rocky = candidate
		elif first_icy == null:
			first_icy = candidate
	if first_rocky != null:
		return first_rocky
	if first_icy != null:
		return first_icy
	if largest_surface != null:
		return largest_surface
	return state.planets[home.planet_ids[0]]


## Default games start on a terran colony with two solar arrays (12 produced, 1 used).
## The legacy sandbox home planet is restored first when a different planet is chosen,
## using a fresh generation of the same seed (generation is deterministic).
static func _upgrade_default_homeworld(state: WorldState, p_seed: int, system_count: int) -> void:
	if not state.systems.has(state.home_system_id):
		return
	var home: StarSystem = state.systems[state.home_system_id]
	if home.planet_ids.is_empty():
		return
	var legacy: Planet = null
	for planet_id: int in home.planet_ids:
		var candidate: Planet = state.planets[planet_id]
		if candidate.owner_id == 1:
			legacy = candidate
			break
	if legacy == null:
		return

	# Choose from generated geography so legacy promotions do not hide the original types.
	var generated: WorldState = WorldState.new(p_seed)
	GalaxyGenerator.generate(generated, system_count)
	var chosen_id: int = -1
	var chosen_size: int = -1
	for planet_id: int in home.planet_ids:
		if not generated.planets.has(planet_id):
			continue
		var original: Planet = generated.planets[planet_id]
		if original.planet_type == "terran" and original.size >= 3 and original.size > chosen_size:
			chosen_id = planet_id
			chosen_size = original.size
	if chosen_id == -1:
		for planet_id: int in home.planet_ids:
			if not generated.planets.has(planet_id):
				continue
			var original: Planet = generated.planets[planet_id]
			if original.is_surface() and original.size > chosen_size:
				chosen_id = planet_id
				chosen_size = original.size
	var chosen: Planet = legacy
	if chosen_id != -1 and state.planets.has(chosen_id):
		chosen = state.planets[chosen_id]

	if chosen != legacy:
		if generated.planets.has(legacy.id):
			var original: Planet = generated.planets[legacy.id]
			legacy.planet_type = original.planet_type
			legacy.size = original.size
			legacy.deposits = original.deposits.duplicate()
			legacy.custom_planetary_slots = original.custom_planetary_slots
			legacy.custom_orbital_slots = original.custom_orbital_slots
			legacy.planetary_slots = original.planetary_slots
			legacy.orbital_slots = original.orbital_slots
		legacy.owner_id = 0
		legacy.settlement_type = ""
		legacy.stockpile = {}
		legacy.buildings.clear()
		legacy.energy_produced = 0
		legacy.energy_consumed = 0
		chosen.owner_id = 1

	chosen.planet_type = "terran"
	if chosen.size < 3:
		chosen.size = 3
		chosen.planet_type = "terran"
	chosen.settlement_type = "colony"
	if int(chosen.deposits.get("titanium_ore", 0)) < 1:
		chosen.deposits["titanium_ore"] = 1
	chosen.stockpile = {"fuel": 80, "titanium": 100, "tungsten": 80, "uranium": 10}

	var defs: Dictionary = ContentLoader.load_buildings()
	if defs.is_empty():
		push_error("NewGameSetup: cannot create starter buildings without building definitions")
		return
	chosen.buildings.clear()
	for building_id: String in ["solar_array", "solar_array", "titanium_mine"]:
		if not defs.has(building_id):
			push_error("NewGameSetup: missing starter building '%s'" % building_id)
			continue
		EconomySystem.create_building(state, chosen, defs[building_id] as Dictionary)
	EconomySystem.update_energy(chosen, defs)


static func create_hauling_prototype(p_seed: int = 1, system_count: int = 30) -> WorldState:
	var state: WorldState = create_sandbox(p_seed, system_count)
	if not state.systems.has(state.home_system_id):
		return state
	var home: StarSystem = state.systems[state.home_system_id]
	var extractor: Planet = null
	for planet_id: int in home.planet_ids:
		var planet: Planet = state.planets[planet_id]
		if planet.owner_id == 1:
			extractor = planet
			break
	if extractor == null:
		push_error("NewGameSetup: hauling prototype requires a home planet")
		return state

	var neighbors: Dictionary = {}
	for lane_id: int in home.lane_ids:
		if state.lanes.has(lane_id):
			var lane: Lane = state.lanes[lane_id]
			var other: int = lane.other_system(home.id)
			if other != -1 and state.systems.has(other):
				neighbors[other] = true

	var neighbor_ids: Array = neighbors.keys()
	neighbor_ids.sort()
	var candidates: Array[Planet] = []
	for neighbor_key: Variant in neighbor_ids:
		var system: StarSystem = state.systems[neighbor_key]
		for planet_id: int in system.planet_ids:
			var planet: Planet = state.planets[planet_id]
			if planet.owner_id == 0:
				candidates.append(planet)
	candidates.sort_custom(func(a: Planet, b: Planet) -> bool: return a.id < b.id)
	var refinery: Planet = null
	for planet: Planet in candidates:
		if planet.planet_type == "rocky" or planet.planet_type == "icy":
			refinery = planet
			break
	if refinery == null:
		if candidates.is_empty():
			push_error("NewGameSetup: hauling prototype requires a neighboring planet")
			return state
		refinery = candidates[0]

	extractor.name = "Extractor World"
	extractor.stockpile["titanium_ore"] = 120
	extractor.stock_targets = {"titanium_ore": 20}
	extractor.stock_priorities = {"titanium_ore": 1}

	refinery.name = "Refinery World"
	refinery.owner_id = 1
	refinery.settlement_type = "colony"
	refinery.stockpile["titanium_ore"] = 0
	refinery.stock_targets = {"titanium_ore": 60}
	refinery.stock_priorities = {"titanium_ore": 2}
	var defs: Dictionary = ContentLoader.load_buildings()
	for building_id: String in ["solar_array", "ore_refinery"]:
		if not defs.has(building_id):
			push_error("NewGameSetup: missing building '%s'" % building_id)
			continue
		var building: BuildingInstance = EconomySystem.create_building(
			state, refinery, defs[building_id] as Dictionary
		)
		if building_id == "ore_refinery":
			building.recipe_id = "refine_titanium"
	EconomySystem.update_energy(refinery, defs)

	var design_id: int = _next_id(state.ship_designs)
	var weapons: Array[String] = []
	var design: ShipDesign = ShipDesign.new(design_id, "TEST-hauler", 100.0, 1.0, weapons, 50)
	state.ship_designs[design.id] = design
	for i: int in 2:
		var ship_id: int = _next_id(state.ships)
		var fleet_id: int = _next_id(state.fleets)
		state.ships[ship_id] = Ship.new(ship_id, "TEST-hauler %d" % (i + 1), design.id)
		var fleet: Fleet = Fleet.new(fleet_id, "Hauler %d" % (i + 1), home.id, [ship_id])
		fleet.auto_haul = true
		state.fleets[fleet.id] = fleet
	return state


static func _next_id(registry: Dictionary) -> int:
	var next_id: int = 1
	for key: Variant in registry:
		next_id = maxi(next_id, int(key) + 1)
	return next_id
