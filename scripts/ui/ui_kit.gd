extends RefCounted
## One UI style for the whole game. Static helpers only; load with
## const UiKit := preload("res://scripts/ui/ui_kit.gd")

const NeonPalette := preload("res://scripts/palette.gd")
const SlantStyleBox := preload("res://scripts/ui/slant_stylebox.gd")
const KitButton := preload("res://scripts/ui/kit_button.gd")
const KitTitle := preload("res://scripts/ui/kit_title.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const PixelFont := preload("res://fonts/Silkscreen-Regular.ttf")

const SIZES := [16, 24, 32, 48, 64]
const PURPLE := Color("#4b1d7a")
const DEEP := Color("#2a0f45")

## Task 8 wires this to the audio system: sfx_hook.call("ui_hover") / ("ui_click"). No-op until set.
static var sfx_hook: Callable


static func ui_sfx(sfx_name: String) -> void:
	if sfx_hook.is_valid():
		sfx_hook.call(sfx_name)


# ------------------------------------------------------------------ pure helpers

static func is_valid_size(s: int) -> bool:
	return SIZES.has(s)


static func snap_size(s: int) -> int:
	var best: int = SIZES[0]
	for v in SIZES:
		if absi(v - s) < absi(best - s):
			best = v
	return best


## Per column of a bar: {state: "fill"|"ghost"|"empty", notch: bool}.
static func bar_cells(width_px: int, fill: float, ghost: float, segment_every: int) -> Array:
	var out := []
	fill = clampf(fill, 0.0, 1.0)
	ghost = clampf(ghost, 0.0, 1.0)
	for x in maxi(width_px, 0):
		var f := (x + 0.5) / width_px
		var st := "empty"
		if f <= fill:
			st = "fill"
		elif f <= ghost:
			st = "ghost"
		out.append({"state": st, "notch": segment_every > 0 and x % segment_every == segment_every - 1})
	return out


## Raw prompt label for an action on the last-used device: "SPACE" or "A" / "RT" (PlayStation pads: "X" / "R2").
static func prompt_key(action_name: String) -> String:
	return Inputs.current_label(action_name)


## Bracketed prompt for an action on the last-used device: "[SPACE]" on keyboard, "[A]" / "[RT]" on a pad.
static func prompt_badge(action_name: String) -> String:
	return "[%s]" % prompt_key(action_name)


# ------------------------------------------------------------------ drawing

## Slanted, segmented bar with a chip-damage trail, drawn in "art pixels" (px screen pixels each).
## origin is the top-left of the bar's first (bottom-most slanted) column area.
static func draw_segmented_bar(ci: CanvasItem, origin: Vector2, px: float, width_px: int, rows: int,
		fill: float, ghost: float, fill_color: Color, ghost_color: Color, empty_color: Color,
		segment_every: int = 6, slant := true, fill_top := Color(0, 0, 0, 0), fill_bottom := Color(0, 0, 0, 0)) -> void:
	var cells := bar_cells(width_px, fill, ghost, segment_every)
	for r in rows:
		var sl := (rows - 1 - r) if slant else 0
		ci.draw_rect(Rect2(origin + Vector2(sl - 1, r) * px, Vector2(width_px + 2, 1) * px), NeonPalette.NIGHT)
		for x in width_px:
			var cell: Dictionary = cells[x]
			var col: Color
			match cell.state:
				"fill":
					col = fill_color
					if r == 0 and fill_top.a > 0.0:
						col = fill_top
					if r == rows - 1 and fill_bottom.a > 0.0:
						col = fill_bottom
				"ghost":
					col = ghost_color
				_:
					col = empty_color
			if cell.notch:
				col = col.darkened(0.45)
			ci.draw_rect(Rect2(origin + Vector2(sl + x, r) * px, Vector2(px, px)), col)


# ------------------------------------------------------------------ styles and widgets

static func panel_style(accent: Color) -> StyleBox:
	var sb := SlantStyleBox.new()
	sb.accent = accent
	sb.update_margins(12.0)
	return sb


static func _button_style(fill: Color, border: Color) -> StyleBox:
	var sb := SlantStyleBox.new()
	sb.fill = fill
	sb.border = border
	sb.cut = 8.0
	sb.border_width = 4.0
	sb.stripe_height = 0.0
	sb.shadow = 0.0
	sb.update_margins(6.0)
	# Room on the left for the arrow marker.
	sb.set_content_margin(SIDE_LEFT, 28.0)
	sb.set_content_margin(SIDE_RIGHT, 28.0)
	return sb


## Slanted card/slot style for big multi-line buttons (upgrade cards): same cut corners as the kit buttons.
static func card_style(fill: Color, border: Color) -> StyleBox:
	var sb := _button_style(fill, border)
	sb.set_content_margin(SIDE_LEFT, 12.0)
	sb.set_content_margin(SIDE_RIGHT, 12.0)
	return sb


# Focus style is border-only (transparent fill): Godot draws it over the state
# style, so an opaque fill would hide hover/pressed on a focused button.
static func style_button(b: Button, accent: Color) -> void:
	b.add_theme_stylebox_override("normal", _button_style(PURPLE, NeonPalette.CYAN))
	b.add_theme_stylebox_override("hover", _button_style(accent, NeonPalette.CYAN))
	b.add_theme_stylebox_override("focus", _button_style(Color(accent, 0.0), NeonPalette.CREAM))
	b.add_theme_stylebox_override("pressed", _button_style(NeonPalette.YELLOW, NeonPalette.CREAM))
	b.add_theme_stylebox_override("disabled", _button_style(DEEP, PURPLE))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", NeonPalette.NIGHT)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", NeonPalette.NIGHT)
	b.add_theme_color_override("font_disabled_color", Color(NeonPalette.CREAM, 0.35))
	b.add_theme_font_size_override("font_size", 24)


static func button(text: String, accent: Color = NeonPalette.HOT_PINK) -> Button:
	var b: Button = KitButton.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.focus_mode = Control.FOCUS_ALL
	style_button(b, accent)
	b.mouse_entered.connect(ui_sfx.bind("ui_hover"))
	b.focus_entered.connect(ui_sfx.bind("ui_hover"))
	b.pressed.connect(ui_sfx.bind("ui_click"))
	return b


## Text field in the kit style (deep fill, cyan border, cream text).
static func line_edit(placeholder: String = "", accent: Color = NeonPalette.CYAN) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.custom_minimum_size = Vector2(0, 48)
	var normal := _button_style(DEEP, accent)
	normal.set_content_margin(SIDE_LEFT, 16.0)
	normal.set_content_margin(SIDE_RIGHT, 16.0)
	var focus := _button_style(Color(DEEP, 0.0), NeonPalette.CREAM)
	focus.set_content_margin(SIDE_LEFT, 16.0)
	focus.set_content_margin(SIDE_RIGHT, 16.0)
	e.add_theme_stylebox_override("normal", normal)
	e.add_theme_stylebox_override("focus", focus)
	e.add_theme_stylebox_override("read_only", normal)
	e.add_theme_color_override("font_color", NeonPalette.CREAM)
	e.add_theme_color_override("font_placeholder_color", Color(NeonPalette.CREAM, 0.4))
	e.add_theme_color_override("caret_color", NeonPalette.YELLOW)
	e.add_theme_color_override("selection_color", Color(accent, 0.5))
	e.add_theme_font_size_override("font_size", 16)
	e.focus_entered.connect(ui_sfx.bind("ui_hover"))
	return e


static func label(text: String, size: int = 16, color: Color = NeonPalette.CREAM) -> Label:
	assert(is_valid_size(size), "UiKit.label size must be one of 16/24/32/48/64")
	size = snap_size(size)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", NeonPalette.NIGHT)
	l.add_theme_constant_override("outline_size", maxi(6, size / 4))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func title(text: String) -> Control:
	var l: Label = KitTitle.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 64)
	l.add_theme_color_override("font_outline_color", NeonPalette.NIGHT)
	l.add_theme_constant_override("outline_size", 16)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Call once at startup: Silkscreen as default font, kit styles as theme defaults.
static func apply_theme() -> void:
	var font: FontFile = PixelFont.duplicate()
	font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	font.hinting = TextServer.HINTING_NONE
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	var theme := ThemeDB.get_default_theme()
	theme.default_font = font
	theme.default_font_size = 16
	ThemeDB.fallback_font = font
	theme.set_stylebox("panel", "PanelContainer", panel_style(NeonPalette.HOT_PINK))
	theme.set_stylebox("panel", "Panel", panel_style(NeonPalette.HOT_PINK))
	theme.set_stylebox("normal", "Button", _button_style(PURPLE, NeonPalette.CYAN))
	theme.set_stylebox("hover", "Button", _button_style(NeonPalette.HOT_PINK, NeonPalette.CYAN))
	theme.set_stylebox("focus", "Button", _button_style(Color(NeonPalette.HOT_PINK, 0.0), NeonPalette.CREAM))
	theme.set_stylebox("pressed", "Button", _button_style(NeonPalette.YELLOW, NeonPalette.CREAM))
	theme.set_stylebox("disabled", "Button", _button_style(DEEP, PURPLE))
	theme.set_color("font_color", "Button", Color.WHITE)
	theme.set_color("font_hover_color", "Button", NeonPalette.NIGHT)
	theme.set_color("font_focus_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", NeonPalette.NIGHT)
	theme.set_color("font_disabled_color", "Button", Color(NeonPalette.CREAM, 0.35))


# ------------------------------------------------------------------ bits (currency)

## Silkscreen has no diamond glyph, so the bits mark is drawn: a small night-outlined diamond.
static func draw_diamond(ci: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	var outer := PackedVector2Array([center + Vector2(0, -r - 2), center + Vector2(r + 2, 0), center + Vector2(0, r + 2), center + Vector2(-r - 2, 0)])
	var inner := PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0), center + Vector2(0, r), center + Vector2(-r, 0)])
	ci.draw_colored_polygon(outer, NeonPalette.NIGHT)
	ci.draw_colored_polygon(inner, color)
	ci.draw_colored_polygon(PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0), center]), color.lightened(0.35))


## A drawn diamond as a control (size x size px).
static func diamond(size := 16, color: Color = NeonPalette.MINT) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(size + 6, size + 6)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func(): draw_diamond(c, c.size * 0.5, size * 0.5 - 1.0, color))
	return c


## "<diamond> 123": the bits mark plus an amount. Update with set_bits(chip, n).
static func bits_chip(amount: int, size := 24, color: Color = NeonPalette.MINT) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var d := diamond(size * 2 / 3 if size > 16 else 12, color)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(d)
	var l := label(str(amount), size, color)
	l.name = "Amount"
	h.add_child(l)
	return h


static func set_bits(chip: HBoxContainer, amount: int) -> void:
	(chip.get_node("Amount") as Label).text = str(amount)
