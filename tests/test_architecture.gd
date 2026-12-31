extends SceneTree
## Enforces the AGENTS.md rules on every script under res://sim/.

const DATA_DIR: String = "res://sim/data/"
const CORE_STATE: Array[String] = [
	"res://sim/core/world_state.gd",
	"res://sim/core/command.gd",
	"res://sim/core/sim_event.gd",
]
# Script variables that are saved under a different to_dict() key.
const KEY_ALIASES: Dictionary = {"rng": "rng_state"}

# pattern -> explanation
const FORBIDDEN: Dictionary = {
	"(?<![\\w.])(randi|randf|randi_range|randf_range|randfn|randomize|rand_from_seed|seed)\\s*\\(": "global RNG call",
	"\\.(shuffle|pick_random)\\s*\\(": "shuffle()/pick_random() use the global RNG",
	"\\b(Time|OS|Engine)\\.": "wall clock, OS or engine access",
	"\\b(_process|_physics_process|get_tree)\\b": "scene tree or frame dependency",
	"res://ui/": "reference to ui/",
}

var failures: Array[String] = []


func _init() -> void:
	var paths: Array[String] = []
	_collect("res://sim/", paths)
	if paths.is_empty():
		failures.append("No scripts found under res://sim/")
	for path: String in paths:
		_check_script(path)
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("Scripts checked: %d" % paths.size())
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _collect(dir_path: String, out: Array[String]) -> void:
	for file_name: String in DirAccess.get_files_at(dir_path):
		if file_name.ends_with(".gd"):
			out.append(dir_path.path_join(file_name))
	for sub: String in DirAccess.get_directories_at(dir_path):
		_collect(dir_path.path_join(sub) + "/", out)


func _check_script(path: String) -> void:
	var script: GDScript = load(path) as GDScript
	if script == null or not script.can_instantiate():
		failures.append("%s does not load or compile" % path)
		return

	var base: StringName = script.get_instance_base_type()
	if base != &"RefCounted" and base != &"Resource":
		failures.append("%s extends %s; sim/ allows only RefCounted or Resource" % [path, base])

	var line_number: int = 0
	for line: String in FileAccess.get_file_as_string(path).split("\n"):
		line_number += 1
		var code: String = _strip_comment(line)
		if path != "res://sim/core/save_codec.gd" and RegEx.create_from_string("static[[:space:]]+func[[:space:]]+_save_").search(code) != null:
			failures.append("%s:%d duplicated save helper; use SaveCodec" % [path, line_number])
		for pattern: String in FORBIDDEN:
			if RegEx.create_from_string(pattern).search(code) != null:
				failures.append("%s:%d %s" % [path, line_number, FORBIDDEN[pattern]])

	if path.begins_with(DATA_DIR) or path in CORE_STATE:
		_check_serialization(path, script)


func _strip_comment(line: String) -> String:
	var quote: String = ""
	for i: int in line.length():
		var c: String = line[i]
		if quote == "":
			if c == "#":
				return line.substr(0, i)
			if c == "\"" or c == "'":
				quote = c
		elif c == quote and (i == 0 or line[i - 1] != "\\"):
			quote = ""
	return line


func _check_serialization(path: String, script: GDScript) -> void:
	var instance: Object = script.new()
	if not instance.has_method("to_dict"):
		failures.append("%s has no to_dict()" % path)
		return
	var saved: Dictionary = instance.call("to_dict")
	for property: Dictionary in script.get_script_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		var property_name: String = property["name"]
		var key: String = KEY_ALIASES.get(property_name, property_name)
		if not saved.has(key):
			failures.append("%s: '%s' is missing from to_dict()" % [path, property_name])
