extends RefCounted
## All upgrade definitions as plain data (no scene tree): 13 items, 12 charms, 9 abilities (Q / E / R), 2 melee weapons.
## Every `line` is ONE short plain sentence. Icons are 7x7 pixel glyphs ("X" = the def's color).
## Offers are deterministic: give offer() a seeded RandomNumberGenerator.

const NeonPalette := preload("res://scripts/palette.gd")

const KIND_ITEM := "item"
const KIND_CHARM := "charm"
const KIND_ABILITY := "ability"
const KIND_BADGE := {"item": "ITEM", "charm": "CHARM", "ability": "ABILITY"}
const KIND_COLOR := {"item": NeonPalette.CYAN, "charm": NeonPalette.HOT_PINK, "ability": NeonPalette.YELLOW}

const ItemMath := preload("res://scripts/world/item_math.gd")

const ITEM_IDS := ["cache", "overclock", "ssd", "checksum", "mirror", "firewall", "threads", "magnet",
	"kinetic", "arcwelder", "coin", "singularity", "overdrive"]
const CHARM_IDS := ["killstreak", "glass", "vampire", "echo", "static", "lucky", "backup", "zoom",
	"parry", "slam", "barrel", "engine"]
## Ability pools by slot: Q (utility), E (gadget), R (ultimate).
const Q_IDS := ["symlink", "blink", "undo"]
const E_IDS := ["mine", "prism", "defrag", "pulse"]
const R_IDS := ["rail", "stim"]
const ABILITY_IDS := ["symlink", "blink", "undo", "mine", "prism", "defrag", "pulse", "rail", "stim"]
const SLOT_KEYS := ["Q", "E", "R"]
const ABILITY_SLOTS := 3
## Old ids keep working (saves, tests): they resolve to what they merged into.
const ALIASES := {"fork": "blink", "readonly": "prism", "siphon": "vampire", "vampiric": "vampire"}

const DEFS := {
	# --- items (passive, stack) ---
	"cache": {"kind": "item", "rarity": "common", "name": "CACHE", "line": "+15 MAX HP", "color": NeonPalette.HOT_PINK,
		"icon": ["...X...", "...X...", "...X...", "XXXXXXX", "...X...", "...X...", "...X..."]},
	"overclock": {"kind": "item", "rarity": "common", "name": "OVERCLOCK", "line": "+10% FIRE RATE", "color": NeonPalette.YELLOW,
		"icon": ["...XXX.", "..XX...", ".XX....", "XXXXXX.", "...XX..", "..XX...", ".XX...."]},
	"ssd": {"kind": "item", "rarity": "common", "name": "SSD", "line": "+8% MOVE SPEED", "color": NeonPalette.CYAN,
		"icon": ["X..X...", ".X..X..", "..X..X.", "...X..X", "..X..X.", ".X..X..", "X..X..."]},
	"checksum": {"kind": "item", "rarity": "uncommon", "name": "CHECKSUM", "line": "HEAL 3 ON KILL", "color": NeonPalette.MINT,
		"icon": [".......", "......X", ".....XX", "X...XX.", "XX.XX..", ".XXX...", "..X...."]},
	"mirror": {"kind": "item", "rarity": "uncommon", "name": "MIRROR", "line": "10% CHANCE DOUBLE SHARDS", "color": NeonPalette.VIOLET,
		"icon": ["XXXXX..", "X...X..", "X.XXXXX", "XXX..X.", "..X..X.", "..X..X.", "..XXXXX"]},
	"firewall": {"kind": "item", "rarity": "common", "name": "FIREWALL", "line": "+20 MAX SHIELD", "color": NeonPalette.CYAN,
		"icon": ["XXXXXXX", "X.....X", "X.....X", "X.....X", ".X...X.", "..X.X..", "...X..."]},
	"threads": {"kind": "item", "rarity": "uncommon", "name": "THREADS", "line": "+1 DASH CHARGE", "color": NeonPalette.MINT,
		"icon": ["XXXXXX.", ".......", ".XXXXXX", ".......", "XXXXXX.", ".......", ".XXXXXX"]},
	"magnet": {"kind": "item", "rarity": "common", "name": "MAGNET", "line": "+60% SHARD PICKUP RANGE", "color": NeonPalette.HOT_PINK,
		"icon": ["XX...XX", "XX...XX", "XX...XX", "XX...XX", "XXX.XXX", ".XXXXX.", "..XXX.."]},
	"kinetic": {"kind": "item", "name": "KINETIC COIL", "rarity": "common", "line": "+12% FIRE RATE WHILE AIRBORNE", "color": NeonPalette.YELLOW,
		"icon": ["..XXX..", ".X...X.", "XX.XX.X", ".X...X.", "X.XXXXX", ".X...X.", "..XXX.."]},
	"arcwelder": {"kind": "item", "name": "ARC-WELDER", "rarity": "uncommon", "line": "SHOTS ARC TO 3 FOES FOR 60% DMG", "color": NeonPalette.CYAN,
		"icon": ["...X...", "..XX...", ".XXXXX.", "..XX...", ".XX.XX.", "X.....X", "......."]},
	"coin": {"kind": "item", "name": "RICOCHET COIN", "rarity": "uncommon", "line": "SWAPPING TOSSES A CRIT COIN", "color": NeonPalette.YELLOW,
		"icon": ["..XXX..", ".X...X.", "X..X..X", "X.XXX.X", "X..X..X", ".X...X.", "..XXX.."]},
	"singularity": {"kind": "item", "name": "SINGULARITY CORE", "rarity": "legendary", "line": "CRITS MAY SPAWN A BLACK HOLE", "color": NeonPalette.HOT_PINK,
		"icon": ["..XXX..", ".X...X.", "X.XXX.X", "X.X.X.X", "X.XXX.X", ".X...X.", "..XXX.."]},
	"overdrive": {"kind": "item", "name": "GLASS OVERDRIVE", "rarity": "void", "unique": true, "line": "+100% DAMAGE, HALF HP TO SHIELD", "color": NeonPalette.VIOLET,
		"icon": ["X.....X", ".X.X.X.", "..XXX..", "XXXXXXX", "..XXX..", ".X.X.X.", "X.....X"]},
	# --- charms (cost 1-3 notches of the 6-notch grid) ---
	"killstreak": {"kind": "charm", "rarity": "common", "cost": 1, "name": "KILL STREAK", "line": "+1 SEC COMBO TIME", "color": NeonPalette.ORANGE,
		"icon": ["...X...", "..XXX..", ".XXXXX.", "...X...", "...X...", "XXXXXXX", "......."]},
	"glass": {"kind": "charm", "rarity": "uncommon", "cost": 2, "name": "GLASS", "line": "x1.5 DAMAGE, -30 MAX HP", "color": NeonPalette.CYAN,
		"icon": ["...X...", "..X.X..", ".X...X.", "X..X..X", ".X...X.", "..X.X..", "...X..."]},
	"vampire": {"kind": "charm", "rarity": "uncommon", "cost": 2, "name": "VAMPIRE", "line": "MELEE KILLS HEAL 5 AND DROP ORBS", "color": NeonPalette.HOT_PINK,
		"icon": ["...X...", "..XXX..", ".XXXXX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX.."]},
	"echo": {"kind": "charm", "rarity": "common", "cost": 1, "name": "ECHO SHOT", "line": "EVERY 5TH SHOT FIRES TWICE", "color": NeonPalette.VIOLET,
		"icon": ["..XXX..", ".X...X.", "X..X..X", "X.XXX.X", "X..X..X", ".X...X.", "..XXX.."]},
	"static": {"kind": "charm", "rarity": "uncommon", "cost": 2, "name": "STATIC", "line": "DASH LEAVES A DAMAGING TRAIL", "color": NeonPalette.YELLOW,
		"icon": ["...XXX.", "..XX...", ".XXXXX.", "...XX..", "..XX...", ".X.....", "X......"]},
	"lucky": {"kind": "charm", "rarity": "common", "cost": 1, "name": "LUCKY", "line": "+1 CARD REROLL PER FLOOR", "color": NeonPalette.LIME,
		"icon": ["..X.X..", ".XXXXX.", "..XXX..", "XXXXXXX", "..XXX..", ".XXXXX.", "..X.X.."]},
	"backup": {"kind": "charm", "rarity": "legendary", "cost": 3, "name": "BACKUP", "line": "REVIVE ONCE AT 30% HP", "color": NeonPalette.MINT,
		"icon": [".XX.XX.", "XXXXXXX", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."]},
	"zoom": {"kind": "charm", "rarity": "common", "cost": 1, "name": "ZOOM", "line": "+25% SHOT SPEED AND RANGE", "color": NeonPalette.CYAN,
		"icon": ["...X...", "...X...", ".......", "XX.X.XX", ".......", "...X...", "...X..."]},
	"parry": {"kind": "charm", "name": "PARRY RESONATOR", "rarity": "uncommon", "cost": 2, "line": "MELEE REFLECTS BOLTS, REFILLS DASH", "color": NeonPalette.MINT,
		"icon": ["...X...", "..XXX..", ".X.X.X.", "XXXXXXX", ".X.X.X.", "..XXX..", "...X..."]},
	"slam": {"kind": "charm", "name": "SLAM BOOTS", "rarity": "uncommon", "cost": 2, "line": "MELEE IN AIR SLAMS DOWN, LAUNCHES", "color": NeonPalette.ORANGE,
		"icon": ["..XXX..", "..XXX..", "...X...", "XXXXXXX", ".XXXXX.", "X.XXX.X", "......."]},
	"barrel": {"kind": "charm", "name": "OVERHEATED BARREL", "rarity": "common", "cost": 1, "line": "KEEP STYLE FRESH WHILE SWAPPING", "color": NeonPalette.ORANGE,
		"icon": [".......", "XXXXXXX", "X.....X", "XXXXXXX", ".XX....", ".XX....", ".XX...."]},
	"engine": {"kind": "charm", "name": "BLOOD ENGINE", "rarity": "legendary", "cost": 3, "line": "HIT GIVES 2 S OF +40% SPEED", "color": NeonPalette.HOT_PINK,
		"icon": ["...X...", "..XXX..", ".XXXXX.", "XXX.XXX", ".XXXXX.", "..XXX..", "...X..."]},
	# --- abilities (3 slots: Q / E / R) ---
	"undo": {"kind": "ability", "rarity": "common", "slot": 0, "name": "UNDO", "line": "REWIND 3 SECONDS", "color": NeonPalette.VIOLET, "cooldown": 18.0,
		"icon": ["..X....", ".XX.XXX", "XXXX..X", ".XX...X", "..X...X", ".....XX", "...XXX."]},
	"symlink": {"kind": "ability", "rarity": "common", "slot": 0, "name": "SYMLINK", "line": "GRAPPLE WALLS, PULL LIGHT FOES IN", "color": NeonPalette.CYAN, "cooldown": 8.0,
		"icon": ["XXX....", "X.X....", "XXX.XXX", "....X.X", "....XXX", ".......", "......."]},
	"pulse": {"kind": "ability", "rarity": "common", "slot": 1, "name": "PULSE", "line": "PULL NEARBY ENEMIES IN", "color": NeonPalette.HOT_PINK, "cooldown": 12.0,
		"icon": ["X..X..X", ".X.X.X.", "..XXX..", "XXXXXXX", "..XXX..", ".X.X.X.", "X..X..X"]},
	"defrag": {"kind": "ability", "name": "DEFRAG", "rarity": "common", "slot": 1, "line": "SLOW ENEMIES FOR 3 SECONDS", "color": NeonPalette.ORANGE, "cooldown": 20.0,
		"icon": ["XXX.X.X", "XXX.X.X", "XXX.X.X", ".......", "X.XX.XX", "X.XX.XX", "X.XX.XX"]},
	"blink": {"kind": "ability", "name": "PHASE BLINK", "rarity": "uncommon", "slot": 0, "line": "BLINK FORWARD, LEAVE A DECOY", "color": NeonPalette.MINT, "cooldown": 10.0,
		"icon": ["X.....X", ".X...X.", "..X.X..", "...X...", "..X.X..", ".X...X.", "X.....X"]},
	"mine": {"kind": "ability", "name": "MAG-MINE", "rarity": "uncommon", "slot": 1, "line": "STICKY MINE, SHOOT IT TO BLAST", "color": NeonPalette.ORANGE, "cooldown": 12.0,
		"icon": ["...X...", ".X.X.X.", "..XXX..", "XXXXXXX", "..XXX..", ".X.X.X.", "...X..."]},
	"prism": {"kind": "ability", "name": "STASIS PRISM", "rarity": "uncommon", "slot": 1, "line": "CUBE FIELD SLOWS ENEMY SHOTS 80%", "color": NeonPalette.CYAN, "cooldown": 14.0,
		"icon": ["..XXXXX", ".X....X", "XXXXX.X", "X...X.X", "X...XX.", "X...X..", "XXXXX.."]},
	"rail": {"kind": "ability", "name": "RAIL-STRIKE", "rarity": "legendary", "slot": 2, "line": "MARKED SPOT GETS A DEADLY PILLAR", "color": NeonPalette.CYAN, "cooldown": 45.0,
		"icon": ["..XXX..", "..XXX..", "..XXX..", "..XXX..", "..XXX..", ".XXXXX.", "XXXXXXX"]},
	"stim": {"kind": "ability", "name": "OVERCLOCK STIM", "rarity": "legendary", "slot": 2, "line": "HEAL RECENT DAMAGE, FAST FIRE 6 S", "color": NeonPalette.LIME, "cooldown": 50.0,
		"icon": ["...XX..", "..XX...", ".XXX...", "XXXXXXX", "...XXX.", "...XX..", "..XX..."]},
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


## Old ids (FORK, READ-ONLY, ...) map to what they merged into; every other id maps to itself.
static func canon(id: String) -> String:
	return String(ALIASES.get(id, id))


static func get_def(id: String) -> Dictionary:
	return DEFS.get(canon(id), {})


static func kind_of(id: String) -> String:
	return String(DEFS.get(canon(id), {}).get("kind", ""))


static func ids_of_kind(kind: String) -> Array:
	match kind:
		"item": return ITEM_IDS
		"charm": return CHARM_IDS
		"ability": return ABILITY_IDS
	return []


static func ability_cooldown(id: String) -> float:
	return float(DEFS.get(canon(id), {}).get("cooldown", 10.0))


## 0 = Q, 1 = E, 2 = R: where an ability lives.
static func slot_of(id: String) -> int:
	return int(DEFS.get(canon(id), {}).get("slot", 0))


static func rarity_of(id: String) -> String:
	return String(DEFS.get(canon(id), {}).get("rarity", "common"))


static func rarity_color(id: String) -> Color:
	return ItemMath.rarity_color(rarity_of(id))


## Notches a charm takes in the 6-notch grid (1-3).
static func charm_cost(id: String) -> int:
	return int(DEFS.get(canon(id), {}).get("cost", 1))


static func is_unique(id: String) -> bool:
	return bool(DEFS.get(canon(id), {}).get("unique", false))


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


## Picks one id of `pool` for a rolled rarity: the rolled rarity if it has entries, else the nearest
## more common one (then rarer). Removes and returns it; "" when the pool is empty.
static func _draw(rng: RandomNumberGenerator, pool: Array, rolled: String) -> String:
	if pool.is_empty():
		return ""
	var have: Array = []
	for id in pool:
		var r := rarity_of(id)
		if not have.has(r):
			have.append(r)
	var rar := ItemMath.settle_rarity(rolled, have)
	var cands: Array = []
	for id in pool:
		if rarity_of(id) == rar:
			cands.append(id)
	var pick: String = cands[rng.randi_range(0, cands.size() - 1)]
	pool.erase(pick)
	return pick


## Pick `count` distinct cards for the floor pick screen: a mix of items (stackable) and charms that are
## not already equipped. Every card rolls a rarity (60 / 28 / 9 / 3). Draw order is fixed by the rng, so
## the same seed gives the same offers; a reroll is simply the next call with the same rng.
## `owned_items` (id -> stacks) hides one-of-a-kind items you already hold.
static func offer(rng: RandomNumberGenerator, owned_charms: Array, count := 3, owned_items := {}) -> Array:
	var items: Array = []
	for i in ITEM_IDS:
		if not (is_unique(i) and int(owned_items.get(i, 0)) > 0):
			items.append(i)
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
		var rolled := ItemMath.roll_rarity(rng)
		out.append(_draw(rng, pool, rolled))
	return out


## Boss reward: `count` distinct abilities the player does not hold right now, for any slot.
## R abilities (ultimates) are only offered once `allow_r` (from the 2nd boss on).
static func offer_abilities(rng: RandomNumberGenerator, held: Array, count := 2, allow_r := true) -> Array:
	var pool: Array = []
	var holding: Array = []
	for h in held:
		holding.append(canon(String(h)))
	for a in ABILITY_IDS:
		if holding.has(a) or (not allow_r and slot_of(a) == 2):
			continue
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
