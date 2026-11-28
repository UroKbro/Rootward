extends Node3D

const NeonPalette := preload("res://scripts/palette.gd")
## "Glitches": the first enemy type. Procedural pixel critters (each one a unique
## mirrored 9x9 sprite) that hunt the player. 3 hits to pop; touching them hurts.
## Kills feed the same combo as shards, so fighting and collecting chain together.

signal killed(pos: Vector3, color: Color)

const MAX_ALIVE := 7
const SPAWN_EVERY := 3.0
const SPEED := 3.6
const HP := 3
const CONTACT_DAMAGE := 12
const MIN_SPAWN_DIST := 12.0

var _player: Node3D
var _cells: Array[Vector2i] = []
var _cell := 3.0
var _rng := RandomNumberGenerator.new()
var _spawn_timer := 1.0
var enemies: Array[CharacterBody3D] = []
var active := true


func setup(player: Node3D, open_cells: Array[Vector2i], cell_size: float) -> void:
	_player = player
	_cells = open_cells
	_cell = cell_size
	_rng.seed = 4242
	for i in 4:
		_spawn()


func _process(delta: float) -> void:
	if not active:
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = SPAWN_EVERY
		if enemies.size() < MAX_ALIVE:
			_spawn()


func _physics_process(delta: float) -> void:
	if not active or _player == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	for e in enemies:
		var to: Vector3 = _player.global_position - e.global_position
		to.y = 0.0
		var dist := to.length()
		var dir := to / maxf(dist, 0.001)
		# Jittery "glitch" movement: mostly chase, with a sideways wobble.
		var side := Vector3(-dir.z, 0, dir.x) * sin(t * 5.0 + e.get_meta("phase")) * 0.6
		e.velocity = (dir + side).normalized() * SPEED * (1.0 if dist > 1.0 else 0.0)
		e.velocity.y = 0.0
		e.move_and_slide()
		var spr: Sprite3D = e.get_meta("sprite")
		spr.position.y = 1.0 + absf(sin(t * 8.0 + e.get_meta("phase"))) * 0.15
		var flash: float = e.get_meta("flash")
		if flash > 0.0:
			e.set_meta("flash", flash - delta)
			spr.modulate = Color(3, 3, 3) if flash > 0.04 else Color.WHITE
		else:
			spr.modulate = Color.WHITE
		if dist < 1.3:
			_player.take_damage(CONTACT_DAMAGE)


## Hitscan from the player's camera. Returns true if an enemy was hit.
func shoot(origin: Vector3, dir: Vector3, max_dist: float) -> bool:
	var best: CharacterBody3D = null
	var best_t := max_dist
	for e in enemies:
		var center: Vector3 = e.global_position + Vector3(0, 1.0, 0)
		var t := (center - origin).dot(dir)
		if t < 0.0 or t > best_t:
			continue
		var miss := (origin + dir * t).distance_to(center)
		if miss < 0.65:
			best = e
			best_t = t
	if best == null:
		return false
	var hp: int = best.get_meta("hp") - 1
	best.set_meta("hp", hp)
	best.set_meta("flash", 0.08)
	best.velocity = dir * 6.0
	if hp <= 0:
		var pos := best.global_position + Vector3(0, 1.0, 0)
		var col: Color = best.get_meta("color")
		enemies.erase(best)
		best.queue_free()
		killed.emit(pos, col)
	return true


func clear_all() -> void:
	for e in enemies:
		e.queue_free()
	enemies.clear()


func _spawn() -> void:
	var pos := Vector3.ZERO
	for attempt in 20:
		var c: Vector2i = _cells[_rng.randi_range(0, _cells.size() - 1)]
		pos = Vector3((c.x + 0.5) * _cell, 0.05, (c.y + 0.5) * _cell)
		if _player == null or pos.distance_to(_player.global_position) > MIN_SPAWN_DIST:
			break
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.45
	shape.shape = sph
	shape.position.y = 0.5
	body.add_child(shape)
	body.collision_layer = 2 # don't block the player or each other
	body.collision_mask = 1
	var col: Color = [NeonPalette.LIME, NeonPalette.CYAN, NeonPalette.ORANGE, NeonPalette.VIOLET][_rng.randi_range(0, 3)]
	var spr := _critter_sprite(col)
	spr.position.y = 1.0
	body.add_child(spr)
	body.set_meta("hp", HP)
	body.set_meta("flash", 0.0)
	body.set_meta("phase", _rng.randf() * TAU)
	body.set_meta("sprite", spr)
	body.set_meta("color", col)
	add_child(body)
	body.global_position = pos
	enemies.append(body)


## A unique, symmetrical pixel critter: random left half mirrored, with eyes.
func _critter_sprite(color: Color) -> Sprite3D:
	var w := 9
	var h := 9
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var dark := color.darkened(0.45)
	for y in h:
		for x in 5:
			var dy := absf(y - 4.0)
			var fill := _rng.randf() < (0.75 - dy * 0.08 - (4 - x) * -0.02)
			if y == 0 or y == h - 1:
				fill = _rng.randf() < 0.35
			if fill:
				var c := color if _rng.randf() < 0.8 else dark
				img.set_pixel(x, y, c)
				img.set_pixel(w - 1 - x, y, c)
	# Eyes: two bright pixels with dark pupils, always present.
	for ex in [2, 6]:
		img.set_pixel(ex, 3, Color.WHITE)
		img.set_pixel(ex, 4, NeonPalette.NIGHT)
	var spr := Sprite3D.new()
	spr.texture = ImageTexture.create_from_image(img)
	spr.pixel_size = 0.11
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.shaded = false
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	return spr
