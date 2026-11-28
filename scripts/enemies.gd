extends Node3D
## Roster-driven enemy spawner. Each floor's roster (scripts/world/mobgen.gd roster_for_dir) is
## spawned in order, staggered, >= 12 m from the player. Every enemy is a light CharacterBody3D
## with a per-family pixel critter (scripts/world/critter_art.gd) and a behavior
## (scripts/enemy_behaviors.gd). Kills feed the combo through `killed`.
## Only roster enemies count toward the floor's kill quota; hoarder split children and swarm
## group members are extras.

const NeonPalette := preload("res://scripts/palette.gd")
const MobGen := preload("res://scripts/world/mobgen.gd")
const B := preload("res://scripts/world/behavior_math.gd")
const Art := preload("res://scripts/world/critter_art.gd")
const Behaviors := preload("res://scripts/enemy_behaviors.gd")

signal killed(pos: Vector3, color: Color, points: int, family: String)

const MAX_ALIVE := 7
const SPAWN_EVERY := 3.0
const MIN_SPAWN_DIST := 12.0
const PIXEL := 0.11
const RING_SPEED := 5.0
const RING_MAX := 7.0
const RING_BAND := 0.45
const SWARM_GROUP := 3


## One enemy. Plain fields instead of metadata keep the behaviors readable.
class Mob extends CharacterBody3D:
	var family := "glitch"
	var hp := 3
	var max_hp := 3
	var speed := 3.6
	var damage := 12
	var points := 25
	var color := Color.WHITE
	var scale_f := 1.0
	var quota := true
	var group := 0 ## swarm group id (0 = none); a group is ONE quota kill when its last member dies
	var shielded := false
	var flash := 0.0
	var phase := 0.0
	var timer := 0.0 ## the family's main action timer (shot, blink, pulse, shield, lunge)
	var lunge := 0.0 ## elite: seconds of lunge left
	var lunge_dir := Vector3.ZERO
	var knock := Vector3.ZERO
	var los := false
	var los_timer := 0.0
	var side := 1.0
	var base_y := 0.6 ## sprite center height
	var radius := 0.65 ## hitscan radius
	var sprite: Sprite3D
	var outline: Sprite3D
	var pips: Sprite3D

	func center() -> Vector3:
		return global_position + Vector3(0, base_y, 0)


var _player: Node3D
var _cells: Array[Vector2i] = []
var _open := {}
var _cell := 3.0
var _rng := RandomNumberGenerator.new()
var _spawn_timer := 1.0
var _roster: Array = []
var enemies: Array[CharacterBody3D] = []
var active := true
## DEFRAG slows enemies (1.0 = normal); FORK's decoy draws their attention for decoy_t seconds.
var time_scale := 1.0
var decoy_pos := Vector3.ZERO
var decoy_t := 0.0
## Enemy bolt pool (scripts/projectiles.gd), owned by game_world. Scriptlings need it to shoot.
var projectiles: Node3D
## -1 = endless (respawn forever, sandbox behavior). >= 0 = spawn exactly this many
## for the floor, staggered (at most MAX_ALIVE alive at once).
var total := -1
var spawned := 0
var kills := 0
var _quota_kills := 0
var _next_group := 0
var _rings: Array[Dictionary] = []
var _puffs: Array[Dictionary] = []
var _t := 0.0


func setup(player: Node3D, open_cells: Array[Vector2i], cell_size: float, spawn_total := -1, rng_seed := 4242, roster: Array = []) -> void:
	_player = player
	_cells = open_cells
	_cell = cell_size
	total = spawn_total
	_roster = roster
	_rng.seed = rng_seed
	for c in open_cells:
		_open[c] = true
	for i in 4:
		if not _can_spawn():
			break
		_spawn()


## Kills that count toward the 70% exit quota (roster enemies only).
func quota_kills() -> int:
	return _quota_kills


func _can_spawn() -> bool:
	if _cells.is_empty():
		return false
	return total < 0 or spawned < total


## True once every enemy of a finite floor has been spawned and killed.
func all_cleared() -> bool:
	return total >= 0 and spawned >= total and enemies.is_empty()


func player() -> Node3D:
	return _player


func player_center() -> Vector3:
	return _player.global_position + Vector3(0, 1.0, 0)


## What enemies chase and shoot at: the FORK decoy while it lasts, else the player.
func target_pos() -> Vector3:
	return decoy_pos if decoy_t > 0.0 else _player.global_position


func target_center() -> Vector3:
	return decoy_pos + Vector3(0, 1.0, 0) if decoy_t > 0.0 else player_center()


func _process(delta: float) -> void:
	_update_puffs(delta)
	if not active:
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = SPAWN_EVERY
		if _quota_alive() < MAX_ALIVE and _can_spawn():
			_spawn()


## Living quota enemies, a swarm group counting once (extras and split children excluded).
func _quota_alive() -> int:
	var members: Array = []
	for e in enemies:
		members.append([(e as Mob).quota, (e as Mob).group])
	return B.quota_alive_count(members)


func _physics_process(delta: float) -> void:
	if not active or _player == null:
		return
	decoy_t = maxf(decoy_t - delta, 0.0)
	delta *= time_scale
	_t += delta
	for e in enemies.duplicate():
		var m := e as Mob
		if not is_instance_valid(m) or m.hp <= 0:
			continue
		m.los_timer -= delta
		if m.los_timer <= 0.0:
			m.los_timer = 0.2
			m.los = has_los(m.center(), target_center())
		Behaviors.update(self, m, delta, _t)
		m.velocity = (m.velocity + m.knock) * time_scale
		m.knock = m.knock.move_toward(Vector3.ZERO, delta * 30.0)
		m.velocity.y = 0.0
		m.move_and_slide()
		_animate(m, delta)
		var to: Vector3 = _player.global_position - m.global_position
		to.y = 0.0
		if m.damage > 0 and to.length() < 1.0 + 0.3 * m.scale_f:
			_player.take_damage(m.damage)
	_update_rings(delta)


func _animate(m: Mob, delta: float) -> void:
	m.sprite.position.y = m.base_y + absf(sin(_t * 8.0 + m.phase)) * 0.15 * m.scale_f
	if m.flash > 0.0:
		m.flash -= delta
		m.sprite.modulate = Color(3, 3, 3) if m.flash > 0.04 else Color.WHITE
	else:
		m.sprite.modulate = Color.WHITE


## Physics ray against the level (layer 1), ignoring the player.
func has_los(from: Vector3, to: Vector3) -> bool:
	var ex: Array[RID] = []
	if _player is CollisionObject3D:
		ex.append((_player as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, ex)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func is_open_pos(p: Vector3) -> bool:
	return _open.has(Vector2i(floori(p.x / _cell), floori(p.z / _cell)))


func randf_side() -> float:
	return -1.0 if _rng.randf() < 0.5 else 1.0


## The enemy a ray hits first within max_dist (null if none), plus its distance in `out_t[0]`.
func pick(origin: Vector3, dir: Vector3, max_dist: float, out_t: Array = []) -> CharacterBody3D:
	var best: Mob = null
	var best_t := max_dist
	for e in enemies:
		var m := e as Mob
		var center := m.center()
		var t := (center - origin).dot(dir)
		if t < 0.0 or t > best_t:
			continue
		var miss := (origin + dir * t).distance_to(center)
		if miss < m.radius:
			best = m
			best_t = t
	if best != null:
		out_t.assign([best_t])
	return best


## The single damage entry point (guns, melee, later weapons). A scribe shield eats one hit.
func apply_damage(enemy: Node, amount: int, source_pos: Vector3) -> void:
	var m := enemy as Mob
	if m == null or not is_instance_valid(m) or m.hp <= 0 or amount <= 0:
		return
	var push := m.global_position - source_pos
	push.y = 0.0
	push = push.normalized() if push.length() > 0.001 else Vector3.ZERO
	if m.shielded:
		set_shield(m, false)
		puff(m.center(), NeonPalette.CYAN)
		m.knock = push * 2.0
		return
	m.hp -= amount
	m.flash = 0.08
	m.knock = push * (6.0 / m.scale_f)
	_update_pips(m)
	if m.hp <= 0:
		_kill(m, push)


func _kill(m: Mob, push: Vector3) -> void:
	var pos := m.center()
	enemies.erase(m)
	kills += 1
	var members: Array = []
	for e in enemies:
		members.append([(e as Mob).quota, (e as Mob).group])
	if B.kill_counts_for_quota(m.quota, m.group, members):
		_quota_kills += 1
	if m.family == "hoarder":
		for spec in B.split_children(m.global_position, push if push != Vector3.ZERO else Vector3(0, 0, 1)):
			var p: Vector3 = spec["pos"]
			if not is_open_pos(p):
				p = m.global_position
			_make_mob(spec, p, false)
		puff(pos, m.color)
	m.queue_free()
	killed.emit(pos, m.color, m.points, m.family)


func clear_all() -> void:
	for e in enemies:
		e.queue_free()
	enemies.clear()
	for r in _rings:
		(r["node"] as Node).queue_free()
	_rings.clear()


func set_shield(m: Mob, on: bool) -> void:
	m.shielded = on
	m.outline.visible = on


func _spawn() -> void:
	var pos := Vector3.ZERO
	for attempt in 20:
		var c: Vector2i = _cells[_rng.randi_range(0, _cells.size() - 1)]
		pos = Vector3((c.x + 0.5) * _cell, 0.05, (c.y + 0.5) * _cell)
		if _player == null or pos.distance_to(_player.global_position) > MIN_SPAWN_DIST:
			break
	var spec: Dictionary = _roster[spawned] if spawned < _roster.size() else _default_spec()
	spawned += 1
	if spec["family"] == "swarm":
		var offs := B.group_offsets(SWARM_GROUP, 0.8)
		_next_group += 1
		for i in offs.size():
			_make_mob(spec, pos + offs[i], true).group = _next_group
	else:
		_make_mob(spec, pos, true)


## Boss summons: an extra (non-quota) enemy from a roster spec at pos.
func spawn_minion(spec: Dictionary, pos: Vector3) -> Node:
	return _make_mob(spec, pos, false)


func _default_spec() -> Dictionary:
	var f: Dictionary = MobGen.FAMILIES["glitch"]
	return {"family": "glitch", "hp": f["hp"], "speed": f["speed"], "damage": f["damage"],
		"points": f["points"], "color": f["color"], "scale": 1.0, "variant": "normal",
		"sprite_seed": int(_rng.randi())}


func _make_mob(spec: Dictionary, pos: Vector3, quota: bool) -> Mob:
	var fam: String = spec.get("family", "glitch")
	var base: Dictionary = MobGen.FAMILIES.get(fam, MobGen.FAMILIES["glitch"])
	var m := Mob.new()
	m.family = fam
	m.max_hp = int(spec.get("hp", base["hp"]))
	m.hp = m.max_hp
	m.speed = float(spec.get("speed", base["speed"]))
	m.damage = int(spec.get("damage", base["damage"]))
	m.points = int(spec.get("points", base["points"]))
	m.color = spec.get("color", base["color"])
	m.scale_f = float(spec.get("scale", 1.0))
	m.quota = quota
	m.phase = _rng.randf() * TAU
	m.side = randf_side()
	m.timer = _rng.randf_range(0.6, 1.6) # stagger first actions
	var px := PIXEL * m.scale_f * (0.8 if fam == "swarm" else 1.0)
	var tint := m.color.darkened(0.2) if spec.get("variant", "") == "dormant" else m.color
	var img := Art.critter_image(fam, tint, int(spec.get("sprite_seed", _rng.randi())))
	var h := img.get_height() * px
	m.base_y = h * 0.5 + 0.1
	m.radius = maxf(0.35, img.get_width() * px * 0.55)

	var shape := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = clampf(m.radius * 0.7, 0.25, 0.6)
	shape.shape = sph
	shape.position.y = sph.radius + 0.05
	m.add_child(shape)
	m.collision_layer = 2 # don't block the player or each other
	m.collision_mask = 1

	m.sprite = _sprite(ImageTexture.create_from_image(img), px)
	m.sprite.position.y = m.base_y
	m.add_child(m.sprite)
	m.outline = _sprite(ImageTexture.create_from_image(Art.outline_image(img, NeonPalette.CYAN)), px)
	m.outline.visible = false
	m.sprite.add_child(m.outline)
	m.pips = _sprite(null, 0.045)
	m.pips.position.y = m.base_y + h * 0.5 + 0.25
	m.pips.visible = false
	m.add_child(m.pips)

	add_child(m)
	m.global_position = pos
	enemies.append(m)
	return m


func _update_pips(m: Mob) -> void:
	if m.hp >= m.max_hp or m.hp <= 0:
		m.pips.visible = false
		return
	var n := B.pip_count(m.max_hp)
	m.pips.texture = ImageTexture.create_from_image(Art.pip_image(B.pip_fill(m.hp, m.max_hp, n), n, m.color))
	m.pips.visible = true


static func _sprite(tex: Texture2D, px: float) -> Sprite3D:
	var spr := Sprite3D.new()
	spr.texture = tex
	spr.pixel_size = px
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.shaded = false
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	return spr


# ---------------------------------------------------------------- effects

## Enemy bolt toward a point (scriptlings). Needs `projectiles`.
func fire_bolt(m: Mob, target: Vector3, speed: float) -> void:
	if projectiles == null:
		return
	var origin := m.center()
	projectiles.fire(origin, (target - origin).normalized(), speed, m.damage, m.color)


## Echo pulse: a flat expanding ring on the floor. Jump over it (feet above 0.8 m) to dodge.
func emit_ring(m: Mob, start_radius := 0.6) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.rings = 24
	tm.ring_segments = 3
	mi.mesh = tm
	mi.material_override = _toon(m.color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var c := m.global_position
	mi.global_position = Vector3(c.x, 0.15, c.z)
	var ring := {"node": mi, "mesh": tm, "center": c, "r": start_radius, "damage": m.damage, "hit": false}
	_set_ring_radius(ring)
	_rings.append(ring)


func _set_ring_radius(ring: Dictionary) -> void:
	var tm: TorusMesh = ring["mesh"]
	var r: float = ring["r"]
	tm.inner_radius = maxf(0.05, r - 0.14)
	tm.outer_radius = r + 0.14


func _update_rings(delta: float) -> void:
	for ring in _rings.duplicate():
		ring["r"] = float(ring["r"]) + RING_SPEED * delta
		if float(ring["r"]) > RING_MAX:
			(ring["node"] as Node).queue_free()
			_rings.erase(ring)
			continue
		_set_ring_radius(ring)
		if not ring["hit"]:
			var c: Vector3 = ring["center"]
			var p := _player.global_position
			var d := Vector2(p.x - c.x, p.z - c.z).length()
			if B.ring_hits(d, p.y, ring["r"], RING_BAND):
				ring["hit"] = true
				_player.take_damage(int(ring["damage"]))


func ring_count() -> int:
	return _rings.size()


## A tiny pixel puff that shrinks away (glint blinks, shield pops, hoarder splits).
func puff(pos: Vector3, color: Color) -> void:
	var spr := NeonPalette.pixel_sprite(color, 0.08, "orb")
	add_child(spr)
	spr.global_position = pos
	_puffs.append({"node": spr, "life": 0.35})


func _update_puffs(delta: float) -> void:
	for p in _puffs.duplicate():
		p["life"] = float(p["life"]) - delta
		var spr: Sprite3D = p["node"]
		if float(p["life"]) <= 0.0:
			spr.queue_free()
			_puffs.erase(p)
		else:
			var s := 0.4 + float(p["life"]) / 0.35 * 0.9
			spr.scale = Vector3(s, s, s)


static func _toon(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.roughness = 1.0
	mat.metallic = 0.0
	return mat


# ---------------------------------------------------------------- debug

## Screenshot helper: one of each family in a fan in front of `origin` looking along `forward`,
## with the visible extras on (scribe shields, a damaged hoarder, a bolt, an echo ring).
func debug_spawn_families(origin: Vector3, forward: Vector3) -> Array:
	clear_all()
	var f := Vector3(forward.x, 0, forward.z).normalized()
	var r := Vector3(-f.z, 0, f.x)
	# An arc around the viewer (radius 4.6 m, +-56 deg) fits a 3-cell-wide room without overlaps.
	var order := ["glitch", "glint", "scriptling", "scribe", "swarm", "echo", "hoarder", "elite"]
	var out := []
	for i in order.size():
		var fam: String = order[i]
		var base: Dictionary = MobGen.FAMILIES[fam]
		var spec := {"family": fam, "hp": base["hp"], "speed": base["speed"], "damage": base["damage"],
			"points": base["points"], "color": base["color"], "scale": 1.0,
			"variant": "normal", "sprite_seed": hash([fam, 7])}
		var a := deg_to_rad(lerpf(-56.0, 56.0, float(i) / (order.size() - 1)))
		var p := origin + f * (cos(a) * 4.6) + r * (sin(a) * 4.6)
		p.y = 0.05
		out.append(_make_mob(spec, p, false))
	# The hoarder took hits (health pips); the scribe shields its neighbours.
	apply_damage(out[6], 3, origin)
	Behaviors.shield_allies(self, out[3])
	if projectiles:
		var sc: Mob = out[2]
		var from := sc.center()
		var dir := (origin + Vector3(0, 1.0, 0) - from).normalized()
		projectiles.fire(from + dir * 1.4, dir, 9.0, sc.damage, sc.color)
	emit_ring(out[5], 1.6)
	return out
