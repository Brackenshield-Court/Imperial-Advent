class_name SaveSystem
extends RefCounted
## JSON save/load for a complete WorldState. Loads never mutate a running game.

const FORMAT: String = "imperial-advent-save"
const CURRENT_SCHEMA_VERSION: int = 1
const SAVE_DIR: String = "user://saves"


static func serialize(state: WorldState) -> String:
	var world: Dictionary = state.to_dict()
	# 64-bit generator values exceed JSON's exact integer range, so store them as strings.
	world["rng_state"] = str(state.rng.state)
	world["seed"] = str(state.seed)
	world["last_heartbeat_roll"] = str(state.last_heartbeat_roll)
	var version: String = "dev"
	if ProjectSettings.has_setting("application/config/version"):
		var configured: Variant = ProjectSettings.get_setting("application/config/version")
		if configured is String and not (configured as String).is_empty():
			version = configured
	var envelope: Dictionary = {
		"format": FORMAT,
		"schema_version": CURRENT_SCHEMA_VERSION,
		"game_version": version,
		"saved_tick": state.tick,
		# The full event log is saved. Truncation is post-MVP.
		"world": world,
	}
	return JSON.stringify(envelope, "", true)


static func deserialize(text: String) -> Dictionary:
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return _fail("Save file is not valid JSON.")
	var parsed: Variant = json.data
	if not (parsed is Dictionary):
		return _fail("Save file is not valid JSON.")
	var envelope: Dictionary = parsed
	if str(envelope.get("format", "")) != FORMAT:
		return _fail("Save file format is not recognized.")
	var version_value: Variant = envelope.get("schema_version", null)
	if not (version_value is int or version_value is float):
		return _fail("Save file is missing a schema version.")
	var version: int = int(version_value)
	if version_value is float and not is_equal_approx(version_value, float(version)):
		return _fail("Save file has an invalid schema version.")
	if version < 1:
		return _fail("Save file has an invalid schema version.")
	if version > CURRENT_SCHEMA_VERSION:
		return _fail("Save file was written by a newer version of the game.")
	if version < CURRENT_SCHEMA_VERSION:
		envelope = _migrate(envelope, version)
	if not (envelope.get("world") is Dictionary):
		return _fail("Save file is missing world data.")
	var world: Dictionary = envelope["world"]
	for required: String in ["tick", "systems", "planets"]:
		if not world.has(required):
			return _fail("Save file world data is missing %s." % required)
	if not (world["systems"] is Dictionary) or not (world["planets"] is Dictionary):
		return _fail("Save file world data is damaged.")
	var state: WorldState = WorldState.from_dict(world)
	return {"ok": true, "state": state, "error": ""}


static func _migrate(data: Dictionary, from_version: int) -> Dictionary:
	# No older schema exists yet. Future migrations upgrade one version at a time.
	var _unused: int = from_version
	return data


static func save_to_file(state: WorldState, path: String) -> Error:
	var directory: String = path.get_base_dir()
	if not directory.is_empty():
		var made: Error = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
		if made != OK and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(directory)):
			return made
	# Write a temp file beside the slot, then rename it over the slot, so a failed
	# or partial write never damages the existing save.
	var temp_path: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(serialize(state))
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
		return write_error
	var renamed: Error = DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temp_path), ProjectSettings.globalize_path(path)
	)
	if renamed != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
	return renamed


static func load_from_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _fail("Save file was not found.")
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("Save file could not be opened.")
	var text: String = file.get_as_text()
	file.close()
	return deserialize(text)


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "state": null, "error": message}
