extends Control
## Victory / defeat overlay shown on top of the game view. Built with the UI kit.
## setup(result) takes Game.last_result: {victory, score, best_combo, floor_reached, floors_total, floor_name}.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Skins := preload("res://scripts/meta/skins.gd")

signal retry_pressed
signal menu_pressed

var _first: Button


func setup(result: Dictionary) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var victory: bool = result.get("victory", false)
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
	var sub := UiKit.label("you fought your way to the root" if victory else "the folder fought back",
		24, NeonPalette.CREAM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)
	var rows := [
		["SCORE", "%07d" % int(result.get("score", 0))],
		["BEST COMBO", "x%d" % int(result.get("best_combo", 0))],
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
	_first.pressed.connect(func(): retry_pressed.emit())
	box.add_child(_first)
	var menu := UiKit.button("MAIN MENU", NeonPalette.CYAN)
	menu.pressed.connect(func(): menu_pressed.emit())
	box.add_child(menu)


func focus_first() -> void:
	_first.grab_focus()
