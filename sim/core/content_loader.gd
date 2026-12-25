class_name ContentLoader
extends RefCounted

const RESOURCES_PATH: String = "res://content/resources.json"
const GALAXY_PATH: String = "res://content/galaxy.json"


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


static func load_galaxy_config(path: String = GALAXY_PATH) -> Dictionary:
	var root: Dictionary = load_json_dict(path)
	if root.is_empty():
		return {}

	var required_ints: Array[String] = [
		"min_planets_per_system",
		"max_planets_per_system",
		"max_lanes_per_system",
		"home_resource_jump_limit",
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
		"home_resource_jump_limit": int(root["home_resource_jump_limit"]),
		"distance_per_tick": int(root["distance_per_tick"]),
		"min_system_distance": int(root["min_system_distance"]),
		"map_density_scale": float(root.get("map_density_scale", 1.8)),
		"extra_lane_chance": float(root.get("extra_lane_chance", 0.35)),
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
