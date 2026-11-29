extends "res://scripts/ui/hud/hud_panel.gd"
## Bottom left, borderless: pixel heart, "HP / MAX HP +N SHIELD", ONE segmented bar (HP in pink, then
## shield in cyan, scaled to max HP + max shield) with a chip-damage trail, then one pip per dash charge
## (THREADS adds pips) and "[SHIFT] DASH". Stays visible when the HUD is hidden.

const W := 420.0
const H := 66.0
const PX := 4.0
const BAR_X := 48.0
const BAR_W := 300.0
const SEGS := 30
const HEART := [
	".XX...XX.",
	"XHHX.XXXX",
	"XHXXXXXXX",
	"XXXXXXXXX",
	".XXXXXXX.",
	"..XXXXX..",
	"...XXX...",
	"....X....",
]

var ghost := 100.0
var _shake := 0.0
var _t := 0.0


func panel_size() -> Vector2:
	return Vector2(W, H)


func hurt() -> void:
	_shake = 1.0


func tick(delta: float) -> void:
	var p = hud.player
	_t += delta
	_shake = move_toward(_shake, 0.0, delta * 3.0)
	ghost = move_toward(ghost, p.health, delta * (25.0 if ghost - p.health < 30.0 else 60.0))
	if p.health > ghost:
		ghost = p.health
	super.tick(delta)


func _low() -> bool:
	return hud.player.health / hud.player.max_health < 0.3


func animating() -> bool:
	var p = hud.player
	return _shake > 0.0 or _low() or absf(ghost - p.health) > 0.01 or p.dash_refill_ratio() < 1.0


func signature() -> Array:
	var p = hud.player
	return [int(ceil(p.health)), p.max_health, int(p.shield * 4.0), p.max_shield, p.dash_charges(), p.max_dash,
		UiKit.prompt_badge("dash")]


func _draw() -> void:
	var p = hud.player
	var low := _low()
	var pulse := 0.5 + 0.5 * sin(_t * (10.0 if low else 3.0))
	var off := (Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * 5.0).round()
	# Heart (beats when low).
	var ho := off + Vector2(2, 14) - (Vector2(1, 1) if low and pulse > 0.8 else Vector2.ZERO)
	for pass_i in 2:
		for y in HEART.size():
			var row: String = HEART[y]
			for x in row.length():
				if row[x] == ".":
					continue
				if pass_i == 0:
					draw_rect(Rect2(ho + Vector2(x, y) * PX - Vector2(2, 2), Vector2(PX + 4, PX + 4)), NeonPalette.NIGHT)
				else:
					draw_rect(Rect2(ho + Vector2(x, y) * PX, Vector2(PX, PX)), NeonPalette.CREAM if row[x] == "H" else NeonPalette.HOT_PINK)
	# Numbers.
	var x := off.x + BAR_X
	x += HD.mono(self, Vector2(x, off.y), "%d" % int(ceil(p.health)), 32, NeonPalette.CREAM)
	x += HD.text(self, Vector2(x + 8, off.y + 10), "/ %d HP" % p.max_health, 16, Color(NeonPalette.CREAM, 0.75)) + 20.0
	if p.shield > 0.5:
		HD.text(self, Vector2(x, off.y + 10), "+%d SHIELD" % int(p.shield), 16, NeonPalette.CYAN)
	# One segmented bar: HP (pink), shield (cyan), chip-damage trail (cream), empty (deep).
	var total := maxf(1.0, float(p.max_health) + float(p.max_shield))
	var hp_end := clampf(p.health / total, 0.0, 1.0)
	var ghost_end := clampf((ghost + p.shield) / total, 0.0, 1.0)
	var sh_end := clampf((p.health + p.shield) / total, 0.0, 1.0)
	var pink := NeonPalette.HOT_PINK.lightened(0.25) if low and pulse > 0.6 else NeonPalette.HOT_PINK
	var bar := Rect2(off + Vector2(BAR_X, 28), Vector2(BAR_W, 10))
	HD.backed(self, bar, 2.0)
	var gap := 2.0
	var sw := (BAR_W - gap * (SEGS - 1)) / SEGS
	for i in SEGS:
		var a := float(i) / SEGS
		var b := float(i + 1) / SEGS
		var r := Rect2(bar.position + Vector2(i * (sw + gap), 0), Vector2(sw, bar.size.y))
		draw_rect(r, HD.DEEP)
		_fill_seg(r, a, b, 0.0, hp_end, pink)
		_fill_seg(r, a, b, hp_end, sh_end, NeonPalette.CYAN)
		_fill_seg(r, a, b, sh_end, ghost_end, NeonPalette.CREAM)
		draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(1, 1, 1, 0.18))
	# Dash pips + label.
	var label := "%s DASH" % UiKit.prompt_badge("dash")
	var n: int = maxi(1, p.max_dash)
	var pw := clampf( (BAR_W - HD.width(label, HD.sm()) - 12.0 - (n - 1) * 6.0) / n, 8.0, 48.0)
	var charges: int = p.dash_charges()
	var px0 := off.x + BAR_X
	for i in n:
		var f: float = 1.0 if i < charges else (p.dash_refill_ratio() if i == charges else 0.0)
		_pip(Vector2(px0, off.y + 48), pw, f)
		px0 += pw + 6.0
	HD.text(self, Vector2(px0 + 6.0, off.y + (46 if HD.large_small else 48)), label, HD.sm(), NeonPalette.CYAN)


## Fills the part of segment [a, b] (bar fractions) that lies inside [from, to].
func _fill_seg(r: Rect2, a: float, b: float, from: float, to: float, col: Color) -> void:
	var lo := maxf(a, from)
	var hi := minf(b, to)
	if hi <= lo:
		return
	var x0 := r.position.x + roundf((lo - a) / (b - a) * r.size.x)
	var x1 := r.position.x + roundf((hi - a) / (b - a) * r.size.x)
	if x1 > x0:
		draw_rect(Rect2(x0, r.position.y, x1 - x0, r.size.y), col)


## A slanted pip: 3 rows, each shifted 1 px right going up, on a dark backing.
func _pip(o: Vector2, w: float, f: float) -> void:
	draw_rect(Rect2(o - Vector2(1, 1), Vector2(w + 4, 8)), NeonPalette.NIGHT)
	for r in 3:
		var sl := 2.0 - r
		var row := Rect2(o + Vector2(sl, r * 2.0), Vector2(w, 2))
		draw_rect(row, HD.DEEP)
		if f > 0.0:
			draw_rect(Rect2(row.position, Vector2(roundf(w * f), 2)), NeonPalette.CYAN if f >= 1.0 else Color("#3a6bff"))
