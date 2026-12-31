class_name ChartsView
extends VBoxContainer
## Line charts drawn with _draw() from the UI-side HistoryRecorder.

var _recorder: HistoryRecorder
var _legend: HBoxContainer
var _hidden_resources: Dictionary = {}
var _stock_chart: ChartCanvas
var _energy_chart: ChartCanvas
var _count_chart: ChartCanvas


class ChartCanvas extends Control:
	var title: String = ""
	var series: Array[Dictionary] = []
	var ticks: Array[int] = []
	var hover_x: float = -1.0

	func _init(p_title: String) -> void:
		title = p_title
		custom_minimum_size = Vector2(300, 150)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			hover_x = (event as InputEventMouseMotion).position.x
			queue_redraw()

	func _draw() -> void:
		var font: Font = get_theme_default_font()
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.07, 0.11))
		draw_string(font, Vector2(8, 16), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.86, 0.89, 0.94))
		var plot: Rect2 = Rect2(Vector2(48, 24), size - Vector2(64, 44))
		draw_rect(plot, Color(0.18, 0.22, 0.32), false, 1.0)
		var lo: float = 0.0
		var hi: float = 1.0
		var any: bool = false
		for s: Dictionary in series:
			for v: float in s["values"]:
				if not any:
					lo = v
					hi = v
					any = true
				lo = minf(lo, v)
				hi = maxf(hi, v)
		if hi - lo < 0.001:
			hi = lo + 1.0
		draw_string(font, Vector2(4, plot.position.y + 10), str(snappedf(hi, 0.1)), HORIZONTAL_ALIGNMENT_LEFT, 42, 11, Color(0.6, 0.65, 0.75))
		draw_string(font, Vector2(4, plot.end.y), str(snappedf(lo, 0.1)), HORIZONTAL_ALIGNMENT_LEFT, 42, 11, Color(0.6, 0.65, 0.75))
		if not ticks.is_empty():
			draw_string(font, Vector2(plot.position.x, size.y - 4), "t%d" % ticks[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.65, 0.75))
			draw_string(font, Vector2(plot.end.x - 40, size.y - 4), "t%d" % ticks[-1], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.65, 0.75))
		var n: int = ticks.size()
		for s: Dictionary in series:
			var values: Array = s["values"]
			var pts: PackedVector2Array = PackedVector2Array()
			for i: int in values.size():
				var x: float = plot.position.x + (plot.size.x * float(i) / float(maxi(1, n - 1)))
				var y: float = plot.end.y - plot.size.y * (float(values[i]) - lo) / (hi - lo)
				pts.append(Vector2(x, y))
			if pts.size() >= 2:
				draw_polyline(pts, s["color"], 1.5)
			elif pts.size() == 1:
				draw_circle(pts[0], 2.0, s["color"])
		if hover_x >= plot.position.x and hover_x <= plot.end.x and n > 0:
			var idx: int = clampi(int(round((hover_x - plot.position.x) / maxf(plot.size.x, 1.0) * float(maxi(1, n - 1)))), 0, n - 1)
			var hx: float = plot.position.x + plot.size.x * float(idx) / float(maxi(1, n - 1))
			draw_line(Vector2(hx, plot.position.y), Vector2(hx, plot.end.y), Color(1, 1, 1, 0.3), 1.0)
			var parts: Array[String] = ["t%d" % ticks[idx]]
			for s: Dictionary in series:
				var values: Array = s["values"]
				if idx < values.size():
					parts.append("%s %s" % [str(s["name"]), str(snappedf(float(values[idx]), 0.1))])
			draw_string(font, Vector2(plot.position.x + 6, plot.position.y + 14), "  ".join(parts), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func _init() -> void:
	name = "ChartsView"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_FILL
	var title: Label = Label.new()
	title.text = "Charts (sampled every 6 ticks; history is not saved)"
	add_child(title)
	_legend = HBoxContainer.new()
	_legend.name = "ChartLegend"
	add_child(_legend)
	_stock_chart = ChartCanvas.new("Stockpile per resource")
	add_child(_stock_chart)
	_energy_chart = ChartCanvas.new("Energy produced vs consumed")
	add_child(_energy_chart)
	_count_chart = ChartCanvas.new("Colonies and fleets")
	add_child(_count_chart)


func set_recorder(recorder: HistoryRecorder) -> void:
	_recorder = recorder


func point_counts() -> Dictionary:
	return {
		"stockpile": _stock_chart.ticks.size(),
		"energy": _energy_chart.ticks.size(),
		"counts": _count_chart.ticks.size(),
	}


func refresh() -> void:
	var samples: Array[Dictionary] = _recorder.samples if _recorder != null else [] as Array[Dictionary]
	var ticks: Array[int] = []
	var resources: Dictionary = {}
	for s: Dictionary in samples:
		ticks.append(int(s.get("tick", 0)))
		for r: Variant in (s.get("stock", {}) as Dictionary).keys():
			resources[str(r)] = true
	var names: Array = resources.keys()
	names.sort()

	for child: Node in _legend.get_children():
		_legend.remove_child(child)
		child.queue_free()
	var stock_series: Array[Dictionary] = []
	var palette: Array[Color] = [Color(0.3, 0.72, 0.95), Color(0.95, 0.7, 0.25), Color(0.4, 0.8, 0.45), Color(0.85, 0.5, 0.9), Color(0.9, 0.4, 0.4), Color(0.6, 0.6, 0.95)]
	for i: int in names.size():
		var res: String = str(names[i])
		var toggle: CheckButton = CheckButton.new()
		toggle.text = res
		toggle.button_pressed = not _hidden_resources.has(res)
		toggle.toggled.connect(func(on: bool) -> void:
			if on:
				_hidden_resources.erase(res)
			else:
				_hidden_resources[res] = true
			refresh()
		)
		var entry: HBoxContainer = HBoxContainer.new()
		entry.add_theme_constant_override("separation", 2)
		var swatch: ColorRect = ColorRect.new()
		swatch.name = "LegendSwatch_%s" % res
		swatch.color = palette[i % palette.size()]
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		entry.add_child(swatch)
		entry.add_child(toggle)
		_legend.add_child(entry)
		if _hidden_resources.has(res):
			continue
		var values: Array[float] = []
		for s: Dictionary in samples:
			values.append(float((s.get("stock", {}) as Dictionary).get(res, 0)))
		stock_series.append({"name": res, "values": values, "color": palette[i % palette.size()]})
	_stock_chart.series = stock_series
	_stock_chart.ticks = ticks

	var produced: Array[float] = []
	var consumed: Array[float] = []
	var colonies: Array[float] = []
	var fleets: Array[float] = []
	for s: Dictionary in samples:
		produced.append(float(s.get("energy_produced", 0)))
		consumed.append(float(s.get("energy_consumed", 0)))
		colonies.append(float(int(s.get("colonies", 0)) + int(s.get("outposts", 0))))
		fleets.append(float(s.get("fleets", 0)))
	_energy_chart.series = [
		{"name": "produced", "values": produced, "color": Color(0.4, 0.8, 0.45)},
		{"name": "consumed", "values": consumed, "color": Color(0.9, 0.4, 0.4)},
	]
	_energy_chart.ticks = ticks
	_count_chart.series = [
		{"name": "colonies", "values": colonies, "color": Color(0.3, 0.72, 0.95)},
		{"name": "fleets", "values": fleets, "color": Color(0.95, 0.7, 0.25)},
	]
	_count_chart.ticks = ticks
	_stock_chart.queue_redraw()
	_energy_chart.queue_redraw()
	_count_chart.queue_redraw()
