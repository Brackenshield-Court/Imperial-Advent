class_name MainUI
extends Control
## Root text UI shell for Imperial Advent (Slice 4).
## Drives fixed simulation ticks from _process(delta) via a rate-independent
## accumulator, reads WorldState directly for display, and mutates state only
## through SimulationEngine commands.

# Pre-launch testing default: "Debug: Reveal Galaxy" starts ON so testers can see
# the whole galaxy. With it OFF, visibility comes from sim/ empire knowledge
# (WorldState.get_system_knowledge).
# IMPORTANT: Set to false before launch.
const DEFAULT_DEBUG_REVEAL_ALL: bool = true
const DEFAULT_SANDBOX_SEED: int = 1
const DEFAULT_SYSTEM_COUNT: int = 30
const MAX_TICKS_PER_FRAME: int = 5

var state: WorldState
var engine: SimulationEngine

var selected_system_id: int = -1
var selected_planet_id: int = -1
var selected_fleet_id: int = 1
var active_view: String = "galaxy"

var paused: bool = true
var speed_multiplier: int = 1
var _tick_accumulator: float = 0.0
var debug_reveal_all: bool = DEFAULT_DEBUG_REVEAL_ALL

var galaxy_view: GalaxyView
var system_view: SystemView
var planet_view: PlanetView
var planet_scroll: ScrollContainer
var ship_classes_view: ShipClassesView
var logistics_board_view: LogisticsBoardView
var logistics_scroll: ScrollContainer
var fleet_panel: FleetPanel
var event_log_panel: EventLogPanel

var _clock_label: Label
var _seed_label: Label
var _breadcrumb_label: Label
var _reveal_toggle: CheckButton
var _pause_button: Button
var _speed_buttons: Dictionary = {}
var _view_buttons: Dictionary = {}
var galaxy_map: GalaxyMapView
var charts_view: ChartsView
var charts_scroll: ScrollContainer
var history: HistoryRecorder = HistoryRecorder.new()
var toast_strip: ToastStrip
var breadcrumb_bar: HBoxContainer
var _menu_game: MenuButton
var _menu_view: MenuButton
var _menu_debug: MenuButton
var _seed_field: SpinBox
var _nav_stack: Array[String] = []
var _save_message: Label
var _save_list: ItemList
const QUICKSAVE_PATH: String = "user://saves/quicksave.json"
const SAVE_DIR: String = "user://saves"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = GameTheme.build()

	state = NewGameSetup.create_default_game(DEFAULT_SANDBOX_SEED, DEFAULT_SYSTEM_COUNT)
	engine = SimulationEngine.new(state)
	selected_system_id = state.home_system_id
	if state.systems.has(selected_system_id):
		var home_sys: StarSystem = state.systems[selected_system_id]
		if not home_sys.planet_ids.is_empty():
			selected_planet_id = home_sys.planet_ids[0]

	_build_ui()
	_refresh_ui()


func _process(delta: float) -> void:
	if paused or engine == null:
		return

	_tick_accumulator += delta * float(speed_multiplier)
	var steps: int = 0
	while _tick_accumulator >= 1.0 and steps < MAX_TICKS_PER_FRAME:
		_tick_accumulator -= 1.0
		_consume_events(engine.step())
		steps += 1

	# Prevent runaway backlog if a frame stalls longer than MAX_TICKS_PER_FRAME.
	if _tick_accumulator >= float(MAX_TICKS_PER_FRAME):
		_tick_accumulator = 0.0

	if steps > 0:
		_refresh_ui()


func _unhandled_input(event: InputEvent) -> void:
	_shortcut(event)
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_SPACE:
			set_paused(not paused)
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var root_margin: MarginContainer = MarginContainer.new()
	root_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_margin.add_theme_constant_override("margin_left", 8)
	root_margin.add_theme_constant_override("margin_right", 8)
	root_margin.add_theme_constant_override("margin_top", 8)
	root_margin.add_theme_constant_override("margin_bottom", 8)
	add_child(root_margin)

	var main_vbox: VBoxContainer = VBoxContainer.new()
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_margin.add_child(main_vbox)

	_build_top_bar(main_vbox)

	var vertical_split: VSplitContainer = VSplitContainer.new()
	vertical_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vertical_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vertical_split.split_offset = 420
	main_vbox.add_child(vertical_split)

	var middle_split: HSplitContainer = HSplitContainer.new()
	middle_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_split.split_offset = 680
	vertical_split.add_child(middle_split)

	var view_container: PanelContainer = PanelContainer.new()
	view_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_split.add_child(view_container)

	var view_stack: MarginContainer = MarginContainer.new()
	view_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_container.add_child(view_stack)

	galaxy_view = GalaxyView.new()
	galaxy_view.system_selected.connect(_on_galaxy_system_selected)
	galaxy_view.open_system_requested.connect(open_system)
	galaxy_view.move_order_requested.connect(_on_move_order_requested)
	view_stack.add_child(galaxy_view)
	galaxy_map = galaxy_view.map

	charts_scroll = ScrollContainer.new()
	charts_scroll.name = "ChartsScroll"
	charts_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	view_stack.add_child(charts_scroll)
	charts_view = ChartsView.new()
	charts_view.set_recorder(history)
	charts_scroll.add_child(charts_view)

	system_view = SystemView.new()
	system_view.open_system_requested.connect(open_system)
	system_view.open_planet_requested.connect(open_planet)
	system_view.back_to_galaxy_requested.connect(show_galaxy_view)
	system_view.fleet_selected.connect(_on_fleet_selected)
	view_stack.add_child(system_view)

	planet_scroll = ScrollContainer.new()
	planet_scroll.name = "PlanetScroll"
	planet_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	view_stack.add_child(planet_scroll)
	planet_view = PlanetView.new()
	planet_view.bind_engine(engine)
	planet_view.set_history(history)
	planet_view.open_system_requested.connect(open_system)
	planet_view.economy_command_queued.connect(_refresh_ui)
	planet_scroll.add_child(planet_view)

	ship_classes_view = ShipClassesView.new()
	view_stack.add_child(ship_classes_view)

	logistics_scroll = ScrollContainer.new()
	logistics_scroll.name = "LogisticsScroll"
	logistics_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	view_stack.add_child(logistics_scroll)
	logistics_board_view = LogisticsBoardView.new()
	logistics_scroll.add_child(logistics_board_view)

	var right_panel: PanelContainer = PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(300, 0)
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_split.add_child(right_panel)

	fleet_panel = FleetPanel.new()
	fleet_panel.fleet_selected.connect(_on_fleet_selected)
	fleet_panel.move_order_requested.connect(_on_move_order_requested)
	fleet_panel.survey_order_requested.connect(_on_survey_order_requested)
	fleet_panel.logistics_command_queued.connect(_on_fleet_logistics_queued)
	right_panel.add_child(fleet_panel)

	var bottom_panel: PanelContainer = PanelContainer.new()
	bottom_panel.custom_minimum_size = Vector2(0, 140)
	bottom_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vertical_split.add_child(bottom_panel)

	var bottom_box: VBoxContainer = VBoxContainer.new()
	bottom_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_panel.add_child(bottom_box)
	toast_strip = ToastStrip.new()
	toast_strip.toast_activated.connect(_on_toast_activated)
	bottom_box.add_child(toast_strip)
	event_log_panel = EventLogPanel.new()
	event_log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_box.add_child(event_log_panel)


func _build_top_bar(parent: VBoxContainer) -> void:
	var bar_vbox: VBoxContainer = VBoxContainer.new()
	bar_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(bar_vbox)
	_build_menu_bar(bar_vbox)

	var row1: HBoxContainer = HBoxContainer.new()
	row1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_vbox.add_child(row1)

	_clock_label = Label.new()
	_clock_label.text = "Tick 0 (Day 1, 00:00)"
	row1.add_child(_clock_label)

	_pause_button = Button.new()
	_pause_button.text = "Pause"
	_pause_button.toggle_mode = true
	_pause_button.button_pressed = paused
	_pause_button.pressed.connect(func() -> void: set_paused(not paused))
	row1.add_child(_pause_button)

	for speed: int in [1, 2, 5, 10]:
		var speed_btn: Button = Button.new()
		speed_btn.text = "%dx" % speed
		speed_btn.toggle_mode = true
		speed_btn.button_pressed = (speed == speed_multiplier)
		speed_btn.pressed.connect(func() -> void: set_speed_multiplier(speed))
		row1.add_child(speed_btn)
		_speed_buttons[speed] = speed_btn

	var step_btn: Button = Button.new()
	step_btn.text = "+1 Tick"
	step_btn.pressed.connect(step_single_tick)
	row1.add_child(step_btn)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(spacer)

	_seed_label = Label.new()
	_seed_label.text = "Seed: %d" % state.seed
	row1.add_child(_seed_label)

	_reveal_toggle = CheckButton.new()
	_reveal_toggle.text = "Debug: Reveal Galaxy"
	_reveal_toggle.button_pressed = debug_reveal_all
	_reveal_toggle.toggled.connect(set_debug_reveal_all)
	row1.add_child(_reveal_toggle)

	var row2: HBoxContainer = HBoxContainer.new()
	row2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_vbox.add_child(row2)

	var galaxy_btn: Button = Button.new()
	galaxy_btn.text = "Galaxy"
	galaxy_btn.toggle_mode = true
	galaxy_btn.pressed.connect(show_galaxy_view)
	row2.add_child(galaxy_btn)
	_view_buttons["galaxy"] = galaxy_btn

	var system_btn: Button = Button.new()
	system_btn.text = "System"
	system_btn.toggle_mode = true
	system_btn.pressed.connect(func() -> void: open_system(selected_system_id))
	row2.add_child(system_btn)
	_view_buttons["system"] = system_btn

	var planet_btn: Button = Button.new()
	planet_btn.text = "Planet"
	planet_btn.toggle_mode = true
	planet_btn.pressed.connect(func() -> void: open_planet(selected_planet_id))
	row2.add_child(planet_btn)
	_view_buttons["planet"] = planet_btn

	var ship_classes_btn: Button = Button.new()
	ship_classes_btn.text = "Ship Classes"
	ship_classes_btn.toggle_mode = true
	ship_classes_btn.pressed.connect(show_ship_classes_view)
	row2.add_child(ship_classes_btn)
	_view_buttons["ship_classes"] = ship_classes_btn

	var logistics_btn: Button = Button.new()
	logistics_btn.text = "Logistics"
	logistics_btn.toggle_mode = true
	logistics_btn.pressed.connect(show_logistics_board_view)
	row2.add_child(logistics_btn)
	_view_buttons["logistics"] = logistics_btn

	breadcrumb_bar = HBoxContainer.new()
	breadcrumb_bar.name = "BreadcrumbBar"
	breadcrumb_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(breadcrumb_bar)
	_breadcrumb_label = Label.new()
	_breadcrumb_label.visible = false
	breadcrumb_bar.add_child(_breadcrumb_label)

	var row3: HBoxContainer = HBoxContainer.new()
	row3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_vbox.add_child(row3)

	var save_btn: Button = Button.new()
	save_btn.text = "Save"
	save_btn.pressed.connect(quick_save)
	row3.add_child(save_btn)

	var load_btn: Button = Button.new()
	load_btn.text = "Load"
	load_btn.pressed.connect(quick_load)
	row3.add_child(load_btn)

	_save_list = ItemList.new()
	_save_list.name = "SaveFileList"
	_save_list.custom_minimum_size = Vector2(220, 48)
	_save_list.item_selected.connect(_on_save_file_selected)
	row3.add_child(_save_list)

	_save_message = Label.new()
	_save_message.name = "SaveLoadMessage"
	_save_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row3.add_child(_save_message)
	_refresh_save_list()


## Read-only visibility projection from sim/ empire knowledge.
## Debug reveal shows every system; otherwise unknown systems are hidden.
func get_visible_system_ids() -> Array[int]:
	var out: Array[int] = []
	if state == null:
		return out

	var all_keys: Array = state.systems.keys()
	all_keys.sort()
	for raw_id: Variant in all_keys:
		var sys_id: int = int(raw_id)
		if debug_reveal_all or state.get_system_knowledge(sys_id) != ExplorationSystem.KNOWLEDGE_UNKNOWN:
			out.append(sys_id)
	return out


func is_planet_deposits_visible(system_id: int) -> bool:
	return debug_reveal_all or state.get_system_knowledge(system_id) == ExplorationSystem.KNOWLEDGE_SURVEYED


func _can_view_system_planets(system_id: int) -> bool:
	if debug_reveal_all:
		return true
	if state == null:
		return false
	return ExplorationSystem.knowledge_rank(state.get_system_knowledge(system_id)) >= ExplorationSystem.knowledge_rank(ExplorationSystem.KNOWLEDGE_EXPLORED)


func _can_view_planet(planet_id: int) -> bool:
	if state == null or not state.planets.has(planet_id):
		return false
	return _can_view_system_planets((state.planets[planet_id] as Planet).system_id)


func _sync_selected_planet_to_system(system_id: int) -> void:
	if state == null or not state.systems.has(system_id) or not _can_view_system_planets(system_id):
		selected_planet_id = -1
		return
	var sys: StarSystem = state.systems[system_id]
	if sys.planet_ids.is_empty():
		selected_planet_id = -1
	elif not sys.planet_ids.has(selected_planet_id):
		selected_planet_id = sys.planet_ids[0]


func set_debug_reveal_all(enabled: bool) -> void:
	debug_reveal_all = enabled
	if _reveal_toggle != null and _reveal_toggle.button_pressed != enabled:
		_reveal_toggle.button_pressed = enabled
	if not enabled and state != null:
		var visible_ids: Array[int] = get_visible_system_ids()
		if not visible_ids.has(selected_system_id):
			selected_system_id = state.home_system_id
			_sync_selected_planet_to_system(selected_system_id)
			if active_view == "system" or active_view == "planet":
				active_view = "galaxy"
		elif not _can_view_system_planets(selected_system_id) or (selected_planet_id != -1 and not _can_view_planet(selected_planet_id)):
			_sync_selected_planet_to_system(selected_system_id)
			if active_view == "planet":
				active_view = "system"
	_refresh_ui()


func set_paused(is_paused: bool) -> void:
	paused = is_paused
	if paused:
		_tick_accumulator = 0.0
	_refresh_ui()


func set_speed_multiplier(mult: int) -> void:
	speed_multiplier = maxi(1, mult)
	_refresh_time_controls()


func step_single_tick() -> void:
	if engine == null:
		return
	_consume_events(engine.step())
	_refresh_ui()


func _consume_events(events: Array) -> void:
	if history != null:
		history.sample(state, debug_reveal_all)
	if toast_strip != null:
		toast_strip.push_events(events, state, debug_reveal_all)


func show_ship_classes_view() -> void:
	active_view = "ship_classes"
	_refresh_ui()


func show_logistics_board_view() -> void:
	active_view = "logistics"
	_refresh_ui()


func show_galaxy_view() -> void:
	active_view = "galaxy"
	_refresh_ui()


func open_system(system_id: int) -> void:
	if not debug_reveal_all and state.get_system_knowledge(system_id) == ExplorationSystem.KNOWLEDGE_UNKNOWN:
		_refresh_ui()
		return
	if state.systems.has(system_id):
		selected_system_id = system_id
		_sync_selected_planet_to_system(system_id)
	active_view = "system"
	_refresh_ui()


func open_planet(planet_id: int) -> void:
	if not debug_reveal_all and not _can_view_planet(planet_id):
		_refresh_ui()
		return
	if state.planets.has(planet_id):
		selected_planet_id = planet_id
		var planet: Planet = state.planets[planet_id]
		selected_system_id = planet.system_id
	active_view = "planet"
	_refresh_ui()


func _on_galaxy_system_selected(system_id: int) -> void:
	selected_system_id = system_id
	_sync_selected_planet_to_system(system_id)
	_refresh_ui()


func _on_fleet_selected(fleet_id: int) -> void:
	selected_fleet_id = fleet_id
	_refresh_ui()


func _on_move_order_requested(fleet_id: int, destination_system_id: int) -> void:
	if engine == null:
		return
	engine.enqueue_move_fleet(state.tick, fleet_id, destination_system_id)
	_refresh_ui()
	if paused:
		fleet_panel.show_queued_hint(state.tick)


func _on_fleet_logistics_queued() -> void:
	_refresh_ui()
	if paused:
		fleet_panel.show_queued_hint(state.tick)


func _on_survey_order_requested(fleet_id: int) -> void:
	if engine == null:
		return
	engine.enqueue_survey_system(state.tick, fleet_id)
	_refresh_ui()
	if paused:
		fleet_panel.show_queued_hint(state.tick)


func _refresh_time_controls() -> void:
	if _pause_button != null:
		_pause_button.button_pressed = paused
		_pause_button.text = "Paused" if paused else "Pause"
	for speed_key: Variant in _speed_buttons.keys():
		var speed: int = int(speed_key)
		var btn: Button = _speed_buttons[speed_key] as Button
		btn.button_pressed = (speed == speed_multiplier)


func _refresh_ui() -> void:
	if state == null or engine == null:
		return

	var day: int = (state.tick / 24) + 1
	var hour: int = state.tick % 24
	_clock_label.text = "Tick %d (Day %d, %02d:00)" % [state.tick, day, hour]
	_seed_label.text = "Seed: %d" % state.seed
	_refresh_time_controls()

	if not debug_reveal_all:
		if selected_planet_id != -1 and not _can_view_planet(selected_planet_id):
			selected_planet_id = -1
			if active_view == "planet":
				active_view = "galaxy"
		if selected_planet_id == -1 and _can_view_system_planets(selected_system_id):
			_sync_selected_planet_to_system(selected_system_id)

	var visible_ids: Array[int] = get_visible_system_ids()
	var visible_set: Dictionary = {}
	for sys_id: int in visible_ids:
		visible_set[sys_id] = true

	galaxy_view.visible = (active_view == "galaxy")
	if charts_scroll != null:
		charts_scroll.visible = (active_view == "charts")
		charts_view.visible = charts_scroll.visible
	system_view.visible = (active_view == "system")
	planet_view.visible = (active_view == "planet")
	planet_scroll.visible = planet_view.visible
	ship_classes_view.visible = (active_view == "ship_classes")
	logistics_scroll.visible = (active_view == "logistics")
	logistics_board_view.visible = logistics_scroll.visible

	for view_key: Variant in _view_buttons.keys():
		var btn: Button = _view_buttons[view_key] as Button
		btn.button_pressed = (str(view_key) == active_view)
	(_view_buttons["planet"] as Button).disabled = not _can_view_planet(selected_planet_id)

	_update_breadcrumb()

	if active_view == "galaxy":
		galaxy_view.set_selected_fleet(selected_fleet_id)
		galaxy_view.refresh(state, visible_ids, selected_system_id, debug_reveal_all)
	elif active_view == "charts":
		charts_view.refresh()
	elif active_view == "system":
		system_view.refresh(
			state,
			selected_system_id,
			visible_set,
			is_planet_deposits_visible(selected_system_id),
			debug_reveal_all
		)
	elif active_view == "planet":
		var planet_sys_id: int = selected_system_id
		if state.planets.has(selected_planet_id):
			planet_sys_id = (state.planets[selected_planet_id] as Planet).system_id
		planet_view.refresh(
			state,
			selected_planet_id,
			is_planet_deposits_visible(planet_sys_id)
		)
	elif active_view == "ship_classes":
		ship_classes_view.refresh(state)
	elif active_view == "logistics":
		logistics_board_view.refresh(state, engine)

	fleet_panel.refresh(state, engine, visible_ids, selected_fleet_id, paused, debug_reveal_all)
	event_log_panel.refresh(state, debug_reveal_all)


func _update_breadcrumb() -> void:
	if breadcrumb_bar == null:
		return
	for child: Node in breadcrumb_bar.get_children():
		if child != _breadcrumb_label:
			breadcrumb_bar.remove_child(child)
			child.queue_free()
	var galaxy: Button = Button.new()
	galaxy.text = "Galaxy"
	galaxy.flat = true
	galaxy.pressed.connect(show_galaxy_view)
	breadcrumb_bar.add_child(galaxy)
	if (active_view == "system" or active_view == "planet") and state.systems.has(selected_system_id):
		_add_crumb_separator()
		var sys: StarSystem = state.systems[selected_system_id]
		var sys_btn: Button = Button.new()
		sys_btn.text = sys.name
		sys_btn.flat = true
		sys_btn.pressed.connect(open_system.bind(sys.id))
		breadcrumb_bar.add_child(sys_btn)
	if active_view == "planet" and state.planets.has(selected_planet_id):
		_add_crumb_separator()
		var planet: Planet = state.planets[selected_planet_id]
		var planet_btn: Button = Button.new()
		planet_btn.text = planet.name
		planet_btn.flat = true
		planet_btn.pressed.connect(open_planet.bind(planet.id))
		breadcrumb_bar.add_child(planet_btn)
	if active_view == "ship_classes" or active_view == "logistics" or active_view == "charts":
		_add_crumb_separator()
		var other: Label = Label.new()
		other.text = {"ship_classes": "Ship Classes", "logistics": "Logistics", "charts": "Charts"}[active_view]
		breadcrumb_bar.add_child(other)


func _add_crumb_separator() -> void:
	var sep: Label = Label.new()
	sep.text = "▸"
	breadcrumb_bar.add_child(sep)


func quick_save() -> void:
	if state == null:
		return
	var err: Error = SaveSystem.save_to_file(state, QUICKSAVE_PATH)
	if err != OK:
		_save_message.text = "Save failed."
		return
	_save_message.text = "Saved tick %d." % state.tick
	_refresh_save_list()


func quick_load() -> void:
	_load_save_path(QUICKSAVE_PATH)


func _on_save_file_selected(index: int) -> void:
	if _save_list == null or index < 0 or index >= _save_list.item_count:
		return
	_load_save_path(SAVE_DIR.path_join(_save_list.get_item_text(index)))


func _load_save_path(path: String) -> void:
	var result: Dictionary = SaveSystem.load_from_file(path)
	if not bool(result.get("ok", false)):
		_save_message.text = str(result.get("error", "Load failed."))
		return
	var loaded: WorldState = result.get("state") as WorldState
	if loaded == null:
		_save_message.text = "Load failed."
		return
	state = loaded
	engine.set_state(loaded)
	if planet_view != null:
		planet_view.bind_engine(engine)
	_reset_view_state()
	_save_message.text = "Loaded tick %d." % state.tick
	_refresh_save_list()
	_refresh_ui()


func _refresh_save_list() -> void:
	if _save_list == null:
		return
	_save_list.clear()
	var dir: DirAccess = DirAccess.open(SAVE_DIR)
	if dir == null:
		return
	var names: Array[String] = []
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.ends_with(".json"):
			names.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	names.sort()
	for name: String in names:
		_save_list.add_item(name)


func _build_menu_bar(parent: VBoxContainer) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "MenuBar"
	parent.add_child(row)

	_menu_game = MenuButton.new()
	_menu_game.text = "Game"
	row.add_child(_menu_game)
	var game: PopupMenu = _menu_game.get_popup()
	game.add_item("New Game", 0)
	game.add_item("Save", 1)
	game.add_item("Quit", 3)
	var load_menu: PopupMenu = PopupMenu.new()
	load_menu.name = "LoadMenu"
	game.add_child(load_menu)
	game.add_submenu_item("Load", "LoadMenu", 2)
	load_menu.id_pressed.connect(func(id: int) -> void:
		_load_save_path(SAVE_DIR.path_join(load_menu.get_item_text(id)))
	)
	game.about_to_popup.connect(func() -> void:
		load_menu.clear()
		var dir: DirAccess = DirAccess.open(SAVE_DIR)
		if dir == null:
			return
		var names: Array[String] = []
		for file_name: String in dir.get_files():
			if file_name.ends_with(".json"):
				names.append(file_name)
		names.sort()
		for i: int in names.size():
			load_menu.add_item(names[i], i)
	)
	game.id_pressed.connect(func(id: int) -> void:
		match id:
			0:
				new_game(int(_seed_field.value))
			1:
				quick_save()
			3:
				get_tree().quit()
	)

	_seed_field = SpinBox.new()
	_seed_field.name = "NewGameSeed"
	_seed_field.min_value = 0
	_seed_field.max_value = 999999
	_seed_field.value = DEFAULT_SANDBOX_SEED
	_seed_field.prefix = "Seed "
	row.add_child(_seed_field)

	_menu_view = MenuButton.new()
	_menu_view.text = "View"
	row.add_child(_menu_view)
	var view: PopupMenu = _menu_view.get_popup()
	var view_names: Array[String] = ["Galaxy", "System", "Planet", "Ship Classes", "Logistics", "Charts"]
	for i: int in view_names.size():
		view.add_item(view_names[i], i)
	view.id_pressed.connect(func(id: int) -> void:
		match id:
			0:
				show_galaxy_view()
			1:
				open_system(selected_system_id if selected_system_id != -1 else state.home_system_id)
			2:
				open_planet(selected_planet_id)
			3:
				show_ship_classes_view()
			4:
				show_logistics_board_view()
			5:
				show_charts_view()
	)

	_menu_debug = MenuButton.new()
	_menu_debug.text = "Debug"
	row.add_child(_menu_debug)
	var debug: PopupMenu = _menu_debug.get_popup()
	debug.add_check_item("Reveal Galaxy", 0)
	debug.set_item_checked(0, debug_reveal_all)
	debug.id_pressed.connect(func(_id: int) -> void:
		set_debug_reveal_all(not debug_reveal_all)
		debug.set_item_checked(0, debug_reveal_all)
	)


func show_charts_view() -> void:
	active_view = "charts"
	_refresh_ui()


func breadcrumb_text() -> String:
	if breadcrumb_bar == null:
		return ""
	var parts: Array[String] = []
	for child: Node in breadcrumb_bar.get_children():
		if child is Button:
			parts.append((child as Button).text)
		elif child is Label and (child as Label).visible and (child as Label).text.strip_edges() not in [">", ""]:
			parts.append((child as Label).text)
	return " ▸ ".join(parts)


func new_game(seed_value: int) -> void:
	state = NewGameSetup.create_default_game(seed_value, DEFAULT_SYSTEM_COUNT)
	engine = SimulationEngine.new(state)
	if planet_view != null:
		planet_view.bind_engine(engine)
	_reset_view_state()
	if _seed_label != null:
		_seed_label.text = "Seed: %d" % state.seed
	_refresh_ui()


func _reset_view_state() -> void:
	selected_system_id = -1
	selected_planet_id = -1
	selected_fleet_id = -1
	active_view = "galaxy"
	_nav_stack.clear()
	_tick_accumulator = 0.0
	if history != null:
		history.clear()
	if toast_strip != null:
		toast_strip.clear()
	if galaxy_map != null:
		galaxy_map.center_on_home()
	if galaxy_view != null:
		galaxy_view.set_list_mode(false)


func _on_toast_activated(kind: String, id: int) -> void:
	if kind == "planet":
		open_planet(id)
	elif kind == "fleet":
		selected_fleet_id = id
		_refresh_ui()


func _shortcut(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_1:
			set_speed_multiplier(1)
		KEY_2:
			set_speed_multiplier(2)
		KEY_3:
			set_speed_multiplier(5)
		KEY_G:
			show_galaxy_view()
		KEY_L:
			show_logistics_board_view()
		KEY_C:
			show_charts_view()
		KEY_F5:
			quick_save()
		KEY_F9:
			quick_load()
		KEY_ESCAPE:
			_go_back()
		_:
			return
	get_viewport().set_input_as_handled()


func _go_back() -> void:
	if active_view == "planet":
		open_system(selected_system_id)
	elif active_view != "galaxy":
		show_galaxy_view()
