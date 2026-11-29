extends Control
## Animated art for the loading screen's steps, drawn in 4 px "art pixels" in palette colors:
##   scan  file glyphs stream down into a funnel (procedural, never real names)
##   map   a pixel tree of folders draws itself, the run path lights up
##   story a process hops up the floors toward ROOT
##   build the floor map prints cell by cell from the spawn
## Set `mode`, `t` (seconds since the step started) and, for "build", set_floor().

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")

const PX := 4.0
const FILE_COUNT := 26
const FILE_COLORS := [NeonPalette.YELLOW, NeonPalette.CYAN, NeonPalette.HOT_PINK, NeonPalette.MINT, NeonPalette.ORANGE, NeonPalette.VIOLET]
const FOLDER := [
	"XXX......",
	"XYYYYYYY.",
	"XYYYYYYYY",
	"XYYYYYYYY",
	"XYYYYYYYY",
	"XXXXXXXXX",
]

var mode := "scan"
var t := 0.0
var floors := 5 ## floors in the run (story mode)
var _map: PackedStringArray = PackedStringArray()
var _map_t0 := -1.0
var _order: Array[Vector2i] = []
var _spawn := Vector2i.ZERO
var _exit := Vector2i.ZERO
var _tree: Array = [] ## {pos, parent, on_path}
var _files: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	for i in FILE_COUNT:
		_files.append({"x": rng.randf(), "phase": rng.randf(), "speed": 0.35 + rng.randf() * 0.25, "c": i % FILE_COLORS.size(), "kind": rng.randi() % 3})
	_make_tree(rng)


func reset(new_mode: String) -> void:
	mode = new_mode
	t = 0.0


## Hands the generated floor (Floorgen dict) to the "build" art; the print starts now.
func set_floor(f: Dictionary) -> void:
	_map = f.get("map", PackedStringArray())
	_spawn = f.get("spawn", Vector2i.ZERO)
	_exit = f.get("exit", Vector2i.ZERO)
	_order = []
	for y in _map.size():
		for x in _map[y].length():
			if _map[y][x] == ".":
				_order.append(Vector2i(x, y))
	var sp := _spawn
	_order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := absi(a.x - sp.x) + absi(a.y - sp.y)
		var db := absi(b.x - sp.x) + absi(b.y - sp.y)
		return da < db or (da == db and (a.y < b.y or (a.y == b.y and a.x < b.x))))
	_map_t0 = t


## 0..1 how much of the floor map has printed (1 when there is no map yet is NOT assumed: 0).
func reveal_ratio() -> float:
	if _map_t0 < 0.0 or _order.is_empty():
		return 0.0
	return clampf((t - _map_t0) / 1.1, 0.0, 1.0)


## Prints the whole floor map at once (any button on the loading screen).
func skip_reveal() -> void:
	if _map_t0 >= 0.0:
		_map_t0 = minf(_map_t0, t - 1.1)


func _process(delta: float) -> void:
	t += delta
	queue_redraw()


func _r(x: float, y: float, w: float, h: float, c: Color) -> void:
	draw_rect(Rect2(floorf(x / PX) * PX, floorf(y / PX) * PX, maxf(w, PX), maxf(h, PX)), c)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(NeonPalette.NIGHT, 0.55))
	match mode:
		"scan": _draw_scan()
		"map": _draw_map()
		"story": _draw_story()
		"build": _draw_build()
	# Frame ticks in the corners keep the art area reading as one panel.
	for c in [Vector2(0, 0), Vector2(size.x - 16, 0), Vector2(0, size.y - 4), Vector2(size.x - 16, size.y - 4)]:
		_r(c.x, c.y, 16, 4, NeonPalette.VIOLET)


# ------------------------------------------------------------------ scan

func _draw_file(cx: float, cy: float, s: float, col: Color, kind: int) -> void:
	var u := PX * 1.5 if s > 0.7 else PX * 0.75 # art pixel of this page: shrinks as it nears the funnel
	var w := 5.0 * u
	var h := 6.0 * u
	var x := floorf((cx - w * 0.5) / PX) * PX
	var y := floorf((cy - h * 0.5) / PX) * PX
	draw_rect(Rect2(x - 2, y - 2, w + 4, h + 4), NeonPalette.CREAM) # white outline reads on the dark panel
	draw_rect(Rect2(x, y, w, h), col)
	draw_rect(Rect2(x + w - u, y, u, u), NeonPalette.CREAM) # folded corner
	draw_rect(Rect2(x + w - u, y, u, u), NeonPalette.NIGHT.lerp(col, 0.2))
	if u >= PX:
		var line := col.darkened(0.55)
		draw_rect(Rect2(x + u * 0.8, y + h * 0.42, w - u * 1.6, u * 0.5), line)
		draw_rect(Rect2(x + u * 0.8, y + h * 0.62, (w - u * 1.6) * (0.5 if kind == 1 else 0.85), u * 0.5), line)
		if kind == 2:
			draw_rect(Rect2(x + u * 0.8, y + h * 0.82, (w - u * 1.6) * 0.6, u * 0.5), line)


func _draw_scan() -> void:
	var cx := floorf(size.x * 0.5 / PX) * PX
	var top := size.y * 0.42
	var bot := size.y - 12.0
	# Funnel: filled, narrowing toward the bottom, cyan edges.
	var rows := int((bot - top) / PX)
	for i in rows:
		var f := float(i) / maxf(rows - 1, 1)
		var half := floorf(lerpf(200.0, 14.0, f) / PX) * PX
		var y := top + i * PX
		_r(cx - half, y, half * 2.0, PX, Color("#2a0f45") if i % 2 == 0 else Color("#3b1766"))
		_r(cx - half, y, PX, PX, NeonPalette.CYAN)
		_r(cx + half - PX, y, PX, PX, NeonPalette.CYAN)
	_r(cx - 14, bot, 28, PX, NeonPalette.MINT)
	# Files rain in from the top and funnel toward the center, shrinking.
	for f in _files:
		var u: float = fposmod(t * float(f["speed"]) + float(f["phase"]), 1.0)
		var x0 := lerpf(40.0, size.x - 40.0, float(f["x"]))
		var e := smoothstep(0.3, 0.95, u)
		var x := lerpf(x0, cx, e)
		var y := lerpf(-12.0, bot - 6.0, u)
		var sc := lerpf(1.0, 0.4, e)
		_draw_file(x, y, sc, FILE_COLORS[f["c"]], f["kind"])
	# Counter pips under the funnel pulse as files land.
	for k in 5:
		var on := (int(t * 6.0) % 5) == k
		_r(cx - 40 + k * 16, bot + 4, PX, PX, NeonPalette.YELLOW if on else NeonPalette.VIOLET)


# ------------------------------------------------------------------ map

func _make_tree(rng: RandomNumberGenerator) -> void:
	# 4 levels; level sizes fixed, slots spread over the width in normalized x.
	var counts := [1, 3, 6, 10]
	var levels: Array = []
	var idx := 0
	for L in counts.size():
		var row: Array = []
		for i in counts[L]:
			var x: float = (i + 0.5) / float(counts[L])
			row.append(idx)
			_tree.append({"pos": Vector2(x, L), "parent": -1, "path": false})
			idx += 1
		levels.append(row)
	for L in range(1, counts.size()):
		for id in levels[L]:
			var px: float = _tree[id]["pos"].x
			var best: int = levels[L - 1][0]
			for pid in levels[L - 1]:
				if absf(_tree[pid]["pos"].x - px) < absf(_tree[best]["pos"].x - px):
					best = pid
			_tree[id]["parent"] = best
	# The run path: a chain from the root down to one deep leaf.
	var leaf: int = levels[3][rng.randi() % levels[3].size()]
	var cur := leaf
	while cur >= 0:
		_tree[cur]["path"] = true
		cur = _tree[cur]["parent"]


func _tree_xy(i: int) -> Vector2:
	var n: Dictionary = _tree[i]
	return Vector2(40.0 + n["pos"].x * (size.x - 80.0), 12.0 + n["pos"].y * 36.0)


func _draw_map() -> void:
	var prog := clampf(t / 1.5, 0.0, 1.0)
	var shown := int(prog * (_tree.size() + 1))
	var pulse := int(t * 5.0) % 2
	for pass_i in 2: # edges first, nodes on top
		for i in _tree.size():
			if i >= shown:
				break
			var n: Dictionary = _tree[i]
			var p := _tree_xy(i)
			if pass_i == 0 and n["parent"] >= 0:
				var q := _tree_xy(n["parent"])
				var col: Color = NeonPalette.MINT if n["path"] else NeonPalette.VIOLET
				var my := (q.y + p.y) * 0.5
				_r(q.x, q.y + 8, PX, my - q.y - 8, col)
				_r(minf(q.x, p.x), my, absf(p.x - q.x) + PX, PX, col)
				_r(p.x, my, PX, p.y - my, col)
			elif pass_i == 1:
				_draw_folder(p, NeonPalette.MINT if n["path"] and pulse == 1 else (NeonPalette.YELLOW if n["path"] else NeonPalette.ORANGE if i == 0 else NeonPalette.CYAN))
	if shown > 0:
		var root := _tree_xy(0)
		var font := ThemeDB.fallback_font
		draw_string(font, root + Vector2(22, 14), "ROOT", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, NeonPalette.YELLOW)


func _draw_folder(c: Vector2, col: Color) -> void:
	var ox := c.x - 18.0
	var oy := c.y - 12.0
	for y in FOLDER.size():
		for x in FOLDER[y].length():
			var ch: String = FOLDER[y][x]
			if ch == ".":
				continue
			draw_rect(Rect2(ox + x * 4.0, oy + y * 4.0, 4, 4), NeonPalette.NIGHT if ch == "X" else col)


# ------------------------------------------------------------------ story

func _draw_story() -> void:
	var n := clampi(floors, 2, 14)
	var y := size.y * 0.55
	var x0 := 48.0
	var x1 := size.x - 64.0
	_r(x0, y, x1 - x0, PX, NeonPalette.VIOLET)
	var pos := fposmod(t * 0.45, 1.0) * (n - 1)
	for i in n:
		var x := lerpf(x0, x1, float(i) / (n - 1))
		var lit := float(i) <= pos + 0.01
		var col: Color = NeonPalette.MINT if lit else UiKit.PURPLE
		UiKit.draw_diamond(self, Vector2(floorf(x / PX) * PX, y + 2), 6.0 if i < n - 1 else 9.0, NeonPalette.YELLOW if i == n - 1 else col)
		if lit and i < n - 1:
			_r(x - 2, y + 18, PX, PX, Color(NeonPalette.MINT, 0.6))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(x1 - 22, y + 40), "ROOT", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, NeonPalette.YELLOW)
	draw_string(font, Vector2(x0 - 8, y + 40), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, NeonPalette.CYAN)
	# The process: a pink block hopping along the line, with a blinking cursor tail.
	var px_ := lerpf(x0, x1, pos / (n - 1))
	var hop := absf(sin(pos * PI)) * 24.0
	_r(px_ - 8, y - 20 - hop, 16, 16, NeonPalette.NIGHT)
	_r(px_ - 4, y - 16 - hop, 8, 8, NeonPalette.HOT_PINK)
	if int(t * 4.0) % 2 == 0:
		_r(px_ + 12, y - 16 - hop, PX, 12, NeonPalette.CREAM)
	# Falling data specks in the background.
	for k in 18:
		var sx := fposmod(k * 83.0, size.x)
		var sy := fposmod(t * (20.0 + k % 5 * 8.0) + k * 37.0, size.y)
		_r(sx, sy, PX, PX, Color(NeonPalette.VIOLET, 0.5))


# ------------------------------------------------------------------ build

func _draw_build() -> void:
	var side := maxi(_map.size(), 1)
	var cell := clampf(floorf((size.y - 12.0) / side), 2.0, 8.0)
	var mw := side * cell
	var ox := floorf((size.x - mw) * 0.5)
	var oy := floorf((size.y - mw) * 0.5)
	if _map.is_empty():
		# Waiting for the generator: a sweeping scan grid.
		for gy in 8:
			for gx in 24:
				var on := (gx + gy * 3 + int(t * 10.0)) % 11 == 0
				_r(size.x * 0.5 - 96 + gx * 8, size.y * 0.5 - 32 + gy * 8, PX, PX, NeonPalette.CYAN if on else Color(NeonPalette.VIOLET, 0.35))
		return
	draw_rect(Rect2(ox - 2, oy - 2, mw + 4, mw + 4), Color(UiKit.PURPLE, 0.6))
	var count := int(reveal_ratio() * _order.size())
	for i in count:
		var c := _order[i]
		var col: Color = NeonPalette.CYAN if (c.x + c.y) % 2 == 0 else Color("#2fa8c8")
		draw_rect(Rect2(ox + c.x * cell, oy + c.y * cell, cell, cell), col)
	var head := _order[clampi(count - 1, 0, _order.size() - 1)] if count > 0 else _spawn
	if count < _order.size():
		draw_rect(Rect2(ox + head.x * cell - 2, oy + head.y * cell - 2, cell + 4, cell + 4), NeonPalette.YELLOW)
	var blink := int(t * 4.0) % 2 == 0
	if count > 0:
		draw_rect(Rect2(ox + _spawn.x * cell - 2, oy + _spawn.y * cell - 2, cell + 4, cell + 4), NeonPalette.HOT_PINK)
	if reveal_ratio() >= 1.0:
		draw_rect(Rect2(ox + _exit.x * cell - 2, oy + _exit.y * cell - 2, cell + 4, cell + 4), NeonPalette.YELLOW if blink else NeonPalette.MINT)
