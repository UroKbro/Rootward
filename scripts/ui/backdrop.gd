extends Control
## Shared animated menu/loading background: night sky with twinkling pixel stars and a
## scrolling synthwave floor grid, all snapped to 4 px "art pixels" in palette colors.

const NeonPalette := preload("res://scripts/palette.gd")

const PX := 4.0
const STAR_COLORS := [NeonPalette.CREAM, NeonPalette.CYAN, NeonPalette.VIOLET, NeonPalette.HOT_PINK]

var _t := 0.0
var _stars: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 90:
		_stars.append([Vector2(rng.randf(), rng.randf() * 0.55), rng.randi() % STAR_COLORS.size(), rng.randf() * TAU])


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _snap(v: float) -> float:
	return floorf(v / PX) * PX


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), NeonPalette.NIGHT)
	var horizon := _snap(size.y * 0.62)
	# Stars.
	for s in _stars:
		var p: Vector2 = s[0] * size
		var tw := 0.5 + 0.5 * sin(_t * 2.0 + s[2])
		if tw < 0.25:
			continue
		var c: Color = STAR_COLORS[s[1]]
		draw_rect(Rect2(Vector2(_snap(p.x), _snap(p.y)), Vector2(PX, PX)), c if tw > 0.7 else c.darkened(0.5))
	# Sun bands above the horizon.
	var cx := _snap(size.x * 0.5)
	var r := 26
	for row in r:
		var y := horizon - (r - row) * PX
		if row % 4 == 3 and row > r / 2:
			continue
		var half := sqrt(maxf(0.0, float(r * r - (r - row) * (r - row)))) * PX
		var col: Color = NeonPalette.HOT_PINK if row > r * 0.6 else (NeonPalette.ORANGE if row > r * 0.3 else NeonPalette.YELLOW)
		draw_rect(Rect2(Vector2(cx - _snap(half), y), Vector2(_snap(half) * 2.0, PX)), col.darkened(0.35))
	# Ground.
	draw_rect(Rect2(Vector2(0, horizon), Vector2(size.x, size.y - horizon)), Color("#2a0f45"))
	# Horizontal grid lines scroll toward the viewer (perspective spacing).
	var depth := size.y - horizon
	for i in 12:
		var z := fmod(float(i) + fmod(_t * 1.2, 1.0), 12.0) / 12.0
		var y := horizon + _snap(depth * z * z)
		draw_rect(Rect2(Vector2(0, y), Vector2(size.x, PX)), Color("#7b2cbf") if z > 0.3 else Color("#4b1d7a"))
	# Converging vertical lines.
	for k in range(-12, 13):
		var x_far := cx + k * 24.0
		var x_near := cx + k * 180.0
		var steps := int(depth / PX)
		for j in range(0, steps, 2):
			var f := float(j) / steps
			var x := _snap(lerpf(x_far, x_near, f))
			draw_rect(Rect2(Vector2(x, horizon + j * PX), Vector2(PX, PX * 2.0)), Color("#7b2cbf"))
	draw_rect(Rect2(Vector2(0, horizon), Vector2(size.x, PX)), NeonPalette.HOT_PINK)
