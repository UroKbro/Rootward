extends Control
## Card pick screen (UI kit): choose 1 of N upgrade cards. Each card shows a kind badge (ITEM / CHARM /
## ABILITY), icon, name and ONE short line. The border and icon frame show the rarity colour, with a small
## tag (COMMON / UNCOMMON / LEGENDARY / VOID). Mouse, keyboard (arrows + Enter, or keys 1-3) or gamepad
## (d-pad + A, B = back / skip). When the new card needs room (charm notches full, ability slot taken) a second
## step asks what to replace: one ability, or any charms to drop until the new one fits the 6 notches.
##   setup(title, offers, reroll_fn, rerolls, can_skip)  then await `finished(id, replace_index)`
##   id == "" means skipped. `drops` holds the charm ids chosen to drop (read it after `finished`).

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
const ItemMath := preload("res://scripts/world/item_math.gd")

signal finished(id: String, replace_index: int)

## ~25% smaller than the first version (264x300) so the screen reads at a glance.
const CARD_W := 200.0
const CARD_H := 248.0

var _title := ""
var _offers: Array = []
var _reroll_fn: Callable
var _rerolls := 0
var rerolls_used := 0 ## how many rerolls this screen spent (RECYCLER pays for them)
var _can_skip := false
var _panel_holder: CenterContainer
var _cards: Array[Button] = []
var _done := false
var _in_replace := false
var _skip_btn: Button
var _back_btn: Button
var _slot_badges: Array = [] ## [Label, ability slot index] on the replace step
var drops: Array = [] ## charms picked to drop on the replace step
var _confirm_btn: Button
var _need_label: Label
var _drop_cards := {} ## charm id -> its card (replace step)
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
	_drop_cards.clear()
	_confirm_btn = null
	_need_label = null
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(accent))
	_panel_holder.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	return box


func _centered(text: String, size: int, color: Color) -> Label:
	var l := UiKit.label(text, size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _show_offers() -> void:
	_in_replace = false
	var box := _reset_panel(NeonPalette.YELLOW)
	box.add_child(_centered(_title, 24, NeonPalette.YELLOW))
	box.add_child(_centered("PICK ONE", 16, NeonPalette.VIOLET))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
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
		rb.custom_minimum_size = Vector2(180, 40)
		rb.pressed.connect(_on_reroll)
		foot.add_child(rb)
		_foot.append(rb)
	if _can_skip:
		var sb := UiKit.button("SKIP", NeonPalette.CYAN)
		sb.custom_minimum_size = Vector2(180, 40)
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
	rerolls_used += 1
	_offers = _reroll_fn.call()
	_show_offers()


## Step 2: the new card needs room. Show what is held and let the player pick what to replace.
func _show_replace(new_id: String) -> void:
	_in_replace = true
	new_id = Defs.canon(new_id)
	drops = []
	var nd: Dictionary = Defs.DEFS[new_id]
	var is_charm: bool = nd["kind"] == "charm"
	var box := _reset_panel(Defs.rarity_color(new_id))
	box.add_child(_centered("DROP WHICH?" if is_charm else "REPLACE WHICH?", 24, NeonPalette.YELLOW))
	box.add_child(_centered("NEW: %s - %s" % [nd["name"], nd["line"]], 16, nd["color"]))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8 if is_charm else 12)
	box.add_child(row)
	if is_charm:
		_need_label = _centered("", 16, NeonPalette.CREAM)
		box.add_child(_need_label)
		for i in Game.loadout.charms.size():
			var hid: String = Game.loadout.charms[i]
			var card := _make_card(hid, "", true)
			card.pressed.connect(_toggle_drop.bind(hid, new_id))
			row.add_child(card)
			_cards.append(card)
			_drop_cards[hid] = card
		_confirm_btn = UiKit.button("EQUIP", NeonPalette.MINT)
		_confirm_btn.custom_minimum_size = Vector2(180, 40)
		_confirm_btn.pressed.connect(func(): _finish(new_id, -1))
		_refresh_drops(new_id)
	else:
		var slot := Defs.slot_of(new_id)
		var hid: String = Game.loadout.abilities[slot]
		var card := _make_card(hid, "SLOT %s" % UiKit.prompt_key("ability_%d" % (slot + 1)))
		_slot_badges.append([card.get_child(0).get_child(0), slot])
		card.pressed.connect(_finish.bind(new_id, slot))
		row.add_child(card)
		_cards.append(card)
	var back := UiKit.button("BACK", NeonPalette.CYAN)
	_back_btn = back
	_relabel()
	back.pressed.connect(_show_offers)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 16)
	box.add_child(foot)
	if _confirm_btn != null:
		foot.add_child(_confirm_btn)
		_foot.append(_confirm_btn)
	back.custom_minimum_size = Vector2(180, 40)
	foot.add_child(back)
	_foot.append(back)
	_focus_first.call_deferred()


func _toggle_drop(hid: String, new_id: String) -> void:
	if drops.has(hid):
		drops.erase(hid)
	else:
		drops.append(hid)
	_refresh_drops(new_id)


## Marks the charms picked to drop and enables EQUIP once the new charm fits the notches.
func _refresh_drops(new_id: String) -> void:
	var lo = Game.loadout
	var fits: bool = lo.charm_fits(new_id, drops)
	for hid in _drop_cards:
		var card: Button = _drop_cards[hid]
		var on := drops.has(hid)
		card.add_theme_stylebox_override("normal", UiKit.card_style(Color(NeonPalette.HOT_PINK, 0.35) if on else UiKit.DEEP,
			NeonPalette.HOT_PINK if on else Defs.rarity_color(hid)))
		var tag: Label = card.get_meta("tag")
		tag.text = "DROP" if on else _tag_text(hid)
	var freed := 0
	for c in lo.charms:
		if not drops.has(c):
			freed += Defs.charm_cost(c)
	_need_label.text = "USED %d/%d  NEW NEEDS %d" % [freed, lo.NOTCHES, Defs.charm_cost(new_id)]
	_need_label.add_theme_color_override("font_color", NeonPalette.MINT if fits else NeonPalette.HOT_PINK)
	_confirm_btn.disabled = not fits


## Rewrites the device-dependent prompts (SKIP / BACK badges, ability slot keys) for the current device.
func _relabel(_dev := "") -> void:
	if _skip_btn != null:
		_skip_btn.text = "SKIP  %s" % UiKit.prompt_badge("ui_cancel")
	if _back_btn != null:
		_back_btn.text = "BACK  %s" % UiKit.prompt_badge("ui_cancel")
	for sb in _slot_badges:
		(sb[0] as Label).text = "SLOT %s" % UiKit.prompt_key("ability_%d" % (int(sb[1]) + 1))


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

## An 8 px label (UiKit.label starts at 16).
func _small(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 8)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _tag_text(id: String) -> String:
	var d: Dictionary = Defs.DEFS[id]
	var t := ItemMath.rarity_tag(Defs.rarity_of(id))
	if d["kind"] == "charm":
		t += "  %d NOTCH" % Defs.charm_cost(id)
	return t


func _kind_badge(id: String) -> String:
	var d: Dictionary = Defs.DEFS[id]
	if d["kind"] == "ability":
		var slot := Defs.slot_of(id)
		return "%s %s" % [Defs.SLOT_KEYS[slot], "ULTIMATE" if slot == 2 else "ABILITY"]
	return Defs.KIND_BADGE[d["kind"]]


func _make_card(id: String, badge_override: String, compact := false) -> Button:
	var d: Dictionary = Defs.DEFS[id]
	var kind: String = d["kind"]
	var kcol: Color = Defs.KIND_COLOR[kind]
	var rcol := Defs.rarity_color(id)
	var w := 150.0 if compact else CARD_W
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, CARD_H)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", UiKit.card_style(UiKit.DEEP, rcol))
	b.add_theme_stylebox_override("hover", UiKit.card_style(UiKit.PURPLE, NeonPalette.CREAM))
	b.add_theme_stylebox_override("focus", UiKit.card_style(Color(UiKit.PURPLE, 0.55), NeonPalette.CREAM))
	b.add_theme_stylebox_override("pressed", UiKit.card_style(NeonPalette.YELLOW, NeonPalette.CREAM))
	b.mouse_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.focus_entered.connect(UiKit.ui_sfx.bind("ui_hover"))
	b.pressed.connect(UiKit.ui_sfx.bind("ui_click"))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var badge := _centered(badge_override if badge_override != "" else _kind_badge(id), 16, kcol)
	v.add_child(badge)
	var tag := _small(_tag_text(id), rcol)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tag)
	b.set_meta("tag", tag)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(0, 72)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rows: Array = d["icon"]
	var col: Color = d["color"]
	icon.draw.connect(func():
		var r := Rect2(Vector2.ZERO, icon.size)
		var frame := Rect2(r.get_center() - Vector2(34, 34), Vector2(68, 68)) # rarity-colour icon frame
		icon.draw_rect(frame, rcol, false, 2.0)
		Defs.draw_icon(icon, rows, NeonPalette.NIGHT, Rect2(r.position + Vector2(3, 3), r.size), 8.0)
		Defs.draw_icon(icon, rows, col, r, 8.0))
	v.add_child(icon)
	var nm := UiKit.label(d["name"], 16, col)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.custom_minimum_size = Vector2(w - 36.0, 0)
	v.add_child(nm)
	var line := UiKit.label(d["line"], 16, NeonPalette.CREAM) if not compact else _small(d["line"], NeonPalette.CREAM)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size = Vector2(w - 36.0, 0)
	v.add_child(line)
	return b
