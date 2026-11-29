extends Node3D
## Runtime for the arsenal items (the scene side of scripts/world/item_math.gd):
##   crit sparks (pink), ARC-WELDER zaps, RICOCHET COIN, MAG-MINE, SINGULARITY CORE black holes.
## Everything here is capped (coins, mines, arcs, black holes, spark dots) and every node is freed when it
## ends. Owned by game_world, which routes all damage through apply_damage and calls on_hit / on_crit.

const NeonPalette := preload("res://scripts/palette.gd")
const IM := preload("res://scripts/world/item_math.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const FM := preload("res://scripts/world/forge_math.gd")
const BossScript := preload("res://scripts/boss.gd")

const MAX_COINS := 6
const MAX_MINES := 3
const MAX_FX := 80 ## live spark / zap dots; new ones are skipped past this
const COIN_LIFE := 2.2
const COIN_DAMAGE := 3 ## doubled by the forced crit
const COIN_HIT_RADIUS := 0.7
const MINE_LIFE := 14.0
const MINE_RADIUS := 5.0
const MINE_DAMAGE := 12
const MINE_BOSS_DAMAGE := 20
const MINE_HIT_RADIUS := 0.9
const ARC_GAP := 0.06 ## seconds between two arc procs (the PIPE ticks fast)

var active := true
var chaining := false ## true while ARC-WELDER damage is applied, so zaps never trigger more zaps

var _world: Node
var _player: Node3D
var _rng := RandomNumberGenerator.new()
var _coins: Array[Dictionary] = []
var _mines: Array[Dictionary] = []
var _holes: Array[Dictionary] = []
var _fx: Array[Dictionary] = []
var _arc_cd := 0.0
var _volt_cd := 0.0
var _arc_carry := 0.0
var _t := 0.0


func setup(world: Node, player: Node3D, rng_seed: int) -> void:
	_world = world
	_player = player
	_rng.seed = rng_seed


# ------------------------------------------------------------------ counts (tests, caps)

func coin_count() -> int:
	return _coins.size()


func mine_count() -> int:
	return _mines.size()


func hole_count() -> int:
	return _holes.size()


func fx_count() -> int:
	return _fx.size()


func clear_all() -> void:
	for c in _coins:
		(c["node"] as Node).queue_free()
	for m in _mines:
		(m["node"] as Node).queue_free()
	for h in _holes:
		(h["node"] as Node).queue_free()
	for f in _fx:
		(f["node"] as Node).queue_free()
	_coins.clear()
	_mines.clear()
	_holes.clear()
	_fx.clear()


# ------------------------------------------------------------------ small pixel effects

func _dot(color: Color, px: float, at: Vector3) -> Sprite3D:
	var spr := NeonPalette.pixel_sprite(color, px, "orb")
	add_child(spr)
	spr.global_position = at
	return spr


func _fx_add(color: Color, px: float, at: Vector3, vel: Vector3, life: float) -> void:
	if _fx.size() >= MAX_FX:
		return
	_fx.append({"node": _dot(color, px, at), "vel": vel, "life": life, "max": life})


## The pink crit spark: a small burst of dots at the hit.
func crit_spark(pos: Vector3) -> void:
	for i in 6:
		var a := TAU * i / 6.0 + _t * 3.0
		var v := Vector3(cos(a), 0.6 + 0.3 * float(i % 2), sin(a)) * 3.2
		_fx_add(NeonPalette.HOT_PINK if i % 2 == 0 else NeonPalette.CREAM, 0.05, pos, v, 0.25)


func ring(at: Vector3, col: Color, radius: float, n := 16) -> void:
	for i in n:
		var a := TAU * i / n
		var v := Vector3(cos(a), 0.0, sin(a)) * radius / 0.3
		_fx_add(col if i % 2 == 0 else NeonPalette.CREAM, 0.06, at + Vector3(0, 0.3, 0), v, 0.3)


func _zap(a: Vector3, b: Vector3, col := NeonPalette.CYAN) -> void:
	var n := clampi(int(a.distance_to(b) / 0.45), 2, 14)
	for i in n + 1:
		var f := float(i) / n
		var jitter := Vector3(_rng.randf_range(-0.12, 0.12), _rng.randf_range(-0.12, 0.12), _rng.randf_range(-0.12, 0.12))
		_fx_add(col if i % 2 == 0 else NeonPalette.CREAM, 0.04, a.lerp(b, f) + jitter, Vector3.ZERO, 0.14)


# ------------------------------------------------------------------ hooks from apply_damage

## Called after a hit landed on `target` (an enemy or the boss) for `amount`.
func on_hit(target: Object, amount: int) -> void:
	var stacks: int = Game.loadout.count("arcwelder")
	if stacks <= 0 or chaining or _arc_cd > 0.0 or not active:
		return
	if _rng.randf() >= IM.arc_chance(stacks):
		return
	if chain_from(target, amount, IM.ARC_TARGETS, IM.ARC_RANGE, false) > 0:
		_arc_cd = ARC_GAP


## VOLT chamber hit: the ARC-WELDER chain at a smaller scale (FM.VOLT_TARGETS near enemies for half the hit).
## Returns how many enemies were zapped.
func volt_hit(target: Object, amount: int) -> int:
	if chaining or _volt_cd > 0.0 or not active:
		return 0
	var n := chain_from(target, amount, FM.VOLT_TARGETS, FM.VOLT_RANGE, true)
	if n > 0:
		_volt_cd = FM.VOLT_GAP
	return n


## The shared chain code: zaps up to `max_count` enemies within `link_range` of `target`. ARC-WELDER does 60% (with a
## fractional carry), VOLT (`volt`) half the hit, min 1. Chained damage never crits and never chains again.
func chain_from(target: Object, amount: int, max_count: int, link_range: float, volt: bool) -> int:
	var from := _center(target)
	var nodes: Array = []
	var positions: Array = []
	for e in _world.enemies.enemies:
		if e != target and is_instance_valid(e):
			nodes.append(e)
			positions.append(_center(e))
	var idx := IM.arc_targets(from, positions, -1, max_count, link_range)
	if idx.is_empty():
		return 0
	chaining = true
	for i in idx:
		var dmg := 0
		if volt:
			dmg = FM.volt_damage(amount)
		else:
			var r := IM.arc_damage(amount, _arc_carry)
			_arc_carry = r["carry"]
			dmg = int(r["damage"])
		_zap(from, positions[i], NeonPalette.YELLOW if volt else NeonPalette.CYAN)
		if dmg > 0:
			_world.apply_damage(nodes[i], dmg, from, 0)
	chaining = false
	return idx.size()


## A small colored puff of dots at `pos` (element hit effects).
func burst(pos: Vector3, color: Color, n := 8, px := 0.09) -> void:
	for i in n:
		var a := TAU * i / n + _t * 2.0
		var v := Vector3(cos(a), 0.5 + 0.4 * float(i % 3), sin(a)) * 4.0
		_fx_add(color if i % 2 == 0 else NeonPalette.CREAM, px, pos, v, 0.3)


## A crit landed at `pos`: SINGULARITY CORE may open a black hole.
func on_crit(pos: Vector3) -> void:
	var stacks: int = Game.loadout.count("singularity")
	if stacks > 0 and _rng.randf() < IM.singularity_chance(stacks):
		spawn_singularity(pos)


func _center(n: Object) -> Vector3:
	return (n as Node3D).call("center") if (n as Object).has_method("center") else (n as Node3D).global_position


# ------------------------------------------------------------------ RICOCHET COIN

## A weapon swap tosses `n` coins up and forward (beyond MAX_COINS the oldest are dropped).
func toss_coins(n: int) -> void:
	if not active or _player == null:
		return
	var cam: Camera3D = _player.camera
	var fwd := -cam.global_transform.basis.z
	var right := cam.global_transform.basis.x
	for i in n:
		while _coins.size() >= MAX_COINS:
			var old: Dictionary = _coins.pop_front()
			(old["node"] as Node).queue_free()
		var side := (float(i) - float(n - 1) * 0.5) * 1.1
		var start := cam.global_position + fwd * 1.0 + Vector3(0, -0.2, 0)
		var spr := _dot(NeonPalette.YELLOW, 0.07, start)
		_coins.append({"node": spr, "pos": start, "vel": fwd * 2.4 + right * side + Vector3(0, 4.2, 0), "life": COIN_LIFE})


func _update_coins(delta: float) -> void:
	for c in _coins.duplicate():
		c["life"] = float(c["life"]) - delta
		var spr: Sprite3D = c["node"]
		if float(c["life"]) <= 0.0:
			spr.queue_free()
			_coins.erase(c)
			continue
		var v: Vector3 = c["vel"]
		var p: Vector3 = c["pos"]
		v.y -= 7.0 * delta
		p += v * delta
		if p.y < 0.5:
			p.y = 0.5
			v = Vector3.ZERO
		c["vel"] = v
		c["pos"] = p
		spr.global_position = p
		spr.scale = Vector3.ONE * (1.0 + 0.2 * sin(_t * 14.0 + p.x))
		spr.visible = float(c["life"]) > 0.5 or fmod(_t * 10.0, 1.0) > 0.4


## A coin was shot: the nearest enemy to it takes a forced crit.
func _coin_pop(c: Dictionary) -> void:
	var p: Vector3 = c["pos"]
	(c["node"] as Node).queue_free()
	_coins.erase(c)
	var best: Object = null
	var best_d := 40.0
	for e in _world.enemies.enemies:
		if is_instance_valid(e):
			var d := p.distance_to(_center(e))
			if d < best_d:
				best_d = d
				best = e
	var b: Node3D = _world.boss
	if best == null and b != null and is_instance_valid(b) and b.is_alive():
		best = b
	crit_spark(p)
	if best != null:
		_zap(p, _center(best))
		_world.apply_damage(best, COIN_DAMAGE, p, 1)


# ------------------------------------------------------------------ MAG-MINE

## Sticks a mine at `pos` (on `mob` when given: it follows). The 4th mine replaces the oldest.
func add_mine(pos: Vector3, mob: Object = null) -> bool:
	while _mines.size() >= MAX_MINES:
		var old: Dictionary = _mines.pop_front()
		ring(old["pos"], NeonPalette.ORANGE, 1.0, 8)
		(old["node"] as Node).queue_free()
	var spr := _dot(NeonPalette.ORANGE, 0.1, pos)
	Audio.sfx("mine_arm")
	_mines.append({"node": spr, "pos": pos, "mob": mob, "off": Vector3.ZERO, "life": MINE_LIFE})
	if mob != null:
		_mines[_mines.size() - 1]["off"] = pos - (mob as Node3D).global_position
	return true


func _update_mines(delta: float) -> void:
	for m in _mines.duplicate():
		m["life"] = float(m["life"]) - delta
		var mob = m["mob"]
		if mob != null:
			if is_instance_valid(mob) and (mob as Node3D).is_inside_tree() and int(mob.get("hp")) > 0:
				m["pos"] = (mob as Node3D).global_position + (m["off"] as Vector3)
			else:
				m["mob"] = null
		var spr: Sprite3D = m["node"]
		spr.global_position = m["pos"]
		spr.scale = Vector3.ONE * (1.0 + 0.25 * maxf(sin(_t * 8.0), 0.0))
		spr.modulate = Color.WHITE if fmod(_t * 4.0, 1.0) > 0.5 else NeonPalette.YELLOW
		if float(m["life"]) <= 0.0:
			_mine_blast(m)


func _mine_blast(m: Dictionary) -> void:
	var p: Vector3 = m["pos"]
	(m["node"] as Node).queue_free()
	_mines.erase(m)
	Audio.sfx("mine_boom")
	ring(p, NeonPalette.ORANGE, MINE_RADIUS)
	ring(p, NeonPalette.YELLOW, MINE_RADIUS * 0.6, 10)
	_world.flash(0.9)
	for e in _world.enemies.enemies.duplicate():
		if is_instance_valid(e):
			var c := _center(e)
			if Vector2(c.x - p.x, c.z - p.z).length() <= MINE_RADIUS:
				_world.apply_damage(e, MINE_DAMAGE, p, 0)
	var b: Node3D = _world.boss
	if b != null and is_instance_valid(b) and b.is_alive():
		if Vector2(b.global_position.x - p.x, b.global_position.z - p.z).length() <= MINE_RADIUS + BossScript.RADIUS:
			_world.apply_damage(b, MINE_BOSS_DAMAGE, p, 0)


# ------------------------------------------------------------------ shooting coins and mines

## A shot (origin, unit dir, reaching max_t) passes near a coin or a mine: pop / detonate it. True if one went.
func try_shoot(origin: Vector3, dir: Vector3, max_t: float) -> bool:
	for c in _coins:
		if IM.ray_point_dist(origin, dir, c["pos"], max_t) <= COIN_HIT_RADIUS:
			_coin_pop(c)
			return true
	for m in _mines:
		if IM.ray_point_dist(origin, dir, m["pos"], max_t) <= MINE_HIT_RADIUS:
			_mine_blast(m)
			return true
	return false


## A PIPE orb or other point-shaped hit at `pos` (radius `r`): pops a coin or detonates a mine.
func try_hit_point(pos: Vector3, r: float) -> bool:
	for c in _coins:
		if pos.distance_to(c["pos"]) <= r + COIN_HIT_RADIUS:
			_coin_pop(c)
			return true
	for m in _mines:
		if pos.distance_to(m["pos"]) <= r + MINE_HIT_RADIUS:
			_mine_blast(m)
			return true
	return false


## A melee swing: pops every coin and detonates every mine inside the arc and reach.
func try_melee(origin: Vector3, fwd: Vector3, reach: float, arc: float) -> bool:
	var hit := false
	for c in _coins.duplicate():
		if AM.arc_hit(origin, fwd, c["pos"], reach, arc, COIN_HIT_RADIUS):
			_coin_pop(c)
			hit = true
	for m in _mines.duplicate():
		if _mines.has(m) and AM.arc_hit(origin, fwd, m["pos"], reach, arc, MINE_HIT_RADIUS):
			_mine_blast(m)
			hit = true
	return hit


# ------------------------------------------------------------------ SINGULARITY CORE

## Opens a pull-and-pop micro black hole (max 3 at once; false when full).
func spawn_singularity(pos: Vector3) -> bool:
	if _holes.size() >= IM.SING_MAX_ACTIVE:
		return false
	var core := _dot(NeonPalette.VIOLET, 0.14, pos)
	var ring_nodes: Array = []
	for i in 8:
		ring_nodes.append(_dot(NeonPalette.CREAM if i % 2 == 0 else NeonPalette.VIOLET, 0.05, pos))
	_holes.append({"node": core, "ring": ring_nodes, "pos": pos, "t": 0.0})
	return true


func _update_holes(delta: float) -> void:
	for h in _holes.duplicate():
		h["t"] = float(h["t"]) + delta
		var p: Vector3 = h["pos"]
		var f := float(h["t"]) / IM.SING_TIME
		var ring_nodes: Array = h["ring"]
		for i in ring_nodes.size():
			var a := TAU * i / ring_nodes.size() + float(h["t"]) * 9.0
			var r := lerpf(2.4, 0.4, minf(f, 1.0))
			(ring_nodes[i] as Sprite3D).global_position = p + Vector3(cos(a) * r, 0.0, sin(a) * r)
		(h["node"] as Sprite3D).scale = Vector3.ONE * (0.6 + f * 0.8)
		for e in _world.enemies.enemies:
			var m := e as Node3D
			if not is_instance_valid(m):
				continue
			var to := p - m.global_position
			to.y = 0.0
			var d := to.length()
			if d > IM.SING_RADIUS or d < 0.6:
				continue
			var np := m.global_position + to / d * minf(7.0 * delta, d - 0.5)
			if _world.enemies.is_open_pos(np):
				m.global_position = np
		if float(h["t"]) >= IM.SING_TIME:
			_pop(h)


func _pop(h: Dictionary) -> void:
	var p: Vector3 = h["pos"]
	(h["node"] as Node).queue_free()
	for n in h["ring"]:
		(n as Node).queue_free()
	_holes.erase(h)
	ring(p, NeonPalette.VIOLET, IM.SING_POP_RADIUS)
	_world.flash(0.7)
	for e in _world.enemies.enemies.duplicate():
		if is_instance_valid(e):
			var c := _center(e)
			if Vector2(c.x - p.x, c.z - p.z).length() <= IM.SING_POP_RADIUS:
				_world.apply_damage(e, IM.SING_POP_DAMAGE, p, 0)
	var b: Node3D = _world.boss
	if b != null and is_instance_valid(b) and b.is_alive():
		if Vector2(b.global_position.x - p.x, b.global_position.z - p.z).length() <= IM.SING_POP_RADIUS + BossScript.RADIUS:
			_world.apply_damage(b, IM.SING_POP_DAMAGE, p, 0)


# ------------------------------------------------------------------ frame

func _physics_process(delta: float) -> void:
	if not active:
		return
	_t += delta
	_arc_cd = maxf(_arc_cd - delta, 0.0)
	_volt_cd = maxf(_volt_cd - delta, 0.0)
	_update_coins(delta)
	_update_mines(delta)
	_update_holes(delta)
	for f in _fx.duplicate():
		f["life"] = float(f["life"]) - delta
		var spr: Sprite3D = f["node"]
		if float(f["life"]) <= 0.0:
			spr.queue_free()
			_fx.erase(f)
		else:
			spr.global_position += (f["vel"] as Vector3) * delta
			spr.scale = Vector3.ONE * clampf(float(f["life"]) / float(f["max"]) * 1.4, 0.2, 1.2)
