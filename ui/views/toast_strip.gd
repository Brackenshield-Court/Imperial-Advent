class_name ToastStrip
extends VBoxContainer
## Notification strip fed by the events returned from SimulationEngine.step().

signal toast_activated(kind: String, id: int)

const MAX_TOASTS: int = 5
const IMPORTANT: Array[String] = [
	"ShipCompleted",
	"PlanetColonized",
	"HaulerStuck",
	"ReinforcementStranded",
	"FleetOverTemplate",
	"OrderRejected",
]

var _toasts: Array[Button] = []


func _init() -> void:
	name = "ToastStrip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Shows a UI message, such as a save or load result, as a toast.
func push_message(text: String) -> void:
	if text.is_empty():
		return
	_add_toast(text, "message", -1)


func toast_count() -> int:
	return _toasts.size()


func clear() -> void:
	for t: Button in _toasts:
		remove_child(t)
		t.queue_free()
	_toasts.clear()


func push_events(events: Array, state: WorldState, reveal_all: bool) -> void:
	for ev: Variant in events:
		if ev is SimEvent:
			_push_event(ev as SimEvent, state, reveal_all)


func _visible_system(state: WorldState, system_id: int, reveal_all: bool) -> bool:
	return reveal_all or state.get_system_knowledge(system_id) != ExplorationSystem.KNOWLEDGE_UNKNOWN


func _push_event(ev: SimEvent, state: WorldState, reveal_all: bool) -> void:
	if not IMPORTANT.has(ev.event_type):
		return
	var data: Dictionary = ev.data
	var text: String = ""
	var kind: String = ""
	var id: int = -1
	match ev.event_type:
		"ShipCompleted":
			var planet_id: int = int(data.get("planet_id", -1))
			if state.planets.has(planet_id):
				var planet: Planet = state.planets[planet_id] as Planet
				if not _visible_system(state, planet.system_id, reveal_all):
					return
				text = "Ship completed: %s at %s" % [str(data.get("ship_class_id", "ship")), planet.name]
				kind = "planet"
				id = planet_id
		"PlanetColonized":
			var colony_id: int = int(data.get("planet_id", -1))
			if state.planets.has(colony_id):
				var colony: Planet = state.planets[colony_id] as Planet
				if not _visible_system(state, colony.system_id, reveal_all):
					return
				text = "Colony founded: %s" % colony.name
				kind = "planet"
				id = colony_id
		"HaulerStuck", "ReinforcementStranded", "FleetOverTemplate":
			var fleet_id: int = int(data.get("fleet_id", -1))
			if not state.fleets.has(fleet_id):
				return
			var fleet: Fleet = state.fleets[fleet_id] as Fleet
			if not fleet.in_transit and not _visible_system(state, fleet.system_id, reveal_all):
				return
			if ev.event_type == "HaulerStuck":
				text = "Hauler stuck: %s" % fleet.name
			elif ev.event_type == "ReinforcementStranded":
				text = "Reinforcement stranded: %s" % fleet.name
			else:
				text = "Fleet over template: %s (%s)" % [fleet.name, str(data.get("class_id", ""))]
			kind = "fleet"
			id = fleet_id
		"OrderRejected":
			text = "Order rejected: %s" % str(data.get("reason", ""))
			if data.has("fleet_id") and state.fleets.has(int(data["fleet_id"])):
				kind = "fleet"
				id = int(data["fleet_id"])
			elif data.has("planet_id") and state.planets.has(int(data["planet_id"])):
				kind = "planet"
				id = int(data["planet_id"])
	if text == "":
		return
	_add_toast(text, kind, id)


func _add_toast(text: String, kind: String, id: int) -> void:
	var button: Button = Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.pressed.connect(func() -> void:
		toast_activated.emit(kind, id)
		_remove(button)
	)
	add_child(button)
	_toasts.append(button)
	while _toasts.size() > MAX_TOASTS:
		_remove(_toasts[0])


func _remove(button: Button) -> void:
	if _toasts.has(button):
		_toasts.erase(button)
		remove_child(button)
		button.queue_free()
