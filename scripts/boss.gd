extends Node3D
## A floor boss (every 3rd floor and the root floor), built from mobgen.boss_for_dir:
## a chunky low-poly construct of 4-7 toon primitives (core + orbiting plates + eye boxes) picked
## by parts_seed, colored by family, slowly rotating. It is rasterized like the rest of the 3D
## layer, so the raycast depth already occludes it.
##
## States: "intro" (2 s, invulnerable, pops in) -> "fight" -> "dead".
## 3 phases at 100/66/33% HP (scripts/world/boss_patterns.gd), each faster. Patterns:
## radial (rings of bolts), spiral (rotating stream), charge (0.8 s pink pixel warning line, then a
## dash across the arena), summon (3 roster minions). The primary pattern is boss_for_dir's
## `pattern`; each phase adds the next one.

const NeonPalette := preload("res://scripts/palette.gd")
const P := preload("res://scripts/world/boss_patterns.gd")
const MobGen := preload("res://scripts/world/mobgen.gd")

signal phase_changed(phase: int)
signal defeated(pos: Vector3, color: Color)

## Parts are modelled ~2.9 m tall and scaled up by BODY_SCALE: ~5.4 m, about 3x the player.
## Boss floors use 6 m walls (game_world BOSS_WALL_H) so it fits under the raycast ceiling.
const BODY_SCALE := 1.85
const HEIGHT := 2.9 * BODY_SCALE
const RADIUS := 2.4
const CORE_Y := 1.5 * BODY_SCALE
const PART_CORE_Y := 1.5
const INTRO_TIME := 2.0
const BOLT_Y := 1.0 ## player center height: bolts fly level with the player
const BOLT_SPEED := 8.0
const BOLT_DAMAGE := 12
const CONTACT_DAMAGE := 18
const CHARGE_DAMAGE := 28
const CHARGE_SPEED := 15.0
const TELEGRAPH_TIME := 0.8
const SPIRAL_TIME := 2.4
const SPIRAL_EVERY := 0.16
const SUMMON_COUNT := 3
const MAX_MINIONS := 9

var spec: Dictionary
var boss_name := "WARDEN"
var title := ""
var intro := "" ## one-line flavor from the bible, shown on the intro card
var taunt := "" ## the boss's confrontation line (bible), shown on the intro card
var color := NeonPalette.YELLOW
var pattern := "radial"
var max_hp := 20
var hp := 20
var phase := 0
var state := "intro"
var active := true
var intro_left := INTRO_TIME

var _player: Node3D
var _projectiles: Node3D
var _enemies: Node3D
var _arena := Rect2() ## world XZ rect
var _dir_node: Dictionary
var _seed := 0
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _visual: Node3D
var _key: OmniLight3D ## key light between boss and player so the side you face reads in toon two-tone
var _plates: Node3D
var _parts: Array[MeshInstance3D] = []
var _base_colors: Array[Color] = []
var _flash := 0.0
var _cool := 1.2
var _pattern_i := 0
var _current := "" ## running attack ("" = idle)
var _attack_t := 0.0
var _volley_t := 0.0
var _spiral_angle := 0.0
var _second_ring := false
var _charge := {} ## {end: Vector2, dir: Vector2, length: float, done: float, hit: bool}
var _telegraph: Array[Sprite3D] = []
var _summons := 0


func setup(boss_spec: Dictionary, info: Dictionary, player: Node3D, projectiles: Node3D, enemies: Node3D,
		arena_world: Rect2, dir_node: Dictionary, seed: int) -> void:
	spec = boss_spec
	boss_name = info.get("name", "WARDEN")
	title = info.get("title", "")
	intro = info.get("intro", "")
	taunt = info.get("taunt", "")
	color = boss_spec.get("color", NeonPalette.YELLOW)
	pattern = boss_spec.get("pattern", "radial")
	max_hp = P.effective_hp(int(boss_spec.get("hp", 400)))
	hp = max_hp
	_player = player
	_projectiles = projectiles
	_enemies = enemies
	_arena = arena_world
	_dir_node = dir_node
	_seed = seed
	_rng.seed = hash([seed, "boss"])
	_spiral_angle = _rng.randf() * TAU
	_build(int(boss_spec.get("parts_seed", 1)))
	_visual.scale = Vector3.ONE * 0.01
	_place_key_light()


func hp_ratio() -> float:
	return float(hp) / float(max_hp)


func intro_ratio() -> float:
	return clampf(1.0 - intro_left / INTRO_TIME, 0.0, 1.0)


func is_alive() -> bool:
	return state != "dead"


func center() -> Vector3:
	return global_position + Vector3(0, CORE_Y, 0)


## Hitscan distance to the boss body, or -1. Shots are blocked even while invulnerable.
func ray_t(origin: Vector3, dir: Vector3) -> float:
	if state == "dead":
		return -1.0
	return P.ray_cylinder(origin, dir, global_position, RADIUS, 0.0, HEIGHT)


## Returns true if the hit did damage (false while invulnerable or dead).
func apply_damage(amount: int) -> bool:
	if state != "fight" or amount <= 0:
		return false
	hp = maxi(0, hp - amount)
	if hp > 0:
		Audio.sfx("enemy_hit", 0.7)
	_flash = 0.07
	var np := P.phase_for(hp_ratio())
	if np > phase and hp > 0:
		phase = np
		phase_changed.emit(phase)
	if hp <= 0:
		_die()
	return true


# ---------------------------------------------------------------- construction

static func _toon(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = 1.0
	m.metallic = 0.0
	return m


func _add_part(parent: Node3D, mesh: Mesh, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _toon(c)
	mi.position = pos
	parent.add_child(mi)
	_parts.append(mi)
	_base_colors.append(c)
	return mi


## core (1) + orbiting plates (2-4) + eye boxes (1-2) = 4-7 primitives.
func _build(parts_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = parts_seed
	_visual = Node3D.new()
	add_child(_visual)
	var dark := Color("#4b1d7a")
	var accents := [NeonPalette.CREAM, Color("#2a0f45"), NeonPalette.CYAN, NeonPalette.HOT_PINK, NeonPalette.ORANGE]
	accents.erase(color)
	var accent: Color = accents[rng.randi() % accents.size()]

	var core: Mesh
	match rng.randi() % 4:
		0:
			var bm := BoxMesh.new()
			bm.size = Vector3(1.9, 1.9, 1.9)
			core = bm
		1:
			var pm := PrismMesh.new()
			pm.size = Vector3(2.2, 2.4, 2.0)
			core = pm
		2:
			var cm := CylinderMesh.new()
			cm.top_radius = 0.8
			cm.bottom_radius = 1.15
			cm.height = 2.2
			cm.radial_segments = 6
			cm.rings = 1
			core = cm
		_:
			var sm := SphereMesh.new()
			sm.radius = 1.1
			sm.height = 2.2
			sm.radial_segments = 6
			sm.rings = 3
			core = sm
	var core_mi := _add_part(_visual, core, Vector3(0, PART_CORE_Y, 0), color)
	core_mi.rotation.y = rng.randf() * TAU

	_plates = Node3D.new()
	_plates.position.y = PART_CORE_Y
	_visual.add_child(_plates)
	var n_plates := rng.randi_range(2, 4)
	var tilt := rng.randf_range(-0.35, 0.35)
	for i in n_plates:
		var bm := BoxMesh.new()
		bm.size = Vector3(rng.randf_range(0.7, 1.1), rng.randf_range(0.9, 1.5), 0.22)
		var a := TAU * i / n_plates
		var r := 1.45
		var mi := _add_part(_plates, bm, Vector3(cos(a) * r, rng.randf_range(-0.5, 0.5), sin(a) * r),
			accent if i % 2 == 0 else dark)
		mi.rotation = Vector3(tilt, -a + PI * 0.5, 0)

	_key = OmniLight3D.new()
	_key.light_color = Color.WHITE
	_key.light_energy = 1.6
	_key.omni_range = 12.0
	_key.shadow_enabled = false
	add_child(_key)

	var n_eyes := rng.randi_range(1, 2)
	var eye_col := NeonPalette.CREAM if color != NeonPalette.CREAM else NeonPalette.HOT_PINK
	for i in n_eyes:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.62 if n_eyes == 1 else 0.38, 0.3, 0.3)
		var x := 0.0 if n_eyes == 1 else (-0.38 if i == 0 else 0.38)
		_add_part(_visual, bm, Vector3(x, PART_CORE_Y + 0.35, -1.0), eye_col)


func _place_key_light() -> void:
	if _player == null:
		return
	var to := _player.global_position - global_position
	to.y = 0.0
	to = to.normalized() if to.length() > 0.01 else Vector3.FORWARD
	_key.global_position = center() + to * (RADIUS + 3.0) + Vector3(0, 1.5, 0)


func part_count() -> int:
	return _parts.size()


# ---------------------------------------------------------------- runtime

func _process(delta: float) -> void:
	if state == "dead":
		return
	var spd := P.phase_speed(phase)
	_t += delta
	_visual.rotation.y += delta * 0.35 * spd
	_plates.rotation.y -= delta * 0.9 * spd
	_visual.position.y = sin(_t * 1.6 * spd) * 0.08
	_place_key_light()
	if _flash > 0.0:
		_flash -= delta
	for i in _parts.size():
		(_parts[i].material_override as StandardMaterial3D).albedo_color = Color.WHITE if _flash > 0.0 else _base_colors[i]
	if _current == "charge" and _attack_t < TELEGRAPH_TIME:
		var blink := _attack_t > TELEGRAPH_TIME - 0.3 and int(_attack_t * 20.0) % 2 == 0
		for s in _telegraph:
			s.visible = not blink


func _physics_process(delta: float) -> void:
	if not active or _player == null or state == "dead":
		return
	if state == "intro":
		intro_left -= delta
		var k := clampf((INTRO_TIME - intro_left) / 0.6, 0.0, 1.0)
		_visual.scale = Vector3.ONE * BODY_SCALE * maxf(0.01, ease(k, 0.4) * (1.0 + 0.15 * sin(k * PI)))
		if intro_left <= 0.0:
			_visual.scale = Vector3.ONE * BODY_SCALE
			state = "fight"
		return
	_contact_damage()
	if _current == "":
		_cool -= delta
		if _cool <= 0.0:
			var list := P.patterns_for_phase(pattern, phase)
			_start_attack(list[_pattern_i % list.size()])
			_pattern_i += 1
		return
	_attack_t += delta
	match _current:
		"radial":
			if _second_ring and _attack_t >= 0.35:
				_fire_ring(PI / P.radial_count(phase))
				_second_ring = false
			if not _second_ring:
				_end_attack()
		"spiral":
			_volley_t -= delta
			if _volley_t <= 0.0:
				_volley_t = SPIRAL_EVERY
				for d in P.spiral_dirs(_spiral_angle, P.spiral_arms(phase)):
					_fire(d)
				_spiral_angle = P.spiral_next(_spiral_angle, phase)
			if _attack_t >= SPIRAL_TIME:
				_end_attack()
		"charge":
			if _attack_t >= TELEGRAPH_TIME:
				_clear_telegraph()
				var step := CHARGE_SPEED * P.phase_speed(phase) * delta
				var left: float = _charge["length"] - _charge["done"]
				step = minf(step, left)
				_charge["done"] = float(_charge["done"]) + step
				var d: Vector2 = _charge["dir"]
				global_position += Vector3(d.x, 0, d.y) * step
				if not _charge["hit"] and _player_dist() < RADIUS + 0.7:
					_charge["hit"] = true
					_player.take_damage(CHARGE_DAMAGE)
				if left - step <= 0.001:
					_end_attack()
		_:
			_end_attack()


func _start_attack(kind: String) -> void:
	_current = kind
	_attack_t = 0.0
	match kind:
		"radial":
			_fire_ring(_rng.randf() * TAU)
			_second_ring = phase >= 2
		"spiral":
			_volley_t = 0.0
		"charge":
			_begin_charge(_player.global_position)
		"summon":
			_summon()


func _end_attack() -> void:
	_current = ""
	_cool = P.attack_cooldown(phase)


func _fire(d: Vector2) -> void:
	if _projectiles == null:
		return
	var dir := Vector3(d.x, 0, d.y)
	var origin := Vector3(global_position.x, BOLT_Y, global_position.z) + dir * (RADIUS + 0.3)
	_projectiles.fire(origin, dir, BOLT_SPEED * P.phase_speed(phase), BOLT_DAMAGE, color)


func _fire_ring(offset: float, start_dist := 0.0) -> void:
	for d in P.radial_dirs(P.radial_count(phase), offset):
		if start_dist > 0.0 and _projectiles:
			var dir := Vector3(d.x, 0, d.y)
			var origin := Vector3(global_position.x, BOLT_Y, global_position.z) + dir * start_dist
			_projectiles.fire(origin, dir, BOLT_SPEED, BOLT_DAMAGE, color)
		else:
			_fire(d)


func _begin_charge(target: Vector3) -> void:
	var from := Vector2(global_position.x, global_position.z)
	_charge = P.charge_path(from, Vector2(target.x, target.z), _arena, RADIUS + 0.8)
	_charge["done"] = 0.0
	_charge["hit"] = false
	_clear_telegraph()
	for p in P.telegraph_points(from, _charge["end"], 1.0):
		var s := NeonPalette.pixel_sprite(NeonPalette.HOT_PINK, 0.05, "shard")
		get_parent().add_child(s)
		s.global_position = Vector3(p.x, 0.25, p.y)
		_telegraph.append(s)


func _clear_telegraph() -> void:
	for s in _telegraph:
		s.queue_free()
	_telegraph.clear()


func _summon() -> void:
	if _enemies == null or _enemies.enemies.size() >= MAX_MINIONS:
		return
	_summons += 1
	var roster := MobGen.roster_for_dir(_dir_node, hash([_seed, "summon", _summons]), SUMMON_COUNT)
	var dirs := P.radial_dirs(SUMMON_COUNT, _rng.randf() * TAU)
	for i in roster.size():
		var p := global_position + Vector3(dirs[i].x, 0, dirs[i].y) * (RADIUS + 1.4)
		if not _arena.grow(-0.8).has_point(Vector2(p.x, p.z)):
			p = global_position + Vector3(dirs[i].x, 0, dirs[i].y) * 0.5
		p.y = 0.05
		_enemies.spawn_minion(roster[i], p)
		_enemies.puff(p + Vector3(0, 0.6, 0), color)


func _player_dist() -> float:
	var d := _player.global_position - global_position
	return Vector2(d.x, d.z).length()


func _contact_damage() -> void:
	if _player_dist() < RADIUS + 0.45:
		_player.take_damage(CONTACT_DAMAGE)


func _die() -> void:
	state = "dead"
	_current = ""
	_clear_telegraph()
	_key.visible = false
	var c := center()
	_burst(c)
	# The construct flies apart: every part shoots outward and shrinks.
	for mi in _parts:
		var out := mi.global_position - c
		out.y = absf(out.y) + 0.6
		out = out.normalized() if out.length() > 0.01 else Vector3.UP
		var tw := mi.create_tween().set_parallel(true)
		tw.tween_property(mi, "global_position", mi.global_position + out * 3.0, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "scale", Vector3.ZERO, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	defeated.emit(c, color)


## Big pixel burst: three rings of palette pixel sprites flying out.
func _burst(c: Vector3) -> void:
	var cols := [color, NeonPalette.CREAM, NeonPalette.YELLOW, NeonPalette.HOT_PINK]
	var n := int(40 * float(Graphics.get_value("particles"))) + 12
	for i in n:
		var s := NeonPalette.pixel_sprite(cols[i % cols.size()], 0.05 + 0.03 * (i % 3), "orb")
		get_parent().add_child(s)
		s.global_position = c
		var dir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.4, 1.0), _rng.randf_range(-1, 1)).normalized()
		var tw := s.create_tween().set_parallel(true)
		var dur := _rng.randf_range(0.6, 1.1)
		tw.tween_property(s, "global_position", c + dir * _rng.randf_range(2.5, 6.0), dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "scale", Vector3.ZERO, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(s.queue_free)


# ---------------------------------------------------------------- debug

## Screenshot helper: intro card moment, construct fully popped in.
func debug_intro_pose() -> void:
	intro_left = INTRO_TIME * 0.4
	_visual.scale = Vector3.ONE * BODY_SCALE


## Screenshot helper: mid-fight pose at ~55% HP (phase 1, chip trail), a bolt ring already in the
## air and a charge warning line toward the player.
func debug_fight_pose() -> void:
	state = "fight"
	intro_left = 0.0
	_visual.scale = Vector3.ONE * BODY_SCALE
	hp = int(round(max_hp * 0.55))
	phase = P.phase_for(hp_ratio())
	_fire_ring(0.2, 3.2)
	_fire_ring(0.2 + PI / P.radial_count(phase), 5.5)
	_current = "charge"
	_attack_t = 0.0
	_begin_charge(_player.global_position)
