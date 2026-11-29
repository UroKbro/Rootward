extends RefCounted
## Static drawing helpers shared by the HUD panels (scripts/ui/hud/*.gd): pixel text with a dark
## outline and hard drop shadow, fixed-width digits, slanted chips, key badges and tiny pixel icons.
## Text positions are the TOP of the capitals (Silkscreen caps are 5 of every 8 px), not the baseline.

const NeonPalette := preload("res://scripts/palette.gd")
const SlantStyleBox := preload("res://scripts/ui/slant_stylebox.gd")

const DEEP := Color("#2a0f45")
const PURPLE := Color("#4b1d7a")
const DIM := Color("#7b2cbf")
const FILL := Color(0.078, 0.031, 0.129, 0.86)

## Outline offsets (scaled by 1-2 px): the 8 neighbours plus one extra step down-right for the shadow.
const OUTLINE_DIRS := [Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(-1, 0), Vector2(1, 0),
	Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1), Vector2(1, 2), Vector2(2, 2)]

static var _boxes := {}
## True when the HUD is drawn below ~0.9x (window under 1280x720 scale): the 8 px lines become 16 px.
static var large_small := false


## Size of the "small" HUD lines: 8 px normally, 16 px on small windows (hud.gd sets large_small).
static func sm() -> int:
	return 16 if large_small else 8


static func font() -> Font:
	return ThemeDB.fallback_font


static func cap(size: int) -> float:
	return roundf(size * 0.625)


static func width(s: String, size: int) -> float:
	return font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Draws s with its cap top at pos. Returns the advance width.
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, shadow := true) -> float:
	var f := font()
	var base := (pos + Vector2(0, cap(size))).floor()
	if shadow:
		# Borderless HUD: a hard 2 px dark pixel outline plus a drop shadow keeps text (8 px too)
		# legible on bright walls. Copies of the glyphs, so pixel edges stay crisp.
		var d := 2.0
		for off in OUTLINE_DIRS:
			ci.draw_string(f, base + off * d, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, NeonPalette.NIGHT)
	ci.draw_string(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return width(s, size)


## Right-aligned at pos.x (cap top at pos.y). Returns the width.
static func text_r(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, shadow := true) -> float:
	var w := width(s, size)
	text(ci, Vector2(pos.x - w, pos.y), s, size, col, shadow)
	return w


static func text_c(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, shadow := true) -> float:
	var w := width(s, size)
	text(ci, Vector2(pos.x - w * 0.5, pos.y), s, size, col, shadow)
	return w


## Width of s when every digit takes the width of "0" (punctuation keeps its own width).
static func mono_width(s: String, size: int) -> float:
	var cell := width("0", size)
	var w := 0.0
	for ch in s:
		w += cell if ch >= "0" and ch <= "9" else width(ch, size)
	return w


## Fixed-width digits, so changing numbers don't jitter. Returns the width.
static func mono(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, shadow := true) -> float:
	var cell := width("0", size)
	var x := pos.x
	for ch in s:
		var cw := width(ch, size)
		if ch >= "0" and ch <= "9":
			text(ci, Vector2(x + floorf((cell - cw) * 0.5), pos.y), ch, size, col, shadow)
			x += cell
		else:
			text(ci, Vector2(x, pos.y), ch, size, col, shadow)
			x += cw
	return x - pos.x


static func mono_r(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, shadow := true) -> float:
	var w := mono_width(s, size)
	mono(ci, Vector2(pos.x - w, pos.y), s, size, col, shadow)
	return w


## Cuts s (adding "…") until it fits max_w.
static func fit(s: String, size: int, max_w: float) -> String:
	if width(s, size) <= max_w:
		return s
	var t := s
	while t.length() > 1 and width(t + "…", size) > max_w:
		t = t.left(-1)
	return t.strip_edges() + "…"


## Compact slanted HUD frame (cut corners, thin border, small drop shadow). Cached per look.
static func frame(ci: CanvasItem, rect: Rect2, border: Color, fill := FILL, bw := 2.0, cut := 8.0) -> void:
	var key := [border, fill, bw, cut]
	var sb: StyleBox = _boxes.get(key)
	if sb == null:
		var s := SlantStyleBox.new()
		s.border = border
		s.fill = fill
		s.border_width = bw
		s.cut = cut
		s.stripe_height = 0.0
		s.shadow = 3.0
		s.update_margins(0.0)
		sb = s
		_boxes[key] = sb
	ci.draw_style_box(sb, rect)


static func outline(ci: CanvasItem, r: Rect2, col: Color, w := 2.0) -> void:
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x, w)), col)
	ci.draw_rect(Rect2(r.position + Vector2(0, r.size.y - w), Vector2(r.size.x, w)), col)
	ci.draw_rect(Rect2(r.position, Vector2(w, r.size.y)), col)
	ci.draw_rect(Rect2(r.position + Vector2(r.size.x - w, 0), Vector2(w, r.size.y)), col)


## Key / tag badge: filled box, 2px border, text. Returns its size.
static func badge(ci: CanvasItem, pos: Vector2, s: String, size: int, fg: Color, bg: Color, border: Color, tight := false) -> Vector2:
	var pad := (3.0 if tight else 6.0) if size > 8 else 4.0
	var h := cap(size) + pad * 2.0
	var w := width(s, size) + pad * 2.0
	var r := Rect2(pos, Vector2(w, h))
	ci.draw_rect(r, bg)
	outline(ci, r, border, 1.0 if size <= 8 else 2.0)
	text(ci, pos + Vector2(pad, pad), s, size, fg, false)
	return r.size


static func badge_size(s: String, size: int, tight := false) -> Vector2:
	var pad := (3.0 if tight else 6.0) if size > 8 else 4.0
	return Vector2(width(s, size) + pad * 2.0, cap(size) + pad * 2.0)


## Solid pixel diamond (the shard counter icon).
static func diamond(ci: CanvasItem, c: Vector2, r: int, col: Color, px := 2.0) -> void:
	for row in range(-r, r + 1):
		var half := r - absi(row)
		ci.draw_rect(Rect2(c + Vector2(-half - 0.5, row - 0.5) * px, Vector2(half * 2 + 1, 1) * px), col)


## Draws rows of "X" pixels (any non-"." char) at px screen pixels each.
static func pixels(ci: CanvasItem, o: Vector2, rows: Array, col: Color, px := 2.0) -> void:
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			if row[x] != ".":
				ci.draw_rect(Rect2(o + Vector2(x, y) * px, Vector2(px, px)), col)


const LOCK := ["..XXX..", ".X...X.", ".X...X.", "XXXXXXX", "XXX.XXX", "XXX.XXX", "XXXXXXX"]
const CLOCK := [".XXXXX.", "X..X..X", "X..X..X", "X..XX.X", "X.....X", "X.....X", ".XXXXX."]
const CHECK := ["......X", ".....XX", "X...XX.", "XX.XX..", ".XXX...", "..X...."]


## Horizontal bar: dark track and a fill.
static func bar(ci: CanvasItem, r: Rect2, f: float, col: Color, track := DEEP) -> void:
	ci.draw_rect(r, track)
	f = clampf(f, 0.0, 1.0)
	if f > 0.0:
		ci.draw_rect(Rect2(r.position, Vector2(roundf(r.size.x * f), r.size.y)), col)


## "3768" -> "3,768".
static func thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(-3)
	return ("-" if n < 0 else "") + s + out


## Dark 1-2 px backing under a bar or icon so it reads over bright walls (no panel box).
static func backed(ci: CanvasItem, r: Rect2, pad := 1.0) -> void:
	ci.draw_rect(r.grow(pad), NeonPalette.NIGHT)


## Slanted tag (parallelogram leaning right), the HUD's accent shape.
static func slant(ci: CanvasItem, r: Rect2, col: Color, cut := 6.0) -> void:
	ci.draw_colored_polygon(PackedVector2Array([r.position + Vector2(cut, 0), Vector2(r.end.x, r.position.y),
		r.end - Vector2(cut, 0), Vector2(r.position.x, r.end.y)]), col)


## Small checkbox: filled mint with a tick when done, else an empty cream frame.
static func checkbox(ci: CanvasItem, o: Vector2, done: bool, col := NeonPalette.MINT) -> void:
	var r := Rect2(o, Vector2(12, 12))
	ci.draw_rect(r.grow(1), NeonPalette.NIGHT)
	if done:
		ci.draw_rect(r, col)
	else:
		ci.draw_rect(r, DEEP)
		outline(ci, r, NeonPalette.CREAM, 2.0)
