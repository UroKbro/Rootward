extends RefCounted
## All upgrade definitions as plain data (no scene tree): 8 items, 8 charms, 6 abilities, 2 melee weapons.
## Every `line` is ONE short plain sentence. Icons are 7x7 pixel glyphs ("X" = the def's color).
## Offers are deterministic: give offer() a seeded RandomNumberGenerator.

const NeonPalette := preload("res://scripts/palette.gd")

const KIND_ITEM := "item"
const KIND_CHARM := "charm"
const KIND_ABILITY := "ability"
const KIND_BADGE := {"item": "ITEM", "charm": "CHARM", "ability": "ABILITY"}
const KIND_COLOR := {"item": NeonPalette.CYAN, "charm": NeonPalette.HOT_PINK, "ability": NeonPalette.YELLOW}

const ITEM_IDS := ["cache", "overclock", "ssd", "checksum", "mirror", "firewall", "threads", "magnet"]
const CHARM_IDS := ["killstreak", "glass", "vampire", "echo", "static", "lucky", "backup", "zoom"]
const ABILITY_IDS := ["undo", "symlink", "pulse", "fork", "readonly", "defrag"]

const DEFS := {
	# --- items (passive, stack) ---
	"cache": {"kind": "item", "name": "CACHE", "line": "+15 MAX HP", "color": NeonPalette.HOT_PINK,
		"icon": ["...X...", "...X...", "...X...", "XXXXXXX", "...X...", "...X...", "...X..."]},
	"overclock": {"kind": "item", "name": "OVERCLOCK", "line": "+10% FIRE RATE", "color": NeonPalette.YELLOW,
		"icon": ["...XXX.", "..XX...", ".XX....", "XXXXXX.", "...XX..", "..XX...", ".XX...."]},
	"ssd": {"kind": "item", "name": "SSD", "line": "+8% MOVE SPEED", "color": NeonPalette.CYAN,
		"icon": ["X..X...", ".X..X..", "..X..X.", "...X..X", "..X..X.", ".X..X..", "X..X..."]},
	"checksum": {"kind": "item", "name": "CHECKSUM", "line": "HEAL 3 ON KILL", "color": NeonPalette.MINT,
		"icon": [".......", "......X", ".....XX", "X...XX.", "XX.XX..", ".XXX...", "..X...."]},
	"mirror": {"kind": "item", "name": "MIRROR", "line": "10% CHANCE DOUBLE SHARDS", "color": NeonPalette.VIOLET,
		"icon": ["XXXXX..", "X...X..", "X.XXXXX", "XXX..X.", "..X..X.", "..X..X.", "..XXXXX"]},
	"firewall": {"kind": "item", "name": "FIREWALL", "line": "+20 MAX SHIELD", "color": NeonPalette.CYAN,
		"icon": ["XXXXXXX", "X.....X", "X.....X", "X.....X", ".X...X.", "..X.X..", "...X..."]},
	"threads": {"kind": "item", "name": "THREADS", "line": "+1 DASH CHARGE", "color": NeonPalette.MINT,
		"icon": ["XXXXXX.", ".......", ".XXXXXX", ".......", "XXXXXX.", ".......", ".XXXXXX"]},
	"magnet": {"kind": "item", "name": "MAGNET", "line": "+60% SHARD PICKUP RANGE", "color": NeonPalette.HOT_PINK,
		"icon": ["XX...XX", "XX...XX", "XX...XX", "XX...XX", "XXX.XXX", ".XXXXX.", "..XXX.."]},
	# --- charms (equip max 3) ---
	"killstreak": {"kind": "charm", "name": "KILL STREAK", "line": "+1 SEC COMBO TIME", "color": NeonPalette.ORANGE,
		"icon": ["...X...", "..XXX..", ".XXXXX.", "...X...", "...X...", "XXXXXXX", "......."]},
	"glass": {"kind": "charm", "name": "GLASS", "line": "x1.5 DAMAGE, -30 MAX HP", "color": NeonPalette.CYAN,
		"icon": ["...X...", "..X.X..", ".X...X.", "X..X..X", ".X...X.", "..X.X..", "...X..."]},
	"vampire": {"kind": "charm", "name": "VAMPIRE", "line": "MELEE KILLS HEAL 5", "color": NeonPalette.HOT_PINK,
		"icon": ["...X...", "..XXX..", ".XXXXX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX.."]},
	"echo": {"kind": "charm", "name": "ECHO SHOT", "line": "EVERY 5TH SHOT FIRES TWICE", "color": NeonPalette.VIOLET,
		"icon": ["..XXX..", ".X...X.", "X..X..X", "X.XXX.X", "X..X..X", ".X...X.", "..XXX.."]},
	"static": {"kind": "charm", "name": "STATIC", "line": "DASH LEAVES A DAMAGING TRAIL", "color": NeonPalette.YELLOW,
		"icon": ["...XXX.", "..XX...", ".XXXXX.", "...XX..", "..XX...", ".X.....", "X......"]},
	"lucky": {"kind": "charm", "name": "LUCKY", "line": "+1 CARD REROLL PER FLOOR", "color": NeonPalette.LIME,
		"icon": ["..X.X..", ".XXXXX.", "..XXX..", "XXXXXXX", "..XXX..", ".XXXXX.", "..X.X.."]},
	"backup": {"kind": "charm", "name": "BACKUP", "line": "REVIVE ONCE AT 30% HP", "color": NeonPalette.MINT,
		"icon": [".XX.XX.", "XXXXXXX", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."]},
	"zoom": {"kind": "charm", "name": "ZOOM", "line": "+25% SHOT SPEED AND RANGE", "color": NeonPalette.CYAN,
		"icon": ["...X...", "...X...", ".......", "XX.X.XX", ".......", "...X...", "...X..."]},
	# --- abilities (2 slots: Q / E) ---
	"undo": {"kind": "ability", "name": "UNDO", "line": "REWIND 3 SECONDS", "color": NeonPalette.VIOLET, "cooldown": 18.0,
		"icon": ["..X....", ".XX.XXX", "XXXX..X", ".XX...X", "..X...X", ".....XX", "...XXX."]},
	"symlink": {"kind": "ability", "name": "SYMLINK", "line": "GRAPPLE TO THE WALL YOU AIM AT", "color": NeonPalette.CYAN, "cooldown": 8.0,
		"icon": ["XXX....", "X.X....", "XXX.XXX", "....X.X", "....XXX", ".......", "......."]},
	"pulse": {"kind": "ability", "name": "PULSE", "line": "PULL NEARBY ENEMIES IN", "color": NeonPalette.HOT_PINK, "cooldown": 12.0,
		"icon": ["X..X..X", ".X.X.X.", "..XXX..", "XXXXXXX", "..XXX..", ".X.X.X.", "X..X..X"]},
	"fork": {"kind": "ability", "name": "FORK", "line": "DROP A DECOY ENEMIES CHASE", "color": NeonPalette.MINT, "cooldown": 16.0,
		"icon": ["X.....X", ".X...X.", "..X.X..", "...X...", "...X...", "...X...", "...X..."]},
	"readonly": {"kind": "ability", "name": "READ-ONLY", "line": "FREEZE NEARBY ENEMY SHOTS", "color": NeonPalette.CYAN, "cooldown": 14.0,
		"icon": ["..XXX..", ".X...X.", ".X...X.", "XXXXXXX", "XXX.XXX", "XXX.XXX", "XXXXXXX"]},
	"defrag": {"kind": "ability", "name": "DEFRAG", "line": "SLOW ENEMIES FOR 3 SECONDS", "color": NeonPalette.ORANGE, "cooldown": 20.0,
		"icon": ["XXX.X.X", "XXX.X.X", "XXX.X.X", ".......", "X.XX.XX", "X.XX.XX", "X.XX.XX"]},
}

## Melee weapons: their own slot (F / right mouse), separate from guns 1-4.
const MELEE := {
	"slice": {"name": "SLICE", "line": "FAST SWING, 3 DAMAGE", "color": NeonPalette.CYAN, "time": 0.35, "arc": 100.0,
		"range": 2.6, "damage": 3, "knock": 1.8, "shock": 0.0,
		"icon": ["......X", ".....XX", "....XX.", "...XX..", "X.XX...", ".XX....", "XX.X..."]},
	"mallet": {"name": "MALLET", "line": "SLOW SWING, 6 DAMAGE, SHOCKWAVE", "color": NeonPalette.HOT_PINK, "time": 0.7, "arc": 100.0,
		"range": 2.8, "damage": 6, "knock": 2.6, "shock": 3.5,
		"icon": [".XXXX..", ".XXXXX.", ".XXXX.X", "..X.XX.", "..X.X..", ".X.....", "X......"]},
}
const MALLET_SHOCK_DAMAGE := 2


static func get_def(id: String) -> Dictionary:
	return DEFS.get(id, {})


static func kind_of(id: String) -> String:
	return String(DEFS.get(id, {}).get("kind", ""))


static func ids_of_kind(kind: String) -> Array:
	match kind:
		"item": return ITEM_IDS
		"charm": return CHARM_IDS
		"ability": return ABILITY_IDS
	return []


static func ability_cooldown(id: String) -> float:
	return float(DEFS.get(id, {}).get("cooldown", 10.0))


static func icon_texture(rows: Array, color: Color, outline := true) -> ImageTexture:
	var n := rows.size()
	var img := Image.create(n + 2, n + 2, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			if String(rows[y])[x] != "X":
				continue
			if outline:
				for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
					var q: Vector2i = Vector2i(x + 1, y + 1) + d
					if img.get_pixel(q.x, q.y).a == 0.0:
						img.set_pixelv(q, NeonPalette.NIGHT)
			img.set_pixel(x + 1, y + 1, color)
	return ImageTexture.create_from_image(img)


## Draws a def's icon with a CanvasItem (art pixel = `px` screen pixels), centered in `rect`.
static func draw_icon(ci: CanvasItem, rows: Array, color: Color, rect: Rect2, px: float) -> void:
	var n := rows.size()
	var o := rect.position + (rect.size - Vector2(n, n) * px) * 0.5
	o = o.floor()
	for y in n:
		for x in n:
			if String(rows[y])[x] == "X":
				ci.draw_rect(Rect2(o + Vector2(x, y) * px, Vector2(px, px)), color)


## Pick `count` distinct cards for the floor pick screen: a mix of items (stackable) and
## charms that are not already equipped. Draw order is fixed by the rng, so the same seed gives
## the same offers; a reroll is simply the next call with the same rng.
static func offer(rng: RandomNumberGenerator, owned_charms: Array, count := 3) -> Array:
	var items: Array = ITEM_IDS.duplicate()
	var charms: Array = []
	for c in CHARM_IDS:
		if not owned_charms.has(c):
			charms.append(c)
	var out: Array = []
	# Slot kinds: item, charm, then a coin flip, so every pick has both kinds in sight.
	var kinds: Array = ["item", "charm", "item" if rng.randf() < 0.5 else "charm"]
	for i in count:
		var kind: String = kinds[i % kinds.size()]
		var pool: Array = items if kind == "item" else charms
		if pool.is_empty():
			pool = items if not items.is_empty() else charms
		if pool.is_empty():
			break
		var idx := rng.randi_range(0, pool.size() - 1)
		out.append(pool[idx])
		pool.remove_at(idx)
	return out


## Boss reward: `count` distinct abilities the player does not hold right now.
static func offer_abilities(rng: RandomNumberGenerator, held: Array, count := 2) -> Array:
	var pool: Array = []
	for a in ABILITY_IDS:
		if not held.has(a):
			pool.append(a)
	var out: Array = []
	for i in mini(count, pool.size()):
		var idx := rng.randi_range(0, pool.size() - 1)
		out.append(pool[idx])
		pool.remove_at(idx)
	return out


## The one floor of a run that holds the rare MALLET pickup (stable per run seed).
static func mallet_floor(run_seed: int, run_length: int) -> int:
	if run_length <= 0:
		return -1
	return absi(hash([run_seed, "mallet"])) % run_length
