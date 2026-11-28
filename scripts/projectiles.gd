extends Node3D
## Enemy projectile pool: up to 128 pixel-sprite bolts moved in _physics_process.
## Walls stop them (physics ray along each step against layer 1); a bolt that passes within
## 0.6 m of the player's center calls player.take_damage(damage). Owned by game_world.

const NeonPalette := preload("res://scripts/palette.gd")
const B := preload("res://scripts/world/behavior_math.gd")

const MAX_BOLTS := 128
const HIT_RADIUS := 0.6
const LIFETIME := 4.0

var active := true
## DEFRAG slows bolts (1.0 = normal). READ-ONLY holds bolts in place for a while (see freeze_in_radius).
var time_scale := 1.0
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
	b["live"] = true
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


func _free_bolt() -> Dictionary:
	for b in _bolts:
		if not b["live"]:
			return b
	if _bolts.size() >= MAX_BOLTS:
		return {}
	var spr := NeonPalette.pixel_sprite(Color.WHITE, 0.04, "orb")
	spr.visible = false
	add_child(spr)
	var b := {"spr": spr, "pos": Vector3.ZERO, "vel": Vector3.ZERO, "damage": 0, "life": 0.0, "hold": 0.0, "live": false}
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
	for b in _bolts:
		if not b["live"]:
			continue
		if float(b["hold"]) > 0.0:
			b["hold"] = float(b["hold"]) - delta
			(b["spr"] as Sprite3D).modulate = NeonPalette.CYAN
			continue
		(b["spr"] as Sprite3D).modulate = Color.WHITE
		var a: Vector3 = b["pos"]
		var nxt: Vector3 = a + (b["vel"] as Vector3) * delta * time_scale
		var q := PhysicsRayQueryParameters3D.create(a, nxt, 1, ex)
		var hit := space.intersect_ray(q)
		var end := nxt
		if hit:
			end = hit.position
		if B.bolt_hits(a, end, player_center(), HIT_RADIUS):
			_player.take_damage(int(b["damage"]))
			_kill(b)
			continue
		b["life"] = float(b["life"]) - delta * time_scale
		if hit or float(b["life"]) <= 0.0:
			_kill(b)
			continue
		b["pos"] = nxt
		(b["spr"] as Sprite3D).global_position = nxt
