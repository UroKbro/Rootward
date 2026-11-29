extends RefCounted
## Chunky low-poly mob bodies as pure part lists (no scene tree): scripts/mob_body.gd turns them
## into shared meshes and toon materials. One family = one readable silhouette; the seed varies
## the details (antenna count, accent color, teeth, pixel bits).
##   scriptling = cube body with a screen face, [ ] bracket arms and antennae
##   glint = floating octahedron with one big eyeball
##   echo = stacked wave rings under a head with headphones
##   hoarder = wide chest whose lid snaps open (teeth + gold inside)
##   scribe = tall page body with a hat, ink lines and a swinging quill arm
##   swarm = tiny buzzing cube with wings and buddy bits
##   elite = big bruiser with shoulders, an angry brow and a crown
##   glitch = a cube split in two halves that jitter apart (RGB-split colors)
##
## Units are "voxels": one unit = metrics()["px"] metres, so every part reads as chunky pixels.
## A part sits around the body center (the hitscan center, Mob.center()), +Y up, -Z = face.
## Part = {shape, size, pos, rot, slot, role, lod, pivot, k}:
##   shape  box | prism | cyl | oct | ring | quad (quads face -Z: eyes and pupils)
##   size   box/prism/oct: extents; cyl: (diameter, height); ring: (outer diameter, tube); quad: (w, h)
##   slot   main | dark | light | accent | eye | pupil (colors via slot_color)
##   role   body | wobble | spin | wave | antenna | lid | arm | orbit | jitter | eye | crown | wing | buzz
##   lod    0 = always, 1 = detail (dropped on the Low graphics preset)
##   pivot  rotation point for antenna / lid / arm / wing; k = per-part index for phase offsets

const NeonPalette := preload("res://scripts/palette.gd")

## Footprint in voxels (width, height). Same numbers as the old billboard critters, so collision
## radius, hitscan radius and center height stay exactly what they were.
const FOOTPRINT := {
	"glitch": Vector2i(9, 9), "scriptling": Vector2i(11, 9), "glint": Vector2i(9, 9),
	"echo": Vector2i(11, 11), "hoarder": Vector2i(13, 11), "scribe": Vector2i(9, 11),
	"swarm": Vector2i(5, 5), "elite": Vector2i(11, 11),
}
const PIXEL := 0.11
const SWARM_PIXEL := 0.8 ## swarm voxels are smaller

## Idle bob height per family, in voxels (glints float, hoarders thump).
const BOB := {
	"glitch": 1.0, "scriptling": 1.0, "glint": 2.2, "echo": 0.8, "hoarder": 0.6,
	"scribe": 0.9, "swarm": 1.2, "elite": 0.7,
}

const ACCENTS := {
	"scriptling": [NeonPalette.HOT_PINK, NeonPalette.YELLOW, NeonPalette.CYAN],
	"glint": [NeonPalette.CREAM, NeonPalette.HOT_PINK],
	"echo": [NeonPalette.CYAN, NeonPalette.MINT, NeonPalette.YELLOW],
	"hoarder": [NeonPalette.YELLOW],
	"scribe": [NeonPalette.VIOLET, NeonPalette.HOT_PINK, NeonPalette.CYAN],
	"swarm": [NeonPalette.CYAN, NeonPalette.LIME],
	"elite": [NeonPalette.YELLOW],
	"glitch": [NeonPalette.HOT_PINK, NeonPalette.CYAN],
}

const SHAPES := ["box", "prism", "cyl", "oct", "ring", "quad"]
const SLOTS := ["main", "dark", "light", "accent", "eye", "pupil"]
const ROLES := ["body", "wobble", "spin", "wave", "antenna", "lid", "arm", "orbit", "jitter", "eye",
	"crown", "wing", "buzz"]


## Pixel size, hitscan radius and center height for a family at a spawn scale
## (identical to the pre-3D billboard formula).
static func metrics(family: String, scale_f: float) -> Dictionary:
	var fp: Vector2i = FOOTPRINT.get(family, FOOTPRINT["glitch"])
	var px := PIXEL * scale_f * (SWARM_PIXEL if family == "swarm" else 1.0)
	var h := fp.y * px
	return {"px": px, "height": h, "base_y": h * 0.5 + 0.1, "radius": maxf(0.35, fp.x * px * 0.55)}


static func nearest_palette(c: Color) -> Color:
	var best: Color = NeonPalette.COLORS[0]
	var best_d := INF
	for p in NeonPalette.COLORS:
		var d := Vector3(p.r - c.r, p.g - c.g, p.b - c.b).length_squared()
		if d < best_d:
			best_d = d
			best = p
	return best


static func accent_for(family: String, seed: int) -> Color:
	var list: Array = ACCENTS.get(family, ACCENTS["glitch"])
	return list[posmod(seed, list.size())]


## The flat color of a slot for a mob whose main color is `main`. Shades snap to the palette, so a
## whole floor shares a handful of materials.
static func slot_color(slot: String, main: Color, accent: Color) -> Color:
	match slot:
		"dark":
			var d := nearest_palette(main.darkened(0.55))
			return d if d != main else Color("#2a0f45")
		"light":
			var l := nearest_palette(main.lightened(0.45))
			return l if l != main else NeonPalette.CREAM
		"accent":
			return accent
		"eye":
			return Color.WHITE
		"pupil":
			return NeonPalette.NIGHT
	return main


static func _p(shape: String, size: Vector3, pos: Vector3, slot: String, role := "body", lod := 0) -> Dictionary:
	return {"shape": shape, "size": size, "pos": pos, "rot": Vector3.ZERO, "slot": slot, "role": role,
		"lod": lod, "pivot": pos, "k": 0}


## Eye quad + pupil quad just in front of it. `look` shifts the pupil (voxels).
static func _eye(out: Array, pos: Vector3, size: Vector2, look := Vector2.ZERO, slant := 0.0) -> void:
	var e := _p("quad", Vector3(size.x, size.y, 0), pos, "eye", "eye")
	e["rot"] = Vector3(0, 0, slant)
	out.append(e)
	var ps := Vector2(maxf(0.5, size.x * 0.5), maxf(0.5, size.y * 0.55))
	var p := _p("quad", Vector3(ps.x, ps.y, 0),
		pos + Vector3(look.x, -size.y * 0.2 + look.y, -0.05), "pupil", "eye")
	p["rot"] = Vector3(0, 0, slant)
	out.append(p)


## Deterministic part list for a family and seed. low = drop the detail parts (Low preset).
static func parts(family: String, seed: int, low := false) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([family, seed])
	var out: Array = []
	match family:
		"scriptling":
			_scriptling(out, rng)
		"glint":
			_glint(out, rng)
		"echo":
			_echo(out, rng)
		"hoarder":
			_hoarder(out, rng)
		"scribe":
			_scribe(out, rng)
		"swarm":
			_swarm(out, rng)
		"elite":
			_elite(out, rng)
		_:
			_glitch(out, rng)
	if low:
		return out.filter(func(p: Dictionary) -> bool: return int(p["lod"]) == 0)
	return out


static func _scriptling(out: Array, rng: RandomNumberGenerator) -> void:
	var bh := 6.0 if rng.randf() < 0.6 else 5.0
	var top := -4.5 + bh
	out.append(_p("box", Vector3(7, bh, 6), Vector3(0, -4.5 + bh * 0.5, 0), "main"))
	# Dark screen face with two pixel eyes and a line of "code".
	out.append(_p("box", Vector3(5, 3, 0.4), Vector3(0, top - 2.6, -3.1), "dark", "body"))
	var look := Vector2(rng.randi_range(-1, 1) * 0.3, 0)
	_eye(out, Vector3(-1.2, top - 2.3, -3.35), Vector2(1.2, 1.6), look)
	_eye(out, Vector3(1.2, top - 2.3, -3.35), Vector2(1.2, 1.6), look)
	var cw := float(rng.randi_range(2, 3))
	out.append(_p("box", Vector3(cw, 0.5, 0.2), Vector3(-1.5 + cw * 0.5, top - 3.6, -3.35), "light", "body", 1))
	# [ ] bracket arms with inward serifs.
	for s in [-1.0, 1.0]:
		var arm := _p("box", Vector3(1, 6, 1.6), Vector3(s * 4.6, -1.5, -1.0), "light", "arm")
		arm["pivot"] = Vector3(s * 4.6, 1.5, -1.0)
		arm["k"] = 0 if s < 0 else 1
		out.append(arm)
		for y in [1.0, -4.0]:
			var serif := _p("box", Vector3(1.2, 1, 1.6), Vector3(s * 3.7, y, -1.0), "light", "arm")
			serif["pivot"] = arm["pivot"]
			serif["k"] = arm["k"]
			out.append(serif)
	# 1-2 antennae with a blinking accent tip.
	var xs := [0.0] if rng.randf() < 0.5 else [-2.0, 2.0]
	for i in xs.size():
		var x: float = xs[i]
		var stalk := _p("box", Vector3(0.6, 2.2, 0.6), Vector3(x, top + 1.0, 0.5), "dark", "antenna")
		stalk["pivot"] = Vector3(x, top, 0.5)
		stalk["k"] = i
		out.append(stalk)
		var tip := _p("box", Vector3(1.4, 1.4, 1.4), Vector3(x, top + 2.4, 0.5), "accent", "antenna")
		tip["pivot"] = stalk["pivot"]
		tip["k"] = i
		out.append(tip)


static func _glint(out: Array, rng: RandomNumberGenerator) -> void:
	out.append(_p("oct", Vector3(7, 8.4, 7), Vector3(0, 0, 0), "main", "wobble"))
	# A light upper cap facet makes the gem read as faceted under flat light.
	out.append(_p("oct", Vector3(4.2, 3.2, 4.2), Vector3(0, 2.6, 0), "light", "wobble"))
	# One big eyeball poking out of the front faces.
	out.append(_p("box", Vector3(2.8, 2.8, 2.6), Vector3(0, 0, -2.3), "eye", "wobble"))
	var look := Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.3, 0.3))
	var pupil := _p("quad", Vector3(1.2, 1.4, 0), Vector3(look.x, look.y, -3.65), "pupil", "wobble")
	out.append(pupil)
	var n := rng.randi_range(2, 3)
	var a0 := rng.randf() * TAU
	for i in n:
		var bit := _p("box", Vector3(1, 1, 1), Vector3.ZERO, "accent", "orbit", 1)
		var a := a0 + TAU * i / n
		bit["pos"] = Vector3(cos(a) * 4.2, rng.randf_range(-2.5, 2.5), sin(a) * 4.2)
		bit["pivot"] = Vector3.ZERO
		bit["k"] = i
		out.append(bit)


static func _echo(out: Array, rng: RandomNumberGenerator) -> void:
	# Three stacked wave rings, wide at the bottom, alternating colors and spin.
	var outer := [11.0, 9.0, 7.0]
	for i in 3:
		var ring := _p("ring", Vector3(outer[i] - rng.randi_range(0, 1), 1.6, 0), Vector3(0, -4.6 + i * 2.0, 0),
			"accent" if i % 2 == 0 else "light", "wave") # never the main color: violet rings vanish on violet floors
		ring["k"] = i
		out.append(ring)
	out.append(_p("cyl", Vector3(2.4, 4.0, 0), Vector3(0, -2.8, 0), "dark", "body", 1)) # neck through the rings
	# Head with eyes and headphones.
	out.append(_p("box", Vector3(4.6, 4, 4), Vector3(0, 2.6, 0), "main"))
	var look := Vector2(rng.randi_range(-1, 1) * 0.25, 0)
	_eye(out, Vector3(-1.0, 2.8, -2.05), Vector2(1.0, 1.4), look)
	_eye(out, Vector3(1.0, 2.8, -2.05), Vector2(1.0, 1.4), look)
	for s in [-1.0, 1.0]:
		out.append(_p("box", Vector3(1.2, 2.4, 2.2), Vector3(s * 2.9, 2.4, 0), "light", "body"))
	out.append(_p("box", Vector3(6.6, 0.8, 1.0), Vector3(0, 5.0, 0), "dark", "body", 1))


static func _hoarder(out: Array, rng: RandomNumberGenerator) -> void:
	var cw := 12.0 if rng.randf() < 0.6 else 11.0
	out.append(_p("box", Vector3(cw, 6, 8), Vector3(0, -2.5, 0), "main"))
	for s in [-1.0, 1.0]:
		out.append(_p("box", Vector3(1.2, 6.2, 8.2), Vector3(s * 3.5, -2.5, 0), "dark", "body", 1))
	out.append(_p("box", Vector3(cw - 1.0, 0.6, 7), Vector3(0, 0.5, 0), "accent")) # gold inside
	var pivot := Vector3(0, 0.5, 4.3)
	var lid := _p("box", Vector3(cw + 0.6, 3, 8.6), Vector3(0, 2.0, 0), "main", "lid")
	lid["pivot"] = pivot
	out.append(lid)
	var lid_parts := []
	for s in [-1.0, 1.0]:
		lid_parts.append(_p("box", Vector3(1.3, 3.2, 8.8), Vector3(s * 3.5, 2.0, 0), "dark", "lid", 1))
	lid_parts.append(_p("box", Vector3(1.6, 2.0, 0.6), Vector3(0, 1.2, -4.45), "accent", "lid"))
	var teeth := rng.randi_range(2, 3)
	for i in teeth:
		var x := (1.6 + i * 1.6) if teeth == 2 else (1.4 + i * 1.6)
		for s in [-1.0, 1.0]:
			lid_parts.append(_p("box", Vector3(0.8, 0.9, 0.5), Vector3(s * x, 0.1, -4.2), "eye", "lid", 1))
	for p in lid_parts:
		p["pivot"] = pivot
		out.append(p)
	var look := Vector2(rng.randi_range(-1, 1) * 0.3, 0)
	_eye(out, Vector3(-2.3, -1.8, -4.05), Vector2(1.8, 1.8), look)
	_eye(out, Vector3(2.3, -1.8, -4.05), Vector2(1.8, 1.8), look)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			out.append(_p("box", Vector3(2, 1, 2), Vector3(sx * 4.3, -5.0, sz * 2.6), "dark", "body", 1))


static func _scribe(out: Array, rng: RandomNumberGenerator) -> void:
	out.append(_p("box", Vector3(6, 9, 3), Vector3(-0.8, -0.8, 0), "main"))
	out.append(_p("prism", Vector3(4.2, 1.8, 3.2), Vector3(-0.8, 4.6, 0), "accent")) # pointy scholar hat
	out.append(_p("box", Vector3(5.2, 0.5, 0.3), Vector3(-0.8, 2.6, -1.65), "dark", "body", 1)) # brow line
	_eye(out, Vector3(-2.2, 1.5, -1.65), Vector2(1.2, 1.4))
	_eye(out, Vector3(0.6, 1.5, -1.65), Vector2(1.2, 1.4))
	# Ink lines on the page (seeded lengths).
	for i in 3:
		var w := float(rng.randi_range(3, 5))
		out.append(_p("box", Vector3(w, 0.5, 0.3), Vector3(-3.3 + w * 0.5, -1.4 - i * 1.3, -1.6), "pupil",
			"body", 0 if i == 0 else 1))
	# Quill arm: writes in the air.
	var pivot := Vector3(3.0, 1.6, -0.4)
	var arm := _p("box", Vector3(1, 3.6, 1), Vector3(3.0, -0.2, -0.4), "dark", "arm")
	var quill := _p("prism", Vector3(1.4, 3.6, 0.6), Vector3(3.0, -3.8, -0.4), "accent", "arm")
	quill["rot"] = Vector3(0, 0, PI)
	var tip := _p("box", Vector3(0.6, 0.6, 0.6), Vector3(3.0, -5.3, -0.4), "pupil", "arm", 1)
	for p in [arm, quill, tip]:
		p["pivot"] = pivot
		out.append(p)


static func _swarm(out: Array, rng: RandomNumberGenerator) -> void:
	out.append(_p("box", Vector3(3.4, 3.4, 3.2), Vector3(0, -0.6, 0), "main", "buzz"))
	_eye(out, Vector3(-0.75, -0.1, -1.65), Vector2(0.9, 1.0))
	_eye(out, Vector3(0.75, -0.1, -1.65), Vector2(0.9, 1.0))
	for s in [-1.0, 1.0]:
		var w := _p("box", Vector3(1.8, 0.4, 1.2), Vector3(s * 2.0, 1.6, 0.3), "light", "wing")
		w["pivot"] = Vector3(s * 1.1, 1.4, 0.3)
		w["k"] = 0 if s < 0 else 1
		out.append(w)
	var n := rng.randi_range(1, 2)
	for i in n:
		var a := rng.randf() * TAU
		var bit := _p("box", Vector3(1.1, 1.1, 1.1), Vector3(cos(a) * 2.2, rng.randf_range(-1.5, 0.5), sin(a) * 2.2),
			"accent", "orbit", 1)
		bit["pivot"] = Vector3.ZERO
		bit["k"] = i
		out.append(bit)


static func _elite(out: Array, rng: RandomNumberGenerator) -> void:
	out.append(_p("box", Vector3(8.5, 7, 7), Vector3(0, -1.5, 0), "main"))
	for s in [-1.0, 1.0]:
		out.append(_p("box", Vector3(2.2, 3, 3.6), Vector3(s * 4.5, -0.6, 0), "dark"))
		out.append(_p("box", Vector3(2.2, 2.2, 2.2), Vector3(s * 4.5, -3.6, -1.0), "dark", "body", 1)) # fists
	out.append(_p("box", Vector3(7, 1, 0.6), Vector3(0, 0.6, -3.6), "dark")) # angry brow
	_eye(out, Vector3(-1.8, -0.6, -3.55), Vector2(1.8, 1.3), Vector2.ZERO, -0.3)
	_eye(out, Vector3(1.8, -0.6, -3.55), Vector2(1.8, 1.3), Vector2.ZERO, 0.3)
	out.append(_p("box", Vector3(3, 0.6, 0.3), Vector3(0, -3.0, -3.6), "pupil", "body", 1))
	for s in [-1.0, 1.0]:
		out.append(_p("box", Vector3(0.6, 0.8, 0.3), Vector3(s * 1.0, -3.6, -3.6), "eye", "body", 1))
	# Crown: band, 3 or 5 spikes, a gem.
	out.append(_p("box", Vector3(7, 1.2, 5.6), Vector3(0, 2.6, 0), "accent", "crown"))
	var spikes := 3 if rng.randf() < 0.5 else 5
	for i in spikes:
		var x := lerpf(-2.8, 2.8, float(i) / (spikes - 1))
		var h := 2.0 if i % 2 == 0 else 1.4
		out.append(_p("prism", Vector3(1.3, h, 1.3), Vector3(x, 3.2 + h * 0.5, -1.6), "accent", "crown"))
	out.append(_p("box", Vector3(1.1, 0.9, 0.4), Vector3(0, 2.6, -2.95), "light" if rng.randf() < 0.5 else "eye", "crown"))


static func _glitch(out: Array, rng: RandomNumberGenerator) -> void:
	var shift := 0.7 if rng.randf() < 0.5 else -0.7
	var top := _p("box", Vector3(8, 3.6, 7), Vector3(shift, 1.6, 0), "main", "jitter")
	top["k"] = 0
	out.append(top)
	var bottom := _p("box", Vector3(8, 3.6, 7), Vector3(-shift, -2.4, 0), "accent", "jitter")
	bottom["k"] = 1
	out.append(bottom)
	out.append(_p("box", Vector3(6, 0.8, 5), Vector3(0, -0.4, 0), "dark", "body", 1)) # the split seam
	var big_left := rng.randf() < 0.5
	var e1 := Vector3((-1.6 if big_left else 1.6) + shift, 1.8, -3.55)
	var e2 := Vector3((1.8 if big_left else -1.8) + shift, 1.4, -3.55)
	var eyes := []
	_eye(eyes, e1, Vector2(1.6, 1.6))
	_eye(eyes, e2, Vector2(1.0, 1.0))
	for e in eyes:
		e["role"] = "jitter"
		e["k"] = 0
		out.append(e)
	var n := rng.randi_range(2, 3)
	for i in n:
		var bit := _p("box", Vector3(1, 1, 1),
			Vector3(rng.randf_range(-4.0, 4.0), rng.randf_range(-4.0, 4.0), rng.randf_range(-3.0, 3.0)),
			"light" if i % 2 == 0 else "accent", "jitter", 1)
		bit["k"] = 2 + i
		out.append(bit)


# ---------------------------------------------------------------- bounds, debris, health plate

## Axis-aligned bounds of the rest pose (voxels), ignoring rotations: [min, max].
static func bounds(list: Array) -> Array:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in list:
		var pos: Vector3 = p["pos"]
		var s: Vector3 = p["size"]
		var half := s * 0.5
		match p["shape"]:
			"cyl":
				half = Vector3(s.x, s.y, s.x) * 0.5
			"ring":
				half = Vector3(s.x * 0.5, s.y * 0.5, s.x * 0.5)
			"quad":
				half = Vector3(s.x * 0.5, s.y * 0.5, 0.0)
		lo = Vector3(minf(lo.x, pos.x - half.x), minf(lo.y, pos.y - half.y), minf(lo.z, pos.z - half.z))
		hi = Vector3(maxf(hi.x, pos.x + half.x), maxf(hi.y, pos.y + half.y), maxf(hi.z, pos.z + half.z))
	return [lo, hi]


## Death shatter: n small cubes flying out from the center (metres, relative to the mob center).
## Deterministic per seed; every piece goes up and outward.
static func shatter_pieces(n: int, seed: int, size_m: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["shatter", seed])
	var out := []
	for i in n:
		var a := TAU * (i + rng.randf_range(-0.3, 0.3)) / maxf(1.0, n)
		var out_dir := Vector3(cos(a), 0, sin(a))
		out.append({
			"offset": out_dir * size_m * 0.25 + Vector3(0, rng.randf_range(-0.2, 0.3) * size_m, 0),
			"vel": out_dir * rng.randf_range(2.0, 3.6) + Vector3(0, rng.randf_range(2.5, 4.5), 0),
			"spin": Vector3(rng.randf_range(-12, 12), rng.randf_range(-12, 12), rng.randf_range(-12, 12)),
			"size": size_m * rng.randf_range(0.18, 0.3),
			"slot": ["main", "dark", "main", "light", "accent"][i % 5],
		})
	return out


const PLATE_SEG := 3
const PLATE_H := 6

## The pixel health plate over a damaged mob, drawn like the HUD bars: night frame, deep purple
## well, one segment per pip (filled = mob color with a light top row, empty = purple).
static func plate_image(filled: int, n: int, color: Color) -> Image:
	var w := n * (PLATE_SEG + 1) + 3
	var img := Image.create(w, PLATE_H, false, Image.FORMAT_RGBA8)
	img.fill(NeonPalette.NIGHT)
	for x in range(1, w - 1):
		for y in range(1, PLATE_H - 1):
			img.set_pixel(x, y, Color("#2a0f45"))
	var top := nearest_palette(color.lightened(0.45))
	for i in n:
		var on := i < filled
		for dx in PLATE_SEG:
			for dy in PLATE_H - 4:
				var c := Color("#4b1d7a")
				if on:
					c = top if dy == 0 else color
				img.set_pixel(2 + i * (PLATE_SEG + 1) + dx, 2 + dy, c)
	return img
