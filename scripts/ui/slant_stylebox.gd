extends StyleBox
## "Slanted pixel panel" StyleBox: top-left and bottom-right corners cut at 45 degrees,
## a palette border, an optional accent stripe on the top edge and a solid drop shadow.
## Usable on any Control (panel, button, ...). No class_name: preload this script.

const NeonPalette := preload("res://scripts/palette.gd")

var fill := Color(NeonPalette.NIGHT, 0.9)
var border := NeonPalette.HOT_PINK
var accent := NeonPalette.HOT_PINK
var cut := 12.0
var border_width := 4.0
var stripe_height := 4.0 # 0 = no accent stripe
var shadow := 4.0 # 0 = no shadow
var shadow_color := NeonPalette.NIGHT


## Call after changing border/stripe values so content never sits under them.
func update_margins(pad: float = 8.0) -> void:
	var m := border_width + pad
	set_content_margin(SIDE_LEFT, m)
	set_content_margin(SIDE_RIGHT, m)
	set_content_margin(SIDE_BOTTOM, m)
	set_content_margin(SIDE_TOP, m + stripe_height)


func _outline(r: Rect2, c: float) -> PackedVector2Array:
	var l := r.position.x
	var t := r.position.y
	var rt := r.end.x
	var b := r.end.y
	c = minf(c, minf(r.size.x, r.size.y) * 0.5)
	return PackedVector2Array([
		Vector2(l + c, t), Vector2(rt, t), Vector2(rt, b - c),
		Vector2(rt - c, b), Vector2(l, b), Vector2(l, t + c)])


func _poly(ci: RID, pts: PackedVector2Array, col: Color) -> void:
	RenderingServer.canvas_item_add_polygon(ci, pts, PackedColorArray([col, col, col, col, col, col]))


func _get_draw_rect(rect: Rect2) -> Rect2:
	return rect.grow_side(SIDE_RIGHT, shadow).grow_side(SIDE_BOTTOM, shadow)


func _draw(ci: RID, rect: Rect2) -> void:
	var body := Rect2(rect.position, rect.size - Vector2(shadow, shadow))
	if shadow > 0.0:
		var sh := Rect2(body.position + Vector2(shadow, shadow), body.size)
		_poly(ci, _outline(sh, cut), shadow_color)
	var outer := _outline(body, cut)
	var bw := border_width
	var inner_rect := body.grow(-bw)
	var inner_cut := maxf(0.0, cut - 0.586 * bw)
	var inner := _outline(inner_rect, inner_cut)
	if bw > 0.0:
		# Border as 6 trapezoids between the outer and inner outlines (fill may be translucent).
		for i in 6:
			var j := (i + 1) % 6
			var quad := PackedVector2Array([outer[i], outer[j], inner[j], inner[i]])
			RenderingServer.canvas_item_add_polygon(ci, quad, PackedColorArray([border, border, border, border]))
	_poly(ci, inner, fill)
	if stripe_height > 0.0:
		var t := inner_rect.position.y
		var h := minf(stripe_height, maxf(inner_cut, stripe_height))
		var x0 := inner_rect.position.x + inner_cut
		var stripe := PackedVector2Array([
			Vector2(x0, t), Vector2(inner_rect.end.x, t),
			Vector2(inner_rect.end.x, t + h), Vector2(maxf(x0 - h, inner_rect.position.x), t + h)])
		RenderingServer.canvas_item_add_polygon(ci, stripe, PackedColorArray([accent, accent, accent, accent]))
