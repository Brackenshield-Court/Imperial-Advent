extends SceneTree
## Slice 2 acceptance tests. Expected to FAIL until Slice 2 is built.
## Reads only to_dict() output, so it does not depend on internal field types.

const GENERATOR: String = "res://sim/generation/galaxy_generator.gd"
const SYSTEM_COUNT: int = 30
const SEEDS: int = 100
const MAX_LANES: int = 5
const HOME_RICHNESS_MAX: int = 2
const PLANET_TYPES: Dictionary = {
	"titanium_ore": ["rocky", "asteroid_belt", "terran"],
	"tungsten_ore": ["rocky", "asteroid_belt", "terran"],
	"uranium_ore": ["rocky", "icy", "terran"],
	"volatiles": ["gas_giant", "icy", "terran"],
}

var failures: Array[String] = []
var generator: GDScript
var totals: Dictionary = {}


func _init() -> void:
	if not ResourceLoader.exists(GENERATOR):
		_finish(["%s not found (expected until Slice 2 is built)" % GENERATOR])
		return
	generator = load(GENERATOR)

	for s: int in range(1, SEEDS + 1):
		_check_galaxy(s, _generate(s))
		if failures.size() > 20:
			break
	_check_determinism()
	_check(
		totals.get("titanium_ore", 0) > totals.get("tungsten_ore", 0)
		and totals.get("tungsten_ore", 0) > totals.get("uranium_ore", 0),
		"Abundance should be titanium > tungsten > uranium, got %s" % str(totals)
	)
	print("Deposit totals over all seeds: %s" % str(totals))
	_finish(failures)


func _finish(found: Array) -> void:
	for f: String in found:
		printerr("FAILURE: %s" % f)
	print("PASS" if found.is_empty() else "FAIL")
	quit(0 if found.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _generate(p_seed: int) -> Dictionary:
	var state: WorldState = WorldState.new(p_seed)
	generator.call("generate", state, SYSTEM_COUNT)
	return state.to_dict()


func _galaxy_only(world: Dictionary) -> String:
	return JSON.stringify([world["systems"], world["lanes"], world["planets"], world.get("home_system_id")])


func _check_determinism() -> void:
	# Re-seeding the GLOBAL RNG must not affect the result.
	seed(1)
	var first: String = _galaxy_only(_generate(4242))
	seed(2)
	var second: String = _galaxy_only(_generate(4242))
	_check(first == second, "Same seed gave different galaxies (global RNG in use?)")
	_check(first != _galaxy_only(_generate(9999)), "Different seeds gave the same galaxy")


func _check_galaxy(s: int, world: Dictionary) -> void:
	var tag: String = "seed %d: " % s
	var systems: Dictionary = world["systems"]
	var lanes: Dictionary = world["lanes"]
	var planets: Dictionary = world["planets"]
	_check(systems.size() == SYSTEM_COUNT, tag + "wrong system count %d" % systems.size())

	var neighbors: Dictionary = {}
	var names: Dictionary = {}
	for key: String in systems:
		neighbors[int(key)] = []
		var system: Dictionary = systems[key]
		_check(int(system["id"]) == int(key), tag + "system id does not match its key")
		_check(not names.has(system["name"]), tag + "duplicate system name %s" % system["name"])
		names[system["name"]] = true
		_check(not system.has("explored"), tag + "systems must not carry an explored flag")
		_check(not (system["planet_ids"] as Array).is_empty(), tag + "system %s has no planets" % key)

	var pairs: Dictionary = {}
	var timing: Array = []
	for key: String in lanes:
		var lane: Dictionary = lanes[key]
		var a: int = int(lane["system_a_id"])
		var b: int = int(lane["system_b_id"])
		if a == b or not neighbors.has(a) or not neighbors.has(b):
			_check(false, tag + "lane %s has bad endpoints" % key)
			continue
		var pair: String = "%d-%d" % [mini(a, b), maxi(a, b)]
		_check(not pairs.has(pair), tag + "duplicate lane " + pair)
		pairs[pair] = true
		neighbors[a].append(b)
		neighbors[b].append(a)
		for end: int in [a, b]:
			_check(_has_id(systems[str(end)]["lane_ids"], int(key)), tag + "system %d does not list lane %s" % [end, key])
		var pa: Dictionary = systems[str(a)]["position"]
		var pb: Dictionary = systems[str(b)]["position"]
		var expected: int = maxi(1, roundi(Vector2(pa["x"], pa["y"]).distance_to(Vector2(pb["x"], pb["y"]))))
		_check(int(lane.get("distance", -1)) == expected, tag + "lane %s distance should be %d" % [key, expected])
		_check(int(lane["travel_ticks"]) >= 1, tag + "lane %s travel_ticks below 1" % key)
		timing.append([int(lane.get("distance", -1)), int(lane["travel_ticks"])])

	timing.sort()
	for i: int in range(1, timing.size()):
		_check(timing[i][1] >= timing[i - 1][1], tag + "a longer lane takes fewer ticks")

	for id: int in neighbors:
		var degree: int = (neighbors[id] as Array).size()
		_check(degree <= MAX_LANES, tag + "system %d has %d lanes" % [id, degree])
		_check((systems[str(id)]["lane_ids"] as Array).size() == degree, tag + "system %d lists stale lanes" % id)

	var listed: int = 0
	for key: String in systems:
		listed += (systems[key]["planet_ids"] as Array).size()
	_check(listed == planets.size(), tag + "planet_ids and planet registry disagree")

	var orbits: Dictionary = {}
	for key: String in planets:
		var planet: Dictionary = planets[key]
		var sid: String = str(int(planet["system_id"]))
		_check(systems.has(sid) and _has_id(systems[sid]["planet_ids"], int(key)), tag + "planet %s is not linked to its system" % key)
		var orbit: String = "%s:%d" % [sid, int(planet["orbit_index"])]
		_check(not orbits.has(orbit), tag + "two planets share orbit " + orbit)
		orbits[orbit] = true
		var size: int = int(planet.get("size", 0))
		_check(size >= 1 and size <= 5, tag + "planet %s size %d" % [key, size])
		var type: String = str(planet.get("planet_type", ""))
		_check(type in ["terran", "rocky", "gas_giant", "icy", "asteroid_belt"], tag + "planet %s type '%s'" % [key, type])
		var deposits: Dictionary = planet.get("deposits", {})
		for resource_id: String in deposits:
			totals[resource_id] = int(totals.get(resource_id, 0)) + 1
			_check(PLANET_TYPES.has(resource_id), tag + "unknown resource " + resource_id)
			_check(type in PLANET_TYPES.get(resource_id, []), tag + "%s on a %s planet" % [resource_id, type])
			var richness: int = int(deposits[resource_id])
			_check(richness >= 1 and richness <= 5, tag + "richness %d out of range" % richness)

	var home: int = int(world.get("home_system_id", 0))
	if not neighbors.has(home):
		_check(false, tag + "home_system_id %d is not a system" % home)
		return

	var jumps: Dictionary = {home: 0}
	var queue: Array[int] = [home]
	while not queue.is_empty():
		var current: int = queue.pop_front()
		for next: int in neighbors[current]:
			if not jumps.has(next):
				jumps[next] = int(jumps[current]) + 1
				queue.append(next)
	_check(jumps.size() == systems.size(), tag + "galaxy is not fully connected")

	var home_resources: Dictionary = {}
	for key: String in planets:
		var planet: Dictionary = planets[key]
		if int(planet["system_id"]) != home:
			continue
		var deposits: Dictionary = planet.get("deposits", {})
		for resource_id: String in deposits:
			home_resources[resource_id] = true
			var richness: int = int(deposits[resource_id])
			_check(
				richness <= HOME_RICHNESS_MAX,
				tag + "home planet %s deposit %s richness %d exceeds max %d" % [key, resource_id, richness, HOME_RICHNESS_MAX]
			)
	for resource_id: String in ["titanium_ore", "tungsten_ore", "uranium_ore", "volatiles"]:
		_check(home_resources.has(resource_id), tag + "home system lacks " + resource_id)


func _has_id(ids: Array, wanted: int) -> bool:
	for id: Variant in ids:
		if int(id) == wanted:
			return true
	return false
