extends Node3D
## Ability runtime: the two slots (Q / E) from Game.loadout.abilities, their cooldowns, and the effects.
##   UNDO      rewind to where you were 3 s ago (position and HP)
##   SYMLINK   grapple to the wall point you aim at
##   PULSE     pull nearby enemies in around you
##   FORK      drop a decoy that enemies chase for 4 s
##   READ-ONLY freeze enemy shots within 10 m for 4 s
##   DEFRAG    enemies and their shots move at 40% speed for 3 s (you do not)
## Also owns the STATIC charm's damaging dash trail. Pure math: scripts/world/ability_math.gd.

const NeonPalette := preload("res://scripts/palette.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const BossScript := preload("res://scripts/boss.gd")

signal used(slot: int, id: String)
signal failed(text: String)

const SYMLINK_REACH := 18.0
const SYMLINK_TIME := 0.18
const PULSE_RADIUS := 9.0
const PULSE_TIME := 0.4
const PULSE_SPEED := 16.0
const FORK_TIME := 4.0
const FREEZE_RADIUS := 10.0
const FREEZE_TIME := 4.0
const DEFRAG_TIME := 3.0
const DEFRAG_SCALE := 0.4
const TRAIL_LIFE := 1.5
const TRAIL_RADIUS := 1.3
const TRAIL_TICK := 0.25

var active := true

var _world: Node
var _player: CharacterBody3D
var _cd: Array[float] = [0.0, 0.0]
var _on: Array[float] = [0.0, 0.0] ## seconds an ability's effect has left (HUD highlight)
var _clock := 0.0
var _rewind: Array = []
var _link := {}
var _pull_t := 0.0
var _slow_t := 0.0
var _decoy: Sprite3D
var _fx: Array[Dictionary] = []
var _trail_emit := 0.0
var _trail_drop := 0.0
var _trail_tick := 0.0
var _trail: Array[Dictionary] = []


func setup(world: Node, player: CharacterBody3D) -> void:
	_world = world
	_player = player
	player.dashed.connect(_on_dashed)


func slot_id(slot: int) -> String:
	return String(Game.loadout.abilities[slot])


func cooldown_total(slot: int) -> float:
	return Defs.ability_cooldown(slot_id(slot))


## 1.0 just used .. 0.0 ready (HUD cooldown wipe).
func cooldown_ratio(slot: int) -> float:
	return AM.cooldown_ratio(_cd[slot], cooldown_total(slot))


func cooldown_left(slot: int) -> float:
	return _cd[slot]


func is_running(slot: int) -> bool:
	return _on[slot] > 0.0


func use(slot: int) -> bool:
	if not active:
		return false
	var id := slot_id(slot)
	if id == "":
		return false
	var r := AM.try_use(_cd[slot], cooldown_total(slot))
	if not r["used"]:
		return false
	if not _fire(id, slot):
		return false
	_cd[slot] = r["remaining"]
	used.emit(slot, id)
	return true


## Debug/shots: put every ability on cooldown at a given fraction.
func debug_set_cooldowns(a: float, b: float) -> void:
	_cd[0] = cooldown_total(0) * a
	_cd[1] = cooldown_total(1) * b


func debug_clear() -> void:
	_cd = [0.0, 0.0]
	_on = [0.0, 0.0]


func _fire(id: String, slot: int) -> bool:
	var pos := _player.global_position
	match id:
		"undo":
			var s := AM.rewind_target(_rewind, _clock)
			if s.is_empty():
				failed.emit("NOTHING TO UNDO")
				return false
			_player.global_position = s["pos"]
			_player.velocity = Vector3.ZERO
			_player.health = maxf(_player.health, float(s["hp"]))
			_rewind.clear()
			_ring(pos, Defs.DEFS[id]["color"])
			_ring(s["pos"], Defs.DEFS[id]["color"])
			_world.flash(0.8)
		"symlink":
			var cam: Camera3D = _player.camera
			var origin := cam.global_position
			var dir := -cam.global_transform.basis.z
			var d: float = _world.wall_dist(origin, dir, SYMLINK_REACH)
			var target = AM.symlink_point(origin, dir, d, SYMLINK_REACH)
			if target == null:
				failed.emit("NO WALL IN REACH")
				return false
			var p: Vector3 = target
			p.y = clampf(p.y - 1.6, 0.05, 1.5)
			var tries := 0
			while not _world.enemies.is_open_pos(p) and tries < 8:
				p -= dir * Vector3(1, 0, 1) * 0.5
				tries += 1
			if not _world.enemies.is_open_pos(p):
				failed.emit("NO ROOM TO LAND")
				return false
			_link = {"from": pos, "to": p, "t": 0.0}
			_ring(pos, Defs.DEFS[id]["color"])
		"pulse":
			_pull_t = PULSE_TIME
			_on[slot] = PULSE_TIME
			_ring(pos, Defs.DEFS[id]["color"])
			_world.flash(0.6)
		"fork":
			var dir2 := -_player.global_transform.basis.z
			dir2.y = 0.0
			var at := pos + dir2.normalized() * 2.0
			if not _world.enemies.is_open_pos(at):
				at = pos
			_world.enemies.decoy_pos = Vector3(at.x, 0.0, at.z)
			_world.enemies.decoy_t = FORK_TIME
			_on[slot] = FORK_TIME
			_make_decoy(at)
			_ring(at, Defs.DEFS[id]["color"])
		"readonly":
			_world.projectiles.freeze_in_radius(pos + Vector3(0, 1.0, 0), FREEZE_RADIUS, FREEZE_TIME)
			_on[slot] = FREEZE_TIME
			_ring(pos, Defs.DEFS[id]["color"])
			_world.flash(0.6)
		"defrag":
			_slow_t = DEFRAG_TIME
			_on[slot] = DEFRAG_TIME
			_world.enemies.time_scale = DEFRAG_SCALE
			_world.projectiles.time_scale = DEFRAG_SCALE
			_world.flash(0.6)
	return true


# ------------------------------------------------------------------ per-frame

func _physics_process(delta: float) -> void:
	if not active or _player == null:
		return
	_clock += delta
	for i in 2:
		_cd[i] = AM.cooldown_tick(_cd[i], delta)
		_on[i] = maxf(_on[i] - delta, 0.0)
	if _player.health > 0.0:
		AM.rewind_push(_rewind, _clock, _player.global_position, _player.health)
	_update_link(delta)
	_update_pull(delta)
	if _slow_t > 0.0:
		_slow_t -= delta
		if _slow_t <= 0.0:
			_world.enemies.time_scale = 1.0
			_world.projectiles.time_scale = 1.0
	_update_decoy()
	_update_trail(delta)
	_update_fx(delta)


func _update_link(delta: float) -> void:
	if _link.is_empty():
		return
	_link["t"] = float(_link["t"]) + delta
	var f := clampf(float(_link["t"]) / SYMLINK_TIME, 0.0, 1.0)
	_player.global_position = (_link["from"] as Vector3).lerp(_link["to"], f)
	_player.velocity = Vector3.ZERO
	if f >= 1.0:
		_link = {}


func _update_pull(delta: float) -> void:
	if _pull_t <= 0.0:
		return
	_pull_t -= delta
	var c := _player.global_position
	for e in _world.enemies.enemies:
		var m := e as Node3D
		var to := c - m.global_position
		to.y = 0.0
		var d := to.length()
		if d > PULSE_RADIUS or d < 2.0:
			continue
		var np := m.global_position + to / d * minf(PULSE_SPEED * delta, d - 1.8)
		if _world.enemies.is_open_pos(np):
			m.global_position = np


func _make_decoy(at: Vector3) -> void:
	if _decoy != null and is_instance_valid(_decoy):
		_decoy.queue_free()
	_decoy = NeonPalette.pixel_sprite(Defs.DEFS["fork"]["color"], 0.16, "orb")
	add_child(_decoy)
	_decoy.global_position = Vector3(at.x, 1.0, at.z)


func _update_decoy() -> void:
	if _decoy == null or not is_instance_valid(_decoy):
		return
	if _world.enemies.decoy_t <= 0.0:
		_decoy.queue_free()
		_decoy = null
		return
	_decoy.scale = Vector3.ONE * (1.0 + 0.15 * sin(_clock * 12.0))
	_decoy.visible = fmod(_clock * 6.0, 1.0) > 0.15 or _world.enemies.decoy_t > 1.0


# ---- STATIC: a damaging trail behind each dash

func _on_dashed() -> void:
	if Game.loadout.has_static_trail():
		_trail_emit = 0.35


func _update_trail(delta: float) -> void:
	if _trail_emit > 0.0:
		_trail_emit -= delta
		_trail_drop -= delta
		if _trail_drop <= 0.0:
			_trail_drop = 0.06
			var spr := NeonPalette.pixel_sprite(NeonPalette.YELLOW, 0.07, "orb")
			add_child(spr)
			var p := _player.global_position + Vector3(0, 0.5, 0)
			spr.global_position = p
			_trail.append({"node": spr, "pos": p, "life": TRAIL_LIFE})
	if _trail.is_empty():
		return
	for t in _trail.duplicate():
		t["life"] = float(t["life"]) - delta
		var spr: Sprite3D = t["node"]
		if float(t["life"]) <= 0.0:
			spr.queue_free()
			_trail.erase(t)
		else:
			spr.visible = float(t["life"]) > 0.4 or fmod(_clock * 12.0, 1.0) > 0.5
	_trail_tick -= delta
	if _trail_tick <= 0.0 and not _trail.is_empty():
		_trail_tick = TRAIL_TICK
		var pts: Array = []
		for t in _trail:
			pts.append(t["pos"])
		for e in _world.enemies.enemies.duplicate():
			var m := e as Node3D
			if is_instance_valid(m) and AM.trail_hit(pts, m.global_position + Vector3(0, 0.5, 0), TRAIL_RADIUS):
				_world.apply_damage(m, 1, m.global_position)
		var b: Node3D = _world.boss
		if b != null and is_instance_valid(b) and b.is_alive():
			if AM.trail_hit(pts, b.global_position + Vector3(0, 0.5, 0), TRAIL_RADIUS + BossScript.RADIUS):
				_world.apply_damage(b, 1, b.global_position)


# ---- small pixel ring effect

func _ring(at: Vector3, col: Color) -> void:
	var cols := [col, NeonPalette.CREAM, col]
	for i in 16:
		var a := TAU * i / 16.0
		var spr := NeonPalette.pixel_sprite(cols[i % 3], 0.045, "orb")
		add_child(spr)
		spr.global_position = at + Vector3(0, 0.9, 0)
		_fx.append({"node": spr, "vel": Vector3(cos(a), 0.1, sin(a)) * 5.0, "life": 0.35, "max": 0.35})


func _update_fx(delta: float) -> void:
	for f in _fx.duplicate():
		f["life"] = float(f["life"]) - delta
		var spr: Sprite3D = f["node"]
		if float(f["life"]) <= 0.0:
			spr.queue_free()
			_fx.erase(f)
		else:
			spr.global_position += (f["vel"] as Vector3) * delta
			spr.scale = Vector3.ONE * clampf(float(f["life"]) / float(f["max"]) * 1.4, 0.2, 1.2)


func reset_effects() -> void:
	_world.enemies.time_scale = 1.0
	_world.enemies.decoy_t = 0.0
	_world.projectiles.time_scale = 1.0
