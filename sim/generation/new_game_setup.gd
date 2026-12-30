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

	return state
