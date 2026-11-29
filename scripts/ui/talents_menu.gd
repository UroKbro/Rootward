extends Control
## TALENTS: 9 upgrades in 3 branches (MOBILITY / STYLE & ECONOMY / SURVIVAL), bought with bits and active from
## the next run. Each card: name, rank pips, ONE plain line, and the price of the next rank.
## Pad: d-pad + A, B = back.   var t = Control.new(); t.set_script(TalentsMenu); parent.add_child(t); t.setup()

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Backdrop := preload("res://scripts/ui/backdrop.gd")
const Talents := preload("res://scripts/meta/talents.gd")

signal closed

const CARD := Vector2(372, 112)

var _cols: Array = [] ## per branch: Array of {btn, id, pips, cost, ...}
var _bits_chip: HBoxContainer
var _msg: Label
var _back: Button
var _cards: Array = [] ## every card, branch by branch


func setup() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(Backdrop.new())
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var top := HBoxContainer.new()
	root.add_child(top)
	var title := UiKit.label("TALENTS", 48, NeonPalette.YELLOW)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(UiKit.label("BITS", 24, NeonPalette.VIOLET))
	_bits_chip = UiKit.bits_chip(Profile.bits(), 32)
	top.add_child(_bits_chip)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(row)
	for br in Talents.BRANCHES:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 10)
		row.add_child(col)
		var head := UiKit.label(br["name"], 24, br["color"])
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(head)
		var list: Array = []
		for t in Talents.in_branch(br["id"]):
			var card := _make_card(t, br["color"])
			col.add_child(card["btn"])
			list.append(card)
			_cards.append(card)
		_cols.append(list)

	_msg = UiKit.label("BOUGHT TALENTS WORK FROM YOUR NEXT RUN", 24, NeonPalette.CREAM)
	_msg.custom_minimum_size = Vector2(0, 32)
	root.add_child(_msg)
	_back = UiKit.button("BACK  %s" % UiKit.prompt_badge("ui_cancel"), NeonPalette.CYAN)
	_back.custom_minimum_size = Vector2(240, 48)
	_back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_back.pressed.connect(close)
	root.add_child(_back)
	_wire_focus()
	for c in _cards:
		_fill(c)
	var isetup := get_node_or_null("/root/InputSetup")
	if isetup != null:
		isetup.device_changed.connect(func(_d): _back.text = "BACK  %s" % UiKit.prompt_badge("ui_cancel"))
	(_cards[0]["btn"] as Button).grab_focus.call_deferred()


func _make_card(t: Dictionary, accent: Color) -> Dictionary:
	var b := Button.new()
	b.custom_minimum_size = CARD
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", UiKit.card_style(UiKit.DEEP, accent))
	b.add_theme_stylebox_override("hover", UiKit.card_style(UiKit.PURPLE, NeonPalette.CREAM))
	b.add_theme_stylebox_override("focus", UiKit.card_style(Color(UiKit.PURPLE, 0.55), NeonPalette.CREAM))
	b.add_theme_stylebox_override("pressed", UiKit.card_style(NeonPalette.YELLOW, NeonPalette.CREAM))
	b.mouse_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.focus_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.pressed.connect(UiKit.ui_sfx.bind("ui_click"))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var nm := UiKit.label(t["name"], 16, accent)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	var pips := Control.new()
	pips.custom_minimum_size = Vector2(16 * Talents.max_rank(t["id"]), 16)
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(pips)
	var line := UiKit.label(t["line"], 16, NeonPalette.CREAM)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size = Vector2(CARD.x - 40, 0)
	v.add_child(line)
	var foot := HBoxContainer.new()
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(foot)
	var card := {"btn": b, "id": t["id"], "pips": pips, "foot": foot, "accent": accent}
	pips.draw.connect(_draw_pips.bind(card))
	b.pressed.connect(_buy.bind(t["id"]))
	return card


func _draw_pips(card: Dictionary) -> void:
	var pips: Control = card["pips"]
	var rank: int = Profile.core.talent_rank(card["id"])
	for i in Talents.max_rank(card["id"]):
		var r := Rect2(i * 16 + 2, 2, 12, 12)
		pips.draw_rect(Rect2(r.position - Vector2(2, 2), r.size + Vector2(4, 4)), NeonPalette.NIGHT)
		pips.draw_rect(r, card["accent"] if i < rank else Color("#4b1d7a"))


func _fill(card: Dictionary) -> void:
	(card["pips"] as Control).queue_redraw()
	var foot: HBoxContainer = card["foot"]
	for c in foot.get_children():
		foot.remove_child(c)
		c.queue_free()
	var id: String = card["id"]
	var cost := Talents.next_cost(id, Profile.core.talent_rank(id))
	if cost < 0:
		foot.add_child(UiKit.label("MAXED", 16, NeonPalette.MINT))
	else:
		foot.add_child(UiKit.bits_chip(cost, 16, NeonPalette.YELLOW if Profile.bits() >= cost else Color("#7b2cbf")))


func _buy(id: String) -> void:
	var r: Dictionary = Profile.core.buy_talent(id)
	var nm: String = Talents.get_talent(id)["name"]
	if r["ok"]:
		Profile.save()
		Audio.sfx("level_up")
		_msg.text = "%s  RANK %d" % [nm, Profile.core.talent_rank(id)]
		_msg.add_theme_color_override("font_color", NeonPalette.MINT)
		for c in _cards:
			_fill(c)
		UiKit.set_bits(_bits_chip, Profile.bits())
	else:
		_msg.text = String(r["reason"])
		_msg.add_theme_color_override("font_color", NeonPalette.HOT_PINK if r["reason"] != "MAXED" else NeonPalette.MINT)


## d-pad: up/down inside a branch, left/right to the same row of the next branch; the bottom row down to BACK.
func _wire_focus() -> void:
	for ci in _cols.size():
		var col: Array = _cols[ci]
		for ri in col.size():
			var b: Button = col[ri]["btn"]
			b.focus_neighbor_top = b.get_path_to(col[ri - 1]["btn"] if ri > 0 else b)
			b.focus_neighbor_bottom = b.get_path_to(col[ri + 1]["btn"] if ri + 1 < col.size() else _back)
			var lc: Array = _cols[ci - 1] if ci > 0 else col
			var rc: Array = _cols[ci + 1] if ci + 1 < _cols.size() else col
			b.focus_neighbor_left = b.get_path_to(lc[mini(ri, lc.size() - 1)]["btn"])
			b.focus_neighbor_right = b.get_path_to(rc[mini(ri, rc.size() - 1)]["btn"])
	var last: Array = _cols[0]
	_back.focus_neighbor_top = _back.get_path_to(last[last.size() - 1]["btn"])
	_back.focus_neighbor_bottom = _back.get_path_to(_back)
	_back.focus_neighbor_left = _back.get_path_to(_back)
	_back.focus_neighbor_right = _back.get_path_to(_back)


func close() -> void:
	Audio.sfx("ui_back")
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
