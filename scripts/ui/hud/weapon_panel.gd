extends "res://scripts/ui/hud/hud_panel.gd"
## Bottom left, above HP, borderless: "N // NAME // MODE xx%" (+ OVERCHARGED / EMPTY / RELOAD) and
## 4 small weapon chips (key, icon, ammo bar; the held one framed in its colour).

const Weapons := preload("res://scripts/weapons.gd")
const W_MATH := preload("res://scripts/world/weapon_math.gd")
const FM := preload("res://scripts/world/forge_math.gd")

const W := 420.0
const H := 62.0
const MODES := {"ping": "TAP", "scatter": "SPREAD", "pipe": "BEAM", "compress": "CHARGE"}
const CHIP := Vector2(48, 34)
const CHIP_Y := 26.0


func panel_size() -> Vector2:
	return Vector2(W, H)


func _fill(id: String) -> float:
	var cap: float = hud.weapons.cap_of(id)
	return 1.0 if cap <= 0.0 else clampf(hud.weapons.ammo(id) / cap, 0.0, 1.0)


func _status() -> String:
	var w = hud.weapons
	var id: String = w.current
	if id == "compress" and W_MATH.charge_ratio(w.charge_t) >= 0.999:
		return "OVERCHARGED"
	if float(Weapons.DEFS[id]["cap"]) > 0.0 and w.ammo(id) <= 0.0:
		return "EMPTY"
	if w.cool_left() > 0.25:
		return "RELOAD"
	return ""


## Held weapon's percentage: charge while COMPRESS charges, else ammo.
func _pct() -> float:
	var w = hud.weapons
	if w.current == "compress" and w.charge_t > 0.0:
		return W_MATH.charge_ratio(w.charge_t)
	return _fill(w.current)


func signature() -> Array:
	var w = hud.weapons
	if w == null:
		return []
	var owned := []
	for id in Weapons.ORDER:
		owned.append([w.owns(id), int(_fill(id) * 40.0)])
	return [w.current, _status(), int(_pct() * 100.0), owned, UiKit.prompt_badge("weapon_1"), Game.forge_state(w.current)]


func _draw() -> void:
	var w = hud.weapons
	if w == null:
		return
	var id: String = w.current
	var def: Dictionary = Weapons.DEFS[id]
	var col: Color = def["color"]
	var pct := "INF" if float(def["cap"]) <= 0.0 else "%d%%" % int(round(_pct() * 100.0))
	var sep := Color(NeonPalette.CREAM, 0.6)
	var x := 0.0
	x += HD.text(self, Vector2(x, 2), "%d" % (Weapons.ORDER.find(id) + 1), 16, NeonPalette.CREAM)
	x += HD.text(self, Vector2(x, 2), " // ", 16, sep)
	x += HD.text(self, Vector2(x, 2), def["name"], 16, col)
	x += HD.text(self, Vector2(x, 2), " // %s " % MODES[id], 16, NeonPalette.CREAM)
	x += HD.mono(self, Vector2(x, 2), pct, 16, NeonPalette.MINT)
	var st := _status()
	if st != "":
		var sc := NeonPalette.MINT if st == "OVERCHARGED" else (NeonPalette.HOT_PINK if st == "EMPTY" else NeonPalette.ORANGE)
		x += HD.text(self, Vector2(x + 12.0, 2), st, 16, sc) + 12.0
	# Forge upgrades on the held gun: its alt-fire key and its element.
	var fs := Game.forge_state(id)
	if fs["alt"]:
		x += HD.text(self, Vector2(x + 8.0, 2), "ALT", 16, NeonPalette.ORANGE) + 8.0
	if fs["element"] != "":
		var ed: Dictionary = FM.ELEMENT_DEF[fs["element"]]
		HD.text(self, Vector2(x + 8.0, 2), String(ed["name"]), 16, ed["color"])
	for i in Weapons.ORDER.size():
		_chip(Vector2(i * (CHIP.x + 6.0), CHIP_Y), Weapons.ORDER[i], i)


func _chip(o: Vector2, id: String, i: int) -> void:
	var w = hud.weapons
	var owned: bool = w.owns(id)
	var cur: bool = id == w.current
	var col: Color = Weapons.DEFS[id]["color"]
	var r := Rect2(o, CHIP)
	draw_rect(r, Color(HD.DEEP, 0.9) if cur else Color(NeonPalette.NIGHT, 0.7))
	HD.outline(self, r, NeonPalette.MINT if cur else HD.PURPLE, 2.0 if cur else 1.0)
	var rows: Array = Weapons.ICONS[id]
	var px := 2.0
	var io := (o + Vector2((CHIP.x - 11 * px) * 0.5 + 4.0, 9)).floor()
	for ry in rows.size():
		for rx in String(rows[ry]).length():
			var ch: String = rows[ry][rx]
			if ch == ".":
				continue
			var pc: Color = Weapons.icon_color(ch, id) if owned else HD.PURPLE
			if owned and not cur:
				pc = pc.darkened(0.4)
			draw_rect(Rect2(io + Vector2(rx, ry) * px, Vector2(px, px)), pc)
	# Number keys exist on keyboard only (pads cycle with the d-pad).
	var key := UiKit.prompt_key("weapon_%d" % (i + 1))
	if key.length() == 1:
		HD.text(self, o + Vector2(4, 4), key, 8, col if owned else HD.DIM, false)
	if owned and float(Weapons.DEFS[id]["cap"]) > 0.0:
		HD.bar(self, Rect2(o + Vector2(5, CHIP.y - 6), Vector2(CHIP.x - 10, 2)), _fill(id), col, HD.PURPLE)
