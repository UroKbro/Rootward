extends Node3D
## Floor pickups: AMMO crates (1-2 per floor, refill the emptiest owned weapon) and WEAPON plates
## (boss drops). Pixel sprites, bobbing, collected by walking into them.

const NeonPalette := preload("res://scripts/palette.gd")
const Weapons := preload("res://scripts/weapons.gd")

## kind: "ammo", "weapon" or "melee"; weapon: the id that was granted.
signal picked(kind: String, weapon: String, pos: Vector3)

const RADIUS := 1.5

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
		"ammo": spr.texture = _crate_tex
		"melee": spr.texture = Weapons.melee_plate_texture(weapon)
		_: spr.texture = Weapons.plate_texture(weapon)
	spr.pixel_size = 0.05 if kind == "ammo" else 0.07 if kind == "melee" else 0.06
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.shaded = false
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	add_child(spr)
	spr.global_position = pos
	_items.append({"node": spr, "kind": kind, "weapon": weapon, "base": pos, "phase": phase})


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
	_t += delta
	var pp := _player.global_position
	for it in _items.duplicate():
		var spr: Sprite3D = it["node"]
		var base: Vector3 = it["base"]
		spr.global_position = base + Vector3(0, 0.15 * sin(_t * 2.5 + float(it["phase"])), 0)
		var s := 1.0 + (0.12 * sin(_t * 6.0) if it["kind"] != "ammo" else 0.0)
		spr.scale = Vector3.ONE * s
		if Vector2(pp.x - base.x, pp.z - base.z).length() > RADIUS:
			continue
		if it["kind"] == "melee":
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
