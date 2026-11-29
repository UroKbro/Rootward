extends Node3D
## Ability runtime: the three slots (Q / E / R) from Game.loadout.abilities, their cooldowns, and the effects.
##   Q  UNDO         rewind to where you were 3 s ago (position and HP)
##   Q  SYMLINK      grapple to the wall you aim at; a light enemy is pulled to you instead, a heavy one pulls you
##   Q  PHASE BLINK  short forward teleport, leaving a decoy for 2 s (FORK merged into it)
##   E  MAG-MINE     sticky mine; shoot it to blast (scripts/arsenal.gd)
##   E  STASIS PRISM a cube field slows enemy shots 80% for 6 s (READ-ONLY merged into it)
##   E  DEFRAG       enemies and their shots move at 40% speed for 3 s (you do not)
##   E  PULSE        pull nearby enemies in around you
##   R  RAIL-STRIKE  marks the floor; 0.8 s later a cyan pillar hits hard, shock tiles linger 3 s
##   R  OVERCLOCK STIM heal the damage of the last 5 s, infinite dash, +50% fire rate for 6 s
## Also owns the STATIC charm's damaging dash trail. Pure math: scripts/world/ability_math.gd.

const NeonPalette := preload("res://scripts/palette.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const IM := preload("res://scripts/world/item_math.gd")
const BossScript := preload("res://scripts/boss.gd")

signal used(slot: int, id: String)
signal failed(text: String)

const SYMLINK_REACH := 18.0
const SYMLINK_TIME := 0.18
const PULSE_RADIUS := 9.0
const PULSE_TIME := 0.4
const PULSE_SPEED := 16.0
const BLINK_DECOY_TIME := 2.0
const PRISM_RADIUS := 3.0
const PRISM_TIME := 6.0
const PRISM_REACH := 4.0
const MAX_PRISMS := 2
const MAX_STRIKES := 2
const PILLAR_LIFE := 0.35
const DEFRAG_TIME := 3.0
const DEFRAG_SCALE := 0.4
const TRAIL_LIFE := 1.5
const TRAIL_RADIUS := 1.3
const TRAIL_TICK := 0.25

var active := true

var _world: Node
var _player: CharacterBody3D
var _cd: Array[float] = [0.0, 0.0, 0.0]
var _on: Array[float] = [0.0, 0.0, 0.0] ## seconds an ability's effect has left (HUD highlight)
var _clock := 0.0
var _rewind: Array = []
var _link := {}
var _mob_link := {}
var _stim_t := 0.0
var _prisms: Array[Dictionary] = []
var _strikes: Array[Dictionary] = []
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


## True when the loadout has an ability in this slot (0-based; the HUD shows the R slot only for 2).
func has_ability(slot: int) -> bool:
	return slot >= 0 and slot < Game.loadout.abilities.size() and slot_id(slot) != ""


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
func debug_set_cooldowns(a: float, b: float, c := 0.0) -> void:
	_cd[0] = cooldown_total(0) * a
	_cd[1] = cooldown_total(1) * b
	_cd[2] = cooldown_total(2) * c


func debug_clear() -> void:
	_cd = [0.0, 0.0, 0.0]
	_on = [0.0, 0.0, 0.0]


## OVERCLOCK STIM is running (infinite dash, +50% fire rate).
func stim_active() -> bool:
	return _stim_t > 0.0


func strike_count() -> int:
	return _strikes.size()


func prism_count() -> int:
	return _prisms.size()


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
			var r: Dictionary = _world.ray_cast(origin, dir, SYMLINK_REACH)
			var tgt: Object = r["target"]
			if tgt != null and tgt != _world.boss:
				var mob := tgt as Node3D
				if AM.symlink_is_light(int(mob.get("hp")), float(mob.get("scale_f"))):
					var fl := dir
					fl.y = 0.0
					var land := pos + fl.normalized() * 2.0
					_mob_link = {"mob": mob, "from": mob.global_position, "to": Vector3(land.x, mob.global_position.y, land.z), "t": 0.0}
					_ring(mob.global_position, Defs.DEFS[id]["color"])
					return true
			if tgt != null:
				var hp: Vector3 = (tgt as Node3D).global_position
				var fd := Vector3(dir.x, 0.0, dir.z).normalized()
				var stop := hp - fd * (float(tgt.get("radius") if tgt != _world.boss else BossScript.RADIUS) + 1.4)
				stop.y = pos.y
				var tr := 0
				while not _world.enemies.is_open_pos(stop) and tr < 6:
					stop -= fd * 0.5
					tr += 1
				if not _world.enemies.is_open_pos(stop) or pos.distance_to(stop) < 1.5:
					failed.emit("NO ROOM TO LAND")
					return false
				_link = {"from": pos, "to": stop, "t": 0.0}
				_ring(pos, Defs.DEFS[id]["color"])
				return true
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
		"blink":
			var fwd := -_player.global_transform.basis.z
			fwd.y = 0.0
			fwd = fwd.normalized()
			var eye := pos + Vector3(0, 1.0, 0)
			var dist := AM.blink_distance(_world.wall_dist(eye, fwd, AM.BLINK_DIST + AM.BLINK_MARGIN))
			var dest := pos + fwd * dist
			var tr2 := 0
			while dist > 0.0 and not _world.enemies.is_open_pos(dest) and tr2 < 8:
				dist -= 0.5
				dest = pos + fwd * dist
				tr2 += 1
			if dist < 1.5 or not _world.enemies.is_open_pos(dest):
				failed.emit("NO ROOM TO BLINK")
				return false
			_world.enemies.decoy_pos = Vector3(pos.x, 0.0, pos.z)
			_world.enemies.decoy_t = BLINK_DECOY_TIME
			_on[slot] = BLINK_DECOY_TIME
			_make_decoy(pos)
			_ring(pos, Defs.DEFS[id]["color"])
			_player.global_position = dest
			_player.velocity = Vector3.ZERO
			_ring(dest, Defs.DEFS[id]["color"])
			_world.flash(0.5)
		"mine":
			var mcam: Camera3D = _player.camera
			var mo := mcam.global_position
			var md := -mcam.global_transform.basis.z
			var mr: Dictionary = _world.ray_cast(mo, md, 20.0)
			var at: Vector3 = mr["end"] - md * 0.2
			at.y = maxf(at.y, 0.4)
			var host: Object = mr["target"]
			if host == _world.boss:
				host = null
			_world.arsenal.add_mine(at, host)
			_ring(at, Defs.DEFS[id]["color"])
		"prism":
			var pd := -_player.global_transform.basis.z
			pd.y = 0.0
			var cube := pos + pd.normalized() * PRISM_REACH
			if not _world.enemies.is_open_pos(cube):
				cube = pos
			_add_prism(Vector3(cube.x, 1.0, cube.z))
			_on[slot] = PRISM_TIME
			_ring(cube, Defs.DEFS[id]["color"])
		"rail":
			if not _start_strike():
				failed.emit("AIM AT THE FLOOR")
				return false
			_on[slot] = AM.RAIL_DELAY + PILLAR_LIFE
		"stim":
			var rec := IM.recent_damage(_player.damage_log, _player.clock())
			_player.heal(float(rec["hp"]))
			_player.shield = minf(float(_player.max_shield), _player.shield + float(rec["shield"]))
			_player.damage_log.clear()
			_stim_t = AM.STIM_TIME
			_on[slot] = AM.STIM_TIME
			_ring(pos, Defs.DEFS[id]["color"])
			_world.flash(1.0)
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
	for i in 3:
		var was_cd: float = _cd[i]
		_cd[i] = AM.cooldown_tick(_cd[i], delta)
		if was_cd > 0.0 and _cd[i] <= 0.0:
			Audio.sfx("ability_ready")
		_on[i] = maxf(_on[i] - delta, 0.0)
	if _player.health > 0.0:
		AM.rewind_push(_rewind, _clock, _player.global_position, _player.health)
	_stim_t = maxf(_stim_t - delta, 0.0)
	_update_link(delta)
	_update_mob_link(delta)
	_update_pull(delta)
	_update_prisms(delta)
	_update_strikes(delta)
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


func _update_mob_link(delta: float) -> void:
	if _mob_link.is_empty():
		return
	var m = _mob_link["mob"]
	if not is_instance_valid(m):
		_mob_link = {}
		return
	_mob_link["t"] = float(_mob_link["t"]) + delta
	var f := clampf(float(_mob_link["t"]) / SYMLINK_TIME, 0.0, 1.0)
	var np: Vector3 = (_mob_link["from"] as Vector3).lerp(_mob_link["to"], f)
	if _world.enemies.is_open_pos(np):
		(m as Node3D).global_position = np
	m.set("knock", Vector3.ZERO)
	if f >= 1.0:
		_mob_link = {}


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
	_decoy = NeonPalette.pixel_sprite(Defs.DEFS["blink"]["color"], 0.16, "orb")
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
	_world.projectiles.clear_fields()
	_stim_t = 0.0
	for p in _prisms:
		(p["node"] as Node).queue_free()
	_prisms.clear()
	for st in _strikes:
		_free_strike(st)
	_strikes.clear()


# ---- STASIS PRISM: a cube field that slows enemy shots

func _add_prism(at: Vector3) -> void:
	while _prisms.size() >= MAX_PRISMS:
		var old: Dictionary = _prisms.pop_front()
		(old["node"] as Node).queue_free()
	_world.projectiles.add_field(at, PRISM_RADIUS, PRISM_TIME, MAX_PRISMS)
	var cube := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * PRISM_RADIUS * 1.6
	cube.mesh = box
	cube.material_override = _flat(Color(NeonPalette.CYAN, 0.28))
	add_child(cube)
	cube.global_position = at
	var edge := MeshInstance3D.new()
	var inner := BoxMesh.new()
	inner.size = Vector3.ONE * 0.5
	edge.mesh = inner
	edge.material_override = _flat(Color(NeonPalette.CREAM, 0.9))
	cube.add_child(edge)
	_prisms.append({"node": cube, "t": PRISM_TIME})


func _update_prisms(delta: float) -> void:
	for p in _prisms.duplicate():
		p["t"] = float(p["t"]) - delta
		var cube: MeshInstance3D = p["node"]
		cube.rotation.y += delta * 0.8
		cube.visible = float(p["t"]) > 1.0 or fmod(_clock * 8.0, 1.0) > 0.4
		if float(p["t"]) <= 0.0:
			cube.queue_free()
			_prisms.erase(p)


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if c.a < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ---- ORBITAL RAIL-STRIKE: mark, 0.8 s, pillar, shock tiles

func _start_strike() -> bool:
	var cam: Camera3D = _player.camera
	var origin := cam.global_position
	var dir := -cam.global_transform.basis.z
	var wd: float = _world.wall_dist(origin, dir, AM.RAIL_MAX_REACH)
	var fp = AM.floor_point(origin, dir, wd)
	var at: Vector3
	if fp != null:
		at = fp
	elif wd < AM.RAIL_MAX_REACH - 0.01:
		var hit := origin + dir * (wd - 0.6)
		at = Vector3(hit.x, 0.0, hit.z)
	else:
		return false
	return add_strike(at)


## Marks `at` (on the floor); 0.8 s later the pillar lands. The 3rd strike replaces the oldest.
func add_strike(at: Vector3) -> bool:
	while _strikes.size() >= MAX_STRIKES:
		var old: Dictionary = _strikes.pop_front()
		_free_strike(old)
	var marks: Array = []
	for i in 13:
		var spr := NeonPalette.pixel_sprite(NeonPalette.CYAN, 0.06, "orb")
		add_child(spr)
		marks.append(spr)
	_strikes.append({"pos": at, "t": 0.0, "marks": marks, "pillar": null, "struck": false})
	_place_marks(_strikes[_strikes.size() - 1])
	return true


func _place_marks(st: Dictionary) -> void:
	var at: Vector3 = st["pos"]
	var marks: Array = st["marks"]
	for i in marks.size():
		var spr: Sprite3D = marks[i]
		if i == 0:
			spr.global_position = at + Vector3(0, 0.12, 0)
		else:
			var a := TAU * (i - 1) / float(marks.size() - 1) + _clock * 2.0
			spr.global_position = at + Vector3(cos(a), 0.0, sin(a)) * AM.RAIL_RADIUS + Vector3(0, 0.12, 0)


func _free_strike(st: Dictionary) -> void:
	for m in st["marks"]:
		(m as Node).queue_free()
	if st["pillar"] != null and is_instance_valid(st["pillar"]):
		(st["pillar"] as Node).queue_free()


func _update_strikes(delta: float) -> void:
	for st in _strikes.duplicate():
		st["t"] = float(st["t"]) + delta
		var t := float(st["t"])
		var at: Vector3 = st["pos"]
		var marks: Array = st["marks"]
		if not st["struck"]:
			_place_marks(st)
			for m in marks:
				(m as Sprite3D).modulate = NeonPalette.HOT_PINK if fmod(t * 10.0, 1.0) > 0.5 else Color.WHITE
			if t >= AM.RAIL_DELAY:
				_strike_land(st)
			continue
		var since := t - AM.RAIL_DELAY
		if st["pillar"] != null and is_instance_valid(st["pillar"]) and since > PILLAR_LIFE:
			(st["pillar"] as Node).queue_free()
			st["pillar"] = null
		# Shock tiles: the marks keep flickering on the floor and zap enemies standing in them.
		for i in marks.size():
			(marks[i] as Sprite3D).modulate = NeonPalette.YELLOW if fmod(t * 14.0 + i, 2.0) < 1.0 else NeonPalette.CYAN
		var tick := int(since / AM.RAIL_TILE_TICK)
		if tick > int(st.get("tick", 0)):
			st["tick"] = tick
			_strike_damage(at, 1, 1)
		if since >= AM.RAIL_TILE_TIME:
			_free_strike(st)
			_strikes.erase(st)


func _strike_land(st: Dictionary) -> void:
	st["struck"] = true
	Audio.sfx("rail_strike")
	var at: Vector3 = st["pos"]
	var pillar := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = AM.RAIL_RADIUS * 0.55
	cyl.bottom_radius = AM.RAIL_RADIUS * 0.55
	cyl.height = 10.0
	cyl.radial_segments = 8
	pillar.mesh = cyl
	pillar.material_override = _flat(Color(NeonPalette.CYAN, 0.85))
	add_child(pillar)
	pillar.global_position = at + Vector3(0, 5.0, 0)
	st["pillar"] = pillar
	_ring(at, NeonPalette.CYAN)
	_world.flash(1.0)
	_strike_damage(at, AM.RAIL_DAMAGE, AM.RAIL_BOSS_DAMAGE)


## Everything standing inside the strike circle takes damage (enemies and the boss).
func _strike_damage(at: Vector3, dmg: int, boss_dmg: int) -> void:
	for e in _world.enemies.enemies.duplicate():
		var m := e as Node3D
		if is_instance_valid(m) and AM.in_pillar(at, m.global_position, AM.RAIL_RADIUS, float(m.get("radius")) * 0.5):
			_world.apply_damage(m, dmg, at, 0)
	var b: Node3D = _world.boss
	if b != null and is_instance_valid(b) and b.is_alive() and AM.in_pillar(at, b.global_position, AM.RAIL_RADIUS, BossScript.RADIUS):
		_world.apply_damage(b, boss_dmg, at, 0)
