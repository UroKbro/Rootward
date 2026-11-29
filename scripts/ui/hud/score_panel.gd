extends "res://scripts/ui/hud/hud_panel.gd"
## Top right, borderless: one line "$ n  <diamond> n  0000000" (score big), then the compact style
## rank (scripts/world/style_rank.gd, Game.style): rank NAME in its colour beside a square letter tile,
## one small "PTS · FRESH/STALE x · CHAIN xN" line and a thin freshness bar.

const StyleRank := preload("res://scripts/world/style_rank.gd")

const W := 340.0
const H := 96.0
const W_BIG := 430.0 ## small windows: the 16 px stats line sits under the tile and needs the width
const H_BIG := 112.0
const TILE := 40.0

var shown := 0.0
var _punch := 0.0
var _rank := 0
var _flash := 0.0


func panel_size() -> Vector2:
	return Vector2(W_BIG, H_BIG) if HD.large_small else Vector2(W, H)


func snap() -> void:
	shown = hud.shards.score


func punch() -> void:
	_punch = 1.0


func gold() -> int:
	return int(Game.get("gold")) if "gold" in Game else 0


## Width of line 1 ($ n, shards, score) for hud.gd's items-chip gap; a little slack for growing counts.
func line_width() -> float:
	var sh := "%d" % (Game.shard_count + hud.shards.collected_count)
	return HD.mono_width("0000000", 48) + 16.0 + HD.mono_width(sh, 16) + 36.0 + HD.mono_width("%d" % gold(), 16) \
		+ 4.0 + HD.width("$", 16) + 24.0


func _source() -> String:
	return hud.weapons.current if hud.weapons != null else ""


func tick(delta: float) -> void:
	var target := float(hud.shards.score)
	shown = move_toward(shown, target, maxf(60.0, absf(target - shown) * 8.0) * delta)
	_punch = move_toward(_punch, 0.0, delta * 5.0)
	var r: int = Game.style.rank()
	if r > _rank:
		_flash = 1.0
	_rank = r
	_flash = move_toward(_flash, 0.0, delta * 2.5)
	super.tick(delta)


func animating() -> bool:
	return _flash > 0.0


func signature() -> Array:
	var st = Game.style
	return [int(shown), Game.shard_count + hud.shards.collected_count, gold(), _punch > 0.0,
		st.total, _rank, int(st.progress() * 40.0), snappedf(st.freshness(_source()), 0.01), hud.shards.combo]


func _draw() -> void:
	var W := size.x
	var big := HD.large_small
	# Line 1: $ and shards, then the score (right).
	var col := NeonPalette.CREAM if _punch > 0.5 else NeonPalette.YELLOW
	var sw := HD.mono_r(self, Vector2(W, 0), "%07d" % mini(int(shown), 9999999), 48, col)
	var y := HD.cap(48) - HD.cap(16)
	var x := W - sw - 16.0
	x -= HD.mono_r(self, Vector2(x, y), "%d" % (Game.shard_count + hud.shards.collected_count), 16, NeonPalette.CYAN) + 14.0
	HD.diamond(self, Vector2(x + 1, y + 5) + Vector2(1, 1), 4, NeonPalette.NIGHT)
	HD.diamond(self, Vector2(x, y + 5), 4, NeonPalette.CYAN)
	x -= 22.0
	x -= HD.mono_r(self, Vector2(x, y), "%d" % gold(), 16, NeonPalette.YELLOW) + 4.0
	HD.text_r(self, Vector2(x, y), "$", 16, NeonPalette.ORANGE)
	# Compact rank: letter tile at the right, name beside it, one small stats line under the name.
	var st = Game.style
	var rd: Dictionary = StyleRank.RANKS[_rank]
	var rc: Color = rd["color"]
	var tile := Rect2(W - TILE, 42, TILE, TILE)
	draw_rect(tile.grow(2), NeonPalette.NIGHT)
	draw_rect(tile, HD.DEEP)
	HD.outline(self, tile, NeonPalette.CREAM if _flash > 0.5 else rc, 2.0)
	var letter: String = rd["id"]
	var ls := 24 if letter.length() == 1 else 16
	HD.text_c(self, Vector2(tile.get_center().x + 1, tile.position.y + (TILE - 6.0 - HD.cap(ls)) * 0.5), letter, ls, rc)
	HD.bar(self, Rect2(tile.position + Vector2(5, TILE - 8), Vector2(TILE - 10, 3)), st.progress(), rc, HD.PURPLE)
	var nx := tile.position.x - 10.0
	HD.text_r(self, Vector2(nx, 44), rd["name"], 24, rc)
	# Stats line, right-aligned to the name: PTS · FRESH/STALE x · CHAIN xN.
	var f: float = st.freshness(_source())
	var stale := f < 0.999
	var parts := [["%s PTS" % HD.thousands(st.total), NeonPalette.CREAM],
		[" · ", Color(NeonPalette.CREAM, 0.5)],
		["%s %.1fX" % ["STALE" if stale else "FRESH", f], NeonPalette.ORANGE if stale else NeonPalette.MINT]]
	var combo: int = hud.shards.combo
	if combo >= 2:
		parts += [[" · ", Color(NeonPalette.CREAM, 0.5)], ["CHAIN X%d" % combo, NeonPalette.HOT_PINK]]
	var fs := HD.sm()
	var pw := 0.0
	for p in parts:
		pw += HD.width(p[0], fs)
	var px := nx - pw
	var py := 74.0
	if big: # 16 px: own row under the tile, right-aligned to the panel edge
		px = W - pw
		py = 88.0
	for p in parts:
		px += HD.text(self, Vector2(px, py), p[0], fs, p[1])
	# Freshness bar: mint when fresh, orange -> pink as the held weapon goes stale.
	var fr := clampf((f - StyleRank.FRESH_MIN) / (1.0 - StyleRank.FRESH_MIN), 0.0, 1.0)
	var fc := NeonPalette.MINT if fr > 0.99 else (NeonPalette.ORANGE if fr > 0.4 else NeonPalette.HOT_PINK)
	var br := Rect2(W - 250.0, 108 if big else 90, 250.0, 3)
	HD.backed(self, br)
	HD.bar(self, br, fr, fc, HD.PURPLE)
