extends Node3D
## Floor pickups: AMMO crates (1-2 per floor, refill the emptiest owned weapon), WEAPON plates (boss drops),
## health orbs, the floor's CHEST (walk into it: it bursts into Gold Scrap coins) and small gold COINS (kills, chests,
## bosses) that fly to the player from 5 m. Pixel sprites, bobbing, collected by walking into them.

const NeonPalette := preload("res://scripts/palette.gd")
const Weapons := preload("res://scripts/weapons.gd")
const IM := preload("res://scripts/world/item_math.gd")
const ForgeMath := preload("res://scripts/world/forge_math.gd")

var active := true ## false while paused or on a pick / forge screen (set by game_world._set_paused)

## kind: "ammo", "weapon", "melee" or "orb"; weapon: the id that was granted.
signal picked(kind: String, weapon: String, pos: Vector3)
## A gold coin was collected: `amount` is what Game.add_gold actually paid (STYLE DIVIDEND included).
signal gold_picked(amount: int, pos: Vector3)

const RADIUS := 1.5
const MAX_ORBS := 12 ## health orbs on the floor at once; the oldest is freed first
const ORB_LIFE := 14.0
const ORB_PICK_RADIUS := 0.9
const MAX_COINS := 40 ## gold coins on the floor at once; past this a new drop is paid out at once instead
const COIN_MAGNET := 5.0
const COIN_PICK_RADIUS := 0.8
const COIN_SPREAD := 1.2

var _player: Node3D
var _weapons: Node
var _items: Array[Dictionary] = []
var _t := 0.0
var _crate_tex: Texture2D


func setup(player: Node3D, weapons: Node, open_cells: Array[Vector2i], cell_size: float, rng_seed: int, ammo_count: int) -> void:
	_player = player
	_weapons = weapons
	_crate_tex = Weapons.crate_texture()
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	for i in mini(ammo_count, open_cells.size()):
		var c: Vector2i = open_cells[rng.randi_range(0, open_cells.size() - 1)]
		_add("ammo", "", Vector3((c.x + 0.5) * cell_size, 0.9, (c.y + 0.5) * cell_size), rng.randf() * TAU)


func _add(kind: String, weapon: String, pos: Vector3, phase: float) -> void:
	var spr := Sprite3D.new()
	match kind:
		"orb": spr.texture = orb_texture()
		"coin": spr.texture = coin_texture()
		"chest": spr.texture = chest_texture()
		"ammo": spr.texture = _crate_tex
		"melee": spr.texture = Weapons.melee_plate_texture(weapon)
		_: spr.texture = Weapons.plate_texture(weapon)
	spr.pixel_size = 0.05 if kind == "ammo" else 0.07 if kind == "melee" else 0.045 if kind == "orb" \
		else 0.04 if kind == "coin" else 0.075 if kind == "chest" else 0.06
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.shaded = false
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	add_child(spr)
	spr.global_position = pos
	_items.append({"node": spr, "kind": kind, "weapon": weapon, "base": pos, "phase": phase, "life": ORB_LIFE})


## Gold Scrap coin (6x6): yellow disc, orange rim, cream glint.
static func coin_texture() -> ImageTexture:
	var rows := [".OOOO.", "OYYWYO", "OYWYYO", "OYYYYO", "OYYYYO", ".OOOO."]
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in 6:
			var ch := String(rows[y])[x]
			if ch == ".":
				continue
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var q: Vector2i = Vector2i(x + 1, y + 1) + d
				if img.get_pixelv(q).a == 0.0:
					img.set_pixelv(q, NeonPalette.NIGHT)
	for y in rows.size():
		for x in 6:
			var ch := String(rows[y])[x]
			if ch != ".":
				img.set_pixel(x + 1, y + 1, NeonPalette.ORANGE if ch == "O" else (NeonPalette.CREAM if ch == "W" else NeonPalette.YELLOW))
	return ImageTexture.create_from_image(img)


## The floor chest (13x10): orange box, yellow bands and lock, night outline.
static func chest_texture() -> ImageTexture:
	var rows := [
		".XXXXXXXXXXX.",
		"XOOOOOOOOOOOX",
		"XOOOOOOOOOOOX",
		"XYYYYYYYYYYYX",
		"XOOOOYYYOOOOX",
		"XOOOOYNYOOOOX",
		"XOOOOOOOOOOOX",
		"XOOOOOOOOOOOX",
		"XOOOOOOOOOOOX",
		".XXXXXXXXXXX.",
	]
	var img := Image.create(13, 10, false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in 13:
			match String(rows[y])[x]:
				"X": img.set_pixel(x, y, NeonPalette.NIGHT)
				"O": img.set_pixel(x, y, NeonPalette.ORANGE)
				"Y": img.set_pixel(x, y, NeonPalette.YELLOW)
				"N": img.set_pixel(x, y, NeonPalette.CREAM)
	return ImageTexture.create_from_image(img)


## A small pixel heart (7x6): the health orb.
static func orb_texture() -> ImageTexture:
	var rows := [".XX.XX.", "XWXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."]
	var img := Image.create(9, 8, false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in 7:
			if String(rows[y])[x] == ".":
				continue
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var q: Vector2i = Vector2i(x + 1, y + 1) + d
				if img.get_pixelv(q).a == 0.0:
					img.set_pixelv(q, NeonPalette.NIGHT)
	for y in rows.size():
		for x in 7:
			var ch := String(rows[y])[x]
			if ch != ".":
				img.set_pixel(x + 1, y + 1, NeonPalette.CREAM if ch == "W" else NeonPalette.HOT_PINK)
	return ImageTexture.create_from_image(img)


## VAMPIRE: a melee kill drops a health orb (heals 3, magnet grows with MAGNET stacks). Max 12 on the floor.
func drop_orb(pos: Vector3) -> void:
	var orbs: Array = []
	for it in _items:
		if it["kind"] == "orb":
			orbs.append(it)
	while orbs.size() >= MAX_ORBS:
		var old: Dictionary = orbs.pop_front()
		_items.erase(old)
		(old["node"] as Node).queue_free()
	_add("orb", "", Vector3(pos.x, 0.7, pos.z), randf() * TAU)


# ------------------------------------------------------------------ Gold Scrap

## A gold coin worth `value` $ pops up at `pos` and flies to the player (paid through Game.add_gold when collected).
## Past MAX_COINS the new coin is paid out at once, so no gold is ever lost.
func drop_gold(pos: Vector3, value: int, spread := 0.0) -> void:
	if value <= 0:
		return
	if coin_count() >= MAX_COINS:
		gold_picked.emit(Game.add_gold(value), pos)
		return
	var p := pos
	if spread > 0.0:
		var a := randf() * TAU
		p += Vector3(cos(a), 0.0, sin(a)) * randf_range(0.3, spread)
	_add("coin", "", Vector3(p.x, 0.7, p.z), randf() * TAU)
	_items[_items.size() - 1]["value"] = value


## A pile of coins adding up to `total` $ (chests, bosses): up to 6 coins spread around `pos`.
func drop_gold_pile(pos: Vector3, total: int) -> void:
	for v in ForgeMath.split_gold(total, 6):
		drop_gold(pos, int(v), COIN_SPREAD)


func add_chest(pos: Vector3) -> void:
	_add("chest", "", Vector3(pos.x, 0.8, pos.z), 0.0)


func chest_count() -> int:
	var n := 0
	for it in _items:
		if it["kind"] == "chest":
			n += 1
	return n


func coin_count() -> int:
	var n := 0
	for it in _items:
		if it["kind"] == "coin":
			n += 1
	return n


func orb_count() -> int:
	var n := 0
	for it in _items:
		if it["kind"] == "orb":
			n += 1
	return n


## Boss reward: a random weapon the player does not own yet. False if everything is owned.
func drop_random_locked(pos: Vector3, rng: RandomNumberGenerator) -> bool:
	var locked: Array = _weapons.locked_ids()
	if locked.is_empty():
		return false
	_add("weapon", locked[rng.randi_range(0, locked.size() - 1)], Vector3(pos.x, 1.0, pos.z), 0.0)
	return true


## The rare MALLET (once per run): replaces SLICE in the melee slot.
func add_melee(id: String, pos: Vector3) -> void:
	_add("melee", id, Vector3(pos.x, 0.9, pos.z), 0.0)


func count() -> int:
	return _items.size()


func _process(delta: float) -> void:
	if not active:
		return
	_t += delta
	var pp := _player.global_position
	for it in _items.duplicate():
		var spr: Sprite3D = it["node"]
		var base: Vector3 = it["base"]
		spr.global_position = base + Vector3(0, 0.15 * sin(_t * 2.5 + float(it["phase"])), 0)
		var s := 1.0 + (0.12 * sin(_t * 6.0) if it["kind"] != "ammo" else 0.0)
		spr.scale = Vector3.ONE * s
		if it["kind"] == "orb":
			it["life"] = float(it["life"]) - delta
			var np := IM.orb_step(base, pp + Vector3(0, 0.7, 0), Game.loadout.orb_radius(), delta)
			it["base"] = np
			spr.global_position = np
			spr.visible = float(it["life"]) > 3.0 or fmod(_t * 8.0, 1.0) > 0.4
			if float(it["life"]) <= 0.0:
				_items.erase(it)
				spr.queue_free()
			elif Vector2(pp.x - np.x, pp.z - np.z).length() <= ORB_PICK_RADIUS:
				_player.heal(float(IM.ORB_HEAL))
				_take(it, "orb", "", np)
			continue
		if it["kind"] == "coin":
			var cp := IM.orb_step(base, pp + Vector3(0, 0.7, 0), COIN_MAGNET * Game.loadout.magnet_mult(), delta)
			it["base"] = cp
			spr.global_position = cp
			if Vector2(pp.x - cp.x, pp.z - cp.z).length() <= COIN_PICK_RADIUS:
				_items.erase(it)
				spr.queue_free()
				gold_picked.emit(Game.add_gold(int(it["value"])), cp)
			continue
		if Vector2(pp.x - base.x, pp.z - base.z).length() > RADIUS:
			continue
		if it["kind"] == "chest":
			_take(it, "chest", "", base)
		elif it["kind"] == "melee":
			Game.loadout.set_melee(String(it["weapon"]))
			_take(it, "melee", String(it["weapon"]), base)
		elif it["kind"] == "weapon":
			var id: String = it["weapon"]
			_weapons.give(id)
			_take(it, "weapon", id, base)
		else:
			var id: String = _weapons.emptiest_owned()
			if id == "":
				continue # nothing to refill yet; it waits
			_weapons.add_ammo(id, float(Weapons.DEFS[id]["pickup"]))
			_take(it, "ammo", id, base)


func _take(it: Dictionary, kind: String, weapon: String, pos: Vector3) -> void:
	_items.erase(it)
	(it["node"] as Node).queue_free()
	picked.emit(kind, weapon, pos)


func clear_all() -> void:
	for it in _items:
		(it["node"] as Node).queue_free()
	_items.clear()


## Screenshot helper.
func debug_add(kind: String, weapon: String, pos: Vector3) -> void:
	_add(kind, weapon, pos, 0.0)
