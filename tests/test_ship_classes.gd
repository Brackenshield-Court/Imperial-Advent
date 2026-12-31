extends SceneTree
## Slice 7 acceptance tests: fixed ship classes, setup registration, and UI.

const TEMP_CONTENT: String = "user://test_ship_classes_content.json"
const VIEW_PATH: String = "res://ui/views/ship_classes_view.gd"

var failures: Array[String] = []
var _main: Control = null
var _frame: int = 0
var _finished: bool = false


func _initialize() -> void:
	if not _check_prerequisites():
		_finish()
		return
	_test_content()
	_test_validation()
	_test_designs()
	_test_setup()
	_test_view()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CONTENT))
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	_main = packed.instantiate() as Control
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _finished or _main == null:
		return false
	_frame += 1
	if _frame < 2:
		return false
	_test_main()
	root.remove_child(_main)
	_main.free()
	_main = null
	_finish()
	return true


func _finish() -> void:
	_finished = true
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _has_method_on(script: Script, method: String) -> bool:
	if script == null:
		return false
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == method:
			return true
	return false


func _check_prerequisites() -> bool:
	var requirements: Dictionary = {
		"res://sim/core/content_loader.gd": ["load_ship_classes"],
		"res://sim/data/ship_design.gd": ["max_jumps", "from_class_def"],
		"res://sim/generation/new_game_setup.gd": ["register_test_ship_classes", "create_default_game"],
	}
	for path: String in requirements:
		var script: Script = load(path) as Script
		for method: String in (requirements[path] as Array):
			_check(_has_method_on(script, method), "%s is missing %s" % [path, method])
	_check(FileAccess.file_exists("res://content/ship_classes.json"), "content/ship_classes.json is missing")
	_check(FileAccess.file_exists(VIEW_PATH), "ShipClassesView is missing")
	if not failures.is_empty():
		return false
	return true


func _expected() -> Dictionary:
	return {
		"TEST-scout": {
			"id": "TEST-scout", "name": "TEST-scout", "role": "scout", "hull_scale": 1,
			"max_hull": 60.0, "speed": 1.5, "cargo_capacity": 0,
			"fuel_capacity": 40, "fuel_burn_per_jump": 5,
			"build_cost": {"hull_parts": 1, "titanium": 20, "tungsten": 8},
			"build_ticks": 10, "unlocked_by": "",
		},
		"TEST-hauler": {
			"id": "TEST-hauler", "name": "TEST-hauler", "role": "hauler", "hull_scale": 1,
			"max_hull": 100.0, "speed": 1.0, "cargo_capacity": 50,
			"fuel_capacity": 48, "fuel_burn_per_jump": 8,
			"build_cost": {"hull_parts": 2, "titanium": 30, "tungsten": 10},
			"build_ticks": 14, "unlocked_by": "",
		},
		"TEST-outpost": {
			"id": "TEST-outpost", "name": "TEST-outpost", "role": "outpost", "hull_scale": 2,
			"max_hull": 120.0, "speed": 0.9, "cargo_capacity": 20,
			"fuel_capacity": 40, "fuel_burn_per_jump": 10,
			"build_cost": {"hull_parts": 3, "titanium": 40, "tungsten": 15},
			"build_ticks": 18, "unlocked_by": "",
		},
		"TEST-colony": {
			"id": "TEST-colony", "name": "TEST-colony", "role": "colony", "hull_scale": 2,
			"max_hull": 180.0, "speed": 0.8, "cargo_capacity": 40,
			"fuel_capacity": 45, "fuel_burn_per_jump": 15,
			"build_cost": {"hull_parts": 5, "titanium": 60, "tungsten": 25},
			"build_ticks": 24, "unlocked_by": "",
		},
	}


func _ranges() -> Dictionary:
	return {"TEST-scout": 8, "TEST-hauler": 6, "TEST-outpost": 4, "TEST-colony": 3}


func _load_classes() -> Dictionary:
	var loader: Script = load("res://sim/core/content_loader.gd") as Script
	return loader.call("load_ship_classes") as Dictionary


func _load_raw(raw: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(TEMP_CONTENT, FileAccess.WRITE)
	file.store_string(raw)
	file.close()
	var loader: Script = load("res://sim/core/content_loader.gd") as Script
	return loader.call("load_ship_classes", TEMP_CONTENT) as Dictionary


func _load_data(data: Dictionary) -> Dictionary:
	return _load_raw(JSON.stringify(data))


func _class_def() -> Dictionary:
	return {
		"id": "custom", "name": "Custom Ship", "role": "scout",
		"max_hull": 12.5, "speed": 2.0, "cargo_capacity": 0,
		"fuel_capacity": 1, "fuel_burn_per_jump": 1,
		"build_cost": {"titanium": 1}, "build_ticks": 1, "unlocked_by": "",
	}


func _test_content() -> void:
	var loader: Script = load("res://sim/core/content_loader.gd") as Script
	_check(str(loader.get_script_constant_map().get("SHIP_CLASSES_PATH", "")) == "res://content/ship_classes.json", "Default ship classes path must point to content/ship_classes.json")
	var classes: Dictionary = _load_classes()
	var expected: Dictionary = _expected()
	_check(classes.size() == 5, "Expected five ship classes, got %d" % classes.size())
	for id: String in expected:
		_check(classes.has(id), "Missing ship class %s" % id)
		if not classes.has(id):
			continue
		var actual: Dictionary = classes[id]
		var wanted: Dictionary = expected[id]
		for key: String in wanted:
			_check(actual.has(key) and actual[key] == wanted[key], "%s.%s must equal %s" % [id, key, str(wanted[key])])
		for key: String in ["cargo_capacity", "fuel_capacity", "fuel_burn_per_jump", "build_ticks"]:
			_check(actual.get(key) is int, "%s.%s must be an integer" % [id, key])
		var costs: Dictionary = actual.get("build_cost", {})
		for resource: Variant in costs:
			_check(costs[resource] is int, "%s cost must use integers" % id)

	var custom: Dictionary = _class_def()
	_check(_load_data({"ship_classes": [custom]}).has("custom"), "Minimum valid values must load")
	custom["unlocked_by"] = "research_example"
	custom["build_cost"] = {"titanium_ore": 2, "fuel": 1}
	_check(_load_data({"ship_classes": [custom]}).has("custom"), "Raw and refined resources and unlock strings must be accepted")


func _reject(data: Dictionary, message: String) -> void:
	_check(_load_data(data).is_empty(), message)


func _test_validation() -> void:
	var loader: Script = load("res://sim/core/content_loader.gd") as Script
	_check(_load_raw("{invalid").is_empty(), "Malformed JSON must fail")
	_check(_load_raw("[]").is_empty(), "Non-object root must fail")
	_check((loader.call("load_ship_classes", "user://missing_slice7_ship_classes.json") as Dictionary).is_empty(), "Missing file must fail")
	_reject({}, "Missing ship_classes array must fail")
	_reject({"ship_classes": {}}, "Non-array ship_classes must fail")
	_reject({"ship_classes": [42]}, "Non-object class must fail")
	_reject({"ship_classes": [_class_def(), _class_def()]}, "Duplicate class ids must fail")

	var valid: Dictionary = _class_def()
	valid["id"] = "valid_second"
	for key: String in _class_def():
		var missing: Dictionary = _class_def()
		missing.erase(key)
		_reject({"ship_classes": [valid, missing]}, "Missing %s must reject the whole file" % key)
		var null_value: Dictionary = _class_def()
		null_value[key] = null
		_reject({"ship_classes": [null_value]}, "Null %s must fail" % key)

	var bad: Array = [
		["id", ""], ["id", 3],
		["name", ""], ["name", 3],
		["role", ""], ["role", "battleship"], ["role", 3],
		["max_hull", 0], ["max_hull", -1], ["max_hull", "10"], ["max_hull", true],
		["speed", 0], ["speed", -0.5], ["speed", "1"], ["speed", true],
		["cargo_capacity", -1],
		["fuel_capacity", 0], ["fuel_capacity", -1],
		["fuel_burn_per_jump", 0], ["fuel_burn_per_jump", -1],
		["build_ticks", 0], ["build_ticks", -1],
		["build_cost", {}], ["build_cost", []],
		["build_cost", {"unknown_resource": 1}],
		["build_cost", {"titanium": 0}], ["build_cost", {"titanium": -1}],
		["build_cost", {"titanium": 1.5}], ["build_cost", {"titanium": "2"}],
		["build_cost", {"titanium": true}], ["build_cost", {"titanium": null}],
		["unlocked_by", 3],
	]
	for key: String in ["cargo_capacity", "fuel_capacity", "fuel_burn_per_jump", "build_ticks"]:
		bad.append([key, 1.5])
		bad.append([key, "2"])
		bad.append([key, true])
	for case_var: Variant in bad:
		var item: Array = case_var
		var entry: Dictionary = _class_def()
		entry[str(item[0])] = item[1]
		_reject({"ship_classes": [valid, entry]}, "Invalid %s=%s must reject the whole file" % [str(item[0]), str(item[1])])


func _design(p_id: int, def: Dictionary) -> ShipDesign:
	var script: Script = load("res://sim/data/ship_design.gd") as Script
	return script.call("from_class_def", p_id, def) as ShipDesign


func _jumps(design: ShipDesign) -> int:
	return int(design.call("max_jumps"))


func _test_designs() -> void:
	var legacy: ShipDesign = ShipDesign.new()
	var defaults: Dictionary = {
		"class_id": "", "role": "", "cargo_capacity": 0,
		"fuel_capacity": 0, "fuel_burn_per_jump": 0,
		"build_cost": {}, "build_ticks": 0, "unlocked_by": "",
	}
	var legacy_dict: Dictionary = legacy.to_dict()
	for key: String in defaults:
		_check(legacy_dict.has(key) and legacy_dict[key] == defaults[key], "Default %s must be preserved and serialized" % key)
	_check(legacy.max_hull == 100.0 and legacy.speed == 1.0, "Legacy hull and speed defaults must remain")
	_check(_jumps(legacy) == 0, "Zero fuel burn must return zero jumps")
	var other_legacy: ShipDesign = ShipDesign.new()
	var costs: Dictionary = legacy.get("build_cost")
	costs["titanium"] = 5
	_check((other_legacy.get("build_cost") as Dictionary).is_empty(), "Default build costs must not be shared between designs")

	var weapons: Array[String] = ["Laser"]
	var old: ShipDesign = ShipDesign.new(9, "Old", 120.0, 2.5, weapons, 7)
	var old_dict: Dictionary = old.to_dict()
	_check(old.id == 9 and old.name == "Old" and old.max_hull == 120.0 and old.speed == 2.5, "Legacy constructor must preserve existing arguments")
	_check(old.weapons == weapons and old.cargo_capacity == 7, "Legacy constructor must preserve weapons and cargo")
	_check(old_dict.get("class_id") == "" and old_dict.get("fuel_burn_per_jump") == 0, "Legacy constructor must leave new fields at defaults")

	var classes: Dictionary = _load_classes()
	var ranges: Dictionary = _ranges()
	var expected: Dictionary = _expected()
	for id: String in expected:
		if not classes.has(id):
			_check(false, "Cannot construct missing class %s" % id)
			continue
		var def: Dictionary = classes[id]
		var design: ShipDesign = _design(12, def)
		_check(design != null, "from_class_def must create %s" % id)
		if design == null:
			continue
		var data: Dictionary = design.to_dict()
		_check(data.get("id") == 12 and data.get("name") == def["name"] and data.get("class_id") == id, "%s identity must be converted" % id)
		_check(data.get("max_hull") is float and data.get("speed") is float, "%s hull and speed must be floats" % id)
		for key: String in ["max_hull", "speed", "role", "cargo_capacity", "fuel_capacity", "fuel_burn_per_jump", "build_cost", "build_ticks", "unlocked_by"]:
			_check(data.get(key) == def[key], "%s converted %s must match its definition" % [id, key])
		_check(_jumps(design) == int(ranges[id]), "%s must have range %d" % [id, int(ranges[id])])
		var second: ShipDesign = _design(12, def)
		_check(JSON.stringify(design.to_dict()) == JSON.stringify(second.to_dict()), "%s serialization must be deterministic" % id)

	var reversed_def: Dictionary = _class_def()
	reversed_def["build_cost"] = {"tungsten": 3, "titanium": 4, "hull_parts": 1}
	reversed_def["unlocked_by"] = "research_example"
	var first: ShipDesign = _design(3, reversed_def)
	reversed_def["build_cost"] = {"titanium": 4, "tungsten": 3, "hull_parts": 1}
	var second_design: ShipDesign = _design(3, reversed_def)
	_check(JSON.stringify(first.to_dict()) == JSON.stringify(second_design.to_dict()), "Cost insertion order must not affect serialization")
	var saved: Dictionary = first.to_dict()
	var saved_cost: Dictionary = saved.get("build_cost", {})
	_check(saved_cost.keys() == ["hull_parts", "titanium", "tungsten"], "Serialized build cost keys must be sorted")
	_check(saved.get("unlocked_by") == "research_example", "Unlock value must be converted")
	saved_cost["titanium"] = 999
	_check(int((first.to_dict()["build_cost"] as Dictionary)["titanium"]) == 4, "Serialized cost must be an independent copy")
	(reversed_def["build_cost"] as Dictionary)["titanium"] = 888
	_check(int((second_design.to_dict()["build_cost"] as Dictionary)["titanium"]) == 4, "Design cost must be independent of its source definition")

	first.set("fuel_capacity", 49)
	first.set("fuel_burn_per_jump", 5)
	_check(_jumps(first) == 9, "Jump range must discard fractional jumps")
	first.set("fuel_capacity", 50)
	_check(_jumps(first) == 10, "50 fuel at 5 per jump must allow 10 jumps")
	first.set("fuel_capacity", 0)
	_check(_jumps(first) == 0, "Empty fuel capacity must allow zero jumps")
	first.set("fuel_capacity", 50)
	first.set("fuel_burn_per_jump", -1)
	_check(_jumps(first) == 0, "Negative fuel burn must return zero jumps")


func _setup_call(method: String, args: Array = []) -> Variant:
	var script: Script = load("res://sim/generation/new_game_setup.gd") as Script
	return script.callv(method, args)


func _classes_in(state: WorldState) -> Dictionary:
	var result: Dictionary = {}
	for key: Variant in state.ship_designs:
		var design: ShipDesign = state.ship_designs[key]
		var class_id: String = str(design.get("class_id"))
		if not class_id.is_empty():
			_check(not result.has(class_id), "Class %s must not be registered twice" % class_id)
			result[class_id] = design
	return result


func _test_setup() -> void:
	var state: WorldState = WorldState.new(4)
	var existing: ShipDesign = ShipDesign.new(7, "Existing")
	state.ship_designs[7] = existing
	var rng_before: int = state.rng.state
	var mapping: Dictionary = _setup_call("register_test_ship_classes", [state]) as Dictionary
	var expected: Dictionary = _expected()
	_check(mapping.size() == 5 and state.ship_designs.size() == 6, "Registration must add five classes alongside existing designs")
	_check(state.ship_designs.get(7) == existing and existing.name == "Existing", "Registration must not overwrite existing designs")
	var seen: Dictionary = {7: true}
	for id: String in expected:
		_check(mapping.has(id), "Registration must return mapping for %s" % id)
		if not mapping.has(id):
			continue
		var design_id: int = int(mapping[id])
		_check(mapping[id] is int and state.ship_designs.has(design_id), "Mapped design id must be an existing integer key")
		_check(not seen.has(design_id), "Registered design ids must be unique")
		seen[design_id] = true
		if state.ship_designs.has(design_id):
			var design: ShipDesign = state.ship_designs[design_id]
			_check(design.id == design_id and str(design.get("class_id")) == id, "Mapping must identify the registered class")
	var repeated: Dictionary = _setup_call("register_test_ship_classes", [state]) as Dictionary
	_check(repeated == mapping and state.ship_designs.size() == 6, "Repeated registration must reuse existing class designs")
	_check(state.rng.state == rng_before, "Registration must not consume randomness")

	var a: WorldState = _setup_call("create_default_game") as WorldState
	var b: WorldState = _setup_call("create_default_game") as WorldState
	_check(a != null and b != null, "Default game must be created")
	if a == null or b == null:
		return
	_check(JSON.stringify(a.to_dict()) == JSON.stringify(b.to_dict()), "Default game must be deterministic")
	_check(a.tick == 0 and a.command_queue.is_empty() and a.event_log.is_empty(), "Default classes must exist at tick 0 before play")
	_check(a.systems.size() == 30, "Default game must generate 30 systems")
	var registered: Dictionary = _classes_in(a)
	_check(registered.size() == 5, "Default game must register all five classes")
	for id: String in expected:
		_check(registered.has(id), "Default game missing %s" % id)
		if registered.has(id):
			var d: ShipDesign = registered[id]
			_check(d.to_dict() == _design(d.id, _expected_for(id)).to_dict(), "Default game must register content definition for %s" % id)
	var custom: WorldState = _setup_call("create_default_game", [3, 5]) as WorldState
	_check(custom != null and custom.seed == 3 and custom.systems.size() == 5, "Default game must support seed and system count")

	var sandbox: WorldState = NewGameSetup.create_sandbox(1, 30)
	var scout: ShipDesign = sandbox.ship_designs.get(1) as ShipDesign
	_check(scout != null and scout.name == "TEST-scout" and scout.max_hull == 100.0 and scout.speed == 1.0, "Legacy sandbox starter design must remain unchanged")
	_check(sandbox.ship_designs.size() == 1, "Legacy sandbox must retain its original design registry")
	var prototype: WorldState = NewGameSetup.create_hauling_prototype(1, 30)
	_check(prototype.fleets.size() == 3, "Hauling prototype must retain its starter and two hauler fleets")
	for fleet_id: int in [2, 3]:
		if not prototype.fleets.has(fleet_id):
			continue
		var fleet: Fleet = prototype.fleets[fleet_id]
		var ship: Ship = prototype.ships[fleet.ship_ids[0]] as Ship
		var hauler: ShipDesign = prototype.ship_designs[ship.design_id] as ShipDesign
		_check(hauler.name == "TEST-hauler" and fleet.get_cargo_capacity(prototype) == 50 and fleet.auto_haul, "Legacy hauling prototype must retain its automatic 50-capacity haulers")
		_check(int(hauler.get("fuel_burn_per_jump")) == 0, "Legacy prototype haulers must retain default fuel behavior")


func _expected_for(id: String) -> Dictionary:
	return _expected()[id] as Dictionary


func _text(node: Node) -> String:
	var out: String = ""
	if node is Label:
		out += (node as Label).text + "\n"
	elif node is Button:
		out += (node as Button).text + "\n"
	for child: Node in node.get_children():
		out += _text(child)
	return out


func _assert_classes_rendered(view: Control) -> void:
	var expected: Dictionary = _expected()
	var state: WorldState = _setup_call("create_default_game") as WorldState
	var registered: Dictionary = _classes_in(state)
	for id: String in expected:
		if not registered.has(id):
			_check(false, "Cannot inspect missing UI class %s" % id)
			continue
		var d: ShipDesign = registered[id]
		var row: Node = view.find_child("ShipDesign_%d" % d.id, true, false)
		_check(row != null, "Ship classes view must render an entry for %s" % id)
		if row == null:
			continue
		var def: Dictionary = expected[id]
		var cost: Dictionary = def["build_cost"]
		var text: String = _text(row)
		_check(text.contains(id), "UI entry must show %s" % id)
		var fragments: Array[String] = [
			"Role: %s" % str(def["role"]),
			"Build time: %d ticks" % int(def["build_ticks"]),
			"Cargo: %d" % int(def["cargo_capacity"]),
			"Fuel capacity: %d" % int(def["fuel_capacity"]),
			"Fuel burn: %d per jump" % int(def["fuel_burn_per_jump"]),
			"Range: %d jumps" % int(_ranges()[id]),
		]
		for resource: String in cost:
			fragments.append("%s %d" % [resource, int(cost[resource])])
		for fragment: String in fragments:
			_check(text.contains(fragment), "%s UI must show '%s'; got: %s" % [id, fragment, text])


func _test_view() -> void:
	var script: Script = load(VIEW_PATH) as Script
	var view: VBoxContainer = script.new() as VBoxContainer
	_check(view != null, "ShipClassesView must be a VBoxContainer")
	if view == null:
		return
	root.add_child(view)
	var state: WorldState = _setup_call("create_default_game") as WorldState
	var before: String = JSON.stringify(state.to_dict())
	view.call("refresh", state)
	_assert_classes_rendered(view)
	_check(JSON.stringify(state.to_dict()) == before, "Rendering ship classes must not mutate world state")
	view.call("refresh", state)
	_assert_classes_rendered(view)

	var legacy: WorldState = WorldState.new()
	var design: ShipDesign = ShipDesign.new(42, "Legacy Vessel", 80.0, 1.0, [], 3)
	legacy.ship_designs[42] = design
	view.call("refresh", legacy)
	var text: String = _text(view)
	_check(text.contains("Legacy Vessel") and text.contains("Range: 0 jumps"), "View must display all registered designs, including legacy designs")
	_check(not text.contains("TEST-colony"), "Refreshing must remove designs no longer registered")
	view.call("refresh", WorldState.new())
	_check(_text(view).contains("No ship designs registered"), "Empty view must show an empty-state message")
	root.remove_child(view)
	view.free()


func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for child: Node in node.get_children():
		var found: Button = _find_button(child, text)
		if found != null:
			return found
	return null


func _test_main() -> void:
	var button: Button = _find_button(_main, "Ship Classes")
	var view: Control = _main.get("ship_classes_view") as Control
	_check(button != null and view != null, "Main UI must provide a Ship Classes button and view")
	if button == null or view == null:
		return
	_check(not view.is_visible_in_tree(), "Ship classes view must start hidden")
	var state: WorldState = _main.get("state") as WorldState
	var before: String = JSON.stringify(state.to_dict())
	button.pressed.emit()
	_check(str(_main.get("active_view")) == "ship_classes", "Ship Classes button must switch views")
	_check(view.is_visible_in_tree() and button.button_pressed, "Ship classes view and button must become active")
	for other: String in ["galaxy_view", "system_view", "planet_view"]:
		_check(not (_main.get(other) as Control).visible, "%s must hide when ship classes are shown" % other)
	_assert_classes_rendered(view)
	_check(JSON.stringify(state.to_dict()) == before, "Opening ship classes must not mutate world state")
	_main.call("show_galaxy_view")
	_check(not view.is_visible_in_tree() and not button.button_pressed, "Returning to galaxy must hide ship classes")
	_check((_main.get("galaxy_view") as Control).visible, "Galaxy view must reappear")
