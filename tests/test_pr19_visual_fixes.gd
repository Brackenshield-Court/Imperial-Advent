extends SceneTree
## Follow-up tests for the visual pass on the review fixes for Slices 9-13.

const QUICKSAVE: String = "user://saves/quicksave.json"

var failures: Array[String] = []
var _main: Control = null
var _frame: int = 0


func _initialize() -> void:
	root.size = Vector2i(1440, 900)
	var packed: PackedScene = load("res://ui/main.tscn") as PackedScene
	_main = packed.instantiate() as Control
	root.add_child(_main)
	_start()


func _start() -> void:
	for _i: int in 4:
		await process_frame
	await _run()
	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _settle() -> void:
	for _i: int in 3:
		await process_frame


func _run() -> void:
	root.size = Vector2i(1440, 900)
	await _settle()
	var state: WorldState = _main.get("state") as WorldState
	var engine: SimulationEngine = _main.get("engine") as SimulationEngine

	# 1. Layout minimum height and shipyard reachability at 900 px.
	var min_size: Vector2 = (_main.get("fleet_panel") as Control).get_combined_minimum_size()
	print("PR19 visual: fleet min %s" % str((_main.get("fleet_panel") as Control).get_combined_minimum_size()))
	print("PR19 visual: root combined minimum size %s, main size %s" % [str(min_size), str(_main.size)])
	_check(min_size.y <= 900.0, "FleetPanel combined minimum height is at most 900, got %.0f" % min_size.y)

	var home: Planet = null
	for key: Variant in state.planets:
		var p: Planet = state.planets[key] as Planet
		if p.owner_id == 1 and p.system_id == state.home_system_id:
			home = p
			break
	var defs: Dictionary = ContentLoader.load_buildings()
	var has_yard: bool = false
	for b: BuildingInstance in home.buildings:
		if b.building_id == "shipyard":
			has_yard = true
	if not has_yard:
		home.planetary_slots = maxi(home.planetary_slots, 20)
		home.orbital_slots = maxi(home.orbital_slots, 10)
		EconomySystem.create_building(state, home, defs["shipyard"] as Dictionary)
	for _i: int in 12:
		_main.call("step_single_tick")
	_main.call("open_planet", home.id)
	await _settle()
	var scroll: ScrollContainer = _main.get("planet_scroll") as ScrollContainer
	var card: Control = (_main.get("planet_view") as Node).find_child("ShipyardCard", true, false) as Control
	_check(card != null and card.is_visible_in_tree(), "Shipyard card exists on the home planet")
	if card != null and scroll != null:
		var bar: VScrollBar = scroll.get_v_scroll_bar()
		scroll.scroll_vertical = int(bar.max_value)
		await _settle()
		var card_rect: Rect2 = card.get_global_rect()
		var view_rect: Rect2 = scroll.get_global_rect()
		print("PR19 visual: shipyard card %s, planet scroll %s, scroll max %.0f" % [str(card_rect), str(view_rect), bar.max_value])
		_check(card_rect.position.y >= view_rect.position.y - 1.0 and card_rect.end.y <= view_rect.end.y + 1.0, "Shipyard card is fully visible when PlanetView is scrolled to the bottom at 900 px")
		_check(card_rect.end.y <= 900.0, "Shipyard card ends within the 900 px window")

	# 4. Old Buildings text lines are hidden.
	var view: Node = _main.get("planet_view") as Node
	var buildings_label: Label = view.get("_buildings_label") as Label
	_check(buildings_label != null and not buildings_label.visible, "Old Buildings text lines are hidden")

	# 3. Sparkline name column.
	var spark: Node = view.find_child("StockSparklines", true, false)
	var names: Array[Node] = view.find_children("SparkName_*", "Label", true, false)
	_check(spark != null and names.size() >= 1, "Sparklines use a name column, got %d names" % names.size())
	for n: Node in names:
		var label: Label = n as Label
		var font: Font = label.get_theme_font("font")
		var width: float = font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		_check(label.size.x + 0.5 >= width and label.custom_minimum_size.x + 0.5 >= width, "Sparkline name '%s' column %.1f fits text width %.1f" % [label.text, label.size.x, width])

	# 2. Save/load feedback through toasts.
	var toasts: Node = _main.get("toast_strip") as Node
	_key(KEY_F5)
	await _settle()
	_check(_toast_text(toasts).contains("Saved tick"), "F5 quick save shows a toast, got: %s" % _toast_text(toasts))
	var f: FileAccess = FileAccess.open(QUICKSAVE, FileAccess.WRITE)
	f.store_string("{broken")
	f.close()
	_key(KEY_F9)
	await _settle()
	var text: String = _toast_text(toasts)
	_check(text.contains("not valid JSON") or text.contains("Load failed"), "Failed load shows an error toast, got: %s" % text)


func _toast_text(toasts: Node) -> String:
	var parts: Array[String] = []
	for child: Node in toasts.get_children():
		if child is Button:
			parts.append((child as Button).text)
	return " | ".join(parts)


func _key(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
