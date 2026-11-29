extends "res://scripts/ui/hud/hud_panel.gd"
## Top left, borderless (NK's v2 reference): line 1 = orange slanted "STAGE x/y" tag, folder name,
## "· mm:ss.cc" run timer and a dim "PAR m:ss" floor par; line 2 = "<THREAT> // <MOOD>" and "LVL n";
## a thin multicolour floor-progress bar; ONE objective line with a checkbox
## ("SLAY GUARDIANS k/n", "DEFEAT <BOSS>", or "EXIT OPEN: ENTER PORTAL ^ 64M").

const W := 420.0
const H := 88.0
const W_BIG := 480.0 ## small windows: PAR moves to line 2 at 16 px
const PROGRESS_COLS := [Color("#2ef2a8"), Color("#19d3ff"), Color("#ffd23f"), Color("#ff9f1c"), Color("#ff2e88"), Color("#c43bff")]

var _fps := 0
var _fps_t := 0.0


func panel_size() -> Vector2:
	return Vector2(W_BIG if HD.large_small else W, H)


func tick(delta: float) -> void:
	if hud.show_fps:
		_fps_t -= delta
		if _fps_t <= 0.0:
			_fps_t = 0.5
			_fps = int(Engine.get_frames_per_second())
	super.tick(delta)


func signature() -> Array:
	return [Game.format_run_time(Game.run_time), Game.floor_index, hud.par_text(), hud.mood_name(),
		snappedf(hud.floor_progress(), 0.01), hud.threat_name(), hud.objective_line(),
		_fps if hud.show_fps else -1]


func _draw() -> void:
	var W := size.x
	var big := HD.large_small
	var i := Game.floor_index
	var n := Game.run_length()
	var dim := Color(NeonPalette.CREAM, 0.6)
	# Line 1: STAGE tag, folder name, run timer, par.
	var tag := "STAGE %d/%d" % [i + 1, n]
	var tr := Rect2(0, 0, HD.width(tag, 16) + 22.0, 24)
	HD.slant(self, Rect2(tr.position + Vector2(2, 2), tr.size), NeonPalette.NIGHT)
	HD.slant(self, tr, NeonPalette.ORANGE)
	HD.text(self, tr.position + Vector2(11, 7), tag, 16, NeonPalette.NIGHT, false)
	var timer := Game.format_run_time(Game.run_time)
	var tail := "" if big else "  PAR %s" % hud.par_text() # big: PAR goes on line 2
	if hud.show_fps:
		tail += "  %d FPS" % _fps
	var right_w := HD.width(" · ", 16) + HD.mono_width(timer, 16) + HD.width(tail, HD.sm())
	var x := tr.end.x + 10.0
	var fname := Game.floor_name(i)
	var max_w := W - x - right_w
	# Story floor name on line 1. The real folder name stays visible: small, right-aligned under the progress bar.
	var folder := Game.folder_name(i)
	var fs := 24 if HD.width(fname, 24) <= max_w else 16
	x += HD.text(self, Vector2(x, (24.0 - HD.cap(fs)) * 0.5), HD.fit(fname, fs, max_w), fs, NeonPalette.YELLOW)
	x += HD.text(self, Vector2(x, 7), " · ", 16, dim)
	x += HD.mono(self, Vector2(x, 7), timer, 16, NeonPalette.CREAM)
	HD.text(self, Vector2(x, 7 if big else 12), tail, HD.sm(), dim)
	# Line 2: threat // mood, enemy level at the bar's right end.
	var lvl := "LVL %d" % (i + 1)
	var lw := HD.text_r(self, Vector2(W, 34), lvl, 16, NeonPalette.YELLOW)
	if big:
		lw += HD.text_r(self, Vector2(W - lw, 34), "PAR %s  " % hud.par_text(), 16, dim)
	var threat := "%s // %s" % [hud.threat_name(), hud.mood_name()]
	HD.text(self, Vector2(0, 34), HD.fit(threat, 16, W - lw - 16.0), 16, NeonPalette.HOT_PINK)
	# Floor progress: one segment per floor, the current one filled by its objective.
	var bar := Rect2(0, 54, W, 4)
	HD.backed(self, bar)
	var gap := 2.0
	var sw := (bar.size.x - gap * (n - 1)) / maxf(1.0, n)
	var cur: float = hud.floor_progress()
	for k in n:
		var r := Rect2(bar.position.x + k * (sw + gap), bar.position.y, sw, bar.size.y)
		var col: Color = PROGRESS_COLS[mini(floori(float(k * PROGRESS_COLS.size()) / maxi(n, 1)), PROGRESS_COLS.size() - 1)]
		var f := 1.0 if k < i else (cur if k == i else 0.0)
		HD.bar(self, r, f, col, HD.DEEP)
		if k == i:
			var mx := r.position.x + roundf(r.size.x * f) - 1.0
			draw_rect(Rect2(mx - 1, r.position.y - 3, 4, r.size.y + 6), NeonPalette.NIGHT)
			draw_rect(Rect2(mx, r.position.y - 2, 2, r.size.y + 4), NeonPalette.CREAM)
	if folder != "":
		var ftxt := HD.fit("DIR " + folder, 8, W * 0.5)
		HD.text_r(self, Vector2(W, 60), ftxt, 8, dim)
	# Objective line.
	var ob: Array = hud.objective_line() # [text, exit open, distance text]
	var exit_open: bool = ob[1]
	HD.checkbox(self, Vector2(0, 68), exit_open)
	var ox := 20.0
	var dist: String = ob[2]
	var dw := HD.width(dist, 16) + 8.0 if dist != "" else 0.0
	ox += HD.text(self, Vector2(ox, 69), HD.fit(ob[0], 16, W - ox - dw), 16, NeonPalette.MINT if exit_open else NeonPalette.CREAM)
	if dist != "":
		HD.text(self, Vector2(ox + 8.0, 69), dist, 16, NeonPalette.CYAN)
