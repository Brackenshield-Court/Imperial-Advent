extends SceneTree
## Slice 10 acceptance tests: expansion (outposts and colonies), terran worlds,
## two-tier discovery, building pause/demolish, and recipe-switch grace.

var failures: Array[String] = []
var building_defs: Dictionary = {}


func _init() -> void:
	building_defs = ContentLoader.load_buildings()
	_test_content_and_serialization()
	_test_terran_homeworld()
	_test_sandbox_stability()
	_test_outposts()
	_test_colonies()
	_test_colonize_rejections()
	_test_outpost_building_rules()
	_test_pause_and_demolish()
	_test_recipe_grace()
	_test_two_tier_discovery_ui()
	_test_expansion_ui()
	_test_multi_seed()
	_test_scale()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _events(events: Array, kind: String) -> Array[SimEvent]:
	var result: Array[SimEvent] = []
	for ev: SimEvent in events:
		if ev.event_type == kind:
			result.append(ev)
	return result


func _settlement(p: Planet) -> String:
	var value: Variant = p.get("settlement_type")
	return str(value) if value != null else "<missing>"


func _count_buildings(p: Planet, building_id: String) -> int:
	var count: int = 0
	for b: BuildingInstance in p.buildings:
		if b.building_id == building_id:
			count += 1
	return count


func _home(state: WorldState) -> Planet:
	var ids: Array = state.planets.keys()
	ids.sort()
	for key: Variant in ids:
		var p: Planet = state.planets[key]
		if p.owner_id == 1:
			return p
	return null


func _cmd(e: SimulationEngine, kind: String, payload: Dictionary) -> Array[SimEvent]:
	e.enqueue_command(Command.new(e.state.tick, 0, kind, payload))
	return e.step()


func _colonize(e: SimulationEngine, fleet_id: int, planet_id: int, mode: String = "auto") -> Array[SimEvent]:
	return _cmd(e, "ColonizePlanet", {"fleet_id": fleet_id, "planet_id": planet_id, "mode": mode})


func _rejected(events: Array[SimEvent]) -> bool:
	return _events(events, "OrderRejected").size() == 1 and _events(events, "PlanetColonized").is_empty()


# Chain of systems 1-2-3-4. System 1 is home.
func _world() -> WorldState:
	var state: WorldState = WorldState.new(5)
	state.home_system_id = 1
	for id: int in range(1, 5):
		state.systems[id] = StarSystem.new(id, "System %d" % id)
	for id: int in range(1, 4):
		state.lanes[id] = Lane.new(id, id, id + 1, 2, 20)
		(state.systems[id] as StarSystem).lane_ids.append(id)
		(state.systems[id + 1] as StarSystem).lane_ids.append(id)
	NewGameSetup.register_test_ship_classes(state)
	state.system_knowledge = {1: "surveyed", 2: "surveyed", 3: "explored", 4: "known"}
	return state


func _planet(state: WorldState, id: int, system_id: int, p_type: String, size: int = 3, deposits: Dictionary = {}) -> Planet:
	var p: Planet = Planet.new(id, "Planet %d" % id, system_id, id, p_type, size, deposits)
	state.planets[id] = p
	(state.systems[system_id] as StarSystem).planet_ids.append(id)
	return p


func _design_for(state: WorldState, class_id: String) -> int:
	for key: Variant in state.ship_designs:
		if (state.ship_designs[key] as ShipDesign).class_id == class_id:
			return int(key)
	return -1


var _next_ship: int = 100


func _fleet(state: WorldState, id: int, system_id: int, classes: Array[String]) -> Fleet:
	var ship_ids: Array[int] = []
	for class_id: String in classes:
		var design_id: int = _design_for(state, class_id)
		var ship: Ship = Ship.new(_next_ship, "%s %d" % [class_id, _next_ship], design_id)
		ship.fuel = (state.ship_designs[design_id] as ShipDesign).fuel_capacity
		state.ships[ship.id] = ship
		ship_ids.append(ship.id)
		_next_ship += 1
	var f: Fleet = Fleet.new(id, "Fleet %d" % id, system_id, ship_ids)
	state.fleets[id] = f
	return f


func _test_content_and_serialization() -> void:
	var galaxy: Dictionary = ContentLoader.load_galaxy_config() if ContentLoader.new().has_method("load_galaxy_config") else {}
	if galaxy.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/galaxy.json"))
		if parsed is Dictionary:
			galaxy = parsed
	var types: Array = galaxy.get("planet_types", [])
	_check(types.has("terran"), "galaxy.json planet_types must include terran, got %s" % str(types))
	var parsed_res: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/resources.json"))
	if parsed_res is Dictionary:
		for entry: Variant in (parsed_res as Dictionary).get("resources", []):
			var res: Dictionary = entry
			var allowed: Array = res.get("planet_types", [])
			_check(allowed.has("terran"), "resources.json %s must allow terran" % str(res.get("id", "")))
	for key: Variant in building_defs:
		var def: Dictionary = building_defs[key]
		var allowed: Array = def["allowed_planet_types"]
		if allowed.has("rocky"):
			_check(allowed.has("terran"), "buildings.json %s allows rocky and must allow terran" % str(key))

	var terran: Planet = Planet.new(1, "T", 1, 1, "terran", 3)
	_check(terran.planetary_slots == 6 and terran.orbital_slots == 4, "Terran size 3 must have 6 planetary and 4 orbital slots, got %d/%d" % [terran.planetary_slots, terran.orbital_slots])
	var rocky: Planet = Planet.new(2, "R", 1, 1, "rocky", 3)
	_check(rocky.planetary_slots == 5 and rocky.orbital_slots == 4, "Rocky slots unchanged")
	var gas: Planet = Planet.new(3, "G", 1, 1, "gas_giant", 3)
	_check(gas.planetary_slots == 0 and gas.orbital_slots == 4, "Gas giant slots unchanged")
	_check(terran.has_method("is_surface") and bool(terran.call("is_surface")), "Terran is a surface planet")
	if rocky.has_method("is_surface"):
		_check(bool(rocky.call("is_surface")) and not bool(gas.call("is_surface")), "Surface helper covers rocky but not gas giants")
	_check(terran.to_dict().has("settlement_type") and str(terran.to_dict().get("settlement_type", "x")) == "", "Planet.to_dict() serializes settlement_type, default empty")
	var b: BuildingInstance = BuildingInstance.new(1, "ore_refinery", "planetary")
	var bd: Dictionary = b.to_dict()
	_check(bd.has("paused") and bd.get("paused") == false, "BuildingInstance.to_dict() serializes paused=false")
	_check(bd.has("recipe_started_tick") and int(bd.get("recipe_started_tick", 0)) == -1, "BuildingInstance.to_dict() serializes recipe_started_tick=-1")
	var commands: Dictionary = (load("res://sim/core/command.gd") as Script).get_script_constant_map()
	for name: String in ["TYPE_COLONIZE_PLANET", "TYPE_SET_BUILDING_PAUSED", "TYPE_DEMOLISH_BUILDING"]:
		_check(commands.has(name), "Command.%s is missing" % name)
	var events: Dictionary = (load("res://sim/core/sim_event.gd") as Script).get_script_constant_map()
	for name: String in ["TYPE_PLANET_COLONIZED", "TYPE_BUILDING_PAUSED_CHANGED", "TYPE_BUILDING_DEMOLISHED"]:
		_check(events.has(name), "SimEvent.%s is missing" % name)
	var economy: Dictionary = (load("res://sim/systems/economy_system.gd") as Script).get_script_constant_map()
	_check(int(economy.get("RECIPE_SWITCH_GRACE_TICKS", -1)) == 2, "EconomySystem.RECIPE_SWITCH_GRACE_TICKS must be 2")


func _test_terran_homeworld() -> void:
	var started: int = Time.get_ticks_msec()
	var ok_count: int = 0
	for s: int in range(1, 21):
		var state: WorldState = NewGameSetup.create_default_game(s, 30)
		var home: Planet = _home(state)
		var tag: String = "Seed %d: " % s
		if home == null:
			_check(false, tag + "no home planet")
			continue
		var ok: bool = (
			home.planet_type == "terran"
			and home.size >= 3
			and _settlement(home) == "colony"
			and home.get_stockpile("tungsten") == 80
			and home.energy_produced == 12
			and home.energy_consumed == 1
			and _count_buildings(home, "solar_array") == 2
			and _count_buildings(home, "titanium_mine") == 1
			and int(home.deposits.get("titanium_ore", 0)) >= 1
			and home.planetary_slots == home.size + 3
		)
		_check(ok, tag + "default homeworld must be a terran colony with 11 free energy: %s" % str({
			"type": home.planet_type, "size": home.size, "settlement": _settlement(home),
			"tungsten": home.get_stockpile("tungsten"), "produced": home.energy_produced,
			"consumed": home.energy_consumed, "solar": _count_buildings(home, "solar_array"),
		}))
		if ok:
			ok_count += 1
		var owned: int = 0
		for key: Variant in state.planets:
			if (state.planets[key] as Planet).owner_id == 1:
				owned += 1
		_check(owned == 1, tag + "exactly one owned home planet")
	print("Terran homeworld: %d/20 seeds (%d ms)" % [ok_count, Time.get_ticks_msec() - started])


func _test_sandbox_stability() -> void:
	for s: int in range(1, 11):
		var state: WorldState = NewGameSetup.create_sandbox(s, 30)
		var home: Planet = _home(state)
		if home == null:
			_check(false, "Sandbox seed %d has no home planet" % s)
			continue
		_check(home.planet_type in ["rocky", "icy"], "Sandbox seed %d keeps its legacy rocky/icy homeworld, got %s" % [s, home.planet_type])
		_check(_count_buildings(home, "solar_array") == 1, "Sandbox seed %d keeps one starter solar array" % s)
		_check(home.get_stockpile("tungsten") == 80, "Sandbox seed %d keeps 80 tungsten" % s)


func _test_outposts() -> void:
	var state: WorldState = _world()
	var gas: Planet = _planet(state, 10, 2, "gas_giant", 3, {"volatiles": 2})
	var belt: Planet = _planet(state, 11, 2, "asteroid_belt", 2, {"titanium_ore": 2})
	var colony_only: Planet = _planet(state, 12, 2, "rocky", 3, {"titanium_ore": 2})
	var f: Fleet = _fleet(state, 5, 2, ["TEST-outpost", "TEST-scout"])
	f.cargo = {"tungsten": 5, "fuel": 3}
	var e: SimulationEngine = SimulationEngine.new(state)
	var events: Array[SimEvent] = _colonize(e, 5, 10, "outpost")
	var done: Array[SimEvent] = _events(events, "PlanetColonized")
	_check(done.size() == 1, "Outpost on surveyed gas giant must succeed")
	_check(gas.owner_id == 1 and _settlement(gas) == "outpost", "Gas giant becomes an owned outpost")
	_check(gas.get_stockpile("titanium") == 20 and gas.get_stockpile("fuel") == 13, "Outpost receives starter supplies plus fleet cargo (fuel), got %s" % str(gas.stockpile))
	_check(gas.get_stockpile("tungsten") == 5, "Outpost receives fleet cargo (tungsten)")
	_check(f.cargo.is_empty(), "Fleet cargo is cleared after delivery")
	_check(_count_buildings(gas, "solar_array") == 1, "Outpost receives a free solar array")
	_check(gas.energy_produced == 6, "Free solar array updates energy, got %d" % gas.energy_produced)
	if done.size() == 1:
		var d: Dictionary = done[0].data
		_check(int(d.get("planet_id", -1)) == 10 and int(d.get("system_id", -1)) == 2 and int(d.get("fleet_id", -1)) == 5, "PlanetColonized identifies planet, system and fleet")
		_check(str(d.get("settlement_type", "")) == "outpost" and d.has("ship_id") and d.has("starter_supplies"), "PlanetColonized carries settlement type, ship and starter supplies")
	_check(state.fleets.has(5) and f.ship_ids.size() == 1, "Only the outpost ship is consumed")
	_check((e.get("_owned_planet_ids") as Dictionary).has(10), "New outpost joins _owned_planet_ids immediately")
	_check((e.get("_active_planet_ids") as Dictionary).has(10), "New outpost joins _active_planet_ids")

	# Idle low-fuel ship refuels at the new outpost.
	var scout: Fleet = _fleet(state, 6, 2, ["TEST-scout"])
	(state.ships[scout.ship_ids[0]] as Ship).fuel = 5
	e.set_state(state)
	var refueled: bool = false
	for _i: int in 3:
		for ev: SimEvent in e.step():
			if ev.event_type == "ShipRefueled" and int(ev.data.get("planet_id", -1)) == 10 and int(ev.data.get("fleet_id", -1)) == 6:
				refueled = true
	_check(refueled, "New outpost refuels idle ships from its delivered fuel")

	# Asteroid belt outpost with auto mode; fleet holds only the outpost ship afterwards? fleet 5 still has scout.
	var belt_fleet: Fleet = _fleet(state, 7, 2, ["TEST-outpost"])
	var belt_ship: int = belt_fleet.ship_ids[0]
	events = _colonize(e, 7, 11, "auto")
	_check(_events(events, "PlanetColonized").size() == 1 and _settlement(belt) == "outpost", "Auto mode with only an outpost ship establishes an outpost on an asteroid belt")
	_check(not state.fleets.has(7) and not state.ships.has(belt_ship), "Consuming the last ship removes the fleet and ship")
	_check(not (e.get("_idle_fleet_ids") as Dictionary).has(7), "Removed fleet leaves idle tracking")

	# Colony ship alone cannot settle a gas giant, and explicit colony mode is rejected there.
	var cf: Fleet = _fleet(state, 8, 2, ["TEST-colony"])
	var gas2: Planet = _planet(state, 13, 2, "gas_giant", 2, {})
	_check(_rejected(_colonize(e, 8, 13, "colony")), "Colony mode is rejected on a gas giant")
	_check(_rejected(_colonize(e, 8, 13, "auto")), "Auto mode with only a colony ship is rejected on a gas giant")
	_check(gas2.owner_id == 0 and cf.ship_ids.size() == 1, "Rejected colonization changes nothing")
	_check(colony_only.owner_id == 0, "Unrelated planet untouched")


func _test_colonies() -> void:
	for p_type: String in ["terran", "rocky", "icy"]:
		var state: WorldState = _world()
		var target: Planet = _planet(state, 20, 2, p_type, 3, {"titanium_ore": 1})
		var f: Fleet = _fleet(state, 5, 2, ["TEST-colony", "TEST-outpost"])
		f.cargo = {"titanium": 7}
		var e: SimulationEngine = SimulationEngine.new(state)
		var events: Array[SimEvent] = _colonize(e, 5, 20, "auto")
		_check(_events(events, "PlanetColonized").size() == 1, "Auto colony on surveyed %s must succeed" % p_type)
		_check(target.owner_id == 1 and _settlement(target) == "colony", "Auto mode prefers a colony on %s" % p_type)
		_check(target.get_stockpile("titanium") == 47 and target.get_stockpile("tungsten") == 15 and target.get_stockpile("fuel") == 20, "Colony starter supplies plus cargo on %s, got %s" % [p_type, str(target.stockpile)])
		_check(_count_buildings(target, "solar_array") == 1, "Colony receives a free solar array on %s" % p_type)
		_check(f.ship_ids.size() == 1 and state.fleets.has(5), "Colony ship consumed, outpost ship remains on %s" % p_type)
		if f.ship_ids.size() == 1:
			var remaining: Ship = state.ships[f.ship_ids[0]]
			_check((state.ship_designs[remaining.design_id] as ShipDesign).role == "outpost", "The colony-role ship is the one consumed")
		_check((e.get("_owned_planet_ids") as Dictionary).has(20), "New colony joins logistics immediately on %s" % p_type)
		# Full industry is allowed on a colony.
		var placed: Array[SimEvent] = _cmd(e, "QueueBuilding", {"planet_id": 20, "building_id": "ore_refinery"})
		_check(_events(placed, "ConstructionQueued").size() == 1, "Colony supports heavy planetary industry on %s" % p_type)

	# Upgrade an owned outpost to a colony.
	var up_state: WorldState = _world()
	var outpost: Planet = _planet(up_state, 21, 2, "rocky", 3, {"titanium_ore": 1})
	var of: Fleet = _fleet(up_state, 5, 2, ["TEST-outpost"])
	var cf: Fleet = _fleet(up_state, 6, 2, ["TEST-colony"])
	var colony_ship: int = cf.ship_ids[0]
	var outpost_ship: int = of.ship_ids[0]
	var ue: SimulationEngine = SimulationEngine.new(up_state)
	_colonize(ue, 5, 21, "outpost")
	_check(_settlement(outpost) == "outpost", "Fixture outpost established")
	var before_titanium: int = outpost.get_stockpile("titanium")
	var upgraded: Array[SimEvent] = _colonize(ue, 6, 21, "colony")
	_check(_events(upgraded, "PlanetColonized").size() == 1, "Owned outpost can be upgraded to a colony")
	_check(_settlement(outpost) == "colony" and outpost.owner_id == 1, "Upgrade sets settlement_type colony")
	_check(outpost.get_stockpile("titanium") == before_titanium + 40, "Upgrade delivers colony starter supplies")
	_check(_count_buildings(outpost, "solar_array") == 1, "Upgrade does not add a second free solar array")
	_check(not up_state.fleets.has(6) and not up_state.ships.has(colony_ship), "Upgrade consumes the colony ship and empty fleet")
	_check(not up_state.fleets.has(5) and not up_state.ships.has(outpost_ship), "Outpost fleet was consumed earlier")
	_check(_rejected(_colonize(ue, 5, 21, "colony")), "Already-owned colony cannot be colonized again")


func _test_colonize_rejections() -> void:
	var state: WorldState = _world()
	var explored: Planet = _planet(state, 30, 3, "rocky", 3, {"titanium_ore": 1})
	var known: Planet = _planet(state, 31, 4, "rocky", 3, {"titanium_ore": 1})
	var surveyed: Planet = _planet(state, 32, 2, "rocky", 3, {"titanium_ore": 1})
	var other: Planet = _planet(state, 33, 2, "icy", 3, {})
	other.owner_id = 2
	var scout_fleet: Fleet = _fleet(state, 5, 3, ["TEST-colony"])
	var e: SimulationEngine = SimulationEngine.new(state)
	_check(_rejected(_colonize(e, 5, 30)), "Colonizing an explored (unsurveyed) planet is rejected")
	_check(explored.owner_id == 0, "Rejected explored planet stays unowned")
	var kf: Fleet = _fleet(state, 6, 4, ["TEST-outpost"])
	_check(_rejected(_colonize(e, 6, 31, "outpost")), "Colonizing a known (unexplored) planet is rejected")
	_check(known.owner_id == 0 and kf.ship_ids.size() == 1, "Known planet unchanged")
	var local: Fleet = _fleet(state, 7, 2, ["TEST-colony"])
	_check(_rejected(_colonize(e, 7, 33)), "Planet owned by another empire is rejected")
	_check(_rejected(_colonize(e, 5, 32)), "Fleet in another system is rejected")
	_check(_rejected(_colonize(e, 99, 32)), "Missing fleet is rejected")
	_check(_rejected(_colonize(e, 7, 999)), "Missing planet is rejected")
	var hauler: Fleet = _fleet(state, 8, 2, ["TEST-hauler"])
	_check(_rejected(_colonize(e, 8, 32)), "Fleet without outpost or colony ship is rejected")
	_check(_rejected(_colonize(e, 7, 32, "outpost")), "Outpost mode without an outpost ship is rejected")
	_check(_rejected(_colonize(e, 7, 32, "bogus")), "Unknown mode is rejected")
	local.in_transit = true
	_check(_rejected(_colonize(e, 7, 32)), "Fleet in transit is rejected")
	local.in_transit = false
	_check(surveyed.owner_id == 0 and scout_fleet.ship_ids.size() == 1 and hauler.ship_ids.size() == 1, "Rejections consume nothing")
	_check(_events(_colonize(e, 7, 32), "PlanetColonized").size() == 1, "Valid colony order still works afterwards")

	# Legacy worlds without empire knowledge skip the survey requirement.
	var legacy: WorldState = _world()
	legacy.system_knowledge = {}
	var lp: Planet = _planet(legacy, 40, 3, "rocky", 3, {})
	_fleet(legacy, 5, 3, ["TEST-colony"])
	var le: SimulationEngine = SimulationEngine.new(legacy)
	_check(_events(_colonize(le, 5, 40), "PlanetColonized").size() == 1 and lp.owner_id == 1, "Worlds without knowledge records skip the survey check")


func _test_outpost_building_rules() -> void:
	var state: WorldState = _world()
	var outpost: Planet = _planet(state, 50, 2, "rocky", 4, {"titanium_ore": 2, "tungsten_ore": 2})
	_fleet(state, 5, 2, ["TEST-outpost"])
	var e: SimulationEngine = SimulationEngine.new(state)
	_colonize(e, 5, 50, "outpost")
	outpost.stockpile["titanium"] = 500
	outpost.stockpile["tungsten"] = 500
	for building_id: String in ["ore_refinery", "component_factory", "fission_reactor"]:
		for kind: String in ["PlaceBuilding", "QueueBuilding"]:
			var events: Array[SimEvent] = _cmd(e, kind, {"planet_id": 50, "building_id": building_id})
			var rejected: Array[SimEvent] = _events(events, "OrderRejected")
			_check(rejected.size() == 1, "Outpost rejects %s of %s" % [kind, building_id])
			if rejected.size() == 1:
				_check(str(rejected[0].data.get("reason", "")) == "Outpost cannot support heavy planetary industry; upgrade to a colony", "Outpost rejection reason for %s: %s" % [building_id, str(rejected[0].data.get("reason", ""))])
	_check(_events(_cmd(e, "QueueBuilding", {"planet_id": 50, "building_id": "tungsten_mine"}), "ConstructionQueued").size() == 1, "Outpost allows planetary extractors")
	_check(_events(_cmd(e, "QueueBuilding", {"planet_id": 50, "building_id": "fuel_synthesizer"}), "ConstructionQueued").size() == 1, "Outpost allows orbital buildings")

	# Legacy owned planet with empty settlement type keeps full industry.
	var legacy: Planet = _planet(state, 51, 1, "rocky", 4, {"titanium_ore": 2})
	legacy.owner_id = 1
	legacy.stockpile = {"titanium": 500}
	e.set_state(state)
	_check(_events(_cmd(e, "QueueBuilding", {"planet_id": 51, "building_id": "ore_refinery"}), "ConstructionQueued").size() == 1, "Legacy owned planet with empty settlement type allows industry")


func _building(p: Planet, building_id: String) -> BuildingInstance:
	for b: BuildingInstance in p.buildings:
		if b.building_id == building_id:
			return b
	return null


func _test_pause_and_demolish() -> void:
	var state: WorldState = _world()
	var p: Planet = _planet(state, 60, 1, "rocky", 4, {"titanium_ore": 2, "tungsten_ore": 2})
	p.owner_id = 1
	p.stockpile = {"titanium_ore": 100, "tungsten_ore": 100, "titanium": 100}
	EconomySystem.create_building(state, p, building_defs["solar_array"] as Dictionary)
	var refinery: BuildingInstance = EconomySystem.create_building(state, p, building_defs["ore_refinery"] as Dictionary)
	var factory: BuildingInstance = EconomySystem.create_building(state, p, building_defs["component_factory"] as Dictionary)
	EconomySystem.update_energy(p, building_defs)
	var e: SimulationEngine = SimulationEngine.new(state)
	e.step()
	e.step()
	_check(p.energy_consumed == 7 and p.energy_produced == 6, "Fixture brownout: 7 demand vs 6 supply")
	_check(refinery.stalled_reason == "insufficient_energy" and factory.stalled_reason == "insufficient_energy", "Both production buildings stall in brownout")
	var progress: int = refinery.production_progress
	var reserved: bool = refinery.inputs_reserved
	var events: Array[SimEvent] = _cmd(e, "SetBuildingPaused", {"planet_id": 60, "building_instance_id": factory.id, "paused": true})
	_check(_events(events, "BuildingPausedChanged").size() == 1, "Pausing emits BuildingPausedChanged")
	_check(bool(factory.get("paused")) if factory.get("paused") != null else false, "Factory is paused")
	_check(p.energy_consumed == 3, "Paused building consumes no energy immediately, got %d" % p.energy_consumed)
	e.step()
	_check(refinery.stalled_reason != "insufficient_energy", "Pausing the factory relieves the brownout")
	_check(refinery.production_progress > progress or refinery.inputs_reserved != reserved or p.get_stockpile("titanium") > 100, "Refinery resumes after brownout is relieved")
	var factory_progress: int = factory.production_progress
	var factory_reserved: bool = factory.inputs_reserved
	e.step()
	e.step()
	_check(factory.production_progress == factory_progress and factory.inputs_reserved == factory_reserved, "Paused building preserves recipe state")
	_check(p.energy_consumed == 3, "Paused building stays out of energy demand")
	events = _cmd(e, "SetBuildingPaused", {"planet_id": 60, "building_instance_id": factory.id, "paused": false})
	_check(_events(events, "BuildingPausedChanged").size() == 1 and not bool(factory.get("paused")), "Unpausing clears paused")
	_check(p.energy_consumed == 7, "Unpaused building counts toward energy again")

	# Paused extractor extracts nothing; paused reactor produces nothing and pays no upkeep.
	var ex_state: WorldState = _world()
	var ex: Planet = _planet(ex_state, 61, 1, "rocky", 4, {"titanium_ore": 2})
	ex.owner_id = 1
	ex.stockpile = {"uranium": 50}
	EconomySystem.create_building(ex_state, ex, building_defs["solar_array"] as Dictionary)
	var mine: BuildingInstance = EconomySystem.create_building(ex_state, ex, building_defs["titanium_mine"] as Dictionary)
	var reactor: BuildingInstance = EconomySystem.create_building(ex_state, ex, building_defs["fission_reactor"] as Dictionary)
	var ee: SimulationEngine = SimulationEngine.new(ex_state)
	_cmd(ee, "SetBuildingPaused", {"planet_id": 61, "building_instance_id": mine.id, "paused": true})
	_cmd(ee, "SetBuildingPaused", {"planet_id": 61, "building_instance_id": reactor.id, "paused": true})
	var ore_before: int = ex.get_stockpile("titanium_ore")
	for _i: int in 30:
		ee.step()
	_check(ex.get_stockpile("titanium_ore") == ore_before, "Paused extractor extracts nothing")
	_check(ex.get_stockpile("uranium") == 50, "Paused reactor pays no upkeep")
	_check(ex.energy_produced == 6, "Paused reactor produces no energy, got %d" % ex.energy_produced)

	# Paused shipyard does not advance its queue.
	var sy_state: WorldState = _world()
	var sy: Planet = _planet(sy_state, 62, 1, "rocky", 4, {})
	sy.owner_id = 1
	EconomySystem.create_building(sy_state, sy, building_defs["solar_array"] as Dictionary)
	var yard: BuildingInstance = EconomySystem.create_building(sy_state, sy, building_defs["shipyard"] as Dictionary)
	sy.ship_queue.append(ShipConstructionItem.new(1, "TEST-scout", 5))
	var se: SimulationEngine = SimulationEngine.new(sy_state)
	_cmd(se, "SetBuildingPaused", {"planet_id": 62, "building_instance_id": yard.id, "paused": true})
	for _i: int in 6:
		se.step()
	_check(sy.ship_queue.size() == 1 and sy.ship_queue[0].ticks_remaining == 5, "Paused shipyard does not advance ship construction")
	_cmd(se, "SetBuildingPaused", {"planet_id": 62, "building_instance_id": yard.id, "paused": false})
	for _i: int in 6:
		se.step()
	_check(sy.ship_queue.is_empty(), "Unpaused shipyard finishes construction")

	# Invalid pause requests.
	_check(_events(_cmd(e, "SetBuildingPaused", {"planet_id": 60, "building_instance_id": 9999, "paused": true}), "OrderRejected").size() == 1, "Pausing a missing building is rejected")
	_check(_events(_cmd(e, "SetBuildingPaused", {"planet_id": 999, "building_instance_id": factory.id, "paused": true}), "OrderRejected").size() == 1, "Pausing on a missing planet is rejected")

	# Demolish frees the slot immediately and refunds nothing.
	var used_before: int = p.used_slots("planetary")
	var stock_before: Dictionary = p.stockpile.duplicate(true)
	events = _cmd(e, "DemolishBuilding", {"planet_id": 60, "building_instance_id": factory.id})
	_check(_events(events, "BuildingDemolished").size() == 1, "Demolish emits BuildingDemolished")
	_check(_building(p, "component_factory") == null, "Demolished building is removed")
	_check(p.used_slots("planetary") == used_before - 1, "Demolish frees the slot immediately")
	_check(p.energy_consumed == 3, "Demolish updates energy, got %d" % p.energy_consumed)
	_check(p.get_stockpile("titanium") >= int(stock_before.get("titanium", 0)), "Demolish gives no refund but loses nothing")
	_check(_events(_cmd(e, "DemolishBuilding", {"planet_id": 60, "building_instance_id": factory.id}), "OrderRejected").size() == 1, "Demolishing a missing building is rejected")
	var foreign: Planet = _planet(state, 63, 2, "rocky", 3, {})
	var fb: BuildingInstance = EconomySystem.create_building(state, foreign, building_defs["solar_array"] as Dictionary)
	_check(_events(_cmd(e, "DemolishBuilding", {"planet_id": 63, "building_instance_id": fb.id}), "OrderRejected").size() == 1, "Demolishing on an unowned planet is rejected")


func _grace_fixture() -> Dictionary:
	var state: WorldState = _world()
	var p: Planet = _planet(state, 70, 1, "rocky", 4, {})
	p.owner_id = 1
	p.stockpile = {"titanium_ore": 40, "tungsten_ore": 40, "uranium_ore": 40}
	EconomySystem.create_building(state, p, building_defs["solar_array"] as Dictionary)
	EconomySystem.create_building(state, p, building_defs["solar_array"] as Dictionary)
	var refinery: BuildingInstance = EconomySystem.create_building(state, p, building_defs["ore_refinery"] as Dictionary)
	var e: SimulationEngine = SimulationEngine.new(state)
	e.step()
	return {"state": state, "planet": p, "refinery": refinery, "engine": e}


func _switch(e: SimulationEngine, instance_id: int, recipe: String) -> Array[SimEvent]:
	return _events(_cmd(e, "SetBuildingRecipe", {"planet_id": 70, "building_instance_id": instance_id, "recipe_id": recipe}), "RecipeChanged")


func _test_recipe_grace() -> void:
	# refine_uranium takes 4 ticks, so the cycle is still reserved after 3 ticks.
	for elapsed: int in [0, 1, 2, 3]:
		var expect_refund: bool = elapsed <= 2
		var g: Dictionary = _grace_fixture()
		var e: SimulationEngine = g["engine"]
		var p: Planet = g["planet"]
		var refinery: BuildingInstance = g["refinery"]
		var changed: Array[SimEvent] = _switch(e, refinery.id, "refine_uranium")
		_check(changed.size() == 1 and refinery.inputs_reserved, "Grace fixture starts a uranium cycle (elapsed %d)" % elapsed)
		var started: int = int(refinery.get("recipe_started_tick")) if refinery.get("recipe_started_tick") != null else -99
		_check(started >= 0, "Reserving inputs records recipe_started_tick (elapsed %d)" % elapsed)
		while started >= 0 and (g["state"] as WorldState).tick - started < elapsed:
			e.step()
		_check(refinery.inputs_reserved, "Uranium cycle still reserved %d ticks after it started" % elapsed)
		_check(started < 0 or (g["state"] as WorldState).tick - started == maxi(elapsed, 1), "Grace switch happens %d ticks after the cycle started" % elapsed)
		var ore_before: int = p.get_stockpile("uranium_ore")
		changed = _switch(e, refinery.id, "refine_titanium")
		_check(changed.size() == 1, "Switch succeeds (elapsed %d)" % elapsed)
		if changed.size() == 1:
			_check(changed[0].data.has("refunded") and bool(changed[0].data.get("refunded", not expect_refund)) == expect_refund, "Switch after %d ticks: refunded should be %s, got %s" % [elapsed, str(expect_refund), str(changed[0].data.get("refunded", "<missing>"))])
		var refund: int = 4 if expect_refund else 0
		# The switch step may immediately reserve titanium ore for the new recipe.
		_check(p.get_stockpile("uranium_ore") == ore_before + refund, "Switch after %d ticks: uranium ore %d, expected %d" % [elapsed, p.get_stockpile("uranium_ore"), ore_before + refund])
		_check(int(refinery.get("recipe_started_tick")) == e.state.tick - 1 if refinery.inputs_reserved and refinery.get("recipe_started_tick") != null else true, "New cycle records its own start tick")

	# Switching when nothing is reserved reports refunded=false.
	var g2: Dictionary = _grace_fixture()
	var e2: SimulationEngine = g2["engine"]
	var r2: BuildingInstance = g2["refinery"]
	var p2: Planet = g2["planet"]
	p2.stockpile = {}
	e2.step()
	var c2: Array[SimEvent] = _switch(e2, r2.id, "refine_tungsten")
	_check(c2.size() == 1 and c2[0].data.has("refunded") and not bool(c2[0].data.get("refunded", true)), "Switch without reserved inputs reports refunded=false")


func _texts(node: Node) -> String:
	var parts: Array[String] = []
	if node is Label:
		parts.append((node as Label).text)
	elif node is Button:
		parts.append((node as Button).text)
	for child: Node in node.get_children():
		parts.append(_texts(child))
	return "\n".join(parts)


func _buttons(node: Node, prefix: String) -> Array[Button]:
	var result: Array[Button] = []
	if node is Button and (node as Button).text.begins_with(prefix):
		result.append(node as Button)
	for child: Node in node.get_children():
		result.append_array(_buttons(child, prefix))
	return result


func _neighbor_with_planets(state: WorldState, surface_only: bool = false) -> int:
	var home: StarSystem = state.systems[state.home_system_id]
	var ids: Array[int] = []
	for lane_id: int in home.lane_ids:
		ids.append((state.lanes[lane_id] as Lane).other_system(home.id))
	ids.sort()
	if surface_only:
		for sid: int in ids:
			for pid: int in (state.systems[sid] as StarSystem).planet_ids:
				var p: Planet = state.planets[pid]
				if p.planet_type in ["terran", "rocky", "icy"]:
					return sid
	return ids[0] if not ids.is_empty() else -1


func _test_two_tier_discovery_ui() -> void:
	var state: WorldState = NewGameSetup.create_default_game(1, 30)
	var target: int = _neighbor_with_planets(state)
	var sys: StarSystem = state.systems[target]
	state.system_knowledge[target] = "explored"
	var system_view: Control = (load("res://ui/views/system_view.gd") as Script).new() as Control
	var planet_view: Control = (load("res://ui/views/planet_view.gd") as Script).new() as Control
	root.add_child(system_view)
	root.add_child(planet_view)
	var visible: Dictionary = {state.home_system_id: true, target: true}
	system_view.call("refresh", state, target, visible, false, false)
	var text: String = _texts(system_view)
	var first: Planet = state.planets[sys.planet_ids[0]]
	_check(text.contains(first.name) and text.contains(first.planet_type), "Explored system shows planet names and types: " + text)
	_check(not text.contains("size %d" % first.size), "Explored system masks planet size: " + text)
	_check(text.contains("Unsurveyed"), "Explored system says planets are unsurveyed: " + text)
	planet_view.call("refresh", state, first.id, false)
	var ptext: String = _texts(planet_view)
	_check(ptext.contains(first.planet_type) and not ptext.contains("Size: %d" % first.size), "Explored planet view shows type and masks size: " + ptext)
	_check(not ptext.contains("Planetary: "), "Explored planet view masks slot counts: " + ptext)
	_check(ptext.contains("Unsurveyed") or ptext.contains("Unrevealed"), "Explored planet view masks deposits")

	state.system_knowledge[target] = "surveyed"
	system_view.call("refresh", state, target, visible, true, false)
	text = _texts(system_view)
	_check(text.contains("size %d" % first.size), "Surveyed system shows planet size: " + text)
	planet_view.call("refresh", state, first.id, true)
	ptext = _texts(planet_view)
	_check(ptext.contains("Size: %d" % first.size) and ptext.contains("Planetary: "), "Surveyed planet view shows size and slots: " + ptext)
	for node: Control in [system_view, planet_view]:
		root.remove_child(node)
		node.free()


func _test_expansion_ui() -> void:
	var state: WorldState = _world()
	var target: Planet = _planet(state, 80, 2, "rocky", 3, {"titanium_ore": 1})
	var home: Planet = _planet(state, 81, 1, "terran", 3, {"titanium_ore": 1})
	home.owner_id = 1
	home.set("settlement_type", "colony")
	var refinery: BuildingInstance = EconomySystem.create_building(state, home, building_defs["ore_refinery"] as Dictionary)
	_fleet(state, 5, 2, ["TEST-colony", "TEST-outpost"])
	var e: SimulationEngine = SimulationEngine.new(state)
	var planet_view: Control = (load("res://ui/views/planet_view.gd") as Script).new() as Control
	var panel: Control = (load("res://ui/views/fleet_panel.gd") as Script).new() as Control
	var log_panel: Control = (load("res://ui/views/event_log_panel.gd") as Script).new() as Control
	var system_view: Control = (load("res://ui/views/system_view.gd") as Script).new() as Control
	for node: Control in [planet_view, panel, log_panel, system_view]:
		root.add_child(node)
	planet_view.call("bind_engine", e)

	planet_view.call("refresh", state, target.id, true)
	var colonize: Array[Button] = _buttons(planet_view, "Colonize")
	var outpost: Array[Button] = _buttons(planet_view, "Establish Outpost")
	_check(colonize.size() == 1 and outpost.size() == 1, "Surveyed unclaimed planet shows Colonize and Establish Outpost")
	if colonize.size() == 1:
		_check(not colonize[0].disabled, "Colonize enabled with an idle colony ship in the system")
		colonize[0].pressed.emit()
		_check(state.command_queue.size() == 1 and state.command_queue[0].command_type == "ColonizePlanet", "Colonize button only enqueues ColonizePlanet")
		e.step()
	_check(_settlement(target) == "colony", "Colonize button establishes a colony")
	planet_view.call("refresh", state, target.id, true)
	_check(_texts(planet_view).contains("Colony"), "Planet view shows settlement tier Colony")

	state.system_knowledge[2] = "explored"
	var fresh: Planet = _planet(state, 82, 2, "icy", 3, {})
	planet_view.call("refresh", state, fresh.id, false)
	var hidden: Array[Button] = _buttons(planet_view, "Colonize")
	_check(hidden.is_empty() or hidden[0].disabled or not hidden[0].is_visible_in_tree(), "Unsurveyed planet does not offer colonization")
	state.system_knowledge[2] = "surveyed"

	planet_view.call("refresh", state, home.id, true)
	_check(_texts(planet_view).contains("Colony"), "Home planet view shows Colony")
	var pause: Array[Button] = _buttons(planet_view, "Pause")
	var demolish: Array[Button] = _buttons(planet_view, "Demolish")
	_check(pause.size() >= 1 and demolish.size() >= 1, "Owned building rows show Pause and Demolish")
	if pause.size() >= 1:
		pause[0].pressed.emit()
		e.step()
		var any_paused: bool = false
		for b: BuildingInstance in home.buildings:
			if b.get("paused") != null and bool(b.get("paused")):
				any_paused = true
		_check(any_paused, "Pause button pauses a building")
		planet_view.call("refresh", state, home.id, true)
		_check(_buttons(planet_view, "Resume").size() >= 1, "Paused building shows Resume")
		_check(_texts(planet_view).contains("Paused"), "Paused building shows Paused status")
	var before: int = home.buildings.size()
	demolish = _buttons(planet_view, "Demolish")
	if demolish.size() >= 1:
		demolish[0].pressed.emit()
		e.step()
		_check(home.buildings.size() == before - 1, "Demolish button removes a building")
	_check(refinery != null, "refinery fixture exists")

	var visible: Array[int] = [1, 2]
	panel.call("refresh", state, e, visible, 5, false, false)
	var fleet_colonize: Array[Button] = _buttons(panel, "Colonize")
	var fleet_outpost: Array[Button] = _buttons(panel, "Establish Outpost")
	_check(not fleet_colonize.is_empty() or not fleet_outpost.is_empty(), "Fleet panel offers a Colonize action")

	system_view.call("refresh", state, 2, {1: true, 2: true}, true, false)
	_check(_texts(system_view).contains("Colony"), "System view shows settlement badge")

	log_panel.call("refresh", state, false)
	var entries: Array = log_panel.call("get_displayed_entries")
	var log_text: String = ""
	for entry: Variant in entries:
		log_text += str(entry) + "\n"
	for kind: String in ["PlanetColonized", "BuildingPausedChanged", "BuildingDemolished"]:
		var found: bool = false
		for entry: Variant in entries:
			if str(entry).contains("] " + kind + ":") and not str(entry).contains("{"):
				found = true
		_check(found, "Event log formats %s readably: %s" % [kind, log_text])
	for node: Control in [planet_view, panel, log_panel, system_view]:
		root.remove_child(node)
		node.free()


func _surface(p: Planet) -> bool:
	return p.planet_type in ["terran", "rocky", "icy"]


func _fly(e: SimulationEngine, fleet_id: int, destination: int) -> void:
	e.enqueue_move_fleet(e.state.tick, fleet_id, destination)
	for _i: int in 400:
		e.step()
		var f: Fleet = e.state.fleets.get(fleet_id) as Fleet
		if f == null or (not f.in_transit and f.system_id == destination):
			return


func _test_multi_seed() -> void:
	var started: int = Time.get_ticks_msec()
	var completed: int = 0
	for s: int in range(1, 6):
		var state: WorldState = NewGameSetup.create_default_game(s, 30)
		var home: Planet = _home(state)
		var tag: String = "Seed %d: " % s
		var target_system: int = _neighbor_with_planets(state, true)
		var e: SimulationEngine = SimulationEngine.new(state)
		_fly(e, 1, target_system)
		_check(state.get_system_knowledge(target_system) == "explored", tag + "scout explores neighbor")
		e.enqueue_survey_system(state.tick, 1)
		for _i: int in 6:
			e.step()
		_check(state.get_system_knowledge(target_system) == "surveyed", tag + "scout surveys neighbor")
		var target: Planet = null
		for pid: int in (state.systems[target_system] as StarSystem).planet_ids:
			var p: Planet = state.planets[pid]
			if _surface(p) and p.owner_id == 0:
				target = p
				break
		if target == null:
			_check(false, tag + "neighbor has no surface planet")
			continue
		var colony_fleet: Fleet = _fleet(state, 20, state.home_system_id, ["TEST-colony"])
		_fly(e, 20, target_system)
		var events: Array[SimEvent] = _colonize(e, 20, target.id, "colony")
		_check(_events(events, "PlanetColonized").size() == 1 and target.owner_id == 1, tag + "colony ship colonizes surveyed planet")
		_check(not state.fleets.has(20) or colony_fleet.ship_ids.is_empty(), tag + "colony ship consumed")

		var hauler: Fleet = _fleet(state, 21, state.home_system_id, ["TEST-hauler"])
		hauler.auto_haul = true
		e.refresh_hauler_tracking(21)
		home.stockpile["titanium"] = 200
		home.stock_targets["titanium"] = 0
		home.stock_keep["titanium"] = 20
		home.stockpile["fuel"] = 300
		target.stock_targets["titanium"] = 80
		target.stock_priorities["titanium"] = 2
		var delivered: bool = false
		for _i: int in 400:
			e.step()
			for ev: SimEvent in _events(state.event_log, "HaulDelivered"):
				if int(ev.data.get("planet_id", -1)) == target.id and int(ev.data.get("fleet_id", -1)) == 21 and str(ev.data.get("resource_id", "")) == "titanium":
					delivered = true
			if delivered:
				break
		_check(delivered, tag + "hauler autonomously supplies the new colony, stock %d" % target.get_stockpile("titanium"))
		_check(_events(state.event_log, "OrderRejected").is_empty(), tag + "no rejected orders")
		if delivered:
			completed += 1
	print("Expansion multi-seed: %d/5 seeds colonized and supplied in %d ms" % [completed, Time.get_ticks_msec() - started])


func _test_scale() -> void:
	var state: WorldState = NewGameSetup.create_default_game(7, 2000)
	_check(state.systems.size() == 2000, "Scale fixture must contain 2,000 systems")
	var home: Planet = _home(state)
	_check(home != null and home.planet_type == "terran", "Scale homeworld is terran")
	var engine: SimulationEngine = SimulationEngine.new(state)
	var started: int = Time.get_ticks_msec()
	for _i: int in 500:
		engine.step()
	var elapsed: int = Time.get_ticks_msec() - started
	print("Expansion scale: 2,000 systems, 500 ticks: %d ms (budget 5000 ms)" % elapsed)
	_check(elapsed <= 5000, "Expansion scale check exceeded time budget")
	var terran_count: int = 0
	for key: Variant in state.planets:
		var p: Planet = state.planets[key]
		if p.planet_type == "terran":
			terran_count += 1
			_check(p.planetary_slots == p.size + 3 or p.custom_planetary_slots, "Terran planet %d has size + 3 planetary slots" % p.id)
	_check(terran_count > 1, "Terran planets are scattered across the galaxy")
