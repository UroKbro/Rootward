extends Control
## Stage results card (UI kit), shown after every cleared floor: each score line counts up with a tick,
## then the TOTAL and the letter grade stamp. Any button (A, Enter, B, Esc, a click) skips the count-up;
## then the same button CONTINUEs. A button held from the screen before cannot skip (release gate).
##   setup(result, run_total)  then await `finished`.   result = Game.record_stage() / StageScore.compute()

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const StageScore := preload("res://scripts/world/stage_score.gd")

signal finished

const ROW_W := 620.0
const GATE_MIN := 0.25 ## seconds the screen ignores buttons after it opens
const LINE_PAUSE := 0.1
const TICK_EVERY := 0.045

var _result: Dictionary = {}
var _run_total := 0
var _rows: Array[Dictionary] = [] ## {box, value_label, target, detail}
var _total_label: Label
var _run_label: Label
var _stamp: PanelContainer
var _button: Button
var _hint: Label
var _gold: Label
var _idx := 0 ## row being counted (rows.size() = the total row)
var _shown := 0.0 ## value shown on the current row
var _pause := 0.35
var _tick_t := 0.0
var _done := false
var _finishing := false
var _gated := true
var _age := 0.0
var _total_target := 0
var _stamp_t := -1.0


func setup(result: Dictionary, run_total := 0) -> void:
	_result = result
	_run_total = run_total
	_total_target = int(result.get("total", 0))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var isetup := get_node_or_null("/root/InputSetup")
	if isetup != null:
		isetup.device_changed.connect(_relabel)
	var dim := ColorRect.new()
	dim.color = Color(NeonPalette.NIGHT, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var holder := CenterContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.MINT))
	holder.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(ROW_W, 0)
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	box.add_child(head)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(UiKit.label("FLOOR %d CLEAR" % (int(result.get("floor", 0)) + 1), 32, NeonPalette.MINT))
	var nm := UiKit.label(String(result.get("name", "")), 16, NeonPalette.VIOLET)
	nm.clip_text = true
	titles.add_child(nm)
	_stamp = _make_stamp(String(result.get("grade", "D")))
	head.add_child(_stamp)

	for l in result.get("lines", []):
		var row := _make_row(l)
		box.add_child(row["box"])
		_rows.append(row)

	box.add_child(_rule())
	var tot := HBoxContainer.new()
	box.add_child(tot)
	var tl := UiKit.label("TOTAL", 32, NeonPalette.CREAM)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tot.add_child(tl)
	_total_label = UiKit.label("0", 32, NeonPalette.YELLOW)
	_total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tot.add_child(_total_label)
	var sub := HBoxContainer.new()
	box.add_child(sub)
	var par := UiKit.label("FLOOR PAR %s" % _commas(int(result.get("par_score", 0))), 16, NeonPalette.VIOLET)
	par.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.add_child(par)
	_run_label = UiKit.label("RUN %s" % _commas(_run_total - _total_target), 16, NeonPalette.CYAN)
	sub.add_child(_run_label)
	_gold = UiKit.label("", 16, NeonPalette.ORANGE)
	var g := int(result.get("gold", 0))
	if g > 0:
		_gold.text = "GOLD SCRAP +%d $" % g
	box.add_child(_gold)

	_button = UiKit.button("", NeonPalette.MINT)
	_button.custom_minimum_size = Vector2(0, 48)
	_button.pressed.connect(_on_button)
	box.add_child(_button)
	_relabel()
	_focus.call_deferred()


func _make_row(l: Dictionary) -> Dictionary:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.modulate.a = 0.0
	var name_l := UiKit.label(String(l["label"]), 24, NeonPalette.VIOLET)
	name_l.custom_minimum_size = Vector2(150, 0)
	h.add_child(name_l)
	var d := UiKit.label(String(l.get("detail", "")), 16, NeonPalette.CREAM)
	d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d.clip_text = true
	h.add_child(d)
	var v := UiKit.label("+0", 24, NeonPalette.YELLOW if int(l["value"]) > 0 else Color(NeonPalette.CREAM, 0.4))
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.custom_minimum_size = Vector2(120, 0)
	h.add_child(v)
	return {"box": h, "value_label": v, "target": int(l["value"])}


func _rule() -> Control:
	var r := ColorRect.new()
	r.color = NeonPalette.VIOLET
	r.custom_minimum_size = Vector2(0, 4)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _make_stamp(grade: String) -> PanelContainer:
	var p := PanelContainer.new()
	var col := StageScore.grade_color(grade)
	p.add_theme_stylebox_override("panel", UiKit.card_style(UiKit.DEEP, col))
	p.custom_minimum_size = Vector2(96, 96)
	p.pivot_offset = Vector2(48, 48)
	var l := UiKit.label(grade, 64, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.modulate.a = 0.0
	return p


static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += ","
		out += s[i]
	return ("-" if n < 0 else "") + out


## Task 8 replaces this with the count-up tick sound. No-op until then.
func _tick() -> void:
	UiKit.ui_sfx("score_tick")


func is_counting() -> bool:
	return not _done


func _relabel(_dev := "") -> void:
	if _button != null:
		_button.text = ("CONTINUE  %s" if _done else "SKIP  %s") % UiKit.prompt_badge("ui_accept")


func _process(delta: float) -> void:
	_age += delta
	if _gated:
		var held := Input.is_action_pressed("ui_accept") or Input.is_action_pressed("ui_cancel") \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		_gated = Inputs.gate_step(true, held) or _age < GATE_MIN
	if _stamp_t >= 0.0:
		_stamp_t += delta
		var k := clampf(_stamp_t / 0.22, 0.0, 1.0)
		_stamp.modulate.a = 1.0
		_stamp.scale = Vector2.ONE * (2.2 - 1.2 * k + (0.12 * sin(k * PI) if k < 1.0 else 0.0))
	if _done:
		return
	if _pause > 0.0:
		_pause -= delta
		return
	_tick_t -= delta
	if _idx < _rows.size():
		var row: Dictionary = _rows[_idx]
		(row["box"] as Control).modulate.a = 1.0
		var target: int = row["target"]
		var rate := maxf(float(target) / 0.5, 400.0)
		_shown = minf(_shown + rate * delta, float(target))
		_set_value(row, int(_shown))
		if target > 0 and _tick_t <= 0.0 and _shown < target:
			_tick()
			_tick_t = TICK_EVERY
		if _shown >= target:
			if target > 0:
				_tick()
			_idx += 1
			_shown = 0.0
			_pause = LINE_PAUSE
			_update_total()
	else:
		var rate2 := maxf(float(_total_target) / 0.6, 600.0)
		_shown = minf(_shown + rate2 * delta, float(_total_target))
		_total_label.text = _commas(int(_shown))
		if _tick_t <= 0.0 and _shown < _total_target:
			_tick()
			_tick_t = TICK_EVERY
		if _shown >= _total_target:
			_finish_count()


func _set_value(row: Dictionary, v: int) -> void:
	(row["value_label"] as Label).text = "+%s" % _commas(v)


func _update_total() -> void:
	var s := 0
	for i in _idx:
		s += int(_rows[i]["target"])
	_total_label.text = _commas(s)


func _finish_count() -> void:
	_done = true
	for r in _rows:
		(r["box"] as Control).modulate.a = 1.0
		_set_value(r, int(r["target"]))
	_total_label.text = _commas(_total_target)
	_run_label.text = "RUN %s" % _commas(_run_total)
	_stamp_t = 0.0
	_tick()
	_relabel()


## Jumps the count-up to its end (any button while counting).
func skip() -> void:
	if not _done:
		_finish_count()


func _on_button() -> void:
	if _gated or _finishing:
		return
	if not _done:
		skip()
		return
	_finishing = true
	finished.emit()


func _unhandled_input(event: InputEvent) -> void:
	if _gated or _finishing:
		return
	if event.is_action_pressed("ui_cancel"):
		_on_button()
		get_viewport().set_input_as_handled()
	elif not _done and ((event is InputEventKey and event.pressed and not event.echo) \
			or (event is InputEventJoypadButton and event.pressed) \
			or (event is InputEventMouseButton and event.pressed)):
		skip()


func _focus() -> void:
	if is_inside_tree():
		_button.focus_neighbor_left = _button.get_path_to(_button)
		_button.focus_neighbor_right = _button.get_path_to(_button)
		_button.focus_neighbor_top = _button.get_path_to(_button)
		_button.focus_neighbor_bottom = _button.get_path_to(_button)
		_button.grab_focus()
