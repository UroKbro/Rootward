extends Node3D
## Roster-driven enemy spawner. Each floor's roster (scripts/world/mobgen.gd roster_for_dir) is
## spawned in order, staggered, >= 12 m from the player. Every enemy is a light CharacterBody3D
## with a chunky 3D toon body (scripts/mob_body.gd from the part lists in scripts/world/mob_mesh.gd)
## and a behavior (scripts/enemy_behaviors.gd). Kills feed the combo through `killed` and shatter
## the body into a few falling cubes. A camera-following key light reaches only the mob layer.
## Only roster enemies count toward the floor's kill quota; hoarder split children and swarm
## group members are extras.

const NeonPalette := preload("res://scripts/palette.gd")
const MobGen := preload("res://scripts/world/mobgen.gd")
const B := preload("res://scripts/world/behavior_math.gd")
const MobMesh := preload("res://scripts/world/mob_mesh.gd")
const MobBody := preload("res://scripts/mob_body.gd")
const Pace := preload("res://scripts/world/pace.gd")
const Behaviors := preload("res://scripts/enemy_behaviors.gd")

signal killed(pos: Vector3, color: Color, points: int, family: String)

const MAX_ALIVE := 7
const SPAWN_EVERY := Pace.ENEMY_SPAWN_EVERY
const MIN_SPAWN_DIST := 12.0
const DEBRIS_LIFE := 0.55 ## s: shatter cubes fall, spin and shrink away within this
const DEBRIS_PER_MOB := 5
const DEBRIS_PER_MOB_LOW := 3
const MAX_DEBRIS := 40 ## hard cap: the oldest cubes are freed first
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
	var slow := 1.0 ## movement multiplier (CRYO chill sets it, scripts/elements.gd)
	var flash := 0.0
	var phase := 0.0
	var timer := 0.0 ## the family's main action timer (shot, blink, pulse, shield, lunge)
	var lunge := 0.0 ## elite: seconds of lunge left
	var lunge_dir := Vector3.ZERO
	var knock := Vector3.ZERO
	var los := false
	var los_timer := 0.0
	var side := 1.0
	var base_y := 0.6 ## body center height (the hitscan center)
	var radius := 0.65 ## hitscan radius
	var body: MobBody
	var seed := 0

	func center() -> Vector3:
		return global_position + Vector3(0, base_y, 0)


var _player: Node3D
var _cells: Array[Vector2i] = []
var _open := {}
var _cell := 3.0
var _rng := RandomNumberGenerator.new()
var _spawn_timer := Pace.ENEMY_FIRST_SPAWN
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
var _debris: Array[Dictionary] = []
var _t := 0.0
var _vt := 0.0 ## visual clock: advanced in _process, so animation runs at the display rate, even while inactive
var debug_hold_pose := false ## shots: poses are driven by debug_pose only
var _key: DirectionalLight3D
var debug_freeze_debris := false ## shots: hold the shatter mid-flight for the capture


func _ready() -> void:
	# Key light for the mob layer only: follows the camera so the faces you see are lit (toon
	# two-tone against the lavender ambient), without touching walls, pickups or the boss.
	_key = DirectionalLight3D.new()
	_key.light_color = Color.WHITE
	_key.light_energy = 0.5
	_key.light_cull_mask = MobBody.MOB_LAYER
	_key.shadow_enabled = false
	_key.light_specular = 0.0
	add_child(_key)
	Graphics.changed.connect(_on_graphics_changed)


func _low() -> bool:
	return Graphics.preset == "Low"


func _on_graphics_changed() -> void:
	for e in enemies:
		(e as Mob).body.set_low(_low())


## Light travels forward, right and down from the camera: front, left and top faces lit.
func _aim_key() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var b := cam.global_transform.basis
	var fwd := Vector3(-b.z.x, 0, -b.z.z).normalized()
	var right := Vector3(b.x.x, 0, b.x.z).normalized()
	var d := (fwd * 0.5 + right * 0.7 + Vector3.DOWN * 0.9).normalized()
	_key.global_basis = Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)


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
	if not debug_freeze_debris:
		_update_debris(delta)
	_aim_key()
	_animate_all(delta)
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
			m.los_timer = Pace.ENEMY_LOS_EVERY
			m.los = has_los(m.center(), target_center())
		Behaviors.update(self, m, delta, _t)
		m.velocity = (m.velocity + m.knock) * time_scale * m.slow
		m.knock = m.knock.move_toward(Vector3.ZERO, delta * 30.0)
		m.velocity.y = 0.0
		m.move_and_slide()
		var to: Vector3 = _player.global_position - m.global_position
		to.y = 0.0
		if m.damage > 0 and to.length() < 1.0 + 0.3 * m.scale_f:
			_player.take_damage(m.damage)
	_update_rings(delta)


## Visual-only per-frame pose of every mob, from _process (any refresh rate, runs while inactive).
## Hidden mobs and mobs farther than MobBody.ANIM_RANGE from the camera are skipped.
func _animate_all(delta: float) -> void:
	if debug_hold_pose or enemies.is_empty():
		return
	var dt := delta * time_scale
	_vt += dt
	var cam := get_viewport().get_camera_3d()
	var cpos := cam.global_position if cam != null else Vector3.ZERO
	var far2 := MobBody.ANIM_RANGE * MobBody.ANIM_RANGE
	for e in enemies:
		var m := e as Mob
		if not is_instance_valid(m) or not m.visible:
			continue
		if m.flash > 0.0:
			m.flash -= dt
		var idle := m.flash <= 0.0 and m.body.is_settled()
		if cam != null and idle and m.global_position.distance_squared_to(cpos) > far2:
			continue
		m.body.animate(dt, _vt, m.phase, m.flash > 0.04, _face_yaw(m))


func _animate(m: Mob, delta: float) -> void:
	if m.flash > 0.0:
		m.flash -= delta
	m.body.animate(delta, _t, m.phase, m.flash > 0.04, _face_yaw(m))


## Yaw that points a body's -Z face at what it is chasing.
func _face_yaw(m: Mob) -> float:
	var to := target_pos() - m.global_position if _player != null else Vector3.FORWARD
	if Vector2(to.x, to.z).length() < 0.01:
		return m.body.visual.rotation.y
	return atan2(-to.x, -to.z)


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
## `pierce` (VOID DoT) ignores a mob's shield.
func apply_damage(enemy: Node, amount: int, source_pos: Vector3, pierce := false) -> void:
	var m := enemy as Mob
	if m == null or not is_instance_valid(m) or m.hp <= 0 or amount <= 0:
		return
	var push := m.global_position - source_pos
	push.y = 0.0
	push = push.normalized() if push.length() > 0.001 else Vector3.ZERO
	if m.shielded and not pierce:
		set_shield(m, false)
		puff(m.center(), NeonPalette.CYAN)
		m.knock = push * 2.0
		return
	m.hp -= amount
	if m.hp > 0:
		Audio.sfx("enemy_hit", randf_range(0.9, 1.15))
	m.flash = 0.08
	m.knock = push * (6.0 / m.scale_f)
	m.body.hit()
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
	_shatter(m)
	m.queue_free()
	killed.emit(pos, m.color, m.points, m.family)


func clear_all() -> void:
	debug_freeze_debris = false
	debug_hold_pose = false
	for e in enemies:
		e.queue_free()
	enemies.clear()
	for r in _rings:
		(r["node"] as Node).queue_free()
	_rings.clear()
	for d in _debris:
		(d["node"] as Node).queue_free()
	_debris.clear()


func set_shield(m: Mob, on: bool) -> void:
	m.shielded = on
	m.body.set_shield(on)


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
	m.timer = _rng.randf_range(Pace.ENEMY_FIRST_ACTION.x, Pace.ENEMY_FIRST_ACTION.y) # stagger first actions
	var tint := m.color.darkened(0.2) if spec.get("variant", "") == "dormant" else m.color
	m.seed = int(spec.get("sprite_seed", _rng.randi()))
	var mx := MobMesh.metrics(fam, m.scale_f)
	m.base_y = mx["base_y"]
	m.radius = mx["radius"]

	var shape := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = clampf(m.radius * 0.7, 0.25, 0.6)
	shape.shape = sph
	shape.position.y = sph.radius + 0.05
	m.add_child(shape)
	m.collision_layer = 2 # don't block the player or each other
	m.collision_mask = 1

	m.body = MobBody.new()
	m.body.build(fam, tint, m.seed, m.scale_f, _low())
	m.add_child(m.body)

	add_child(m)
	m.global_position = pos
	m.body.animate(0.0, _vt, m.phase, false, _face_yaw(m))
	enemies.append(m)
	return m


## Health plate: hidden until the first hit, then one pip per HP chunk.
func _update_pips(m: Mob) -> void:
	var n := B.pip_count(m.max_hp)
	m.body.set_health(m.hp, m.max_hp, n, B.pip_fill(m.hp, m.max_hp, n))


## Death shatter: a few cubes in the mob's colors pop out, fall, spin and shrink within
## DEBRIS_LIFE, then are freed. Capped at MAX_DEBRIS (oldest go first).
func _shatter(m: Mob) -> void:
	var n := DEBRIS_PER_MOB_LOW if _low() else DEBRIS_PER_MOB
	var center := m.center()
	var size_m := float(MobMesh.metrics(m.family, m.scale_f)["height"])
	for piece in MobMesh.shatter_pieces(n, m.seed + kills, size_m):
		while _debris.size() >= MAX_DEBRIS:
			(_debris[0]["node"] as Node).queue_free()
			_debris.remove_at(0)
		var mi := MeshInstance3D.new()
		mi.mesh = MobBody.debris_mesh()
		mi.material_override = MobBody.debris_material(m.body.slot_color(piece["slot"]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = 1 | MobBody.MOB_LAYER
		var sz: float = piece["size"]
		mi.scale = Vector3.ONE * sz
		add_child(mi)
		mi.global_position = center + piece["offset"]
		_debris.append({"node": mi, "vel": piece["vel"], "spin": piece["spin"], "life": DEBRIS_LIFE, "size": sz})


func _update_debris(delta: float) -> void:
	var i := 0
	while i < _debris.size():
		var d := _debris[i]
		d["life"] = float(d["life"]) - delta
		var mi: MeshInstance3D = d["node"]
		if float(d["life"]) <= 0.0:
			mi.queue_free()
			_debris.remove_at(i)
			continue
		var v: Vector3 = d["vel"]
		v.y -= 18.0 * delta
		d["vel"] = v
		var p := mi.global_position + v * delta
		if p.y < 0.05 + float(d["size"]) * 0.5: # land and skid
			p.y = 0.05 + float(d["size"]) * 0.5
			d["vel"] = Vector3(v.x * 0.6, absf(v.y) * 0.25, v.z * 0.6)
		mi.global_position = p
		mi.rotation += (d["spin"] as Vector3) * delta
		var k := clampf(float(d["life"]) / DEBRIS_LIFE, 0.0, 1.0)
		mi.scale = Vector3.ONE * float(d["size"]) * (0.25 + 0.75 * k)
		i += 1


func debris_count() -> int:
	return _debris.size()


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
	for m in out:
		(m as Mob).flash = 0.0
	debug_pose(0.0)
	if projectiles:
		var sc: Mob = out[2]
		var from := sc.center()
		var dir := (origin + Vector3(0, 1.0, 0) - from).normalized()
		projectiles.fire(from + dir * 1.4, dir, 9.0, sc.damage, sc.color)
	emit_ring(out[5], 1.6)
	return out


## Perf shot helper: n enemies (families cycling) in a grid in front of `origin`.
func debug_spawn_crowd(origin: Vector3, forward: Vector3, n := 30) -> Array:
	clear_all()
	var f := Vector3(forward.x, 0, forward.z).normalized()
	var r := Vector3(-f.z, 0, f.x)
	var out := []
	for i in n:
		var fam: String = MobGen.FAMILY_ORDER[i % MobGen.FAMILY_ORDER.size()]
		var base: Dictionary = MobGen.FAMILIES[fam]
		var spec := {"family": fam, "hp": base["hp"], "speed": base["speed"], "damage": base["damage"],
			"points": base["points"], "color": base["color"], "scale": 1.0,
			"variant": "normal", "sprite_seed": hash([fam, i])}
		var p := origin + f * (2.6 + floorf(i / 6.0) * 1.4) + r * ((i % 6) - 2.5) * 1.3
		p.y = 0.05
		out.append(_make_mob(spec, p, false))
	return out


## Close-up shot: one mob of a family 2.4 m in front of `origin`, a little hurt (health plate) with
## the time picked so the family's signature move is mid-pose (lid open, quill up, halves split).
func debug_spawn_closeup(fam: String, origin: Vector3, forward: Vector3) -> Node3D:
	clear_all()
	var f := Vector3(forward.x, 0, forward.z).normalized()
	var base: Dictionary = MobGen.FAMILIES[fam]
	var spec := {"family": fam, "hp": maxi(4, int(base["hp"])), "speed": base["speed"], "damage": base["damage"],
		"points": base["points"], "color": base["color"], "scale": 1.0,
		"variant": "normal", "sprite_seed": hash([fam, 7])}
	var p := origin + f * float({"swarm": 1.9, "hoarder": 3.1}.get(fam, 2.4))
	p.y = 0.05
	var m := _make_mob(spec, p, false)
	m.phase = 0.0
	m.hp -= 1
	_update_pips(m)
	m.flash = 0.0
	_t = {"hoarder": 0.55, "glitch": 0.12, "scribe": 0.3}.get(fam, 0.2)
	return m


## Shots: runs the per-frame visual animation without moving anyone.
func debug_pose(delta: float) -> void:
	debug_hold_pose = true
	_t += delta
	_vt = _t
	for e in enemies:
		_animate(e as Mob, delta)


## Shots: kill every mob in `list` at once (more cubes than MAX_DEBRIS, so the cap is exercised),
## advance the shatter by `t` seconds, then hold it there for the capture.
func debug_shatter(list: Array, t: float) -> void:
	for m in list:
		apply_damage(m, 9999, (m as Mob).global_position + Vector3(0, 0, 1))
	_update_debris(t)
	debug_freeze_debris = true
