extends Node3D
## Enemy projectile pool: up to 128 pixel-sprite bolts moved in _physics_process.
## Walls stop them (physics ray along each step against layer 1); a bolt that passes within
## 0.6 m of the player's center calls player.take_damage(damage). Owned by game_world.

const NeonPalette := preload("res://scripts/palette.gd")
const B := preload("res://scripts/world/behavior_math.gd")
const AMath := preload("res://scripts/world/ability_math.gd")
const IM := preload("res://scripts/world/item_math.gd")

const MAX_BOLTS := 128
const HIT_RADIUS := 0.6
const LIFETIME := 4.0

var active := true
## DEFRAG slows bolts (1.0 = normal). READ-ONLY holds bolts in place for a while (see freeze_in_radius).
var time_scale := 1.0
## PARRY RESONATOR: a Callable(pos: Vector3) -> bool set by game_world. Called each frame for a reflected
## bolt; returns true when it struck something (the bolt is spent and the blast happens there).
var reflect_hit_fn: Callable
## STASIS PRISM fields: {pos, radius, t}. Bolts inside move at 20% speed.
var fields: Array[Dictionary] = []
var _player: Node3D
var _bolts: Array[Dictionary] = [] # {spr, pos, vel, damage, life, live}
var _textures := {}


func setup(player: Node3D) -> void:
	_player = player


func player_center() -> Vector3:
	return _player.global_position + Vector3(0, 1.0, 0)


## Fires a bolt. Returns false when the pool is full.
func fire(origin: Vector3, dir: Vector3, speed: float, damage: int, color: Color) -> bool:
	var b := _free_bolt()
	if b.is_empty():
		return false
	var spr: Sprite3D = b["spr"]
	spr.texture = _texture(color)
	spr.global_position = origin
	spr.visible = true
	b["pos"] = origin
	b["vel"] = dir.normalized() * speed
	b["damage"] = damage
	b["life"] = LIFETIME
	b["hold"] = 0.0
	b["refl"] = false
	b["live"] = true
	Audio.sfx("enemy_shoot")
	return true


func live_count() -> int:
	var n := 0
	for b in _bolts:
		if b["live"]:
			n += 1
	return n


## READ-ONLY: every live bolt within `radius` of `center` stops dead for `secs` seconds. Returns how many.
func freeze_in_radius(center: Vector3, radius: float, secs: float) -> int:
	var n := 0
	for b in _bolts:
		if b["live"] and (b["pos"] as Vector3).distance_to(center) <= radius:
			b["hold"] = secs
			n += 1
	return n


func clear_all() -> void:
	for b in _bolts:
		_kill(b)
	fields.clear()


## STASIS PRISM: slows bolts inside a field for `secs`. At most `max_fields` at once (the oldest goes first).
func add_field(pos: Vector3, radius: float, secs: float, max_fields := 2) -> void:
	while fields.size() >= max_fields:
		fields.pop_front()
	fields.append({"pos": pos, "radius": radius, "t": secs})


func clear_fields() -> void:
	fields.clear()


## PARRY RESONATOR: every enemy bolt inside the melee arc is thrown back at 3x speed toward `aim`
## (a point, usually the nearest enemy; or straight back when `aim` is the zero vector). Returns how many.
func reflect_in_arc(origin: Vector3, forward: Vector3, reach: float, arc_deg: float, aim: Vector3) -> int:
	var n := 0
	for b in _bolts:
		if not b["live"] or b["refl"]:
			continue
		var p: Vector3 = b["pos"]
		if not arc_ok(origin, forward, p, reach, arc_deg):
			continue
		var speed := (b["vel"] as Vector3).length() * IM.PARRY_SPEED_MULT
		var dir: Vector3 = (aim - p).normalized() if aim != Vector3.ZERO else -(b["vel"] as Vector3).normalized()
		b["vel"] = dir * speed
		b["refl"] = true
		b["life"] = LIFETIME
		b["hold"] = 0.0
		(b["spr"] as Sprite3D).modulate = Color.WHITE
		n += 1
	return n


static func arc_ok(origin: Vector3, forward: Vector3, p: Vector3, reach: float, arc_deg: float) -> bool:
	return AMath.arc_hit(origin, forward, p, reach, arc_deg, 0.6)


func _free_bolt() -> Dictionary:
	for b in _bolts:
		if not b["live"]:
			return b
	if _bolts.size() >= MAX_BOLTS:
		return {}
	var spr := NeonPalette.pixel_sprite(Color.WHITE, 0.04, "orb")
	spr.visible = false
	add_child(spr)
	var b := {"spr": spr, "pos": Vector3.ZERO, "vel": Vector3.ZERO, "damage": 0, "life": 0.0, "hold": 0.0, "live": false, "refl": false}
	_bolts.append(b)
	return b


func _texture(color: Color) -> Texture2D:
	var key := color.to_html()
	if not _textures.has(key):
		var spr := NeonPalette.pixel_sprite(color, 0.04, "orb")
		_textures[key] = spr.texture
		spr.free()
	return _textures[key]


func _kill(b: Dictionary) -> void:
	b["live"] = false
	(b["spr"] as Sprite3D).visible = false


func _physics_process(delta: float) -> void:
	if not active or _player == null:
		return
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = []
	if _player is CollisionObject3D:
		ex.append((_player as CollisionObject3D).get_rid())
	for f in fields.duplicate():
		f["t"] = float(f["t"]) - delta
		if float(f["t"]) <= 0.0:
			fields.erase(f)
	for b in _bolts:
		if not b["live"]:
			continue
		if float(b["hold"]) > 0.0:
			b["hold"] = float(b["hold"]) - delta
			(b["spr"] as Sprite3D).modulate = NeonPalette.CYAN
			continue
		var a: Vector3 = b["pos"]
		var slow := 1.0 if b["refl"] else IM.field_scale(a, fields)
		(b["spr"] as Sprite3D).modulate = NeonPalette.CREAM if b["refl"] else (NeonPalette.CYAN if slow < 1.0 else Color.WHITE)
		var nxt: Vector3 = a + (b["vel"] as Vector3) * delta * time_scale * slow
		var q := PhysicsRayQueryParameters3D.create(a, nxt, 1, ex)
		var hit := space.intersect_ray(q)
		var end := nxt
		if hit:
			end = hit.position
		if b["refl"]:
			# A reflected bolt hurts enemies, never the player.
			if reflect_hit_fn.is_valid() and reflect_hit_fn.call(end):
				_kill(b)
				continue
		elif B.bolt_hits(a, end, player_center(), HIT_RADIUS):
			_player.take_damage(int(b["damage"]))
			_kill(b)
			continue
		b["life"] = float(b["life"]) - delta * time_scale * slow
		if hit or float(b["life"]) <= 0.0:
			_kill(b)
			continue
		b["pos"] = nxt
		(b["spr"] as Sprite3D).global_position = nxt
