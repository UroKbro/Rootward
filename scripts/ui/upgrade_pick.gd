extends Control
## Card pick screen (UI kit): choose 1 of N upgrade cards. Each card shows a kind badge (ITEM / CHARM /
## ABILITY), icon, name and ONE short line. Mouse or keyboard (arrows + Enter, or keys 1-3).
## When the new card needs a slot (4th charm, 3rd ability) a second step asks what to replace.
##   setup(title, offers, reroll_fn, rerolls, can_skip)  then await `finished(id, replace_index)`
##   id == "" means skipped.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")

signal finished(id: String, replace_index: int)

const CARD_W := 264.0
const CARD_H := 300.0

var _title := ""
var _offers: Array = []
var _reroll_fn: Callable
var _rerolls := 0
var _can_skip := false
var _panel_holder: CenterContainer
var _cards: Array[Button] = []
var _done := false


func setup(title: String, offers: Array, reroll_fn: Callable, rerolls := 0, can_skip := false) -> void:
	_title = title
	_offers = offers
	_reroll_fn = reroll_fn
	_rerolls = rerolls
	_can_skip = can_skip
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(NeonPalette.NIGHT, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_panel_holder = CenterContainer.new()
	_panel_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel_holder)
	_show_offers()


# ------------------------------------------------------------------ steps

func _reset_panel(accent: Color) -> VBoxContainer:
	for c in _panel_holder.get_children():
		_panel_holder.remove_child(c)
		c.queue_free()
	_cards.clear()
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(accent))
	_panel_holder.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	return box


func _centered(text: String, size: int, color: Color) -> Label:
	var l := UiKit.label(text, size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _show_offers() -> void:
	var box := _reset_panel(NeonPalette.YELLOW)
	box.add_child(_centered(_title, 32, NeonPalette.YELLOW))
	box.add_child(_centered("PICK ONE", 16, NeonPalette.VIOLET))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	for i in _offers.size():
		var id: String = _offers[i]
		var card := _make_card(id, "")
		card.pressed.connect(_on_offer_pressed.bind(id))
		row.add_child(card)
		_cards.append(card)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 16)
	box.add_child(foot)
	if _rerolls > 0 and _reroll_fn.is_valid():
		var rb := UiKit.button("REROLL  x%d" % _rerolls, NeonPalette.VIOLET)
		rb.custom_minimum_size = Vector2(240, 48)
		rb.pressed.connect(_on_reroll)
		foot.add_child(rb)
	if _can_skip:
		var sb := UiKit.button("SKIP", NeonPalette.CYAN)
		sb.custom_minimum_size = Vector2(240, 48)
		sb.pressed.connect(_finish.bind("", -1))
		foot.add_child(sb)
	_focus_first.call_deferred()


func _on_offer_pressed(id: String) -> void:
	if Game.loadout.needs_replace(id):
		_show_replace(id)
	else:
		_finish(id, -1)


func _on_reroll() -> void:
	_rerolls -= 1
	_offers = _reroll_fn.call()
	_show_offers()


## Step 2: the new card needs a slot. Show what is held and let the player pick one to replace.
func _show_replace(new_id: String) -> void:
	var nd: Dictionary = Defs.DEFS[new_id]
	var is_charm: bool = nd["kind"] == "charm"
	var box := _reset_panel(nd["color"])
	box.add_child(_centered("REPLACE WHICH?", 32, NeonPalette.YELLOW))
	box.add_child(_centered("NEW: %s - %s" % [nd["name"], nd["line"]], 16, nd["color"]))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var held: Array = Game.loadout.charms if is_charm else Game.loadout.abilities
	for i in held.size():
		var hid: String = held[i]
		if hid == "":
			continue
		var badge := "CHARM" if is_charm else "SLOT %s" % ("Q" if i == 0 else "E")
		var card := _make_card(hid, badge)
		card.pressed.connect(_finish.bind(new_id, i))
		row.add_child(card)
		_cards.append(card)
	var back := UiKit.button("BACK", NeonPalette.CYAN)
	back.pressed.connect(_show_offers)
	box.add_child(back)
	_focus_first.call_deferred()


func _finish(id: String, replace_index: int) -> void:
	if _done:
		return
	_done = true
	finished.emit(id, replace_index)


func _focus_first() -> void:
	if not _cards.is_empty() and is_inside_tree():
		_cards[0].grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var n: int = event.physical_keycode - KEY_1
		if n >= 0 and n < _cards.size():
			_cards[n].grab_focus()
			_cards[n].pressed.emit()
			get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ one card

func _make_card(id: String, badge_override: String) -> Button:
	var d: Dictionary = Defs.DEFS[id]
	var kind: String = d["kind"]
	var kcol: Color = Defs.KIND_COLOR[kind]
	var b := Button.new()
	b.custom_minimum_size = Vector2(CARD_W, CARD_H)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", UiKit.card_style(UiKit.DEEP, kcol))
	b.add_theme_stylebox_override("hover", UiKit.card_style(UiKit.PURPLE, NeonPalette.CREAM))
	b.add_theme_stylebox_override("focus", UiKit.card_style(Color(UiKit.PURPLE, 0.55), NeonPalette.CREAM))
	b.add_theme_stylebox_override("pressed", UiKit.card_style(NeonPalette.YELLOW, NeonPalette.CREAM))
	b.mouse_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.focus_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.pressed.connect(UiKit.ui_sfx.bind("ui_click"))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var badge := _centered(badge_override if badge_override != "" else Defs.KIND_BADGE[kind], 16, kcol)
	v.add_child(badge)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(0, 108)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rows: Array = d["icon"]
	var col: Color = d["color"]
	icon.draw.connect(func():
		var r := Rect2(Vector2.ZERO, icon.size)
		Defs.draw_icon(icon, rows, NeonPalette.NIGHT, Rect2(r.position + Vector2(4, 4), r.size), 12.0)
		Defs.draw_icon(icon, rows, col, r, 12.0))
	v.add_child(icon)
	v.add_child(_centered(d["name"], 24, col))
	var line := UiKit.label(d["line"], 16, NeonPalette.CREAM)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size = Vector2(CARD_W - 48.0, 0)
	v.add_child(line)
	return b
