extends SceneTree
## Slice 2 scale test. Expected to FAIL until Slice 2 is built.

const GENERATOR: String = "res://sim/generation/galaxy_generator.gd"
const SYSTEM_COUNT: int = 2000
const TICKS: int = 10000
const GENERATION_BUDGET_MS: int = 10000
const TICK_BUDGET_MS: int = 2000


func _init() -> void:
	var failures: Array[String] = []
	if not ResourceLoader.exists(GENERATOR):
		failures.append("%s not found (expected until Slice 2 is built)" % GENERATOR)
	else:
		var state: WorldState = WorldState.new(7)
		var start: int = Time.get_ticks_msec()
		(load(GENERATOR) as GDScript).call("generate", state, SYSTEM_COUNT)
		var generation_ms: int = Time.get_ticks_msec() - start

		var engine: SimulationEngine = SimulationEngine.new(state)
		start = Time.get_ticks_msec()
		for _i: int in TICKS:
			engine.step()
		var tick_ms: int = Time.get_ticks_msec() - start

		print("Generation: %d ms (budget %d)" % [generation_ms, GENERATION_BUDGET_MS])
		print("%d ticks: %d ms (budget %d)" % [TICKS, tick_ms, TICK_BUDGET_MS])
		if state.systems.size() != SYSTEM_COUNT:
			failures.append("Expected %d systems, got %d" % [SYSTEM_COUNT, state.systems.size()])
		if _reachable(state) != SYSTEM_COUNT:
			failures.append("Large galaxy is not fully connected")
		if generation_ms > GENERATION_BUDGET_MS:
			failures.append("Generation over budget")
		if tick_ms > TICK_BUDGET_MS:
			failures.append("Ticks over budget: is something looping over every system?")

	for f: String in failures:
		printerr("FAILURE: %s" % f)
	print("PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)


func _reachable(state: WorldState) -> int:
	if state.systems.is_empty():
		return 0
	var first: int = state.systems.keys()[0]
	var seen: Dictionary = {first: true}
	var queue: Array[int] = [first]
	var index: int = 0
	while index < queue.size():
		var system: StarSystem = state.systems[queue[index]]
		index += 1
		for lane_id: int in system.lane_ids:
			var lane: Lane = state.lanes[lane_id]
			var other: int = lane.system_b_id if lane.system_a_id == system.id else lane.system_a_id
			if not seen.has(other):
				seen[other] = true
				queue.append(other)
	return seen.size()
