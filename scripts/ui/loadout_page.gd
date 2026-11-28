extends RefCounted
## The pause menu's LOADOUT tab: everything owned, one short line each (UI kit labels).
## LoadoutPage.build(box, Game.loadout) fills a VBoxContainer.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")


static func build(box: VBoxContainer, lo) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	_header(box, "MELEE  %s" % UiKit.prompt_badge("melee"))
	var m: Dictionary = Defs.MELEE[lo.melee]
	_row(box, m["name"], m["line"], m["color"])
	_header(box, "ABILITIES")
	for i in 2:
		var id: String = lo.abilities[i]
		var key := UiKit.prompt_key("ability_1" if i == 0 else "ability_2")
		if id == "":
			_row(box, "%s  EMPTY" % key, "BEAT A BOSS TO GET ONE", Color("#7b2cbf"))
		else:
			var d: Dictionary = Defs.DEFS[id]
			_row(box, "%s  %s" % [key, d["name"]], d["line"], d["color"])
	_header(box, "CHARMS  %d/%d" % [lo.charms.size(), lo.MAX_CHARMS])
	if lo.charms.is_empty():
		_row(box, "NONE YET", "", Color("#7b2cbf"))
	for id in lo.charms:
		var d: Dictionary = Defs.DEFS[id]
		_row(box, d["name"], d["line"], d["color"])
	_header(box, "ITEMS")
	var rows: Array = lo.owned_item_rows()
	if rows.is_empty():
		_row(box, "NONE YET", "", Color("#7b2cbf"))
	for r in rows:
		_row(box, r[0], r[1], r[2])


static func _header(box: VBoxContainer, text: String) -> void:
	box.add_child(UiKit.label(text, 16, NeonPalette.VIOLET))


static func _row(box: VBoxContainer, name_text: String, line: String, color: Color) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var n := UiKit.label(name_text, 16, color)
	n.custom_minimum_size = Vector2(176, 0)
	h.add_child(n)
	h.add_child(UiKit.label(line, 16, NeonPalette.CREAM))
	box.add_child(h)
