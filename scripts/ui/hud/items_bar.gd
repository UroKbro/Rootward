extends "res://scripts/ui/hud/hud_panel.gd"
## Top centre: one compact slanted chip "[TAB] ITEMS (n)" (items + charms, scripts/world/hud_info.gd)
## with a pink dot while something picked up hasn't been seen in BUILD (Game.loadout.unseen).
## TAB still opens the pause menu's LOADOUT page. Sizes itself; hud.gd sets center_x and max_w,
## and the chip drops to 8 px text when 16 px doesn't fit (960x540).

const HudInfo := preload("res://scripts/world/hud_info.gd")

const DOT := 6.0

var center_x := 640.0
var max_w := 400.0


func _count() -> int:
	return HudInfo.item_total(Game.loadout.items, Game.loadout.charms)


func _font_size() -> int:
	return 16 if _chip_w(16) <= max_w else 8


func _chip_w(fs: int) -> float:
	return 14.0 + HD.width(UiKit.prompt_badge("loadout") + " ", fs) + HD.width("ITEMS (%d)" % _count(), fs) \
		+ 10.0 + DOT + 14.0


func signature() -> Array:
	return [_count(), Game.loadout.unseen, UiKit.prompt_badge("loadout"), center_x, max_w]


func tick(delta: float) -> void:
	var before := _sig
	super.tick(delta)
	if _sig == before and size.x > 0.0:
		return
	var fs := _font_size()
	size = Vector2(_chip_w(fs), 24.0 if fs == 16 else 18.0)
	position = Vector2(roundf(center_x - size.x * 0.5), position.y)


func _draw() -> void:
	var fs := _font_size()
	HD.frame(self, Rect2(Vector2.ZERO, size), NeonPalette.VIOLET, Color(NeonPalette.NIGHT, 0.75), 2.0, 6.0)
	var y := floorf((size.y - HD.cap(fs)) * 0.5)
	var x := 14.0
	x += HD.text(self, Vector2(x, y), UiKit.prompt_badge("loadout") + " ", fs, NeonPalette.CYAN, false)
	x += HD.text(self, Vector2(x, y), "ITEMS (%d)" % _count(), fs, NeonPalette.CREAM, false)
	if Game.loadout.unseen:
		draw_rect(Rect2(Vector2(x + 10.0, floorf((size.y - DOT) * 0.5)), Vector2(DOT, DOT)), NeonPalette.HOT_PINK)
