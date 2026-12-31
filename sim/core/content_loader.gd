class_name ContentLoader
extends RefCounted

const RESOURCES_PATH: String = "res://content/resources.json"
const BUILDINGS_PATH: String = "res://content/buildings.json"
const RECIPES_PATH: String = "res://content/recipes.json"
const GALAXY_PATH: String = "res://content/galaxy.json"
const SHIP_CLASSES_PATH: String = "res://content/ship_classes.json"


static func load_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("ContentLoader: missing content file '%s'" % path)
		return {}

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ContentLoader: failed to open '%s' (error %d)" % [path, FileAccess.get_open_error()])
		return {}

	var raw_text: String = file.get_as_text()
	file.close()

	var parser: JSON = JSON.new()
	var parse_err: Error = parser.parse(raw_text)
	if parse_err != OK:
		push_error(
			"ContentLoader: invalid JSON in '%s' at line %d: %s"
			% [path, parser.get_error_line(), parser.get_error_message()]
		)
		return {}

	if not (parser.data is Dictionary):
		push_error("ContentLoader: expected top-level JSON object in '%s'" % path)
		return {}

	return parser.data as Dictionary


static func load_resources(path: String = RESOURCES_PATH) -> Array[Dictionary]:
	var root: Dictionary = load_json_dict(path)
	if root.is_empty():
		return []

	if not root.has("resources") or not (root["resources"] is Array):
		push_error("ContentLoader: '%s' must contain a 'resources' array" % path)
		return []

	var result: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	for entry_var: Variant in (root["resources"] as Array):
		if not (entry_var is Dictionary):
			push_error("ContentLoader: '%s' contains a non-object resource entry" % path)
			return []
		var entry: Dictionary = entry_var as Dictionary
		for req_key: String in ["id", "name", "abundance_weight", "planet_types", "unlocked_by"]:
			if not entry.has(req_key):
				push_error("ContentLoader: '%s' resource entry missing required key '%s'" % [path, req_key])
				return []
		var res_id: String = str(entry["id"])
		if res_id.is_empty() or seen_ids.has(res_id):
			push_error("ContentLoader: '%s' has empty or duplicate resource id '%s'" % [path, res_id])
			return []
		if not (entry["planet_types"] is Array):
			push_error("ContentLoader: '%s' resource '%s' planet_types must be an array" % [path, res_id])
			return []
		var planet_types: Array[String] = []
		for pt_var: Variant in (entry["planet_types"] as Array):
			planet_types.append(str(pt_var))
		seen_ids[res_id] = true
		result.append({
			"id": res_id,
			"name": str(entry["name"]),
			"abundance_weight": int(entry["abundance_weight"]),
			"planet_types": planet_types,
			"unlocked_by": str(entry["unlocked_by"]),
		})

	return result


static func load_all_resources(path: String = RESOURCES_PATH) -> Array[Dictionary]:
	var result: Array[Dictionary] = load_resources(path)
	if result.is_empty():
		return []

	var root: Dictionary = load_json_dict(path)
	if not root.has("refined_resources") or not (root["refined_resources"] is Array):
		push_error("ContentLoader: '%s' must contain a 'refined_resources' array" % path)
		return []

	var seen_ids: Dictionary = {}
	for raw: Dictionary in result:
		seen_ids[str(raw["id"])] = true

	for entry_var: Variant in (root["refined_resources"] as Array):
		if not (entry_var is Dictionary):
			push_error("ContentLoader: '%s' contains a non-object refined resource entry" % path)
			return []
		var entry: Dictionary = entry_var as Dictionary
		for req_key: String in ["id", "name", "unlocked_by"]:
			if not entry.has(req_key) or not (entry[req_key] is String):
				push_error("ContentLoader: '%s' refined resource requires string key '%s'" % [path, req_key])
				return []
		var res_id: String = entry["id"]
		if res_id.is_empty() or seen_ids.has(res_id):
			push_error("ContentLoader: '%s' has empty or duplicate resource id '%s'" % [path, res_id])
			return []
		seen_ids[res_id] = true
		result.append({
			"id": res_id,
			"name": str(entry["name"]),
			"unlocked_by": str(entry["unlocked_by"]),
		})
	return result


static func load_buildings(path: String = BUILDINGS_PATH) -> Dictionary:
	var resources: Array[Dictionary] = load_all_resources()
	if resources.is_empty():
		return {}
	var resource_ids: Dictionary = {}
	for resource: Dictionary in resources:
		resource_ids[str(resource["id"])] = true

	var root: Dictionary = load_json_dict(path)
	if root.is_empty():
		return {}
	if not root.has("buildings") or not (root["buildings"] is Array):
		push_error("ContentLoader: '%s' must contain a 'buildings' array" % path)
		return {}

	var result: Dictionary = {}
	for entry_var: Variant in (root["buildings"] as Array):
		if not (entry_var is Dictionary):
			push_error("ContentLoader: '%s' contains a non-object building entry" % path)
			return {}
		var entry: Dictionary = entry_var as Dictionary
		var normalized: Dictionary = {}

		for key: String in ["id", "name", "slot_type", "extracts_resource", "unlocked_by"]:
			if not entry.has(key) or not (entry[key] is String):
				push_error("ContentLoader: '%s' building requires string key '%s'" % [path, key])
				return {}
			normalized[key] = str(entry[key])

		var building_id: String = normalized["id"]
		if building_id.is_empty() or result.has(building_id):
			push_error("ContentLoader: '%s' has empty or duplicate building id '%s'" % [path, building_id])
			return {}
		if str(normalized["name"]).is_empty():
			push_error("ContentLoader: '%s' building '%s' has an empty name" % [path, building_id])
			return {}
		if not (str(normalized["slot_type"]) in ["planetary", "orbital"]):
			push_error("ContentLoader: '%s' building '%s' has invalid slot_type" % [path, building_id])
			return {}
		var extracts: String = normalized["extracts_resource"]
		if not extracts.is_empty() and not resource_ids.has(extracts):
			push_error("ContentLoader: '%s' building '%s' extracts unknown resource '%s'" % [path, building_id, extracts])
			return {}

		if not entry.has("allowed_planet_types") or not (entry["allowed_planet_types"] is Array):
			push_error("ContentLoader: '%s' building '%s' allowed_planet_types must be an array" % [path, building_id])
			return {}
		var allowed: Array[String] = []
		for type_var: Variant in (entry["allowed_planet_types"] as Array):
			if not (type_var is String) or str(type_var).is_empty():
				push_error("ContentLoader: '%s' building '%s' has an invalid planet type" % [path, building_id])
				return {}
			allowed.append(str(type_var))
		if allowed.is_empty():
			push_error("ContentLoader: '%s' building '%s' must allow at least one planet type" % [path, building_id])
			return {}
		normalized["allowed_planet_types"] = allowed

		for key: String in ["base_output_per_tick", "energy_output", "energy_use", "build_ticks"]:
			if not entry.has(key) or not _is_nonnegative_int(entry[key]):
				push_error("ContentLoader: '%s' building '%s' requires non-negative integer '%s'" % [path, building_id, key])
				return {}
			normalized[key] = int(entry[key])

		for key: String in ["upkeep", "build_cost"]:
			if not entry.has(key) or not (entry[key] is Dictionary):
				push_error("ContentLoader: '%s' building '%s' %s must be an object" % [path, building_id, key])
				return {}
			var costs: Dictionary = entry[key]
			var cost_keys: Array = costs.keys()
			cost_keys.sort()
			var normalized_costs: Dictionary = {}
			for cost_key: Variant in cost_keys:
				if not (cost_key is String) or not resource_ids.has(cost_key) or not _is_nonnegative_int(costs[cost_key]):
					push_error("ContentLoader: '%s' building '%s' has invalid %s entry '%s'" % [path, building_id, key, str(cost_key)])
					return {}
				normalized_costs[str(cost_key)] = int(costs[cost_key])
			normalized[key] = normalized_costs

		var default_recipe: Variant = entry.get("default_recipe_id", "")
		if not (default_recipe is String):
			push_error("ContentLoader: '%s' building '%s' default_recipe_id must be a string" % [path, building_id])
			return {}
		normalized["default_recipe_id"] = str(default_recipe)

		result[building_id] = normalized
	return result


static func load_recipes(path: String = RECIPES_PATH) -> Dictionary:
	var resources: Array[Dictionary] = load_all_resources()
	if resources.is_empty():
		return {}
	var resource_ids: Dictionary = {}
	for resource: Dictionary in resources:
		resource_ids[str(resource["id"])] = true
	var buildings: Dictionary = load_buildings()
	if buildings.is_empty():
		return {}

	var root: Dictionary = load_json_dict(path)
	if root.is_empty():
		return {}
	if not root.has("recipes") or not (root["recipes"] is Array):
		push_error("ContentLoader: '%s' must contain a 'recipes' array" % path)
		return {}

	var result: Dictionary = {}
	for entry_var: Variant in (root["recipes"] as Array):
		if not (entry_var is Dictionary):
			push_error("ContentLoader: '%s' contains a non-object recipe entry" % path)
			return {}
		var entry: Dictionary = entry_var as Dictionary
		var normalized: Dictionary = {}
		for key: String in ["id", "name", "building_id", "unlocked_by"]:
			if not entry.has(key) or not (entry[key] is String):
				push_error("ContentLoader: '%s' recipe requires string key '%s'" % [path, key])
				return {}
			var value: String = entry[key]
			if key != "unlocked_by" and value.is_empty():
				push_error("ContentLoader: '%s' recipe has empty '%s'" % [path, key])
				return {}
			normalized[key] = value

		var recipe_id: String = normalized["id"]
		if result.has(recipe_id):
			push_error("ContentLoader: '%s' has duplicate recipe id '%s'" % [path, recipe_id])
			return {}
		var building_id: String = normalized["building_id"]
		if not buildings.has(building_id):
			push_error("ContentLoader: '%s' recipe '%s' uses unknown building '%s'" % [path, recipe_id, building_id])
			return {}
		if not entry.has("ticks") or not _is_nonnegative_int(entry["ticks"]) or int(entry["ticks"]) < 1:
			push_error("ContentLoader: '%s' recipe '%s' requires positive integer 'ticks'" % [path, recipe_id])
			return {}
		normalized["ticks"] = int(entry["ticks"])

		for key: String in ["inputs", "outputs"]:
			if not entry.has(key) or not (entry[key] is Dictionary):
				push_error("ContentLoader: '%s' recipe '%s' %s must be an object" % [path, recipe_id, key])
				return {}
			var amounts: Dictionary = entry[key]
			if key == "outputs" and amounts.is_empty():
				push_error("ContentLoader: '%s' recipe '%s' must have at least one output" % [path, recipe_id])
				return {}
			var amount_keys: Array = amounts.keys()
			for amount_key: Variant in amount_keys:
				if not (amount_key is String) or not resource_ids.has(amount_key):
					push_error("ContentLoader: '%s' recipe '%s' has unknown %s resource '%s'" % [path, recipe_id, key, str(amount_key)])
					return {}
			amount_keys.sort()
			var normalized_amounts: Dictionary = {}
			for amount_key: Variant in amount_keys:
				if not _is_nonnegative_int(amounts[amount_key]) or int(amounts[amount_key]) < 1:
					push_error("ContentLoader: '%s' recipe '%s' has invalid %s entry '%s'" % [path, recipe_id, key, str(amount_key)])
					return {}
				normalized_amounts[str(amount_key)] = int(amounts[amount_key])
			normalized[key] = normalized_amounts

		if building_id == "ore_refinery" and (normalized["inputs"] as Dictionary).has("fuel"):
			push_error("ContentLoader: '%s' recipe '%s' cannot refine using fuel; refining uses energy" % [path, recipe_id])
			return {}
		result[recipe_id] = normalized

	if path == RECIPES_PATH:
		var building_keys: Array = buildings.keys()
		building_keys.sort()
		for key: Variant in building_keys:
			var building: Dictionary = buildings[key]
			var default_id: String = str(building.get("default_recipe_id", ""))
			if default_id.is_empty():
				continue
			if not result.has(default_id) or str((result[default_id] as Dictionary)["building_id"]) != str(key):
				push_error("ContentLoader: building '%s' has invalid default recipe '%s'" % [str(key), default_id])
				return {}
	return result




static func load_ship_classes(path: String = SHIP_CLASSES_PATH) -> Dictionary:
	var resources: Array[Dictionary] = load_all_resources()
	if resources.is_empty():
		return {}
	var resource_ids: Dictionary = {}
	for resource: Dictionary in resources:
		resource_ids[str(resource["id"])] = true

	var root: Dictionary = load_json_dict(path)
	if root.is_empty():
		return {}
	if not root.has("ship_classes") or not (root["ship_classes"] is Array):
		push_error("ContentLoader: '%s' must contain a 'ship_classes' array" % path)
		return {}

	var loaded: Dictionary = {}
	for entry_var: Variant in (root["ship_classes"] as Array):
		if not (entry_var is Dictionary):
			push_error("ContentLoader: '%s' contains a non-object ship class entry" % path)
			return {}
		var entry: Dictionary = entry_var as Dictionary
		var normalized: Dictionary = {}
		for key: String in ["id", "name", "role", "unlocked_by"]:
			if not entry.has(key) or not (entry[key] is String):
				push_error("ContentLoader: '%s' ship class requires string key '%s'" % [path, key])
				return {}
			var value: String = entry[key]
			if key != "unlocked_by" and value.is_empty():
				push_error("ContentLoader: '%s' ship class has empty '%s'" % [path, key])
				return {}
			normalized[key] = value

		var class_id: String = normalized["id"]
		if loaded.has(class_id):
			push_error("ContentLoader: '%s' has duplicate ship class id '%s'" % [path, class_id])
			return {}
		if not (str(normalized["role"]) in ["scout", "hauler", "outpost", "colony"]):
			push_error("ContentLoader: '%s' ship class '%s' has invalid role" % [path, class_id])
			return {}

		for key: String in ["max_hull", "speed"]:
			var stat: Variant = entry.get(key)
			if not _is_number(stat):
				push_error("ContentLoader: '%s' ship class '%s' requires positive number '%s'" % [path, class_id, key])
				return {}
			var number: float = float(stat)
			if not is_finite(number) or number <= 0.0:
				push_error("ContentLoader: '%s' ship class '%s' requires positive number '%s'" % [path, class_id, key])
				return {}
			normalized[key] = number

		for key: String in ["cargo_capacity", "fuel_capacity", "fuel_burn_per_jump", "build_ticks"]:
			var minimum: int = 0 if key == "cargo_capacity" else 1
			var amount: Variant = entry.get(key)
			if not _is_nonnegative_int(amount) or int(amount) < minimum:
				push_error("ContentLoader: '%s' ship class '%s' requires integer '%s' >= %d" % [path, class_id, key, minimum])
				return {}
			normalized[key] = int(amount)

		var scale_var: Variant = entry.get("hull_scale", 1)
		if not _is_nonnegative_int(scale_var) or int(scale_var) < 1 or int(scale_var) > 4:
			push_error("ContentLoader: '%s' ship class '%s' requires integer 'hull_scale' between 1 and 4" % [path, class_id])
			return {}
		normalized["hull_scale"] = int(scale_var)

		var cost_var: Variant = entry.get("build_cost")
		if not (cost_var is Dictionary) or (cost_var as Dictionary).is_empty():
			push_error("ContentLoader: '%s' ship class '%s' requires a non-empty build_cost object" % [path, class_id])
			return {}
		var costs: Dictionary = cost_var as Dictionary
		for cost_key: Variant in costs:
			if not (cost_key is String) or not resource_ids.has(cost_key):
				push_error("ContentLoader: '%s' ship class '%s' has unknown build_cost resource '%s'" % [path, class_id, str(cost_key)])
				return {}
		var cost_keys: Array = costs.keys()
		cost_keys.sort()
		var normalized_costs: Dictionary = {}
		for cost_key: Variant in cost_keys:
			var amount: Variant = costs[cost_key]
			if not _is_nonnegative_int(amount) or int(amount) < 1:
				push_error("ContentLoader: '%s' ship class '%s' has invalid build_cost entry '%s'" % [path, class_id, str(cost_key)])
				return {}
			normalized_costs[str(cost_key)] = int(amount)
		normalized["build_cost"] = normalized_costs
		loaded[class_id] = normalized

	var ids: Array = loaded.keys()
	ids.sort()
	var result: Dictionary = {}
	for id_var: Variant in ids:
		var id: String = id_var
		result[id] = loaded[id]
	return result


static func _is_nonnegative_int(value: Variant) -> bool:
	if value is int:
		return int(value) >= 0
	if value is float:
		var number: float = value
		return is_finite(number) and number >= 0.0 and number == floor(number)
	return false


static func load_galaxy_config(path: String = GALAXY_PATH) -> Dictionary:
	var root: Dictionary = load_json_dict(path)
	if root.is_empty():
		return {}

	var required_ints: Array[String] = [
		"min_planets_per_system",
		"max_planets_per_system",
		"max_lanes_per_system",
		"distance_per_tick",
		"min_system_distance",
	]
	for key: String in required_ints:
		if not root.has(key) or not _is_number(root[key]):
			push_error("ContentLoader: '%s' missing or non-numeric key '%s'" % [path, key])
			return {}

	if not root.has("planet_types") or not (root["planet_types"] is Array):
		push_error("ContentLoader: '%s' must contain a 'planet_types' array" % path)
		return {}

	var planet_types: Array[String] = []
	for pt_var: Variant in (root["planet_types"] as Array):
		planet_types.append(str(pt_var))
	if planet_types.is_empty():
		push_error("ContentLoader: '%s' planet_types must not be empty" % path)
		return {}

	var config: Dictionary = {
		"min_planets_per_system": int(root["min_planets_per_system"]),
		"max_planets_per_system": int(root["max_planets_per_system"]),
		"max_lanes_per_system": int(root["max_lanes_per_system"]),
		"distance_per_tick": int(root["distance_per_tick"]),
		"min_system_distance": int(root["min_system_distance"]),
		"map_density_scale": float(root.get("map_density_scale", 1.8)),
		"extra_lane_chance": float(root.get("extra_lane_chance", 0.05)),
		"home_guaranteed_richness_max": int(root.get("home_guaranteed_richness_max", 2)),
		"planet_types": planet_types,
	}

	if int(config["min_planets_per_system"]) < 1 or int(config["max_planets_per_system"]) < int(config["min_planets_per_system"]):
		push_error("ContentLoader: '%s' has invalid planets-per-system bounds" % path)
		return {}
	if int(config["max_lanes_per_system"]) < 2:
		push_error("ContentLoader: '%s' max_lanes_per_system must be >= 2" % path)
		return {}
	if int(config["distance_per_tick"]) < 1:
		push_error("ContentLoader: '%s' distance_per_tick must be >= 1" % path)
		return {}
	if int(config["min_system_distance"]) < 1:
		push_error("ContentLoader: '%s' min_system_distance must be >= 1" % path)
		return {}
	if int(config["home_guaranteed_richness_max"]) < 1 or int(config["home_guaranteed_richness_max"]) > 5:
		push_error("ContentLoader: '%s' home_guaranteed_richness_max must be between 1 and 5" % path)
		return {}

	return config


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
