extends RefCounted
const T := preload("res://tests/t.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")


func _count(cells: Array, state: String) -> int:
	var n := 0
	for c in cells:
		if c.state == state:
			n += 1
	return n


func test_bar_fill_counts() -> void:
	T.eq(_count(UiKit.bar_cells(60, 1.0, 1.0, 6), "fill"), 60, "full")
	T.eq(_count(UiKit.bar_cells(60, 0.5, 0.5, 6), "fill"), 30, "half")
	T.eq(_count(UiKit.bar_cells(60, 0.0, 0.0, 6), "empty"), 60, "empty")
	T.eq(_count(UiKit.bar_cells(60, 0.25, 0.25, 6), "fill"), 15, "quarter")


func test_bar_chip_trail_range() -> void:
	var cells := UiKit.bar_cells(60, 0.5, 0.8, 6)
	T.eq(_count(cells, "fill"), 30, "fill")
	T.eq(_count(cells, "ghost"), 18, "ghost between fill and ghost ratio")
	T.eq(_count(cells, "empty"), 12, "empty")
	T.eq(cells[29].state, "fill", "last fill")
	T.eq(cells[30].state, "ghost", "first ghost")
	T.eq(cells[47].state, "ghost", "last ghost")
	T.eq(cells[48].state, "empty", "first empty")
	# ghost below fill never shows
	T.eq(_count(UiKit.bar_cells(60, 0.5, 0.2, 6), "ghost"), 0, "no ghost under fill")


func test_bar_notches_and_clamp() -> void:
	var cells := UiKit.bar_cells(60, 1.0, 1.0, 6)
	var notches := 0
	for c in cells:
		if c.notch:
			notches += 1
	T.eq(notches, 10, "notch every 6")
	T.ok(cells[5].notch and not cells[4].notch, "notch position")
	T.eq(_count(UiKit.bar_cells(60, 2.0, 2.0, 6), "fill"), 60, "clamp high")
	T.eq(_count(UiKit.bar_cells(60, -1.0, -1.0, 6), "fill"), 0, "clamp low")
	T.eq(UiKit.bar_cells(0, 1.0, 1.0, 6).size(), 0, "zero width")
	T.eq(_count(UiKit.bar_cells(10, 1.0, 1.0, 0), "fill"), 10, "segment 0 means none")


func test_font_size_validation() -> void:
	for s in [16, 24, 32, 48, 64]:
		T.ok(UiKit.is_valid_size(s), "valid %d" % s)
	for s in [0, 8, 12, 20, 40, 72]:
		T.ok(not UiKit.is_valid_size(s), "invalid %d" % s)
	T.eq(UiKit.snap_size(20), 16, "snap down")
	T.eq(UiKit.snap_size(21), 24, "snap up")
	T.eq(UiKit.snap_size(100), 64, "snap max")
	T.eq(UiKit.snap_size(1), 16, "snap min")


func test_prompt_badge() -> void:
	T.eq(UiKit.prompt_badge("jump"), "[SPACE]", "jump")
	T.eq(UiKit.prompt_badge("unknown_action_xyz"), "[UNKNOWN_ACTION_XYZ]", "fallback")
