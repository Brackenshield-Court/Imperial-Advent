class_name HeartbeatSystem
extends RefCounted


static func step(state: WorldState) -> void:
	state.last_heartbeat_roll = state.rng.randi()
