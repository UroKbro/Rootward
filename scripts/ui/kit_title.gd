extends Label
## UiKit title: 64 px label whose color cycles through the palette.

const NeonPalette := preload("res://scripts/palette.gd")
const CYCLE := [NeonPalette.HOT_PINK, NeonPalette.ORANGE, NeonPalette.YELLOW, NeonPalette.MINT,
		NeonPalette.CYAN, NeonPalette.VIOLET]
var speed := 3.0 # palette steps per second
var _t := 0.0


func _process(delta: float) -> void:
	_t += delta * speed
	var i := int(_t) % CYCLE.size()
	add_theme_color_override("font_color", CYCLE[i])
