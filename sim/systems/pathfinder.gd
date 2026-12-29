class_name Pathfinder
extends RefCounted
## Deterministic shortest-path routing over hyperlanes using StarSystem.lane_ids.


static func _lane_cost(lane: Lane) -> int:
	return lane.travel_ticks


static func copy_route(route: Array[Dictionary]) -> Array[Dictionary]:
	var copied: Array[Dictionary] = []
	for hop: Dictionary in route:
		copied.append(hop.duplicate(true))
	return copied


static func find_direct_lane(
	state: WorldState,
	from_system_id: int,
	to_system_id: int
) -> Lane:
	if not state.systems.has(from_system_id):
		return null
	var origin: StarSystem = state.systems[from_system_id]
	var sorted_lane_ids: Array[int] = origin.lane_ids.duplicate()
	sorted_lane_ids.sort()
	for lane_id: int in sorted_lane_ids:
		if not state.lanes.has(lane_id):
			continue
		var candidate: Lane = state.lanes[lane_id]
		if candidate.other_system(from_system_id) == to_system_id:
			return candidate
	return null


static func find_route(
	state: WorldState,
	origin_id: int,
	destination_id: int,
	exclude: Callable = Callable()
) -> Array[Dictionary]:
	if origin_id == destination_id:
		return []
	if not state.systems.has(origin_id) or not state.systems.has(destination_id):
		return []
	var has_filter: bool = exclude.is_valid()
	if has_filter and bool(exclude.call(origin_id, -1)):
		return []

	# Binary min-heap entries: [total_ticks, hops, system_id]
	var heap: Array[Array] = [[0, 0, origin_id]]
	var best_ticks: Dictionary = {origin_id: 0}
	var best_hops: Dictionary = {origin_id: 0}
	var parent_system: Dictionary = {}
	var parent_lane: Dictionary = {}
	var settled: Dictionary = {}

	while not heap.is_empty():
		var current: Array = _heap_pop(heap, parent_system, parent_lane)
		var cur_ticks: int = int(current[0])
		var cur_hops: int = int(current[1])
		var cur_id: int = int(current[2])

		if settled.has(cur_id):
			continue
		if cur_ticks != int(best_ticks.get(cur_id, -1)) or cur_hops != int(best_hops.get(cur_id, -1)):
			continue
		settled[cur_id] = true

		if cur_id == destination_id:
			break

		if not state.systems.has(cur_id):
			continue
		var system: StarSystem = state.systems[cur_id]
		var sorted_lane_ids: Array[int] = system.lane_ids.duplicate()
		sorted_lane_ids.sort()

		for lane_id: int in sorted_lane_ids:
			if not state.lanes.has(lane_id):
				continue
			var lane: Lane = state.lanes[lane_id]
			var next_id: int = lane.other_system(cur_id)
			if next_id == -1 or not state.systems.has(next_id):
				continue
			if settled.has(next_id):
				continue
			if has_filter and bool(exclude.call(next_id, lane_id)):
				continue

			var cand_ticks: int = cur_ticks + _lane_cost(lane)
			var cand_hops: int = cur_hops + 1

			var is_better: bool = false
			if not best_ticks.has(next_id):
				is_better = true
			else:
				var prev_best_ticks: int = int(best_ticks[next_id])
				var prev_best_hops: int = int(best_hops[next_id])
				if cand_ticks < prev_best_ticks:
					is_better = true
				elif cand_ticks == prev_best_ticks and cand_hops < prev_best_hops:
					is_better = true
				elif cand_ticks == prev_best_ticks and cand_hops == prev_best_hops:
					var cand_sig: Array[int] = _build_signature(cur_id, lane_id, next_id, parent_system, parent_lane)
					var prev_sig: Array[int] = _build_signature_from_node(next_id, parent_system, parent_lane)
					if _sig_less(cand_sig, prev_sig):
						is_better = true

			if is_better:
				best_ticks[next_id] = cand_ticks
				best_hops[next_id] = cand_hops
				parent_system[next_id] = cur_id
				parent_lane[next_id] = lane_id
				_heap_push(heap, [cand_ticks, cand_hops, next_id], parent_system, parent_lane)

	if not parent_system.has(destination_id):
		return []

	var route: Array[Dictionary] = []
	var walk_id: int = destination_id
	while walk_id != origin_id:
		var prev_id: int = int(parent_system[walk_id])
		var lane_id: int = int(parent_lane[walk_id])
		var lane: Lane = state.lanes[lane_id]
		route.append({
			"from_system_id": prev_id,
			"to_system_id": walk_id,
			"lane_id": lane_id,
			"travel_ticks": _lane_cost(lane),
		})
		walk_id = prev_id
	route.reverse()
	return route


static func _build_signature_from_node(
	node_id: int,
	parent_system: Dictionary,
	parent_lane: Dictionary
) -> Array[int]:
	var pairs: Array[int] = []
	var walk_id: int = node_id
	while parent_system.has(walk_id):
		var lane_id: int = int(parent_lane[walk_id])
		pairs.append(walk_id)
		pairs.append(lane_id)
		walk_id = int(parent_system[walk_id])
	pairs.reverse()
	return pairs


static func _build_signature(
	prev_id: int,
	last_lane_id: int,
	next_id: int,
	parent_system: Dictionary,
	parent_lane: Dictionary
) -> Array[int]:
	var sig: Array[int] = _build_signature_from_node(prev_id, parent_system, parent_lane)
	sig.append(last_lane_id)
	sig.append(next_id)
	return sig


static func _sig_less(a: Array[int], b: Array[int]) -> bool:
	var n: int = mini(a.size(), b.size())
	for i: int in n:
		if a[i] != b[i]:
			return a[i] < b[i]
	return a.size() < b.size()


static func _node_less(
	a: Array,
	b: Array,
	parent_system: Dictionary,
	parent_lane: Dictionary
) -> bool:
	var a_ticks: int = int(a[0])
	var b_ticks: int = int(b[0])
	if a_ticks != b_ticks:
		return a_ticks < b_ticks
	var a_hops: int = int(a[1])
	var b_hops: int = int(b[1])
	if a_hops != b_hops:
		return a_hops < b_hops
	var a_id: int = int(a[2])
	var b_id: int = int(b[2])
	if a_id == b_id:
		return false
	var sig_a: Array[int] = _build_signature_from_node(a_id, parent_system, parent_lane)
	var sig_b: Array[int] = _build_signature_from_node(b_id, parent_system, parent_lane)
	return _sig_less(sig_a, sig_b)


static func _heap_push(
	heap: Array[Array],
	item: Array,
	parent_system: Dictionary,
	parent_lane: Dictionary
) -> void:
	heap.append(item)
	var idx: int = heap.size() - 1
	while idx > 0:
		var parent_idx: int = (idx - 1) / 2
		if _node_less(heap[idx], heap[parent_idx], parent_system, parent_lane):
			var tmp: Array = heap[parent_idx]
			heap[parent_idx] = heap[idx]
			heap[idx] = tmp
			idx = parent_idx
		else:
			break


static func _heap_pop(
	heap: Array[Array],
	parent_system: Dictionary,
	parent_lane: Dictionary
) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var idx: int = 0
		var size: int = heap.size()
		while true:
			var left: int = idx * 2 + 1
			var right: int = idx * 2 + 2
			var smallest: int = idx
			if left < size and _node_less(heap[left], heap[smallest], parent_system, parent_lane):
				smallest = left
			if right < size and _node_less(heap[right], heap[smallest], parent_system, parent_lane):
				smallest = right
			if smallest != idx:
				var tmp: Array = heap[idx]
				heap[idx] = heap[smallest]
				heap[smallest] = tmp
				idx = smallest
			else:
				break
	return top
