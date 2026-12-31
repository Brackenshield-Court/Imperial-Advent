class_name ShipClassesView
extends VBoxContainer
## Read-only list of all registered ship designs.

var _list: VBoxContainer


func _init() -> void:
	name = "ShipClassesView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var header: Label = Label.new()
	header.text = "Ship Classes"
	add_child(header)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)


func _add_label(parent: Node, text: String) -> void:
	var label: Label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)


func refresh(state: WorldState) -> void:
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()

	if state == null or state.ship_designs.is_empty():
		_add_label(_list, "No ship designs registered")
		return

	var ids: Array = state.ship_designs.keys()
	ids.sort()
	for index: int in ids.size():
		var id: int = int(ids[index])
		var design: ShipDesign = state.ship_designs[ids[index]] as ShipDesign
		if index > 0:
			_list.add_child(HSeparator.new())
		var entry: VBoxContainer = VBoxContainer.new()
		entry.name = "ShipDesign_%d" % id
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_list.add_child(entry)

		var cost: Array[String] = []
		var resource_keys: Array = design.build_cost.keys()
		resource_keys.sort()
		for key: Variant in resource_keys:
			cost.append("%s %d" % [str(key), int(design.build_cost[key])])

		var role_text: String = design.role if not design.role.is_empty() else "unspecified"
		_add_label(entry, design.name)
		_add_label(entry, "Role: %s" % role_text)
		var scale_names: Array[String] = ["Small", "Medium", "Large", "Capital"]
		var scale_index: int = clampi(design.hull_scale, 1, 4) - 1
		_add_label(entry, "Hull scale: %d (%s)" % [design.hull_scale, scale_names[scale_index]])
		_add_label(entry, "Cost: %s" % (", ".join(cost) if not cost.is_empty() else "none"))
		_add_label(entry, "Build time: %d ticks" % design.build_ticks)
		_add_label(entry, "Cargo: %d" % design.cargo_capacity)
		_add_label(entry, "Fuel capacity: %d" % design.fuel_capacity)
		_add_label(entry, "Fuel burn: %d per jump" % design.fuel_burn_per_jump)
		_add_label(entry, "Range: %d jumps" % design.max_jumps())
