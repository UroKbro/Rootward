extends Control
## Victory / defeat overlay shown on top of the game view. Built with the UI kit.
## setup(result) takes Game.last_result: {victory, score, best_combo, floor_reached, floors_total, floor_name}.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Skins := preload("res://scripts/meta/skins.gd")
const StageScore := preload("res://scripts/world/stage_score.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const HudInfo := preload("res://scripts/world/hud_info.gd")

signal retry_pressed
signal menu_pressed

const GATE_MIN := 0.4 ## seconds the screen ignores buttons after it opens (a held fire/accept button cannot press it)

var _first: Button
var _menu_btn: Button
var _gated := true
var _age := 0.0


func setup(result: Dictionary) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var victory: bool = result.get("victory", false)
	Audio.music("victory" if victory else "")
	var dim := ColorRect.new()
	dim.color = Color(NeonPalette.NIGHT, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.MINT if victory else NeonPalette.HOT_PINK))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(520, 0)
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var head: Label
	if victory:
		head = UiKit.title("ROOT REACHED")
	else:
		head = UiKit.label("CORRUPTED", 64, NeonPalette.HOT_PINK)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var ending: String = String(result.get("ending", ""))
	var sub_text := ending if (victory and ending != "") else ("you fought your way to the root" if victory else "the folder fought back")
	var sub := UiKit.label(sub_text, 16 if victory and ending != "" else 24, NeonPalette.CREAM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD
	sub.custom_minimum_size = Vector2(520, 0)
	box.add_child(sub)
	_add_run_total(box, result)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)
	var rows := [
		["BEST COMBO", "x%d" % int(result.get("best_combo", 0))],
		["RUN TIME", Game.format_run_time(float(result.get("run_time", 0.0)))],
		["FLOOR REACHED", "%d/%d  %s" % [int(result.get("floor_reached", 1)), int(result.get("floors_total", 1)),
			String(result.get("floor_name", ""))]],
	]
	for r in rows:
		var k := UiKit.label(r[0], 24, NeonPalette.VIOLET)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(k)
		var v := UiKit.label(r[1], 24, NeonPalette.YELLOW)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(v)
	# The in-run score is demoted to a small line; RUN TOTAL is the one headline number.
	var arc := UiKit.label("ARCADE SCORE %07d  (earns bits)" % int(result.get("score", 0)), 16, NeonPalette.CYAN)
	arc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(arc)
	box.move_child(arc, grid.get_index() + 1)
	# Bits earned = score / 100 (plus the BITS talent), already paid into the profile by Game.end_run.
	var bk := UiKit.label("BITS EARNED", 24, NeonPalette.VIOLET)
	grid.add_child(bk)
	var bits_box := HBoxContainer.new()
	bits_box.alignment = BoxContainer.ALIGNMENT_END
	bits_box.add_child(UiKit.bits_chip(int(result.get("bits", int(result.get("score", 0)) / 100)), 24, NeonPalette.MINT))
	grid.add_child(bits_box)
	for ach in result.get("unlocked", []):
		var what: String = Skins.skin_for_achievement(ach)
		var nl := UiKit.label("UNLOCKED  %s" % (what if what != "" else Skins.ACHIEVEMENTS[ach]["name"]), 24, NeonPalette.YELLOW)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(nl)

	_first = UiKit.button("PLAY AGAIN" if victory else "RETRY FOLDER", NeonPalette.MINT if victory else NeonPalette.HOT_PINK)
	_first.pressed.connect(func(): if not _gated: retry_pressed.emit())
	box.add_child(_first)
	_menu_btn = UiKit.button("MAIN MENU", NeonPalette.CYAN)
	_menu_btn.pressed.connect(func(): if not _gated: menu_pressed.emit())
	box.add_child(_menu_btn)
	var isetup := get_node_or_null("/root/InputSetup")
	if isetup != null:
		isetup.device_changed.connect(_relabel)
	_relabel()
	_first.focus_neighbor_top = _first.get_path_to(_first)
	_first.focus_neighbor_bottom = _first.get_path_to(_menu_btn)
	_menu_btn.focus_neighbor_top = _menu_btn.get_path_to(_first)
	_menu_btn.focus_neighbor_bottom = _menu_btn.get_path_to(_menu_btn)
	for b in [_first, _menu_btn]:
		b.focus_neighbor_left = b.get_path_to(b)
		b.focus_neighbor_right = b.get_path_to(b)


## RUN TOTAL (the sum of every cleared floor's stage score), the grade tiles per floor and the folder record.
func _add_run_total(box: VBoxContainer, result: Dictionary) -> void:
	var stages: Array = result.get("stages", [])
	if stages.is_empty():
		return
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	row.add_child(UiKit.label("RUN TOTAL", 24, NeonPalette.VIOLET))
	var grade := String(result.get("run_grade", "D"))
	row.add_child(UiKit.label(_commas(int(result.get("run_total", 0))), 48, StageScore.grade_color(grade)))
	var gt := PanelContainer.new()
	gt.add_theme_stylebox_override("panel", UiKit.card_style(UiKit.DEEP, StageScore.grade_color(grade)))
	gt.custom_minimum_size = Vector2(64, 64)
	var gl := UiKit.label(grade, 48, StageScore.grade_color(grade))
	gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gt.add_child(gl)
	row.add_child(gt)
	var tiles := HFlowContainer.new()
	tiles.alignment = FlowContainer.ALIGNMENT_CENTER
	tiles.add_theme_constant_override("h_separation", 6)
	tiles.add_theme_constant_override("v_separation", 6)
	box.add_child(tiles)
	for st in stages:
		var g := String(st.get("grade", "D"))
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel", UiKit.card_style(UiKit.DEEP, StageScore.grade_color(g)))
		tile.custom_minimum_size = Vector2(56, 56)
		var l := UiKit.label(g, 24, StageScore.grade_color(g))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tile.add_child(l)
		tiles.add_child(tile)
	var rec: Dictionary = result.get("record", {})
	if rec.get("new_best", false):
		var nb := UiKit.label("NEW RECORD FOR THIS FOLDER", 16, NeonPalette.YELLOW)
		nb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(nb)
	elif int(rec.get("best", 0)) > 0:
		var ob := UiKit.label("FOLDER BEST %s" % _commas(int(rec["best"])), 16, NeonPalette.CYAN)
		ob.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(ob)
	if int(result.get("secrets", 0)) > 0:
		var sl := UiKit.label("SECRETS FOUND %d" % int(result["secrets"]), 16, NeonPalette.MINT)
		sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(sl)


static func _commas(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += ","
		out += s[i]
	return ("-" if n < 0 else "") + out


func _relabel(_dev := "") -> void:
	if _menu_btn != null:
		_menu_btn.text = "MAIN MENU  %s" % UiKit.prompt_badge("ui_cancel")


func _process(delta: float) -> void:
	_age += delta
	if _gated:
		var held := Input.is_action_pressed("ui_accept") or Input.is_action_pressed("ui_cancel") \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		_gated = Inputs.gate_step(true, held) or _age < GATE_MIN


func _unhandled_input(event: InputEvent) -> void:
	if not _gated and event.is_action_pressed("ui_cancel"):
		menu_pressed.emit()
		get_viewport().set_input_as_handled()


func focus_first() -> void:
	_first.grab_focus()
