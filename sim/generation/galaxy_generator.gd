class_name GalaxyGenerator
extends RefCounted

const NAME_PREFIXES: Array[String] = [
	"Al", "An", "Ar", "Bel", "Cal", "Cor", "Cy", "Del", "Den", "El",
	"Er", "Gal", "Hel", "Hyp", "Kas", "Kel", "Lyr", "Mar", "Mer", "Nar",
	"Or", "Pol", "Pro", "Rig", "Sol", "Tau", "Tel", "Val", "Veg", "Zan",
]

const NAME_MIDDLES: Array[String] = [
	"a", "ae", "al", "an", "ar", "e", "el", "en", "er", "i",
	"il", "in", "o", "or", "u", "ul", "un", "y",
]

const NAME_SUFFIXES: Array[String] = [
	"a", "ar", "ax", "en", "er", "ia", "ion", "is", "on", "or",
	"os", "ra", "ris", "th", "um", "un", "us", "va", "ys", "zu",
]

const ROMAN_NUMERALS: Array[String] = [
	"", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X",
]

const CANDIDATE_NEIGHBORS: int = 12


static func generate(state: WorldState, system_count: int = 30) -> void:
	if system_count <= 0:
		return

	var config: Dictionary = ContentLoader.load_galaxy_config()
	var resources: Array[Dictionary] = ContentLoader.load_resources()
	if config.is_empty() or resources.is_empty():
		push_error("GalaxyGenerator: aborting generation due to missing or invalid content data")
		return

	# Sort resources by id so RNG consumption and deposit insertion order are deterministic.
	var resources_by_id: Dictionary = {}
	var resource_ids: Array[String] = []
	for res: Dictionary in resources:
		var res_id: String = str(res["id"])
		resources_by_id[res_id] = res
		resource_ids.append(res_id)
	resource_ids.sort()

	state.systems.clear()
	state.lanes.clear()
	state.planets.clear()
	state.home_system_id = 0

	var min_dist: float = float(config["min_system_distance"])
	var density_scale: float = float(config["map_density_scale"])
	var side: float = maxf(min_dist * 4.0, sqrt(float(system_count)) * min_dist * density_scale)
	var half_side: float = side * 0.5
	var cell_size: float = maxf(1.0, min_dist)

	var spatial_grid: Dictionary = {}
	var positions: Dictionary = {}
	var used_names: Dictionary = {}

	# 1. Place systems with spread-out 2D coordinates and unique names.
	for sys_id: int in range(1, system_count + 1):
		var pos: Vector2 = _place_system(state.rng, half_side, min_dist, cell_size, spatial_grid, positions)
		positions[sys_id] = pos
		var cell: Vector2i = _cell_for(pos, cell_size)
		if not spatial_grid.has(cell):
			var bucket: Array[int] = []
			spatial_grid[cell] = bucket
		(spatial_grid[cell] as Array[int]).append(sys_id)

		var sys_name: String = _unique_system_name(state.rng, used_names)
		used_names[sys_name] = true
		state.systems[sys_id] = StarSystem.new(sys_id, sys_name, pos)

	# 2. Build connected hyperlane graph with degree <= max_lanes_per_system.
	var max_lanes: int = int(config["max_lanes_per_system"])
	var distance_per_tick: int = int(config["distance_per_tick"])
	var extra_lane_chance: float = float(config["extra_lane_chance"])
	_generate_lanes(state, system_count, cell_size, spatial_grid, positions, max_lanes, distance_per_tick, extra_lane_chance)

	# 3. Populate planets and roll resource deposits.
	var min_planets: int = int(config["min_planets_per_system"])
	var max_planets: int = int(config["max_planets_per_system"])
	var planet_types: Array[String] = config["planet_types"]
	var next_planet_id: int = 1

	for sys_id: int in range(1, system_count + 1):
		var system: StarSystem = state.systems[sys_id]
		var planet_count: int = state.rng.randi_range(min_planets, max_planets)
		for orbit: int in range(1, planet_count + 1):
			var p_type: String = planet_types[state.rng.randi_range(0, planet_types.size() - 1)]
			var p_size: int = state.rng.randi_range(1, 5)
			var deposits: Dictionary = _roll_deposits(state.rng, p_type, resource_ids, resources_by_id)
			var p_name: String = "%s %s" % [system.name, _roman_numeral(orbit)]
			var planet: Planet = Planet.new(next_planet_id, p_name, sys_id, orbit, p_type, p_size, deposits)
			state.planets[next_planet_id] = planet
			system.planet_ids.append(next_planet_id)
			next_planet_id += 1

	# 4. Select home system and enforce starting resource guarantees.
	state.home_system_id = state.rng.randi_range(1, system_count)
	var home_richness_max: int = int(config["home_guaranteed_richness_max"])
	var jump_limit: int = int(config["home_resource_jump_limit"])
	_ensure_home_resources(
		state,
		state.home_system_id,
		resource_ids,
		resources_by_id,
		max_planets,
		home_richness_max,
		jump_limit,
		next_planet_id
	)


static func _cell_for(pos: Vector2, cell_size: float) -> Vector2i:
	return Vector2i(floori(pos.x / cell_size), floori(pos.y / cell_size))


static func _place_system(
	rng: RandomNumberGenerator,
	half_side: float,
	min_dist: float,
	cell_size: float,
	spatial_grid: Dictionary,
	positions: Dictionary
) -> Vector2:
	var min_dist_sq: float = min_dist * min_dist
	var best_pos: Vector2 = Vector2.ZERO
	var best_nearest_sq: float = -1.0

	for _attempt: int in range(40):
		var candidate: Vector2 = Vector2(
			rng.randf_range(-half_side, half_side),
			rng.randf_range(-half_side, half_side)
		)
		var cell: Vector2i = _cell_for(candidate, cell_size)
		var nearest_sq: float = INF
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				var neighbor_cell: Vector2i = Vector2i(cell.x + dx, cell.y + dy)
				if not spatial_grid.has(neighbor_cell):
					continue
				for other_id: int in (spatial_grid[neighbor_cell] as Array[int]):
					var d_sq: float = candidate.distance_squared_to(positions[other_id] as Vector2)
					if d_sq < nearest_sq:
						nearest_sq = d_sq

		if nearest_sq >= min_dist_sq:
			return candidate
		if nearest_sq > best_nearest_sq:
			best_nearest_sq = nearest_sq
			best_pos = candidate

	return best_pos


static func _unique_system_name(rng: RandomNumberGenerator, used_names: Dictionary) -> String:
	for _attempt: int in range(64):
		var base: String = (
			NAME_PREFIXES[rng.randi_range(0, NAME_PREFIXES.size() - 1)]
			+ NAME_MIDDLES[rng.randi_range(0, NAME_MIDDLES.size() - 1)]
			+ NAME_SUFFIXES[rng.randi_range(0, NAME_SUFFIXES.size() - 1)]
		)
		if not used_names.has(base):
			return base

	var prefix: String = NAME_PREFIXES[rng.randi_range(0, NAME_PREFIXES.size() - 1)]
	var suffix: int = 100
	while used_names.has("%s-%d" % [prefix, suffix]):
		suffix += 1
	return "%s-%d" % [prefix, suffix]


static func _roman_numeral(value: int) -> String:
	if value >= 1 and value < ROMAN_NUMERALS.size():
		return ROMAN_NUMERALS[value]
	return str(value)


static func _edge_key(a: int, b: int, stride: int) -> int:
	return mini(a, b) * stride + maxi(a, b)


static func _uf_find(parent: PackedInt32Array, x: int) -> int:
	var root: int = x
	while parent[root] != root:
		root = parent[root]
	var cur: int = x
	while parent[cur] != root:
		var next_node: int = parent[cur]
		parent[cur] = root
		cur = next_node
	return root


static func _uf_union(parent: PackedInt32Array, rank: PackedInt32Array, a: int, b: int) -> bool:
	var ra: int = _uf_find(parent, a)
	var rb: int = _uf_find(parent, b)
	if ra == rb:
		return false
	if rank[ra] < rank[rb]:
		parent[ra] = rb
	elif rank[ra] > rank[rb]:
		parent[rb] = ra
	else:
		parent[rb] = ra
		rank[ra] += 1
	return true


static func _generate_lanes(
	state: WorldState,
	system_count: int,
	cell_size: float,
	spatial_grid: Dictionary,
	positions: Dictionary,
	max_lanes: int,
	distance_per_tick: int,
	extra_lane_chance: float
) -> void:
	if system_count <= 1:
		return

	var stride: int = system_count + 1
	var seen_candidates: Dictionary = {}
	var candidates: Array = []

	# Gather local nearest-neighbor candidate edges via expanding spatial grid rings.
	var grid_bounds_min: Vector2i = Vector2i(2147483647, 2147483647)
	var grid_bounds_max: Vector2i = Vector2i(-2147483648, -2147483648)
	for cell_var: Variant in spatial_grid.keys():
		var c: Vector2i = cell_var as Vector2i
		grid_bounds_min.x = mini(grid_bounds_min.x, c.x)
		grid_bounds_min.y = mini(grid_bounds_min.y, c.y)
		grid_bounds_max.x = maxi(grid_bounds_max.x, c.x)
		grid_bounds_max.y = maxi(grid_bounds_max.y, c.y)
	var max_radius: int = maxi(
		grid_bounds_max.x - grid_bounds_min.x,
		grid_bounds_max.y - grid_bounds_min.y
	) + 1

	for sys_id: int in range(1, system_count + 1):
		var pos: Vector2 = positions[sys_id] as Vector2
		var origin: Vector2i = _cell_for(pos, cell_size)
		var local_found: int = 0
		var ring_limit: int = max_radius
		var r: int = 0
		while r <= ring_limit:
			for dy: int in range(-r, r + 1):
				for dx: int in range(-r, r + 1):
					if r > 0 and absi(dx) != r and absi(dy) != r:
						continue
					var ncell: Vector2i = Vector2i(origin.x + dx, origin.y + dy)
					if not spatial_grid.has(ncell):
						continue
					for other_id: int in (spatial_grid[ncell] as Array[int]):
						if other_id == sys_id:
							continue
						local_found += 1
						var a: int = mini(sys_id, other_id)
						var b: int = maxi(sys_id, other_id)
						var ekey: int = a * stride + b
						if seen_candidates.has(ekey):
							continue
						seen_candidates[ekey] = true
						var d_sq: float = pos.distance_squared_to(positions[other_id] as Vector2)
						candidates.append([d_sq, a, b])
			if local_found >= CANDIDATE_NEIGHBORS and ring_limit == max_radius:
				# Check one extra ring to avoid missing closer diagonal neighbors.
				ring_limit = r + 1
			r += 1

	candidates.sort_custom(func(left: Array, right: Array) -> bool:
		var ld: float = float(left[0])
		var rd: float = float(right[0])
		if ld != rd:
			return ld < rd
		var la: int = int(left[1])
		var ra: int = int(right[1])
		if la != ra:
			return la < ra
		return int(left[2]) < int(right[2])
	)

	var parent: PackedInt32Array = PackedInt32Array()
	var rank: PackedInt32Array = PackedInt32Array()
	var degree: PackedInt32Array = PackedInt32Array()
	parent.resize(system_count + 1)
	rank.resize(system_count + 1)
	degree.resize(system_count + 1)
	for i: int in range(system_count + 1):
		parent[i] = i
		rank[i] = 0
		degree[i] = 0

	var added_edges: Dictionary = {}
	var next_lane_id: int = 1
	var components: int = system_count

	# Phase 1: Degree-bounded Kruskal spanning forest over local candidate edges.
	for edge_var: Variant in candidates:
		if components <= 1:
			break
		var edge: Array = edge_var as Array
		var a: int = int(edge[1])
		var b: int = int(edge[2])
		if degree[a] >= max_lanes or degree[b] >= max_lanes:
			continue
		if _uf_find(parent, a) == _uf_find(parent, b):
			continue
		_uf_union(parent, rank, a, b)
		next_lane_id = _add_lane(state, next_lane_id, a, b, positions, distance_per_tick, degree, added_edges, stride)
		components -= 1

	# Connectivity fallback: bridge any remaining disconnected components using nodes with free slots.
	while components > 1:
		var comp_members: Dictionary = {}
		for sys_id: int in range(1, system_count + 1):
			if degree[sys_id] >= max_lanes:
				continue
			var root: int = _uf_find(parent, sys_id)
			if not comp_members.has(root):
				var list: Array[int] = []
				comp_members[root] = list
			(comp_members[root] as Array[int]).append(sys_id)

		var roots: Array = comp_members.keys()
		roots.sort()
		if roots.size() < 2:
			push_error("GalaxyGenerator: unable to connect all components within max_lanes=%d" % max_lanes)
			break

		# Pick the smallest component and connect it to the closest free-slot node in another component.
		var smallest_root: int = int(roots[0])
		var smallest_size: int = (comp_members[smallest_root] as Array[int]).size()
		for root_var: Variant in roots:
			var r_id: int = int(root_var)
			var sz: int = (comp_members[r_id] as Array[int]).size()
			if sz < smallest_size:
				smallest_size = sz
				smallest_root = r_id

		var best_a: int = 0
		var best_b: int = 0
		var best_d_sq: float = INF
		for a: int in (comp_members[smallest_root] as Array[int]):
			var pos_a: Vector2 = positions[a] as Vector2
			for b: int in range(1, system_count + 1):
				if degree[b] >= max_lanes or _uf_find(parent, b) == smallest_root:
					continue
				var d_sq: float = pos_a.distance_squared_to(positions[b] as Vector2)
				if d_sq < best_d_sq:
					best_d_sq = d_sq
					best_a = a
					best_b = b

		if best_a == 0 or best_b == 0:
			push_error("GalaxyGenerator: connectivity bridge search failed")
			break

		_uf_union(parent, rank, best_a, best_b)
		next_lane_id = _add_lane(state, next_lane_id, best_a, best_b, positions, distance_per_tick, degree, added_edges, stride)
		components -= 1

	# Phase 2: Optional extra chords for loops and alternative routes.
	for edge_var: Variant in candidates:
		var edge: Array = edge_var as Array
		var a: int = int(edge[1])
		var b: int = int(edge[2])
		if degree[a] >= max_lanes or degree[b] >= max_lanes:
			continue
		var ekey: int = _edge_key(a, b, stride)
		if added_edges.has(ekey):
			continue
		if state.rng.randf() < extra_lane_chance:
			next_lane_id = _add_lane(state, next_lane_id, a, b, positions, distance_per_tick, degree, added_edges, stride)


static func _add_lane(
	state: WorldState,
	lane_id: int,
	a: int,
	b: int,
	positions: Dictionary,
	distance_per_tick: int,
	degree: PackedInt32Array,
	added_edges: Dictionary,
	stride: int
) -> int:
	var pos_a: Vector2 = positions[a] as Vector2
	var pos_b: Vector2 = positions[b] as Vector2
	var dist: int = maxi(1, roundi(pos_a.distance_to(pos_b)))
	var travel_ticks: int = maxi(1, ceili(float(dist) / float(distance_per_tick)))
	var lane: Lane = Lane.new(lane_id, a, b, travel_ticks, dist)
	state.lanes[lane_id] = lane
	(state.systems[a] as StarSystem).lane_ids.append(lane_id)
	(state.systems[b] as StarSystem).lane_ids.append(lane_id)
	degree[a] += 1
	degree[b] += 1
	added_edges[_edge_key(a, b, stride)] = true
	return lane_id + 1


static func _roll_deposits(
	rng: RandomNumberGenerator,
	planet_type: String,
	resource_ids: Array[String],
	resources_by_id: Dictionary
) -> Dictionary:
	var deposits: Dictionary = {}
	for res_id: String in resource_ids:
		var res: Dictionary = resources_by_id[res_id] as Dictionary
		var allowed_types: Array[String] = res["planet_types"]
		if not (planet_type in allowed_types):
			continue
		var weight: int = int(res["abundance_weight"])
		if rng.randf() < float(weight) / 10.0:
			deposits[res_id] = rng.randi_range(1, 5)
	return deposits


static func _ensure_home_resources(
	state: WorldState,
	home_id: int,
	resource_ids: Array[String],
	resources_by_id: Dictionary,
	max_planets: int,
	home_richness_max: int,
	_jump_limit: int,
	next_planet_id: int
) -> void:
	var home: StarSystem = state.systems[home_id]

	# Cap natural deposits in the home system to minor amounts so expansion stays necessary.
	var present: Dictionary = {}
	for planet_id: int in home.planet_ids:
		var planet: Planet = state.planets[planet_id]
		var dep_keys: Array = planet.deposits.keys()
		dep_keys.sort()
		for res_id_var: Variant in dep_keys:
			var res_id: String = str(res_id_var)
			planet.deposits[res_id] = mini(int(planet.deposits[res_id]), home_richness_max)
			present[res_id] = true

	# Guarantee minor deposits of every resource in the home system while obeying planet_type rules.
	var planet_cursor: int = next_planet_id
	for res_id: String in resource_ids:
		if present.has(res_id):
			continue
		var res: Dictionary = resources_by_id[res_id] as Dictionary
		var allowed_types: Array[String] = res["planet_types"]
		var minor_richness: int = 1 if int(res["abundance_weight"]) <= 3 else state.rng.randi_range(1, home_richness_max)

		var target_planet: Planet = null
		for planet_id: int in home.planet_ids:
			var candidate: Planet = state.planets[planet_id]
			if candidate.planet_type in allowed_types:
				target_planet = candidate
				break

		if target_planet == null and home.planet_ids.size() < max_planets:
			var next_orbit: int = home.planet_ids.size() + 1
			var new_type: String = allowed_types[0]
			var new_size: int = state.rng.randi_range(1, 5)
			var new_name: String = "%s %s" % [home.name, _roman_numeral(next_orbit)]
			target_planet = Planet.new(planet_cursor, new_name, home_id, next_orbit, new_type, new_size, {})
			state.planets[planet_cursor] = target_planet
			home.planet_ids.append(planet_cursor)
			planet_cursor += 1
		elif target_planet == null:
			# Home is already at max_planets; convert a planet that has no unique required resource.
			var new_type: String = allowed_types[0]
			var counts: Dictionary = {}
			for pid: int in home.planet_ids:
				var p: Planet = state.planets[pid]
				for existing_res_var: Variant in p.deposits.keys():
					var er: String = str(existing_res_var)
					counts[er] = int(counts.get(er, 0)) + 1
			for pid: int in home.planet_ids:
				var candidate: Planet = state.planets[pid]
				var can_convert: bool = true
				for existing_res_var: Variant in candidate.deposits.keys():
					var er: String = str(existing_res_var)
					var er_allowed: Array[String] = (resources_by_id[er] as Dictionary)["planet_types"]
					if not (new_type in er_allowed) and int(counts.get(er, 0)) <= 1:
						can_convert = false
						break
				if can_convert:
					candidate.planet_type = new_type
					var kept: Dictionary = {}
					var old_keys: Array = candidate.deposits.keys()
					old_keys.sort()
					for existing_res_var: Variant in old_keys:
						var er: String = str(existing_res_var)
						var er_allowed: Array[String] = (resources_by_id[er] as Dictionary)["planet_types"]
						if new_type in er_allowed:
							kept[er] = int(candidate.deposits[er])
					candidate.deposits = kept
					target_planet = candidate
					break

		if target_planet != null:
			target_planet.deposits[res_id] = minor_richness
			present[res_id] = true
