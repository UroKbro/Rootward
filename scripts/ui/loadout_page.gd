extends RefCounted
## The pause menu's BUILD tab ([TAB]): everything owned, in three compact columns plus one line per gun.
## Left: melee and the Q / E / R ability slots. Middle: the 6-notch charm grid and its charms. Right: items.
## Each row: small icon (framed in its rarity colour), name, one short line.
## LoadoutPage.build(box, Game.loadout) fills a VBoxContainer.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")

const FM := preload("res://scripts/world/forge_math.gd")
const Weapons := preload("res://scripts/weapons.gd")

const ICON_PX := 3.0
const ROW_W := 236.0
const ITEM_W := 292.0 ## items sit in a 2-column wrap grid, so any number of item types fits
const ROW_H := 36.0 ## estimated height of one row (icon + gap), for sizing the scroll area
const MAX_H := 392.0 ## the page scrolls (mouse wheel) past this height


## The BUILD page: header ($), three columns (melee + Q/E/R, 6-notch charm grid, items wrapped in two columns) and
## one line per owned gun with its forge upgrades. Content taller than MAX_H scrolls instead of running off the screen.
static func build(box: VBoxContainer, lo) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ht := UiKit.label("BUILD", 16, NeonPalette.VIOLET)
	ht.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(ht)
	head.add_child(UiKit.label("%d $" % Game.gold, 16, NeonPalette.YELLOW))
	box.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(scroll)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(body)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	cols.alignment = BoxContainer.ALIGNMENT_CENTER
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(cols)
	var left := _column(cols, ROW_W)
	var mid := _column(cols, ROW_W)
	var right := _column(cols, ITEM_W * 2.0 + 8.0)
	_header(left, "MELEE  %s" % UiKit.prompt_badge("melee"))
	var m: Dictionary = Defs.MELEE[lo.melee]
	_row(left, m["name"], m["line"], m["color"], m["icon"])
	_header(left, "ABILITIES")
	for i in Defs.ABILITY_SLOTS:
		var id: String = lo.abilities[i]
		var key: String = UiKit.prompt_badge("ability_%d" % (i + 1))
		if id == "":
			_row(left, "%s EMPTY" % key, "BEAT A BOSS TO GET ONE" if i < 2 else "AFTER THE 2ND BOSS", Color("#7b2cbf"), [])
		else:
			var d: Dictionary = Defs.DEFS[id]
			_row(left, "%s %s" % [key, d["name"]], d["line"], d["color"], d["icon"], Defs.rarity_color(id))
	_header(mid, "CHARMS  %d/%d NOTCHES" % [lo.notches_used(), lo.NOTCHES])
	mid.add_child(_notch_grid(lo))
	if lo.charms.is_empty():
		_row(mid, "NONE YET", "", Color("#7b2cbf"), [])
	for id in lo.charms:
		var d: Dictionary = Defs.DEFS[id]
		_row(mid, "%s  %d" % [d["name"], Defs.charm_cost(id)], d["line"], d["color"], d["icon"], Defs.rarity_color(id))
	_header(right, "ITEMS")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(grid)
	var n_items := 0
	for id in Defs.ITEM_IDS:
		if lo.count(id) > 0:
			n_items += 1
			var d: Dictionary = Defs.DEFS[id]
			_row(grid, "%s X%d" % [d["name"], lo.count(id)], d["line"], d["color"], d["icon"], Defs.rarity_color(id), ITEM_W)
	if n_items == 0:
		_row(grid, "NONE YET", "", Color("#7b2cbf"), [])
	_gun_rows(body, Game.owned_weapons)
	var rows := maxi(maxi(2 + Defs.ABILITY_SLOTS + 1, 2 + lo.charms.size() + 1), 2 + ceili(n_items / 2.0))
	scroll.custom_minimum_size = Vector2(ROW_W * 2.0 + ITEM_W * 2.0 + 8.0 + 28.0 + 12.0, minf(rows * ROW_H + 70.0, MAX_H))


## One compact cell per owned gun: its name and the forge upgrades fitted to it (ALT, element, CAP).
static func _gun_rows(body: VBoxContainer, owned: Array) -> void:
	body.add_child(UiKit.label("GUNS", 16, NeonPalette.VIOLET))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(grid)
	for id in Weapons.ORDER:
		if not owned.has(id):
			continue
		var d: Dictionary = Weapons.DEFS[id]
		var v := VBoxContainer.new()
		v.custom_minimum_size = Vector2(ROW_W, 0)
		v.add_theme_constant_override("separation", 2)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(UiKit.label(String(d["name"]), 16, d["color"]))
		var tags := FM.tags(Game.forge, id)
		var l := Label.new()
		l.text = "  ".join(tags) if not tags.is_empty() else "NO UPGRADES"
		l.add_theme_font_size_override("font_size", 8)
		l.add_theme_color_override("font_color", NeonPalette.CREAM if not tags.is_empty() else Color("#7b2cbf"))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
		grid.add_child(v)


const CELL := 28.0
const CELL_GAP := 4.0


## The 6-notch grid: each charm fills as many cells as it costs (icon in its first cell); free notches are empty frames.
static func _notch_grid(lo) -> Control:
	var grid := Control.new()
	var n: int = lo.NOTCHES
	grid.custom_minimum_size = Vector2(n * CELL + (n - 1) * CELL_GAP, CELL + 4)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var charms: Array = lo.charms.duplicate()
	grid.draw.connect(func():
		for i in n:
			grid.draw_rect(Rect2(Vector2(i * (CELL + CELL_GAP), 2), Vector2(CELL, CELL)), Color("#7b2cbf"), false, 2.0)
		var at := 0
		for id in charms:
			var cost := Defs.charm_cost(id)
			var d: Dictionary = Defs.DEFS[id]
			var r := Rect2(Vector2(at * (CELL + CELL_GAP), 2), Vector2(cost * CELL + (cost - 1) * CELL_GAP, CELL))
			grid.draw_rect(r, Color(d["color"], 0.25))
			grid.draw_rect(r, Defs.rarity_color(id), false, 2.0)
			Defs.draw_icon(grid, d["icon"], d["color"], Rect2(r.position, Vector2(CELL, CELL)), 3.0)
			at += cost)
	return grid


static func _column(parent: Control, width: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.custom_minimum_size = Vector2(width, 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(v)
	return v


static func _header(box: Control, text: String) -> void:
	box.add_child(UiKit.label(text, 16, NeonPalette.VIOLET))


## Icon (7x7 art at ICON_PX) + name (16 px) over its line (8 px).
static func _row(box: Control, name_text: String, line: String, color: Color, icon: Array, frame := Color(0, 0, 0, 0), width := 0.0) -> void:
	var h := HBoxContainer.new()
	if width > 0.0:
		h.custom_minimum_size = Vector2(width, 0)
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Control.new()
	ic.custom_minimum_size = Vector2(7 * ICON_PX + 6, 7 * ICON_PX + 6)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.draw.connect(func():
		var r := Rect2(Vector2.ZERO, ic.size)
		ic.draw_rect(r, Color("#2a0f45"))
		if frame.a > 0.0:
			ic.draw_rect(r, frame, false, 2.0) # rarity colour
		if not icon.is_empty():
			Defs.draw_icon(ic, icon, color, r, ICON_PX))
	h.add_child(ic)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UiKit.label(name_text, 16, color))
	if line != "":
		var l := Label.new()
		l.text = line
		l.add_theme_font_size_override("font_size", 8)
		l.add_theme_color_override("font_color", NeonPalette.CREAM)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
	h.add_child(v)
	box.add_child(h)
