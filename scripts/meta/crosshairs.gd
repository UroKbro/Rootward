extends RefCounted
## The 4 crosshair styles (cross, dot, ring, chevron), drawn in 4 px squares with a night outline.
## Used by the HUD and the locker sample. Loaded with const Crosshairs := preload("res://scripts/meta/crosshairs.gd")

const NeonPalette := preload("res://scripts/palette.gd")


static func _sq(ci: CanvasItem, at: Vector2, half: float, col: Color) -> void:
	ci.draw_rect(Rect2(at - Vector2(half + 1, half + 1), Vector2(half + 1, half + 1) * 2.0), NeonPalette.NIGHT)
	ci.draw_rect(Rect2(at - Vector2(half, half), Vector2(half, half) * 2.0), col)


## c: center. col: the arm color. gap: distance of the arms from the center (grows on a hit).
static func draw(ci: CanvasItem, c: Vector2, style: String, col: Color, gap: float) -> void:
	match style:
		"dot":
			_sq(ci, c, 3.0, NeonPalette.HOT_PINK)
			return
		"ring":
			var r := gap + 4.0
			for i in 8:
				var a := TAU * i / 8.0
				_sq(ci, c + Vector2(cos(a), sin(a)) * r, 2.0, col)
		"chevron":
			for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				var o: Vector2 = c + d * (gap + 2.0)
				_sq(ci, o, 2.0, col)
				_sq(ci, o + Vector2(-d.x * 6.0, 0), 2.0, col)
				_sq(ci, o + Vector2(0, -d.y * 6.0), 2.0, col)
		_:
			for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
				_sq(ci, c + d * gap, 2.0, col)
	ci.draw_rect(Rect2(c - Vector2(2, 2), Vector2(4, 4)), NeonPalette.HOT_PINK)
