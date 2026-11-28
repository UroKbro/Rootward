## Loaded with: const NeonPalette := preload("res://scripts/palette.gd")
## "Neon Arcade": Rootward's palette. Deep purple shadows so the hot colors pop.
## Every pixel on screen is snapped to one of these by shaders/pixel_palette.gdshader.

const COLORS := [
	Color("#140821"), # 0 night (darkest)
	Color("#2a0f45"), # 1 deep purple
	Color("#4b1d7a"), # 2 purple
	Color("#7b2cbf"), # 3 violet
	Color("#c43bff"), # 4 electric violet
	Color("#ff2e88"), # 5 hot pink
	Color("#ff6b6b"), # 6 coral
	Color("#ff9f1c"), # 7 orange
	Color("#ffd23f"), # 8 sunny yellow
	Color("#fff3b0"), # 9 cream
	Color("#b8ff3c"), # 10 lime
	Color("#2ef2a8"), # 11 mint
	Color("#19d3ff"), # 12 cyan
	Color("#3a6bff"), # 13 blue
	Color("#123a6b"), # 14 navy
	Color("#0d5e6b"), # 15 deep teal
	Color("#8a1f5c"), # 16 plum
	Color("#ffffff"), # 17 white
]

const HOT_PINK := Color("#ff2e88")
const YELLOW := Color("#ffd23f")
const LIME := Color("#b8ff3c")
const MINT := Color("#2ef2a8")
const CYAN := Color("#19d3ff")
const VIOLET := Color("#c43bff")
const ORANGE := Color("#ff9f1c")
const NIGHT := Color("#140821")
const CREAM := Color("#fff3b0")

## Colors that read as "loot" — used for shard pickups and combo text.
const LOOT := [Color("#ffd23f"), Color("#2ef2a8"), Color("#19d3ff"), Color("#ff2e88"), Color("#b8ff3c"), Color("#c43bff")]


static func as_vec3_array() -> PackedVector3Array:
	var out := PackedVector3Array()
	for c in COLORS:
		out.append(Vector3(c.r, c.g, c.b))
	return out


## A billboard sprite drawn from a tiny procedural pixel image (no art files needed).
static func pixel_sprite(color: Color, pixel_size: float, shape: String) -> Sprite3D:
	var size := 9
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(4, 4)
	for y in size:
		for x in size:
			var d := Vector2(x, y) - c
			var inside := false
			var edge := false
			if shape == "shard":
				var m := absf(d.x) * 1.6 + absf(d.y)
				inside = m <= 4.2
				edge = m > 3.0
			else:
				var r := d.length()
				inside = r <= 3.9
				edge = r > 2.6
			if inside:
				var px := color.darkened(0.35) if edge else color
				if Vector2(x, y) == Vector2(3, 2) or Vector2(x, y) == Vector2(3, 3):
					px = Color.WHITE
				img.set_pixel(x, y, px)
	var spr := Sprite3D.new()
	spr.texture = ImageTexture.create_from_image(img)
	spr.pixel_size = pixel_size
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.shaded = false
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	return spr
