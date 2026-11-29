extends Node3D
## The player's four weapons: scene-side definitions, firing, and the pixel effects
## (tracers, beam segments, the COMPRESS orb). Pure math is in scripts/world/weapon_math.gd.
##   1 PING      hitscan, 1 dmg, 0.22 s, infinite
##   2 SCATTER   7 pellets in a 10 deg cone, 1 dmg each, 0.8 s, shells
##   3 PIPE      held beam, chains to 3 enemies within 6 m of each other, 4 dmg/s, energy 100 at 20/s
##   4 COMPRESS  hold up to 1.2 s, release a slow orb: pulls enemies within 5 m, then bursts for 1-6
## Melee is its own slot (F / RB, any time): SLICE, replaced by a MALLET pickup. Right mouse / R3 is melee too, unless
## the held gun has an ALT-FIRE CORE (Floor Forge): then it fires the alt mode (player.gd resolves it, ForgeMath.secondary_route):
##   PING burst of 3   SCATTER heavy slug   PIPE thrown boomerang disc   COMPRESS 3 small orbs
## The forge also fits an element (CRYO / VOLT / VOID, scripts/elements.gd) and CAPACITY (+50% ammo cap, half swap time).
## Upgrades (Game.loadout): OVERCLOCK fire rate, ECHO SHOT every 5th shot twice, ZOOM range and speed.
## Owned weapons, ammo and the current weapon live in the Game autoload (reset every run).
## All damage goes through game_world.apply_damage(target, amount, source_pos).

const NeonPalette := preload("res://scripts/palette.gd")
const W := preload("res://scripts/world/weapon_math.gd")
const BossScript := preload("res://scripts/boss.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const Skins := preload("res://scripts/meta/skins.gd")
const IM := preload("res://scripts/world/item_math.gd")
const FM := preload("res://scripts/world/forge_math.gd")

signal fired(hit: bool, kick: float)
signal switched(id: String)
signal acquired(id: String)
signal melee_swung(id: String)

const ORDER := ["ping", "scatter", "pipe", "compress"]
const DEFS := {
	"ping": {"name": "PING", "color": NeonPalette.CYAN, "cooldown": 0.22, "start": -1.0, "cap": -1.0, "pickup": 0.0},
	"scatter": {"name": "SCATTER", "color": NeonPalette.YELLOW, "cooldown": 0.8, "start": 24.0, "cap": 48.0, "pickup": 12.0},
	"pipe": {"name": "PIPE", "color": NeonPalette.MINT, "cooldown": 0.0, "start": 100.0, "cap": 100.0, "pickup": 50.0},
	"compress": {"name": "COMPRESS", "color": NeonPalette.HOT_PINK, "cooldown": 0.0, "start": 6.0, "cap": 12.0, "pickup": 3.0},
}
const PIPE_DPS := 4.0
const PIPE_DRAIN := 20.0
const PIPE_RANGE := 24.0
const ORB_SPEED := 10.0
const ORB_LIFE := 1.6
const ORB_PULL_TIME := 0.45
const ORB_RADIUS := 5.0
const PULL_SPEED := 7.0
const TRACER_LIFE := 0.06
const SMEAR_DOTS := 22

## 11x6 pixel icons (X = weapon color, W cream, Y yellow, P hot pink). Shared by HUD chips and pickups.
const ICONS := {
	"ping": ["..XXXXXXX..", "XXXXXXXXXYY", "XXXXXXXXX..", ".XXX.XX....", ".XXX.W.....", ".XX........"],
	"scatter": ["XXXXXXXXX.Y", "WWWWWWWWW..", "XXXXXXXXX.Y", ".XXXX....Y.", ".XXX.W.....", ".XX........"],
	"pipe": [".W.......W.", "XXXXXXXXXXX", "XWXXXXXXXWX", "XXXXXXXXXXX", ".W.......W.", "..........."],
	"compress": ["XXXX...XXXX", "XX..PPP..XX", "X..PWPPP..X", "X..PPPPP..X", "XX..PPP..XX", "XXXX...XXXX"],
}

static var _dot_cache := {}

var active := true
var current: String:
	get: return Game.current_weapon
var charge_t := 0.0 ## COMPRESS charge so far (HUD reads it)
var beam_on := false
## Screenshot helpers: hold the trigger and aim the beam at a node without spending energy.
var debug_hold := false
var debug_target: Node3D = null

var _world: Node ## game_world: ray_cast(), apply_damage(), flash(), enemies, boss
var _player: Node3D
var _cool := 0.0
var _pipe_acc := 0.0
var _charging := false
var _locked := false ## after launching an orb, the trigger must be released before charging again
var _tracers: Array[Dictionary] = []
var _fx: Array[Dictionary] = []
var _orbs: Array[Dictionary] = []
var _beam: Array[Sprite3D] = []
var _beam_used := 0
var _charge_spr: Sprite3D
var _t := 0.0
var _shots := 0 ## counts shots for ECHO SHOT
var _burst_left := 0 ## PING alt-fire: shots still to come
var _burst_t := 0.0
var _booms: Array[Dictionary] = [] ## PIPE alt-fire discs in flight
# Melee state: remaining cooldown, the swing in progress ({} = none) and its smear dots.
var melee_cool := 0.0
var _swing := {}
var _smear: Array[Sprite3D] = []
var _melee_held := false


func setup(world: Node, player: Node3D) -> void:
	_world = world
	_player = player
	_charge_spr = NeonPalette.pixel_sprite(tinted(DEFS["compress"]["color"]), 0.05, "orb")
	_charge_spr.visible = false
	add_child(_charge_spr)


# ------------------------------------------------------------------ ownership and ammo

static func icon_color(ch: String, id: String) -> Color:
	match ch:
		"X": return DEFS[id]["color"]
		"W": return NeonPalette.CREAM
		"Y": return NeonPalette.YELLOW
		"P": return NeonPalette.HOT_PINK
	return Color(0, 0, 0, 0)


## Pickup sprite art: the icon on a weapon-colored plate (13x8 px).
static func plate_texture(id: String) -> ImageTexture:
	var img := Image.create(13, 8, false, Image.FORMAT_RGBA8)
	var col: Color = DEFS[id]["color"]
	for y in 8:
		for x in 13:
			var edge := x == 0 or y == 0 or x == 12 or y == 7
			img.set_pixel(x, y, col if edge else NeonPalette.NIGHT)
	var rows: Array = ICONS[id]
	for y in 6:
		for x in 11:
			var ch: String = rows[y][x]
			if ch != ".":
				img.set_pixel(x + 1, y + 1, icon_color(ch, id) if ch != "X" else col.lightened(0.15))
	return ImageTexture.create_from_image(img)


## Ammo crate art: a small lime plate with a bolt (9x8 px).
static func crate_texture() -> ImageTexture:
	var img := Image.create(9, 8, false, Image.FORMAT_RGBA8)
	for y in 8:
		for x in 9:
			var edge := x == 0 or y == 0 or x == 8 or y == 7
			img.set_pixel(x, y, NeonPalette.LIME if edge else NeonPalette.NIGHT)
	for p in [Vector2i(5, 1), Vector2i(4, 2), Vector2i(3, 3), Vector2i(4, 3), Vector2i(5, 3), Vector2i(4, 4), Vector2i(3, 5), Vector2i(2, 6)]:
		img.set_pixel(p.x, p.y, NeonPalette.YELLOW)
	return ImageTexture.create_from_image(img)


## The locker's weapon tint: one color for tracers, the beam and the COMPRESS orb. `base` when STOCK.
func tinted(base: Color) -> Color:
	var t := Skins.tint_color(String(Game.cosmetics.get("tint", "stock")))
	return t if t.a > 0.0 else base


## DASH-CANCEL: a dash ends melee recovery and the COMPRESS charge lock, so you can swing / charge again at once.
func dash_cancel() -> void:
	melee_cool = 0.0
	if not _swing.is_empty() and _swing.get("applied", false):
		_swing = {}
		_hide_smear()
	_locked = false


func owns(id: String) -> bool:
	return Game.owned_weapons.has(id)


## Seconds until the current weapon can fire again (HUD RELOAD tag).
func cool_left() -> float:
	return _cool


func ammo(id: String) -> float:
	return float(Game.weapon_ammo.get(id, 0.0))


func locked_ids() -> Array:
	var out := []
	for id in ORDER:
		if not owns(id):
			out.append(id)
	return out


## Unlocks a weapon with its starting ammo (if already owned, tops up like a pickup instead).
func give(id: String) -> void:
	if owns(id):
		add_ammo(id, float(DEFS[id]["pickup"]))
		return
	Game.owned_weapons.append(id)
	Game.weapon_ammo[id] = float(DEFS[id]["start"])
	acquired.emit(id)
	select(id)


## Ammo cap now: the base cap x1.5 once CAPACITY & VENTING is bought for this gun (-1 = infinite).
func cap_of(id: String) -> float:
	return FM.ammo_cap(float(DEFS[id]["cap"]), Game.forge_state(id))


func add_ammo(id: String, amount: float) -> void:
	if not DEFS.has(id) or float(DEFS[id]["cap"]) < 0.0:
		return
	Game.weapon_ammo[id] = W.add_ammo(ammo(id), amount, cap_of(id))


## A forge offer was just bought: CAPACITY also fills the new half of the tank.
func forge_applied(offer: Dictionary) -> void:
	var id: String = offer["weapon"]
	if offer["kind"] == FM.CAP and float(DEFS[id]["cap"]) > 0.0:
		add_ammo(id, cap_of(id) - float(DEFS[id]["cap"]))


## The owned finite weapon with the emptiest tank, or "" when only PING is owned.
func emptiest_owned() -> String:
	var best := ""
	var best_r := 2.0
	for id in ORDER:
		if id == "ping" or not owns(id):
			continue
		var r := ammo(id) / cap_of(id)
		if r < best_r:
			best_r = r
			best = id
	return best


## Fire rate now: OVERCLOCK x KINETIC COIL (airborne or dashing) x OVERCLOCK STIM.
func _rate() -> float:
	var moving: bool = not _player.is_on_floor() or _player.is_dashing()
	var stim: bool = _world.abilities != null and _world.abilities.stim_active()
	return Game.loadout.fire_rate_now(moving, stim)


func select(id: String) -> void:
	if not owns(id) or id == current:
		return
	Game.current_weapon = id
	Game.style.note_swap(Game.loadout.has_charm("barrel")) # OVERHEATED BARREL
	var coins: int = Game.loadout.coins_per_swap()
	if coins > 0 and _world != null and _world.arsenal != null:
		_world.arsenal.toss_coins(coins) # RICOCHET COIN
	_stop_effects()
	_cool = maxf(_cool, FM.swap_cooldown(Game.forge_state(id))) # CAPACITY & VENTING halves it
	switched.emit(id)


func cycle(step: int) -> void:
	var owned: Array = []
	for id in ORDER:
		if owns(id):
			owned.append(id)
	if owned.size() < 2:
		return
	select(owned[posmod(owned.find(current) + step, owned.size())])


func _auto_switch() -> void:
	Game.current_weapon = "ping"
	_stop_effects()
	switched.emit("ping")


## Plate art for a melee pickup (9x9: 7x7 icon in a plate).
static func melee_plate_texture(id: String) -> ImageTexture:
	var def: Dictionary = Defs.MELEE[id]
	var col: Color = def["color"]
	var img := Image.create(11, 11, false, Image.FORMAT_RGBA8)
	for y in 11:
		for x in 11:
			var edge := x == 0 or y == 0 or x == 10 or y == 10
			img.set_pixel(x, y, col if edge else NeonPalette.NIGHT)
	var rows: Array = def["icon"]
	for y in 7:
		for x in 7:
			if String(rows[y])[x] == "X":
				img.set_pixel(x + 2, y + 2, NeonPalette.CREAM if x + y > 6 else col.lightened(0.15))
	return ImageTexture.create_from_image(img)


func _stop_effects() -> void:
	_burst_left = 0
	_charging = false
	charge_t = 0.0
	_charge_spr.visible = false
	_pipe_acc = 0.0
	_beam_off()


# ------------------------------------------------------------------ firing

## One gun hit: damage through the world's single path, then the gun's element (CRYO / VOLT / VOID) if it has one.
func _hit(target: Object, dmg: int, origin: Vector3, id: String) -> bool:
	var did: bool = _world.apply_damage(target, dmg, origin)
	if did and _world.elements != null:
		_world.elements.on_hit(target, String(Game.forge_state(id)["element"]), dmg, origin)
	return did


## True when the crosshair ray lands on an enemy or the boss (aim assist). One ray per call.
func crosshair_on_target() -> bool:
	var cam: Camera3D = _player.camera
	var r: Dictionary = _world.ray_cast(cam.global_position, -cam.global_transform.basis.z, 60.0)
	return r["target"] != null


func _muzzle(cam: Camera3D) -> Vector3:
	var b := cam.global_transform.basis
	return cam.global_position - b.z * 0.9 + b.x * 0.28 - b.y * 0.22


## Called every physics frame by the player with the trigger state.
func trigger(held: bool, delta: float) -> void:
	if debug_hold:
		held = true
	if not active:
		held = false
	_cool = maxf(_cool - delta, 0.0)
	if _locked and not held:
		_locked = false
	var id := current
	if id != "pipe":
		_beam_off()
	if id != "compress" and (_charging or charge_t > 0.0):
		_stop_effects()
	match id:
		"ping", "scatter":
			if held and _cool <= 0.0:
				_fire_hitscan(id)
		"pipe":
			_tick_pipe(held, delta)
		"compress":
			_tick_compress(held, delta)


func _fire_hitscan(id: String) -> void:
	var cam: Camera3D = _player.camera
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var muzzle := _muzzle(cam)
	var color: Color = tinted(DEFS[id]["color"])
	var lo = Game.loadout
	_cool = float(DEFS[id]["cooldown"]) / _rate()
	if id == "scatter":
		var spent := W.spend(ammo(id), 1.0)
		if not spent["ok"]:
			_auto_switch()
			return
		Game.weapon_ammo[id] = spent["ammo"]
	_shots += 1
	var twice := lo.echo_every() > 0 and _shots % lo.echo_every() == 0
	var any_hit := false
	for rep in (2 if twice else 1):
		var dirs: Array[Vector3] = [fwd]
		if id == "scatter":
			dirs = W.pellet_dirs(fwd, W.SCATTER_PELLETS, W.SCATTER_CONE_DEG, _t * 7.0 + rep * 1.3)
		for d in dirs:
			var r: Dictionary = _world.ray_cast(origin, d, 80.0 * lo.projectile_mult())
			if rep == 0 and d == dirs[0] and _world.arsenal != null:
				_world.arsenal.try_shoot(origin, d, float(r["t"])) # coins and mines
			var target: Object = r["target"]
			if target != null and _hit(target, 1, origin, id):
				any_hit = true
			_add_tracer(muzzle, r["end"], color if rep == 0 else NeonPalette.CREAM, TRACER_LIFE)
	fired.emit(any_hit, 3.0 if id == "ping" else 6.0)
	Audio.sfx("shoot_ping" if id == "ping" else "shoot_scatter", randf_range(0.96, 1.05))
	if id == "scatter" and ammo(id) < 1.0:
		_auto_switch()


func _tick_pipe(held: bool, delta: float) -> void:
	var energy := ammo("pipe")
	if not held or energy <= 0.0:
		_beam_off()
		if held and energy <= 0.0 and not debug_hold:
			_auto_switch()
		return
	var cam: Camera3D = _player.camera
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var muzzle := _muzzle(cam)
	var prim: Dictionary
	if debug_hold and is_instance_valid(debug_target):
		prim = {"target": debug_target, "end": debug_target.global_position + Vector3(0, 0.6, 0)}
	else:
		prim = _world.ray_cast(origin, fwd, PIPE_RANGE * Game.loadout.projectile_mult())
	var pts: Array[Vector3] = [muzzle]
	var nodes: Array = []
	var primary: Object = prim["target"]
	if primary != null:
		var positions: Array = []
		nodes.append(primary)
		positions.append(_target_center(primary))
		for e in _world.enemies.enemies:
			if e != primary:
				nodes.append(e)
				positions.append(_target_center(e))
		var hit: Array = []
		for i in W.chain_targets(0, positions):
			pts.append(positions[i])
			hit.append(nodes[i])
		nodes = hit
	else:
		pts.append(prim["end"])
	_draw_beam(pts)
	beam_on = true
	Audio.loop("beam_loop", true)
	if not debug_hold:
		if _world.arsenal != null: # coins and mines in the beam
			_world.arsenal.try_shoot(origin, fwd, float(prim["t"]))
		Game.weapon_ammo["pipe"] = W.drain(energy, PIPE_DRAIN, delta)
		_pipe_acc += PIPE_DPS * _rate() * delta
		var any_hit := false
		while _pipe_acc >= 1.0:
			_pipe_acc -= 1.0
			for n in nodes:
				if _hit(n, 1, origin, "pipe"):
					any_hit = true
		if any_hit:
			fired.emit(true, 0.0)


func _target_center(n: Object) -> Vector3:
	return (n as Node3D).call("center")


func _tick_compress(held: bool, delta: float) -> void:
	var have := ammo("compress") >= 1.0
	if held and have and not _locked:
		if not _charging:
			Audio.sfx("compress_charge")
		_charging = true
		charge_t = minf(charge_t + delta * _rate(), W.CHARGE_MAX_T)
		_update_charge_sprite()
		return
	if _charging:
		var t := charge_t
		_stop_effects()
		if W.charge_ready(t):
			_launch_orb(t)
	elif held and not have and not debug_hold:
		_auto_switch()


func _update_charge_sprite() -> void:
	var cam: Camera3D = _player.camera
	var r := W.charge_ratio(charge_t)
	var pulse := 1.0 + 0.12 * sin(_t * (14.0 + 20.0 * r))
	_charge_spr.visible = true
	_charge_spr.global_position = _muzzle(cam) - cam.global_transform.basis.z * 0.25
	_charge_spr.scale = Vector3.ONE * (0.5 + 1.6 * r) * pulse


func _launch_orb(t: float) -> void:
	var spent := W.spend(ammo("compress"), 1.0)
	if not spent["ok"]:
		return
	Game.weapon_ammo["compress"] = spent["ammo"]
	_locked = true
	var cam: Camera3D = _player.camera
	var fwd := -cam.global_transform.basis.z
	var speed := ORB_SPEED * Game.loadout.projectile_mult()
	_spawn_orb(_muzzle(cam), fwd, W.charge_damage(t), W.charge_ratio(t), speed)
	_shots += 1
	var every: int = Game.loadout.echo_every()
	if every > 0 and _shots % every == 0:
		var side := cam.global_transform.basis.x * 0.7
		_spawn_orb(_muzzle(cam) + side, fwd, W.charge_damage(t), W.charge_ratio(t), speed)
	fired.emit(false, 5.0)


func _spawn_orb(pos: Vector3, dir: Vector3, dmg: int, ratio: float, speed: float, radius := ORB_RADIUS) -> void:
	var spr := NeonPalette.pixel_sprite(tinted(DEFS["compress"]["color"]), 0.07, "orb")
	add_child(spr)
	spr.global_position = pos
	_orbs.append({"node": spr, "pos": pos, "dir": dir, "dmg": dmg, "ratio": ratio, "speed": speed,
		"age": 0.0, "state": "fly", "state_t": 0.0, "radius": radius})


# ------------------------------------------------------------------ alt-fire (ALT-FIRE CORE)

## True when `id` (default: the held gun) has an ALT-FIRE CORE.
func has_alt(id := "") -> bool:
	return bool(Game.forge_state(id if id != "" else current)["alt"])


## Called every physics frame by the player with the right-mouse state, already routed (alt only when the gun has the core).
func alt_trigger(held: bool, _delta: float) -> void:
	if not held or not active or _cool > 0.0 or beam_on or _charging or _burst_left > 0 or not has_alt():
		return
	match current:
		"ping": _alt_burst()
		"scatter": _alt_slug()
		"pipe": _alt_boomerang()
		"compress": _alt_split()


## One alt-fire ray: damage `dmg` through the gun's own hit path (element included), tracer in `color`.
func _alt_ray(id: String, dmg: int, color: Color, kick: float) -> bool:
	var cam: Camera3D = _player.camera
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var r: Dictionary = _world.ray_cast(origin, fwd, 80.0 * Game.loadout.projectile_mult())
	if _world.arsenal != null:
		_world.arsenal.try_shoot(origin, fwd, float(r["t"]))
	var hit := false
	if r["target"] != null:
		hit = _hit(r["target"], dmg, origin, id)
	_add_tracer(_muzzle(cam), r["end"], color, TRACER_LIFE * 2.0)
	fired.emit(hit, kick)
	Audio.sfx("alt_fire")
	return hit


func _alt_burst() -> void:
	_cool = FM.BURST_COOL / _rate()
	_burst_left = FM.BURST_SHOTS - 1
	_burst_t = FM.BURST_GAP
	_alt_ray("ping", FM.BURST_DAMAGE, tinted(DEFS["ping"]["color"]), 2.0)


func _alt_slug() -> void:
	var spent := W.spend(ammo("scatter"), FM.SLUG_COST)
	if not spent["ok"]:
		return
	Game.weapon_ammo["scatter"] = spent["ammo"]
	_cool = FM.SLUG_COOL / _rate()
	_alt_ray("scatter", FM.SLUG_DAMAGE, NeonPalette.CREAM, 9.0)
	if ammo("scatter") < 1.0:
		_auto_switch()


func _alt_boomerang() -> void:
	var spent := W.spend(ammo("pipe"), FM.BOOM_COST)
	if not spent["ok"]:
		return
	Game.weapon_ammo["pipe"] = spent["ammo"]
	_cool = FM.BOOM_COOL / _rate()
	var cam: Camera3D = _player.camera
	var spr := NeonPalette.pixel_sprite(tinted(DEFS["pipe"]["color"]), 0.09, "orb")
	add_child(spr)
	var pos := _muzzle(cam)
	spr.global_position = pos
	_booms.append({"node": spr, "pos": pos, "dir": -cam.global_transform.basis.z, "state": "out",
		"dist": 0.0, "age": 0.0, "hit": []})
	fired.emit(false, 3.0)
	Audio.sfx("alt_fire", 0.8)


func _alt_split() -> void:
	var spent := W.spend(ammo("compress"), FM.SPLIT_COST)
	if not spent["ok"]:
		return
	Game.weapon_ammo["compress"] = spent["ammo"]
	_cool = FM.SPLIT_COOL / _rate()
	var cam: Camera3D = _player.camera
	var fwd := -cam.global_transform.basis.z
	var speed := ORB_SPEED * 1.3 * Game.loadout.projectile_mult()
	for k in FM.SPLIT_COUNT:
		var off := (k - (FM.SPLIT_COUNT - 1) * 0.5) * FM.SPLIT_SPREAD_DEG
		_spawn_orb(_muzzle(cam), fwd.rotated(Vector3.UP, deg_to_rad(off)), FM.SPLIT_DAMAGE, 0.3, speed, 2.4)
	fired.emit(false, 4.0)
	Audio.sfx("alt_fire", 0.7)
	if ammo("compress") < 1.0:
		_auto_switch()


func _update_burst(delta: float) -> void:
	if _burst_left <= 0:
		return
	_burst_t -= delta
	if _burst_t <= 0.0:
		_burst_left -= 1
		_burst_t = FM.BURST_GAP
		_alt_ray("ping", FM.BURST_DAMAGE, tinted(DEFS["ping"]["color"]), 2.0)


## The PIPE disc flies out FM.BOOM_RANGE m (or to a wall), then homes back to the player; each enemy is hit once per leg.
func _update_booms(delta: float) -> void:
	for b in _booms.duplicate():
		var spr: Sprite3D = b["node"]
		b["age"] = float(b["age"]) + delta
		var pos: Vector3 = b["pos"]
		var step := FM.BOOM_SPEED * delta
		var done: bool = float(b["age"]) > FM.BOOM_LIFE
		if b["state"] == "out":
			var d: Vector3 = b["dir"]
			if _world.wall_dist(pos, d, step + 0.3) < step + 0.3 or float(b["dist"]) >= FM.BOOM_RANGE:
				b["state"] = "back"
				b["hit"] = []
			else:
				pos += d * step
				b["dist"] = float(b["dist"]) + step
		else:
			var to: Vector3 = (_player.global_position + Vector3(0, 1.2, 0)) - pos
			if to.length() <= step + 0.7:
				done = true
			else:
				pos += to.normalized() * step
		b["pos"] = pos
		if done:
			spr.queue_free()
			_booms.erase(b)
			continue
		spr.global_position = pos
		spr.scale = Vector3.ONE * (1.1 + 0.35 * sin(float(b["age"]) * 40.0))
		_boom_hits(b, pos)


func _boom_hits(b: Dictionary, pos: Vector3) -> void:
	var hit: Array = b["hit"]
	if _world.arsenal != null:
		_world.arsenal.try_hit_point(pos, 0.6) # coins and mines on the path
	for e in _world.enemies.enemies.duplicate():
		var m := e as Node3D
		if is_instance_valid(m) and not hit.has(m) and pos.distance_to(m.call("center")) <= 1.1:
			hit.append(m)
			_hit(m, FM.BOOM_DAMAGE, pos, "pipe")
	var bs: Node3D = _world.boss
	if bs != null and is_instance_valid(bs) and bs.is_alive() and not hit.has(bs) \
			and pos.distance_to(bs.center()) <= BossScript.RADIUS + 0.4:
		hit.append(bs)
		_hit(bs, FM.BOOM_DAMAGE, pos, "pipe")


func boom_count() -> int:
	return _booms.size()


# ------------------------------------------------------------------ melee

func melee_def() -> Dictionary:
	return Defs.MELEE[Game.loadout.melee]


## 1.0 right after a swing, 0.0 when ready (HUD wipe).
func melee_ratio() -> float:
	return AM.cooldown_ratio(melee_cool, float(melee_def()["time"]))


## Called every physics frame by the player: holding the melee button keeps swinging.
func melee_tick(held: bool, delta: float) -> void:
	melee_cool = AM.cooldown_tick(melee_cool, delta)
	if held and active and melee_cool <= 0.0 and _swing.is_empty():
		swing()
	_melee_held = held


func swing() -> bool:
	if not active or melee_cool > 0.0:
		return false
	var id: String = Game.loadout.melee
	var def: Dictionary = Defs.MELEE[id]
	melee_cool = float(def["time"])
	_swing = {"id": id, "t": 0.0, "dur": float(def["time"]), "applied": false}
	melee_swung.emit(id)
	Audio.sfx("melee_swing")
	return true


func _update_swing(delta: float) -> void:
	if _swing.is_empty():
		_hide_smear()
		return
	if not _swing.get("frozen", false):
		_swing["t"] = float(_swing["t"]) + delta
	var p := clampf(float(_swing["t"]) / float(_swing["dur"]), 0.0, 1.0)
	if not _swing["applied"] and p >= 0.4:
		_swing["applied"] = true
		_melee_hit(Defs.MELEE[_swing["id"]])
	_draw_smear(Defs.MELEE[_swing["id"]], p)
	if float(_swing["t"]) >= float(_swing["dur"]):
		_swing = {}
		_hide_smear()


func _melee_origin() -> Vector3:
	return _player.global_position + Vector3(0, 1.2, 0)


func _melee_forward() -> Vector3:
	var f: Vector3 = -_player.global_transform.basis.z
	f.y = 0.0
	return f.normalized()


## Hits everything in the arc, with knockback; the MALLET adds a small shockwave around the player.
func _melee_hit(def: Dictionary) -> void:
	var origin: Vector3 = _player.global_position
	var fwd := _melee_forward()
	var reach := float(def["range"])
	var arc := float(def["arc"])
	var dmg := int(def["damage"])
	var hit_any := false
	_world.melee_active = true
	var hit: Array = []
	for e in _world.enemies.enemies.duplicate():
		var m := e as Node3D
		if not is_instance_valid(m):
			continue
		if AM.arc_hit(origin, fwd, m.global_position, reach, arc, float(m.get("radius"))):
			hit.append(m)
			_world.apply_damage(m, dmg, origin)
			if is_instance_valid(m) and int(m.get("hp")) > 0:
				m.set("knock", (m.get("knock") as Vector3) * float(def["knock"]))
			hit_any = true
	var b: Node3D = _world.boss
	if b != null and is_instance_valid(b) and b.is_alive():
		if AM.arc_hit(origin, fwd, b.global_position, reach, arc, BossScript.RADIUS):
			if _world.apply_damage(b, dmg, origin):
				hit_any = true
	if _world.arsenal != null and _world.arsenal.try_melee(origin + Vector3(0, 1.0, 0), fwd, reach, arc):
		hit_any = true
	if Game.loadout.has_charm("parry") and _parry(origin, fwd, reach, arc):
		hit_any = true
	var shock := float(def["shock"])
	if shock > 0.0:
		for e in _world.enemies.enemies.duplicate():
			var m2 := e as Node3D
			if not is_instance_valid(m2) or hit.has(m2):
				continue
			if Vector2(m2.global_position.x - origin.x, m2.global_position.z - origin.z).length() <= shock:
				_world.apply_damage(m2, Defs.MALLET_SHOCK_DAMAGE, origin)
				hit_any = true
		_shockwave(origin, shock, def["color"])
		_world.flash(0.5)
	_world.melee_active = false
	if hit_any:
		Audio.sfx("melee_hit")
	fired.emit(hit_any, 4.0 if hit_any else 1.5)


## PARRY RESONATOR: bolts inside the swing fly back at 3x speed toward the nearest enemy in front.
func _parry(origin: Vector3, fwd: Vector3, reach: float, arc: float) -> bool:
	var aim := Vector3.ZERO
	var best := 30.0
	for e in _world.enemies.enemies:
		var m := e as Node3D
		if not is_instance_valid(m):
			continue
		var to := m.global_position - origin
		to.y = 0.0
		if to.dot(fwd) > 0.0 and to.length() < best:
			best = to.length()
			aim = m.call("center")
	var n: int = _world.projectiles.reflect_in_arc(origin, fwd, reach + 0.6, arc * 1.3, aim)
	if n <= 0:
		return false
	_player.on_parry() # PARRY VENT
	_player.refill_dash()
	_world.flash(0.7)
	_world.arsenal.ring(origin + Vector3(0, 0.6, 0) + fwd * 1.2, NeonPalette.MINT, 1.2, 10)
	Game.style.add_event("parry", "parry", 1, "PARRY")
	return true


## SLAM BOOTS landing: a shockwave sized by the fall. Returns the forward launch speed (0 = fall too short).
func slam_impact(fall: float, pos: Vector3) -> float:
	var r := IM.slam(fall)
	if float(r["radius"]) <= 0.0:
		return 0.0
	var radius: float = r["radius"]
	_shockwave(pos, radius, NeonPalette.ORANGE)
	Audio.sfx("land", 0.6)
	_world.flash(0.8)
	for e in _world.enemies.enemies.duplicate():
		var m := e as Node3D
		if is_instance_valid(m) and Vector2(m.global_position.x - pos.x, m.global_position.z - pos.z).length() <= radius:
			_world.apply_damage(m, int(r["damage"]), pos, 0)
	var b: Node3D = _world.boss
	if b != null and is_instance_valid(b) and b.is_alive() \
			and Vector2(b.global_position.x - pos.x, b.global_position.z - pos.z).length() <= radius + BossScript.RADIUS:
		_world.apply_damage(b, int(r["damage"]), pos, 0)
	return float(r["launch"])


func _shockwave(origin: Vector3, radius: float, col: Color) -> void:
	var cols := [col, NeonPalette.CREAM, NeonPalette.YELLOW]
	for i in 20:
		var a := TAU * i / 20.0
		var spr := _make_dot(cols[i % 3], 0.07)
		spr.global_position = origin + Vector3(cos(a), 0.25, sin(a)) * 0.6
		_fx.append({"node": spr, "vel": Vector3(cos(a), 0.0, sin(a)) * radius / 0.3, "life": 0.3, "max": 0.3})


## The pixel smear: dots along the swing arc (cream core, weapon-colored tail) trailing the blade.
func _draw_smear(def: Dictionary, progress: float) -> void:
	var cam: Camera3D = _player.camera
	var dots := AM.smear_dots(progress, float(def["arc"]), SMEAR_DOTS)
	var col: Color = def["color"]
	var reach := float(def["range"]) * 0.8
	var o := _melee_origin() if _player.third_person else cam.global_position + Vector3(0, -0.15, 0)
	var fwd: Vector3 = -cam.global_transform.basis.z
	var up := Vector3.UP
	var px := 0.14 if def["name"] == "SLICE" else 0.2
	while _smear.size() < SMEAR_DOTS:
		_smear.append(_make_dot(col, px))
	for i in _smear.size():
		var spr := _smear[i]
		if i >= dots.size():
			spr.visible = false
			continue
		var d: Dictionary = dots[i]
		var ang := deg_to_rad(float(d["angle"]))
		var dir := fwd.rotated(up, -ang)
		var f := (float(d["angle"]) + float(def["arc"]) * 0.5) / float(def["arc"]) # 0 start .. 1 end
		var lift := 0.55 - 1.0 * f # diagonal slash: high to low
		spr.visible = true
		spr.global_position = o + dir * reach + up * lift
		spr.texture = _dot_texture(NeonPalette.CREAM if float(d["w"]) > 0.7 else col)
		spr.scale = Vector3.ONE * (0.4 + 1.1 * float(d["w"]))


func _hide_smear() -> void:
	for spr in _smear:
		spr.visible = false


# ------------------------------------------------------------------ per-frame effects

func _physics_process(delta: float) -> void:
	if not active:
		return
	_t += delta
	_update_swing(delta)
	_update_burst(delta)
	_update_booms(delta)
	for tr in _tracers.duplicate():
		tr["life"] = float(tr["life"]) - delta
		if float(tr["life"]) <= 0.0:
			(tr["node"] as Node).queue_free()
			_tracers.erase(tr)
	for f in _fx.duplicate():
		f["life"] = float(f["life"]) - delta
		var spr: Sprite3D = f["node"]
		if float(f["life"]) <= 0.0:
			spr.queue_free()
			_fx.erase(f)
		else:
			spr.global_position += (f["vel"] as Vector3) * delta
			spr.scale = Vector3.ONE * clampf(float(f["life"]) / float(f["max"]) * 1.4, 0.2, 1.2)
	for o in _orbs.duplicate():
		_update_orb(o, delta)
	if _charging and not debug_hold:
		_update_charge_sprite()


func _update_orb(o: Dictionary, delta: float) -> void:
	var spr: Sprite3D = o["node"]
	o["age"] = float(o["age"]) + delta
	var pos: Vector3 = o["pos"]
	var base := 0.8 + 0.8 * float(o["ratio"])
	var pulse := base * (1.0 + 0.18 * sin(float(o["age"]) * (18.0 if o["state"] == "pull" else 9.0)))
	spr.scale = Vector3.ONE * pulse
	if o["state"] == "fly":
		var step := float(o["speed"]) * delta
		if step > 0.0:
			var d: Vector3 = o["dir"]
			var wall: float = _world.wall_dist(pos, d, step + 0.3)
			if _world.arsenal != null:
				_world.arsenal.try_hit_point(pos, 0.3) # coins and mines on the flight path
			var contact := wall < step + 0.3 or _orb_touching(pos) or float(o["age"]) >= ORB_LIFE
			if contact:
				o["state"] = "pull"
				o["state_t"] = 0.0
			else:
				pos += d * step
				o["pos"] = pos
				spr.global_position = pos
		return
	o["state_t"] = float(o["state_t"]) + delta
	var o_radius := float(o.get("radius", ORB_RADIUS))
	_pull_enemies(pos, delta, o_radius)
	if float(o["state_t"]) >= ORB_PULL_TIME:
		_explode(pos, int(o["dmg"]), o_radius)
		spr.queue_free()
		_orbs.erase(o)


func _orb_touching(pos: Vector3) -> bool:
	for e in _world.enemies.enemies:
		if pos.distance_to((e as Node3D).call("center")) < 1.1:
			return true
	var b: Node3D = _world.boss
	if b != null and is_instance_valid(b) and b.is_alive():
		var flat := Vector2(pos.x - b.global_position.x, pos.z - b.global_position.z).length()
		if flat < BossScript.RADIUS + 0.3 and pos.y < BossScript.HEIGHT:
			return true
	return false


func _pull_enemies(pos: Vector3, delta: float, radius := ORB_RADIUS) -> void:
	for e in _world.enemies.enemies:
		var m := e as Node3D
		var to := pos - (m.call("center") as Vector3)
		to.y = 0.0
		var d := to.length()
		if d > radius or d < 0.6:
			continue
		var np := m.global_position + to / d * minf(PULL_SPEED * delta, d - 0.5)
		if _world.enemies.is_open_pos(np):
			m.global_position = np


func _explode(pos: Vector3, dmg: int, radius := ORB_RADIUS) -> void:
	var col: Color = tinted(DEFS["compress"]["color"])
	if _world.arsenal != null:
		while _world.arsenal.try_hit_point(pos, radius - 0.9): # the blast pops coins and mines in its radius
			pass
	for e in _world.enemies.enemies.duplicate():
		if pos.distance_to((e as Node3D).call("center")) <= radius:
			_hit(e, dmg, pos, "compress")
	var b: Node3D = _world.boss
	if b != null and is_instance_valid(b) and b.is_alive():
		if pos.distance_to(b.global_position + Vector3(0, BossScript.CORE_Y, 0)) <= radius + BossScript.RADIUS:
			_hit(b, dmg, pos, "compress")
	_world.flash(0.7)
	Audio.sfx("compress_boom")
	var cols := [col, NeonPalette.CREAM, NeonPalette.YELLOW]
	for i in 18:
		var a := TAU * i / 18.0
		var spr := NeonPalette.pixel_sprite(cols[i % 3], 0.06, "orb")
		add_child(spr)
		spr.global_position = pos
		var out := Vector3(cos(a), 0.15 * sin(i * 2.0), sin(a))
		_fx.append({"node": spr, "vel": out * radius / 0.4, "life": 0.4, "max": 0.4})


# ------------------------------------------------------------------ pixel sprites

static func _dot_texture(color: Color) -> ImageTexture:
	var key := color.to_html()
	if _dot_cache.has(key):
		return _dot_cache[key]
	var img := Image.create(3, 3, false, Image.FORMAT_RGBA8)
	img.fill(color.darkened(0.2))
	img.set_pixel(1, 1, Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	_dot_cache[key] = tex
	return tex


func _make_dot(color: Color, px: float) -> Sprite3D:
	var spr := Sprite3D.new()
	spr.texture = _dot_texture(color)
	spr.pixel_size = px
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.shaded = false
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	add_child(spr)
	return spr


## Tracer: pixel dots along the ray from the muzzle for `life` seconds.
func _add_tracer(from: Vector3, to: Vector3, color: Color, life: float) -> void:
	var length := from.distance_to(to)
	var n := clampi(int(length / 0.9), 2, 14)
	for i in n:
		var spr := _make_dot(color, 0.045)
		spr.global_position = from.lerp(to, float(i + 1) / (n + 1))
		_tracers.append({"node": spr, "life": life})


func _draw_beam(pts: Array[Vector3]) -> void:
	var cols := [tinted(NeonPalette.MINT), NeonPalette.CREAM, tinted(NeonPalette.CYAN)]
	var used := 0
	for s in pts.size() - 1:
		var a := pts[s]
		var b := pts[s + 1]
		var n := maxi(1, int(a.distance_to(b) / 0.45))
		for i in n:
			if used >= 140:
				break
			while _beam.size() <= used:
				var spr := _make_dot(cols[0], 0.09)
				_beam.append(spr)
			var spr: Sprite3D = _beam[used]
			spr.texture = _dot_texture(cols[(used + int(_t * 14.0)) % 3])
			spr.visible = true
			spr.global_position = a.lerp(b, float(i) / n) + Vector3(0, 0.04 * sin(_t * 30.0 + used), 0)
			spr.scale = Vector3.ONE * (1.0 + (0.5 if s > 0 else 0.0))
			used += 1
	for i in range(used, _beam.size()):
		_beam[i].visible = false
	_beam_used = used


func _beam_off() -> void:
	Audio.loop("beam_loop", false)
	if beam_on or _beam_used > 0:
		for spr in _beam:
			spr.visible = false
	beam_on = false
	_beam_used = 0


# ------------------------------------------------------------------ debug

## Screenshot helper: a SCATTER volley frozen on screen, the PIPE beam chaining through the lineup
## and a COMPRESS orb mid-flight.
func debug_showcase(target: Node3D) -> void:
	for id in ORDER:
		if not owns(id):
			Game.owned_weapons.append(id)
		if id != "ping":
			Game.weapon_ammo[id] = float(DEFS[id]["start"]) * (0.55 if id == "scatter" else 1.0)
	Game.current_weapon = "pipe"
	var cam: Camera3D = _player.camera
	var fwd := -cam.global_transform.basis.z
	var muzzle := _muzzle(cam)
	for d in W.pellet_dirs(fwd, W.SCATTER_PELLETS, W.SCATTER_CONE_DEG * 3.0):
		_add_tracer(muzzle, cam.global_position + d * 9.0, DEFS["scatter"]["color"], 60.0)
	debug_target = target
	debug_hold = true
	_spawn_orb(muzzle + fwd * 6.0 + cam.global_transform.basis.x * -1.6 + Vector3(0, 0.4, 0), fwd, 6, 0.6, 0.0)


## Screenshot helper: a SLICE swing frozen at `progress`, smear on screen.
func debug_swing_pose(progress: float) -> void:
	var def: Dictionary = melee_def()
	_swing = {"id": Game.loadout.melee, "t": float(def["time"]) * progress, "dur": float(def["time"]),
		"applied": true, "frozen": true}
	_draw_smear(def, progress)


func debug_swing_clear() -> void:
	_swing = {}
	_hide_smear()


## Screenshot helper: remove the showcase effects and take the run back to PING only.
func debug_clear() -> void:
	debug_hold = false
	debug_target = null
	for o in _orbs:
		(o["node"] as Node).queue_free()
	_orbs.clear()
	for bm in _booms:
		(bm["node"] as Node).queue_free()
	_booms.clear()
	debug_swing_clear()
	for tr in _tracers:
		(tr["node"] as Node).queue_free()
	_tracers.clear()
	_stop_effects()
	Game.reset_weapons()
