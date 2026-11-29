extends "res://scripts/ui/hud/hud_panel.gd"
## Bottom right: a tiny hint line "[G] LOOT · [H] HIDE HUD", then the skill slots F (melee) / Q / E
## (abilities), each a slanted frame with its key badge, icon, cooldown wipe and short name. The R slot
## appears only when the abilities module reports an ability in slot 3 (Task 14). Right-aligned:
## hud.gd places the panel by its right edge, and the width follows the slot count.

const Defs := preload("res://scripts/upgrades/defs.gd")

const SLOT := Vector2(84, 80)
const GAP := 8.0
const TOP := 18.0
const H := TOP + SLOT.y

var _t := 0.0


func panel_size() -> Vector2:
	return Vector2(_width(3), H)


func _slots() -> int:
	return 4 if hud.abilities != null and hud.abilities.has_ability(2) else 3


func _width(n: int) -> float:
	return SLOT.x * n + GAP * (n - 1)


func tick(delta: float) -> void:
	_t += delta
	var w := _width(_slots())
	if size.x != w:
		position.x += size.x - w
		size.x = w
		force()
	super.tick(delta)


func animating() -> bool:
	if hud.weapons != null and hud.weapons.melee_ratio() > 0.0:
		return true
	if hud.abilities != null:
		for i in 2:
			if hud.abilities.cooldown_ratio(i) > 0.0 or hud.abilities.is_running(i):
				return true
	return false


func signature() -> Array:
	return [Game.loadout.melee, Game.loadout.abilities.duplicate(), UiKit.prompt_badge("melee"),
		UiKit.prompt_badge("ability_1"), UiKit.prompt_badge("ability_2"), UiKit.prompt_badge("ability_3"),
		UiKit.prompt_badge("hide_hud"), UiKit.prompt_badge("interact"), _slots()]


func _draw() -> void:
	var hint := "%s LOOT · %s HIDE HUD" % [UiKit.prompt_badge("interact"), UiKit.prompt_badge("hide_hud")]
	HD.text_r(self, Vector2(size.x, 2), hint, HD.sm(), Color(NeonPalette.CREAM, 0.8))
	if hud.weapons == null:
		return
	var m: Dictionary = Defs.MELEE[Game.loadout.melee]
	_slot(0, "melee", m["name"], m["icon"], m["color"], hud.weapons.melee_ratio(), 0.0, false, "")
	for i in _slots() - 1:
		var id: String = Game.loadout.abilities[i] if i < Game.loadout.abilities.size() else ""
		var action := "ability_%d" % (i + 1)
		if id == "" or hud.abilities == null:
			_slot(i + 1, action, "EMPTY", [], HD.DIM, 0.0, 0.0, false, "empty")
		else:
			var d: Dictionary = Defs.DEFS[id]
			_slot(i + 1, action, d["name"], d["icon"], d["color"], hud.abilities.cooldown_ratio(i),
				hud.abilities.cooldown_left(i), hud.abilities.is_running(i), "")


func _slot(k: int, action: String, label: String, icon: Array, col: Color, wipe: float, secs: float,
		running: bool, state: String) -> void:
	var o := Vector2(k * (SLOT.x + GAP), TOP)
	var r := Rect2(o, SLOT)
	var dim := state != ""
	var edge := HD.PURPLE if dim else col
	if running and fmod(_t * 8.0, 2.0) < 1.0:
		edge = NeonPalette.CREAM
	HD.frame(self, r, edge, Color(HD.DEEP, 0.85) if not dim else Color(NeonPalette.NIGHT, 0.7), 2.0, 6.0)
	if not icon.is_empty():
		var ready := wipe <= 0.0
		var ic := col if ready else col.darkened(0.45)
		var ir := Rect2(o + Vector2(0, 16), Vector2(SLOT.x, SLOT.y - 40))
		Defs.draw_icon(self, icon, NeonPalette.NIGHT, Rect2(ir.position + Vector2(2, 2), ir.size), 3.0)
		Defs.draw_icon(self, icon, ic, ir, 3.0)
	if wipe > 0.0:
		draw_rect(Rect2(o + Vector2(3, 3), Vector2(SLOT.x - 6, (SLOT.y - 6) * wipe)), Color(NeonPalette.NIGHT, 0.7))
		if secs > 0.0:
			HD.text_c(self, Vector2(o.x + SLOT.x * 0.5, o.y + 28), "%d" % int(ceil(secs)), 16, NeonPalette.CREAM)
	HD.text(self, o + Vector2(7, 7), UiKit.prompt_badge(action), 8, col if not dim else Color(NeonPalette.CREAM, 0.5), false)
	var name_s := label
	var fs := 16 if HD.width(name_s, 16) <= SLOT.x - 10.0 else 8
	HD.text_c(self, Vector2(o.x + SLOT.x * 0.5, o.y + SLOT.y - 8 - HD.cap(fs)), HD.fit(name_s, fs, SLOT.x - 8), fs,
		NeonPalette.CREAM if not dim else Color(NeonPalette.CREAM, 0.5))
