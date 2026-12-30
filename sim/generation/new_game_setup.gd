class_name NewGameSetup
extends RefCounted
## Deterministic starter sandbox factory for playable sessions and tests.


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

	var home_planet: Planet = state.planets[home.planet_ids[0]]
	for planet_id: int in home.planet_ids:
		var candidate: Planet = state.planets[planet_id]
		if int(candidate.deposits.get("titanium_ore", 0)) > 0:
			home_planet = candidate
			break

	home_planet.owner_id = 1
	home_planet.stockpile = {"fuel": 80, "titanium": 100, "tungsten": 40, "uranium": 10}

	var defs: Dictionary = ContentLoader.load_buildings()
	if defs.is_empty():
		push_error("NewGameSetup: cannot create starter buildings without building definitions")
		return

	var starter_ids: Array[String] = ["solar_array"]
	if home_planet.planet_type == "rocky":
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
