extends Control
## Card pick screen (UI kit): choose 1 of N upgrade cards. Each card shows a kind badge (ITEM / CHARM /
## ABILITY), icon, name and ONE short line. Mouse, keyboard (arrows + Enter, or keys 1-3) or gamepad (d-pad + A, B = back / skip).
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
var _in_replace := false
var _skip_btn: Button
var _back_btn: Button
var _slot_badges: Array = [] ## [Label, ability slot index] on the replace step
var _foot: Array[Button] = [] ## buttons under the cards (REROLL / SKIP / BACK)


func setup(title: String, offers: Array, reroll_fn: Callable, rerolls := 0, can_skip := false) -> void:
	_title = title
	_offers = offers
	_reroll_fn = reroll_fn
	_rerolls = rerolls
	_can_skip = can_skip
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
	_foot.clear()
	_skip_btn = null
	_back_btn = null
	_slot_badges.clear()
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
	_in_replace = false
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
		_foot.append(rb)
	if _can_skip:
		var sb := UiKit.button("SKIP", NeonPalette.CYAN)
		sb.custom_minimum_size = Vector2(240, 48)
		sb.pressed.connect(_finish.bind("", -1))
		foot.add_child(sb)
		_foot.append(sb)
		_skip_btn = sb
		_relabel()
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
	_in_replace = true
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
		var badge := "CHARM" if is_charm else "SLOT %s" % UiKit.prompt_key("ability_1" if i == 0 else "ability_2")
		var card := _make_card(hid, badge)
		if not is_charm:
			_slot_badges.append([card.get_child(0).get_child(0), i])
		card.pressed.connect(_finish.bind(new_id, i))
		row.add_child(card)
		_cards.append(card)
	var back := UiKit.button("BACK", NeonPalette.CYAN)
	_back_btn = back
	_relabel()
	back.pressed.connect(_show_offers)
	box.add_child(back)
	_foot.append(back)
	_focus_first.call_deferred()


## Rewrites the device-dependent prompts (SKIP / BACK badges, ability slot keys) for the current device.
func _relabel(_dev := "") -> void:
	if _skip_btn != null:
		_skip_btn.text = "SKIP  %s" % UiKit.prompt_badge("ui_cancel")
	if _back_btn != null:
		_back_btn.text = "BACK  %s" % UiKit.prompt_badge("ui_cancel")
	for sb in _slot_badges:
		(sb[0] as Label).text = "SLOT %s" % UiKit.prompt_key("ability_1" if sb[1] == 0 else "ability_2")


func _finish(id: String, replace_index: int) -> void:
	if _done:
		return
	_done = true
	finished.emit(id, replace_index)


func _focus_first() -> void:
	if not _cards.is_empty() and is_inside_tree():
		_wire_focus()
		_cards[0].grab_focus()


## Explicit d-pad / stick routes: cards left-right, cards down to the footer, footer up to the card above,
## footer buttons left-right (the engine's geometric guess jumps from a card straight to SKIP).
func _wire_focus() -> void:
	for i in _cards.size():
		var c := _cards[i]
		if i > 0:
			c.focus_neighbor_left = c.get_path_to(_cards[i - 1])
		else:
			c.focus_neighbor_left = c.get_path_to(c)
		if i < _cards.size() - 1:
			c.focus_neighbor_right = c.get_path_to(_cards[i + 1])
		else:
			c.focus_neighbor_right = c.get_path_to(c)
		c.focus_neighbor_top = c.get_path_to(c)
		if not _foot.is_empty():
			c.focus_neighbor_bottom = c.get_path_to(_foot[mini(i, _foot.size() - 1)])
	for j in _foot.size():
		var f := _foot[j]
		f.focus_neighbor_left = f.get_path_to(_foot[maxi(j - 1, 0)])
		f.focus_neighbor_right = f.get_path_to(_foot[mini(j + 1, _foot.size() - 1)])
		f.focus_neighbor_bottom = f.get_path_to(f)
		if not _cards.is_empty():
			f.focus_neighbor_top = f.get_path_to(_cards[mini(j, _cards.size() - 1)])


func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	for n in mini(3, _cards.size()):
		if event.is_action_pressed("pick_%d" % (n + 1)):
			_cards[n].grab_focus()
			_cards[n].pressed.emit()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("ui_cancel"):
		if _in_replace:
			_show_offers()
			get_viewport().set_input_as_handled()
		elif _can_skip:
			_finish("", -1)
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
