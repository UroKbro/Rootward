extends RefCounted
## Procedural pixel critters per enemy family (pure Image work, no scene tree).
## Every family has a readable silhouette rule; the details are seeded per enemy:
##   scriptling [ ] brackets on the sides, glint diamond, echo ring, hoarder big box,
##   scribe page with lines, swarm tiny, elite horns, glitch the classic mirrored blob.

const NeonPalette := preload("res://scripts/palette.gd")

const SIZES := {
	"glitch": Vector2i(9, 9), "scriptling": Vector2i(11, 9), "glint": Vector2i(9, 9),
	"echo": Vector2i(11, 11), "hoarder": Vector2i(13, 11), "scribe": Vector2i(9, 11),
	"swarm": Vector2i(5, 5), "elite": Vector2i(11, 11),
}


static func critter_image(family: String, color: Color, sprite_seed: int) -> Image:
	var size: Vector2i = SIZES.get(family, SIZES["glitch"])
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = sprite_seed
	var dark := color.darkened(0.45)
	match family:
		"scriptling":
			_blob(img, rng, color, dark, 2, 0, 7, 9)
			# [ ] brackets: lighter vertical bars with serifs pointing inward.
			var br := color.lightened(0.35)
			for y in size.y:
				img.set_pixel(0, y, br)
				img.set_pixel(size.x - 1, y, br)
			for y in [0, size.y - 1]:
				img.set_pixel(1, y, br)
				img.set_pixel(size.x - 2, y, br)
			_eyes(img, [4, 6], 3)
		"glint":
			for y in size.y:
				for x in 5:
					var m := absi(x - 4) + absi(y - 4)
					if m <= 4:
						var c := dark if m == 4 else (color if rng.randf() < 0.8 else color.lightened(0.3))
						# facet: the upper-left half is lighter
						if m < 4 and y < 4:
							c = color.lightened(0.25)
						_mirror(img, x, y, c)
			img.set_pixel(3, 2, Color.WHITE) # sparkle
			_eyes(img, [3, 5], 4)
		"echo":
			var cx := 5.0
			for y in size.y:
				for x in 6:
					var r := Vector2(x - cx, y - cx).length()
					if r >= 3.6 and r <= 5.4:
						_mirror(img, x, y, dark if r > 4.8 else color)
					elif r <= 1.8:
						_mirror(img, x, y, color.lightened(0.2) if rng.randf() < 0.3 else color)
			# a few seeded "sound notches" knocked out of the ring
			for i in 2:
				var a := rng.randf_range(0.3, 1.2)
				var nx := int(round(cx + cos(a) * 4.5))
				var ny := int(round(cx + sin(a) * 4.5))
				_mirror(img, mini(nx, 10 - nx), ny, Color(0, 0, 0, 0))
			img.set_pixel(4, 5, Color.WHITE)
			img.set_pixel(6, 5, Color.WHITE)
		"hoarder":
			for y in range(1, size.y):
				for x in 7:
					var edge := x == 0 or y == 1 or y == size.y - 1
					var c := dark if edge else color
					if y == 4: # the lid seam
						c = dark
					if not edge and y > 4 and rng.randf() < 0.12:
						c = color.lightened(0.25)
					_mirror(img, x, y, c)
			# clasp + handle
			img.set_pixel(6, 4, NeonPalette.YELLOW)
			img.set_pixel(6, 5, NeonPalette.YELLOW)
			for x in range(5, 8):
				img.set_pixel(x, 0, dark)
			_eyes(img, [4, 8], 2)
		"scribe":
			for y in size.y:
				for x in size.x:
					var fold := x + (size.y - 1 - y) > size.x + size.y - 5 # top-right dog-ear
					if fold:
						continue
					var c := color
					if x == 0 or y == size.y - 1 or x == size.x - 1 or y == 0:
						c = color.darkened(0.25)
					img.set_pixel(x, y, c)
			for y in [5, 7, 9]: # page lines (seeded lengths)
				var n := rng.randi_range(4, 7)
				for x in range(1, 1 + n):
					img.set_pixel(x, y, NeonPalette.NIGHT)
			img.set_pixel(size.x - 3, 1, color.darkened(0.4))
			img.set_pixel(size.x - 2, 2, color.darkened(0.4))
			_eyes(img, [2, 5], 2)
		"swarm":
			for y in size.y:
				for x in 3:
					var fill := rng.randf() < 0.85 or (x == 2)
					if (y == 0 or y == 4) and x == 0:
						fill = false
					if fill:
						_mirror(img, x, y, color if rng.randf() < 0.85 else dark)
			img.set_pixel(1, 1, Color.WHITE)
			img.set_pixel(3, 1, Color.WHITE)
		"elite":
			# horns
			for p in [Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 2), Vector2i(2, 1)]:
				_mirror(img, p.x, p.y, NeonPalette.CREAM)
			_blob(img, rng, color, dark, 1, 3, 9, 8)
			for x in range(2, 9): # brow
				img.set_pixel(x, 3, dark)
			_eyes(img, [3, 7], 5)
			img.set_pixel(5, 8, NeonPalette.NIGHT) # mouth
		_:
			_blob(img, rng, color, dark, 0, 0, 9, 9)
			_eyes(img, [2, 6], 3)
	return img


## Cyan shield outline: transparent pixels that touch the critter, grown by 1 px each side.
## Its interior stays empty, so it never overlaps (or z-fights) the critter sprite.
static func outline_image(src: Image, color: Color) -> Image:
	var w := src.get_width() + 2
	var h := src.get_height() + 2
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			if _opaque(src, x - 1, y - 1):
				continue
			var near := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if _opaque(src, x - 1 + d.x, y - 1 + d.y):
					near = true
					break
			if near:
				out.set_pixel(x, y, color)
	return out


## Tiny segmented health bar: n pips of 2x2 with 1 px gaps inside a 1 px dark frame.
static func pip_image(filled: int, n: int, color: Color) -> Image:
	var w := n * 3 + 1
	var img := Image.create(w, 4, false, Image.FORMAT_RGBA8)
	img.fill(NeonPalette.NIGHT)
	for i in n:
		var c := color if i < filled else Color("#4b1d7a")
		for dx in 2:
			for dy in 2:
				img.set_pixel(1 + i * 3 + dx, 1 + dy, c)
	return img


static func _opaque(img: Image, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return false
	return img.get_pixel(x, y).a > 0.5


static func _mirror(img: Image, x: int, y: int, c: Color) -> void:
	img.set_pixel(x, y, c)
	img.set_pixel(img.get_width() - 1 - x, y, c)


## The classic glitch fill: random left half mirrored, denser toward the middle row.
static func _blob(img: Image, rng: RandomNumberGenerator, color: Color, dark: Color, x0: int, y0: int, w: int, h: int) -> void:
	var half := int((w + 1) / 2.0)
	var mid := (h - 1) * 0.5
	for y in h:
		for x in half:
			var dy := absf(y - mid)
			var fill := rng.randf() < (0.75 - dy * 0.08 + (half - 1 - x) * -0.02 + 0.08)
			if y == 0 or y == h - 1:
				fill = rng.randf() < 0.35
			if x == half - 1:
				fill = fill or (y > 0 and y < h - 1) # solid spine keeps it in one piece
			if fill:
				var c := color if rng.randf() < 0.8 else dark
				img.set_pixel(x0 + x, y0 + y, c)
				img.set_pixel(x0 + w - 1 - x, y0 + y, c)


static func _eyes(img: Image, xs: Array, y: int) -> void:
	for ex in xs:
		img.set_pixel(ex, y, Color.WHITE)
		if y + 1 < img.get_height():
			img.set_pixel(ex, y + 1, NeonPalette.NIGHT)
