extends SceneTree


func _parse_seed() -> int:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for arg: String in args:
		if arg.begins_with("--seed="):
			return int(arg.trim_prefix("--seed="))
	return 42


func _init() -> void:
	var galaxy_seed: int = _parse_seed()
	var system_count: int = 30

	var state: WorldState = WorldState.new(galaxy_seed)
	GalaxyGenerator.generate(state, system_count)

	print("=== Imperial Advent Galaxy Dump (seed=%d) ===" % galaxy_seed)
	print("Systems: %d | Lanes: %d | Planets: %d | Home System ID: %d" % [
		state.systems.size(),
		state.lanes.size(),
		state.planets.size(),
		state.home_system_id,
	])
	print("")

	var sys_ids: Array = state.systems.keys()
	sys_ids.sort()
	for sys_id_var: Variant in sys_ids:
		var sys: StarSystem = state.systems[int(sys_id_var)]
		var home_tag: String = " [HOME]" if sys.id == state.home_system_id else ""
		var neighbor_parts: Array[String] = []
		for lane_id: int in sys.lane_ids:
			var lane: Lane = state.lanes[lane_id]
			var other_id: int = lane.system_b_id if lane.system_a_id == sys.id else lane.system_a_id
			var other_sys: StarSystem = state.systems[other_id]
			neighbor_parts.append("%s(#%d, d=%d, t=%d)" % [other_sys.name, other_id, lane.distance, lane.travel_ticks])
		print("[%02d] %s%s (%.1f, %.1f) -> lanes: %s" % [
			sys.id,
			sys.name,
			home_tag,
			sys.position.x,
			sys.position.y,
			", ".join(neighbor_parts),
		])
		for planet_id: int in sys.planet_ids:
			var p: Planet = state.planets[planet_id]
			var dep_parts: Array[String] = []
			var dep_keys: Array = p.deposits.keys()
			dep_keys.sort()
			for res_id_var: Variant in dep_keys:
				var res_id: String = str(res_id_var)
				dep_parts.append("%s:%d" % [res_id, int(p.deposits[res_id])])
			var dep_text: String = ", ".join(dep_parts) if not dep_parts.is_empty() else "none"
			print("     orbit %d: %s (%s, size %d) [%s]" % [
				p.orbit_index,
				p.name,
				p.planet_type,
				p.size,
				dep_text,
			])

	quit(0)
