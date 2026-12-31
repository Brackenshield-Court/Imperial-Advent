class_name HistoryRecorder
extends RefCounted
## UI-only history for charts. Never saved and never part of simulation state.
## Samples every SAMPLE_INTERVAL ticks into a ring buffer of MAX_SAMPLES.

const SAMPLE_INTERVAL: int = 6
const MAX_SAMPLES: int = 200

var samples: Array[Dictionary] = []
var _engine: SimulationEngine = null


## Binds the running engine so shortage sampling reuses its cached routes and owned planets.
func bind_engine(engine: SimulationEngine) -> void:
	_engine = engine


func clear() -> void:
	samples.clear()


## Records a sample when the current tick is a positive multiple of the interval.
func sample(state: WorldState, reveal_all: bool) -> void:
	if state == null or state.tick <= 0 or state.tick % SAMPLE_INTERVAL != 0:
		return
	if not samples.is_empty() and int((samples[-1] as Dictionary).get("tick", -1)) == state.tick:
		return
	samples.append(capture(state, reveal_all))
	while samples.size() > MAX_SAMPLES:
		samples.pop_front()


static func _visible(state: WorldState, system_id: int, reveal_all: bool) -> bool:
	return reveal_all or state.get_system_knowledge(system_id) != ExplorationSystem.KNOWLEDGE_UNKNOWN


func capture(state: WorldState, reveal_all: bool) -> Dictionary:
	var stock: Dictionary = {}
	var by_planet: Dictionary = {}
	var energy_produced: int = 0
	var energy_consumed: int = 0
	var colonies: int = 0
	var outposts: int = 0
	var planet_ids: Array = state.planets.keys()
	planet_ids.sort()
	for key: Variant in planet_ids:
		var planet: Planet = state.planets[key] as Planet
		if planet.owner_id != 1 or not _visible(state, planet.system_id, reveal_all):
			continue
		if planet.settlement_type == "outpost":
			outposts += 1
		else:
			colonies += 1
		energy_produced += planet.energy_produced
		energy_consumed += planet.energy_consumed
		var local: Dictionary = {}
		for res: Variant in planet.stockpile.keys():
			var amount: int = int(planet.stockpile[res])
			local[str(res)] = amount
			stock[str(res)] = int(stock.get(str(res), 0)) + amount
		by_planet[planet.id] = local

	var fleets: int = 0
	var haulers: int = 0
	for key: Variant in state.fleets.keys():
		var fleet: Fleet = state.fleets[key] as Fleet
		if fleet.ship_ids.is_empty():
			continue
		if not fleet.in_transit and not _visible(state, fleet.system_id, reveal_all):
			continue
		fleets += 1
		if fleet.auto_haul:
			haulers += 1

	var shortages: int = 0
	var owned: Dictionary = {}
	var hauler_ids: Dictionary = {}
	var finder: Callable = func(a: int, b: int) -> Array[Dictionary]: return Pathfinder.find_route(state, a, b)
	if _engine != null and _engine.state == state:
		owned = _engine.get("_owned_planet_ids") as Dictionary
		hauler_ids = _engine.get("_auto_hauler_fleet_ids") as Dictionary
		finder = Callable(_engine, "find_route")
	else:
		for key: Variant in planet_ids:
			if (state.planets[key] as Planet).owner_id == 1:
				owned[int(key)] = true
		for key: Variant in state.fleets.keys():
			if (state.fleets[key] as Fleet).auto_haul:
				hauler_ids[int(key)] = true
	var board: Dictionary = HaulingSystem.new().build_status_board(state, finder, owned, hauler_ids)
	for row: Variant in board.get("shortages", []):
		if row is Dictionary:
			var planet_id: int = int((row as Dictionary).get("planet_id", -1))
			if state.planets.has(planet_id) and _visible(state, (state.planets[planet_id] as Planet).system_id, reveal_all):
				shortages += 1

	return {
		"tick": state.tick,
		"stock": stock,
		"by_planet": by_planet,
		"energy_produced": energy_produced,
		"energy_consumed": energy_consumed,
		"colonies": colonies,
		"outposts": outposts,
		"fleets": fleets,
		"haulers": haulers,
		"shortages": shortages,
	}


## Stock of one resource on one planet at the sample nearest to ticks_ago before the latest.
func planet_stock_ago(planet_id: int, resource_id: String, ticks_ago: int) -> int:
	if samples.is_empty():
		return -1
	var latest: int = int((samples[-1] as Dictionary).get("tick", 0))
	var target: int = latest - ticks_ago
	var best: Dictionary = {}
	var best_gap: int = 1 << 30
	for s: Dictionary in samples:
		var gap: int = absi(int(s.get("tick", 0)) - target)
		if gap < best_gap:
			best_gap = gap
			best = s
	var by_planet: Dictionary = best.get("by_planet", {})
	if not by_planet.has(planet_id):
		return -1
	return int((by_planet[planet_id] as Dictionary).get(resource_id, 0))


func planet_series(planet_id: int, resource_id: String) -> Array[int]:
	var out: Array[int] = []
	for s: Dictionary in samples:
		var by_planet: Dictionary = s.get("by_planet", {})
		out.append(int((by_planet.get(planet_id, {}) as Dictionary).get(resource_id, 0)))
	return out
