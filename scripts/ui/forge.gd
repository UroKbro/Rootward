extends Control
## The Floor Forge screen (UI kit), opened after a floor's upgrade pick: spend Gold Scrap ($) on per-weapon upgrades.
## One line per upgrade: weapon, what it does, price (yellow = affordable, pink = too poor, mint = bought).
## The focused line explains itself in the footer. Mouse, keyboard (arrows + Enter) or gamepad (d-pad + A);
## LEAVE, Esc or B closes it without buying. A held button from the screen before cannot buy (release gate).
##   setup(offers)  then await `finished`;  `bought` fires with each offer that went through (Game.buy_forge).

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const FM := preload("res://scripts/world/forge_math.gd")
const Weapons := preload("res://scripts/weapons.gd")

signal finished
signal bought(offer: Dictionary)

const ROW_W := 600.0
const ROW_H := 40.0
const GATE_MIN := 0.25 ## seconds the screen ignores buttons after it opens

var _offers: Array = []
var _rows: Array[Button] = []
var _price_labels: Array[Label] = []
var _gold_label: Label
var _info: Label
var _leave: Button
var _done := false
var _gated := true
var _age := 0.0


func setup(offers: Array) -> void:
	_offers = offers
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
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.ORANGE))
	holder.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(ROW_W, 0)
	box.add_child(head)
	var title := UiKit.label("FLOOR FORGE", 24, NeonPalette.ORANGE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_gold_label = UiKit.label("", 24, NeonPalette.YELLOW)
	head.add_child(_gold_label)
	for i in _offers.size():
		var b := _make_row(i)
		box.add_child(b)
		_rows.append(b)
	_info = UiKit.label("", 16, NeonPalette.CREAM)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.custom_minimum_size = Vector2(ROW_W, 24)
	box.add_child(_info)
	_leave = UiKit.button("LEAVE", NeonPalette.CYAN)
	_leave.custom_minimum_size = Vector2(200, 40)
	_leave.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_leave.pressed.connect(_leave_pressed)
	box.add_child(_leave)
	_refresh()
	_relabel()
	_focus_first.call_deferred()


func _make_row(i: int) -> Button:
	var o: Dictionary = _offers[i]
	var wcol: Color = Weapons.DEFS[o["weapon"]]["color"]
	var b := Button.new()
	b.custom_minimum_size = Vector2(ROW_W, ROW_H)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", UiKit.card_style(UiKit.DEEP, NeonPalette.VIOLET))
	b.add_theme_stylebox_override("hover", UiKit.card_style(UiKit.PURPLE, NeonPalette.CREAM))
	b.add_theme_stylebox_override("focus", UiKit.card_style(Color(UiKit.PURPLE, 0.55), NeonPalette.CREAM))
	b.add_theme_stylebox_override("pressed", UiKit.card_style(NeonPalette.YELLOW, NeonPalette.CREAM))
	b.mouse_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.focus_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.focus_entered.connect(_show_info.bind(i))
	b.mouse_entered.connect(_show_info.bind(i))
	b.pressed.connect(_on_row.bind(i))
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	var w := UiKit.label(String(Weapons.DEFS[o["weapon"]]["name"]), 16, wcol)
	w.custom_minimum_size = Vector2(132, 0)
	h.add_child(w)
	var ncol: Color = NeonPalette.CREAM
	if o["kind"] == FM.ELEMENT:
		ncol = FM.ELEMENT_DEF[o["element"]]["color"]
	var n := UiKit.label(FM.offer_name(o), 16, ncol)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(n)
	var p := UiKit.label("", 16, NeonPalette.YELLOW)
	p.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p.custom_minimum_size = Vector2(88, 0)
	h.add_child(p)
	for c in [w, n, p]:
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_price_labels.append(p)
	return b


func is_bought(i: int) -> bool:
	var o: Dictionary = _offers[i]
	var s := Game.forge_state(o["weapon"])
	match String(o["kind"]):
		FM.ALT: return s["alt"]
		FM.ELEMENT: return s["element"] != ""
		FM.CAP: return s["cap"]
	return false


## Price tags and the $ total (after every buy).
func _refresh() -> void:
	_gold_label.text = "%d $" % Game.gold
	for i in _offers.size():
		var p := _price_labels[i]
		if is_bought(i):
			p.text = "BOUGHT"
			p.add_theme_color_override("font_color", NeonPalette.MINT)
		else:
			var price := FM.price(_offers[i]["kind"])
			p.text = "%d $" % price
			p.add_theme_color_override("font_color", NeonPalette.YELLOW if FM.can_afford(Game.gold, _offers[i]["kind"]) else NeonPalette.HOT_PINK)


func _show_info(i: int) -> void:
	_info.text = FM.offer_line(_offers[i])
	_info.add_theme_color_override("font_color", NeonPalette.CREAM)


func _relabel(_dev := "") -> void:
	if _leave != null:
		_leave.text = "LEAVE  %s" % UiKit.prompt_badge("ui_cancel")


func _on_row(i: int) -> void:
	if _done or _gated:
		return
	var o: Dictionary = _offers[i]
	if is_bought(i):
		return
	if not FM.can_afford(Game.gold, o["kind"]):
		_info.text = "NEED %d $ MORE" % (FM.price(o["kind"]) - Game.gold)
		_info.add_theme_color_override("font_color", NeonPalette.HOT_PINK)
		return
	if Game.buy_forge(o):
		Audio.sfx("forge_buy")
		bought.emit(o)
		_refresh()
		_info.text = "%s FITTED" % FM.offer_name(o)
		_info.add_theme_color_override("font_color", NeonPalette.MINT)


func _leave_pressed() -> void:
	if _done or _gated:
		return
	_done = true
	finished.emit()


func _process(delta: float) -> void:
	_age += delta
	if _gated:
		var held := Input.is_action_pressed("ui_accept") or Input.is_action_pressed("ui_cancel") \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		_gated = Inputs.gate_step(true, held) or _age < GATE_MIN


func _unhandled_input(event: InputEvent) -> void:
	if _done or _gated:
		return
	if event.is_action_pressed("ui_cancel"):
		_leave_pressed()
		get_viewport().set_input_as_handled()


func _focus_first() -> void:
	if not is_inside_tree():
		return
	_wire_focus()
	if not _rows.is_empty():
		_rows[0].grab_focus()
	else:
		_leave.grab_focus()


## Explicit d-pad / stick routes: rows up and down, the last row down to LEAVE, sideways stays put.
func _wire_focus() -> void:
	var chain: Array[Control] = []
	for r in _rows:
		chain.append(r)
	chain.append(_leave)
	for i in chain.size():
		var c := chain[i]
		c.focus_neighbor_left = c.get_path_to(c)
		c.focus_neighbor_right = c.get_path_to(c)
		c.focus_neighbor_top = c.get_path_to(chain[maxi(i - 1, 0)])
		c.focus_neighbor_bottom = c.get_path_to(chain[mini(i + 1, chain.size() - 1)])
