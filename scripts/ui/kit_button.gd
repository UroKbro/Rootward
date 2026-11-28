extends Button
## UiKit button: draws a 2 px "pixel arrow" marker left of the text on hover/focus.

const NeonPalette := preload("res://scripts/palette.gd")

const ARROW := ["X..", "XX.", "XXX", "XX.", "X.."]


func _draw() -> void:
	if not (has_focus() or is_hovered()) or disabled:
		return
	var font := get_theme_font("font")
	var fs := get_theme_font_size("font_size")
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var px := 2.0
	var h := ARROW.size() * px
	var x := (size.x - tw) * 0.5 - 3 * px - 8.0
	var y := (size.y - h) * 0.5
	for r in ARROW.size():
		for c in 3:
			if ARROW[r][c] == "X":
				draw_rect(Rect2(Vector2(x + c * px, y + r * px), Vector2(px, px)), NeonPalette.CREAM if has_focus() and not is_hovered() else NeonPalette.NIGHT)
