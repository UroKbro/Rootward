extends Node3D

const NeonPalette := preload("res://scripts/palette.gd")
## One floor of a run (game.tscn), built from Game.current_floor():
## - The level grid is drawn by the raycast shader (writes depth); colliders match it.
## - Rasterized layer: player body, shards, glitches, decorative orbs/crystals, the exit portal.
## - One shared pixel + palette filter (shaders/pixel_palette.gdshader) styles everything.
## - Exit portal unlocks at ceil(70%) of the floor's enemies killed; touching it goes up a floor.
## - Boss floors (every 3rd + the root): entering the arena spawns the boss (scripts/boss.gd) with
##   an intro card; the exit stays locked until the boss dies (the 70% rule does not apply).
##
## Screenshot mode: godot --path . -- --autostart=/abs/folder --shots=/abs/output/dir

const RaycastShader := preload("res://shaders/raycast_world.gdshader")
const PlayerScript := preload("res://scripts/player.gd")
const PixelShader := preload("res://shaders/pixel_palette.gdshader")
const HudScript := preload("res://scripts/hud.gd")
const ShardsScript := preload("res://scripts/shards.gd")
const EnemiesScript := preload("res://scripts/enemies.gd")
const ProjectilesScript := preload("res://scripts/projectiles.gd")
const MobGen := preload("res://scripts/world/mobgen.gd")
const EndScreen := preload("res://scripts/ui/end_screen.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const GameState := preload("res://scripts/game_state.gd")
const BossScript := preload("res://scripts/boss.gd")
const WeaponsScript := preload("res://scripts/weapons.gd")
const PickupsScript := preload("res://scripts/pickups.gd")
const AbilitiesScript := preload("res://scripts/abilities.gd")
const UpgradePick := preload("res://scripts/ui/upgrade_pick.gd")
const LoadoutPage := preload("res://scripts/ui/loadout_page.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
const Loadout := preload("res://scripts/upgrades/loadout.gd")
const AM := preload("res://scripts/world/ability_math.gd")

const CELL := 3.0
const WALL_H := 3.0
## Boss floors get a double-height hall so the ~3x-player-height boss fits under the ceiling.
const BOSS_WALL_H := 6.0
const PORTAL_RADIUS := 1.5
const DIRS8 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

var floor_data: Dictionary
var map: PackedStringArray
var map_size := Vector2i.ZERO
var open_cells: Array[Vector2i] = []
var spawn_pos := Vector3.ZERO
var spawn_look := Vector3.ZERO
var exit_pos := Vector3.ZERO

var player: CharacterBody3D
var raycast_mat: ShaderMaterial
var env: Environment
var orbs: Array[Node3D] = []
var lights: Array[OmniLight3D] = []
var hud: Control
var menu: Control
var ui_layer: CanvasLayer
var pixel_mat: ShaderMaterial
var shards: Node3D
var enemies: Node3D
var projectiles: Node3D
var weapons: Node3D
var pickups: Node3D
var abilities: Node3D
var pick_screen: Control
var pick_open := false
var _pick_pending := false ## boss died and an ability pick is still to come: the portal stays shut
## True while a melee swing applies damage: kills in that window score +50% and VAMPIRE heals.
var melee_active := false
var _dmg_carry := 0.0
var _gfx_page: Control
var _menu_hint: Label
var _sens_label: Label
var _rumble_btn: Button
var _loadout_box: VBoxContainer
var _tab_gfx: Button
var _tab_loadout: Button
var kit_demo: Control
var end_screen: Control

var portal: Node3D
var _portal_ring: MeshInstance3D
var _portal_sprite: Sprite3D
var _portal_light: OmniLight3D
var _tex_locked: Texture2D
var _tex_open: Texture2D
var unlocked := false
var kills_needed := 0
var is_boss_floor := false
var boss_arena := Rect2i()
var boss: Node3D
var boss_down := false
var wall_h := WALL_H

var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _flash := 0.0
var _anim_paused := false
var _over := false # died or leaving: no more portal/death handling
var _shots := false


func _ready() -> void:
	if Game.state != "running" or Game.run_path.is_empty():
		# Opened directly (no run in progress): back to the menu.
		Game.goto_menu.call_deferred()
		return
	_shots = Game.shots_dir != ""
	floor_data = Game.current_floor()
	map = floor_data["map"]
	map_size = floor_data["size"]
	_rng.seed = hash([Game.run_seed, Game.floor_index, "decor"])
	for z in map.size():
		for x in map[z].length():
			if map[z][x] == ".":
				open_cells.append(Vector2i(x, z))
	spawn_pos = _cell_pos(floor_data["spawn"], 0.05)
	spawn_look = _best_view(floor_data["spawn"])
	exit_pos = _cell_pos(floor_data["exit"], 0.0)
	kills_needed = GameState.kills_needed(int(floor_data["enemy_count"]))
	is_boss_floor = bool(floor_data.get("is_boss", false)) and floor_data.has("boss_arena")
	if is_boss_floor:
		boss_arena = floor_data["boss_arena"]
		wall_h = BOSS_WALL_H
	Graphics.set_era(float(Game.floor_index) / maxf(1.0, Game.run_length() - 1.0))

	_build_environment()
	_build_raycast_layer()
	_build_colliders()
	_build_decor()
	_build_portal()
	_build_player()
	_build_shards()
	_build_enemies()
	_build_weapons()
	UiKit.apply_theme()
	_build_ui()
	Graphics.changed.connect(_on_graphics_changed)
	var isetup := get_node_or_null("/root/InputSetup")
	if isetup != null:
		isetup.device_changed.connect(_on_device_changed)
	get_viewport().size_changed.connect(_on_graphics_changed)
	_on_graphics_changed()
	_update_objective()
	hud.show_banner(Game.floor_name(Game.floor_index), NeonPalette.YELLOW)

	if _shots:
		_run_screenshots(Game.shots_dir)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _cell_pos(c: Vector2i, y: float) -> Vector3:
	return Vector3((c.x + 0.5) * CELL, y, (c.y + 0.5) * CELL)


func _is_open(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.y < map.size() and c.x < map[c.y].length() and map[c.y][c.x] == "."


## Look target from a cell: the longest open straight line among 8 directions.
func _best_view(from: Vector2i) -> Vector3:
	var best_d: Vector2i = DIRS8[0]
	var best_n := -1
	for d in DIRS8:
		var n := 0
		var c: Vector2i = from + d
		while _is_open(c) and n < 40:
			n += 1
			c += d
		if n > best_n:
			best_n = n
			best_d = d
	return _cell_pos(from + best_d * maxi(best_n, 1), 1.5)


# ---------------------------------------------------------------- build

func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = NeonPalette.NIGHT
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.6, 0.95)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false # no bloom: the art style is flat pixel art
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_raycast_layer() -> void:
	var img := Image.create(map_size.x, map_size.y, false, Image.FORMAT_R8)
	for z in map.size():
		for x in map[z].length():
			var ch: String = map[z][x]
			var id := 0 if ch == "." else int(ch)
			img.set_pixel(x, z, Color8(id, 0, 0))
	var tex := ImageTexture.create_from_image(img)

	raycast_mat = ShaderMaterial.new()
	raycast_mat.shader = RaycastShader
	raycast_mat.set_shader_parameter("map_tex", tex)
	raycast_mat.set_shader_parameter("map_size", map_size)
	raycast_mat.set_shader_parameter("cell_size", CELL)
	raycast_mat.set_shader_parameter("wall_height", wall_h)
	raycast_mat.set_shader_parameter("wall_tile_height", WALL_H)
	raycast_mat.set_shader_parameter("theme", int(floor_data.get("theme", 0)))

	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.name = "RaycastLayer"
	mi.mesh = quad
	mi.material_override = raycast_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0 # never frustum-culled; it always covers the screen
	add_child(mi)


func _build_colliders() -> void:
	# Physics + shadow casters for the raycast walls. Only walls touching an open cell
	# matter (the rest can never be reached or seen), which keeps big floors cheap.
	var body := StaticBody3D.new()
	body.name = "LevelCollision"
	add_child(body)
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(CELL, wall_h, CELL)
	var shape := BoxShape3D.new()
	shape.size = Vector3(CELL, wall_h, CELL)
	for z in map.size():
		for x in map[z].length():
			if map[z][x] == ".":
				continue
			var exposed := false
			for d in DIRS8:
				if _is_open(Vector2i(x, z) + d):
					exposed = true
					break
			if not exposed:
				continue
			var center := Vector3((x + 0.5) * CELL, wall_h * 0.5, (z + 0.5) * CELL)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.position = center
			body.add_child(cs)
			var caster := MeshInstance3D.new()
			caster.mesh = box_mesh
			caster.position = center
			caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			add_child(caster)
	var size := Vector3(map_size.x * CELL, 1.0, map_size.y * CELL)
	for y in [-0.5, wall_h + 0.5]:
		var cs := CollisionShape3D.new()
		var plane := BoxShape3D.new()
		plane.size = size
		cs.shape = plane
		cs.position = Vector3(size.x * 0.5, y, size.z * 0.5)
		body.add_child(cs)


## A few light orbs (tint the raycast walls) and flat low-poly crystals on seeded open cells.
func _build_decor() -> void:
	var cells := open_cells.duplicate()
	cells.erase(floor_data["spawn"])
	cells.erase(floor_data["exit"])
	for i in mini(4, cells.size()):
		var c: Vector2i = cells[_rng.randi_range(0, cells.size() - 1)]
		var col: Color = NeonPalette.LOOT[(i + int(floor_data.get("theme", 0))) % NeonPalette.LOOT.size()]
		var orb := Node3D.new()
		orb.add_child(NeonPalette.pixel_sprite(col, 0.06, "orb"))
		orb.add_child(_make_light(col, 1.8, 7.0))
		orb.set_meta("base", _cell_pos(c, 2.0))
		orb.set_meta("phase", _rng.randf() * TAU)
		add_child(orb)
		orb.position = orb.get_meta("base")
		orbs.append(orb)
	for i in mini(3, cells.size()):
		var c: Vector2i = cells[_rng.randi_range(0, cells.size() - 1)]
		var crystal := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.9, 1.7, 0.9)
		crystal.mesh = pm
		crystal.material_override = _toon(NeonPalette.MINT if i % 2 == 0 else NeonPalette.CYAN)
		crystal.position = _cell_pos(c, 0.85) + Vector3(_rng.randf_range(-0.8, 0.8), 0, _rng.randf_range(-0.8, 0.8))
		add_child(crystal)


func _build_portal() -> void:
	portal = Node3D.new()
	portal.name = "ExitPortal"
	add_child(portal)
	portal.position = exit_pos
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.2
	cyl.bottom_radius = 1.4
	cyl.height = 0.25
	cyl.radial_segments = 8
	cyl.rings = 1
	base.mesh = cyl
	base.material_override = _toon(Color("#4b1d7a"))
	base.position.y = 0.12
	portal.add_child(base)
	_portal_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.2
	tm.rings = 12
	tm.ring_segments = 4
	_portal_ring.mesh = tm
	_portal_ring.material_override = _toon(Color("#7b2cbf"))
	_portal_ring.rotation.x = PI * 0.5
	_portal_ring.position.y = 1.45
	portal.add_child(_portal_ring)
	_tex_locked = _portal_texture(false)
	_tex_open = _portal_texture(true)
	_portal_sprite = Sprite3D.new()
	_portal_sprite.texture = _tex_locked
	_portal_sprite.pixel_size = 0.11
	_portal_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_portal_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_portal_sprite.shaded = false
	_portal_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_portal_sprite.position.y = 1.45
	portal.add_child(_portal_sprite)
	_portal_light = _make_light(NeonPalette.VIOLET, 1.2, 7.0)
	_portal_light.position.y = 1.5
	portal.add_child(_portal_light)


## 15x15 pixel swirl: concentric rings, with a padlock when locked.
static func _portal_texture(open: bool) -> ImageTexture:
	var n := 15
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var cols: Array = [NeonPalette.MINT, NeonPalette.CYAN, Color("#3a6bff"), NeonPalette.CREAM] if open \
		else [Color("#7b2cbf"), Color("#4b1d7a"), Color("#2a0f45"), Color("#8a1f5c")]
	for y in n:
		for x in n:
			var d := Vector2(x - 7, y - 7)
			var r := d.length()
			if r > 6.6:
				continue
			var a := atan2(d.y, d.x)
			var band := int(floor(r * 0.8 + a * 0.9 + 8.0)) % 3
			img.set_pixel(x, y, cols[band])
	if open:
		img.set_pixel(7, 7, Color.WHITE)
	else:
		# padlock: cream shackle + body
		for p in [Vector2i(6, 4), Vector2i(7, 4), Vector2i(8, 4), Vector2i(5, 5), Vector2i(9, 5), Vector2i(5, 6), Vector2i(9, 6)]:
			img.set_pixel(p.x, p.y, NeonPalette.CREAM)
		for y in range(7, 11):
			for x in range(4, 11):
				img.set_pixel(x, y, NeonPalette.YELLOW if y > 7 else NeonPalette.CREAM)
		img.set_pixel(7, 8, NeonPalette.NIGHT)
		img.set_pixel(7, 9, NeonPalette.NIGHT)
	return ImageTexture.create_from_image(img)


## Flat color with hard two-tone (toon) lighting: no shine, no glow.
static func _toon(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = 1.0
	m.metallic = 0.0
	return m


func _make_light(color: Color, energy: float, range_m: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	lights.append(l)
	return l


func _build_player() -> void:
	player = CharacterBody3D.new()
	player.set_script(PlayerScript)
	player.name = "Player"
	add_child(player)
	player.global_position = spawn_pos
	player.look_at_point(spawn_look)


func _build_shards() -> void:
	shards = Node3D.new()
	shards.set_script(ShardsScript)
	shards.name = "Shards"
	add_child(shards)
	var start: Array[Vector2i] = []
	for c in floor_data["shard_cells"]:
		start.append(c)
	shards.setup(player, open_cells, CELL, start, hash([Game.run_seed, Game.floor_index, "shards"]))
	# The run's score carries across floors.
	shards.score = Game.score
	shards.best_combo = Game.best_combo
	_apply_loadout_to_shards()


func _apply_loadout_to_shards() -> void:
	shards.combo_window = Game.loadout.combo_window()
	shards.magnet_mult = Game.loadout.magnet_mult()
	shards.mirror_chance = Game.loadout.mirror_chance()


func _build_enemies() -> void:
	projectiles = Node3D.new()
	projectiles.set_script(ProjectilesScript)
	projectiles.name = "Projectiles"
	add_child(projectiles)
	projectiles.setup(player)
	enemies = Node3D.new()
	enemies.set_script(EnemiesScript)
	enemies.name = "Enemies"
	add_child(enemies)
	enemies.projectiles = projectiles
	var count := int(floor_data["enemy_count"])
	var roster := MobGen.roster_for_dir(Game.run_path[Game.floor_index], hash([Game.run_seed, Game.floor_index, "roster"]), count)
	enemies.setup(player, open_cells, CELL, count, hash([Game.run_seed, Game.floor_index, "mobs"]), roster)
	enemies.killed.connect(_on_enemy_killed)
	player.died.connect(_on_player_died)
	player.damaged.connect(func(_a):
		_flash = 0.6
		Inputs.rumble(0.3, 0.6, 0.22))


func _on_enemy_killed(pos: Vector3, col: Color, points: int, family: String) -> void:
	var lo = Game.loadout
	var label := family.to_upper() + " DOWN"
	if melee_active:
		points = AM.melee_points(points)
		label = "MELEE " + label
		player.heal(lo.melee_kill_heal())
	player.heal(lo.heal_on_kill())
	shards.register(pos, col, points, label)
	_flash = 1.0
	_update_objective()


func _build_weapons() -> void:
	weapons = Node3D.new()
	weapons.set_script(WeaponsScript)
	weapons.name = "Weapons"
	add_child(weapons)
	weapons.setup(self, player)
	player.set_weapons(weapons)
	pickups = Node3D.new()
	pickups.set_script(PickupsScript)
	pickups.name = "Pickups"
	add_child(pickups)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Game.run_seed, Game.floor_index, "ammo"])
	var cells := open_cells.duplicate()
	cells.erase(floor_data["spawn"])
	cells.erase(floor_data["exit"])
	var typed: Array[Vector2i] = []
	typed.assign(cells)
	pickups.setup(player, weapons, typed, CELL, rng.randi(), rng.randi_range(1, 2))
	pickups.picked.connect(_on_pickup)
	weapons.acquired.connect(func(id: String):
		hud.show_banner("%s ACQUIRED" % WeaponsScript.DEFS[id]["name"], WeaponsScript.DEFS[id]["color"]))
	abilities = Node3D.new()
	abilities.set_script(AbilitiesScript)
	abilities.name = "Abilities"
	add_child(abilities)
	abilities.setup(self, player)
	abilities.failed.connect(func(text: String): hud.show_banner(text, NeonPalette.CYAN))
	player.abilities = abilities
	player.backed_up.connect(func():
		_flash = 1.0
		hud.show_banner("BACKUP ONLINE", NeonPalette.MINT))
	# The rare MALLET: one floor per run holds it (until picked up).
	if Game.loadout.melee != "mallet" and Defs.mallet_floor(Game.run_seed, Game.run_length()) == Game.floor_index \
			and not typed.is_empty():
		var mrng := RandomNumberGenerator.new()
		mrng.seed = hash([Game.run_seed, Game.floor_index, "mallet"])
		var pool: Array[Vector2i] = []
		for c in typed:
			if not (is_boss_floor and boss_arena.has_point(c)):
				pool.append(c)
		if not pool.is_empty():
			pickups.add_melee("mallet", _cell_pos(pool[mrng.randi_range(0, pool.size() - 1)], 0.0))


func _on_pickup(kind: String, weapon: String, pos: Vector3) -> void:
	if kind == "melee":
		var md: Dictionary = Defs.MELEE[weapon]
		shards.register(pos, md["color"], 100, "%s ONLINE" % md["name"])
		hud.show_banner("%s EQUIPPED" % md["name"], md["color"])
		_flash = 0.8
		return
	var def: Dictionary = WeaponsScript.DEFS[weapon]
	if kind == "ammo":
		shards.register(pos, def["color"], 25, "%s AMMO" % def["name"])
		hud.show_banner("+%s AMMO" % def["name"], def["color"])
	else:
		shards.register(pos, def["color"], 100, "%s ONLINE" % def["name"])
	_flash = 0.8


func flash(amount: float) -> void:
	_flash = maxf(_flash, amount)


## Distance along a ray to the first wall (max_dist if clear).
func wall_dist(origin: Vector3, dir: Vector3, max_dist: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_dist, 1, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return origin.distance_to(hit.position) if hit else max_dist


## One hitscan ray: walls stop it, then the nearest of enemy / boss along it is the target.
## Returns {"t": distance, "target": Object or null, "end": Vector3}.
func ray_cast(origin: Vector3, dir: Vector3, max_dist := 80.0) -> Dictionary:
	var wall := wall_dist(origin, dir, max_dist)
	var boss_t := -1.0
	if boss and is_instance_valid(boss):
		boss_t = boss.ray_t(origin, dir)
	var limit := wall if (boss_t < 0.0 or boss_t > wall) else boss_t
	var out_t := []
	var mob = enemies.pick(origin, dir, limit, out_t)
	if mob != null:
		return {"t": out_t[0], "target": mob, "end": origin + dir * float(out_t[0])}
	if boss_t >= 0.0 and boss_t <= wall:
		return {"t": boss_t, "target": boss, "end": origin + dir * boss_t}
	return {"t": wall, "target": null, "end": origin + dir * wall}


## The one damage path for every weapon, against enemies and the boss. True if it did damage.
func apply_damage(target: Object, amount: int, source_pos: Vector3) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var scaled := AM.scale_damage(amount, Game.loadout.damage_mult(), _dmg_carry) # GLASS x1.5
	_dmg_carry = scaled["carry"]
	amount = scaled["damage"]
	if target == boss:
		Inputs.rumble(0.0, 0.25, 0.08)
		return boss.apply_damage(amount)
	enemies.apply_damage(target, amount, source_pos)
	return true


## Plain 1-damage hitscan (PING without visuals), for automated smoke tests.
func _shoot(origin: Vector3, dir: Vector3) -> bool:
	var r := ray_cast(origin, dir)
	return apply_damage(r["target"], 1, origin)


# ---------------------------------------------------------------- boss

func _arena_world() -> Rect2:
	return Rect2(Vector2(boss_arena.position) * CELL, Vector2(boss_arena.size) * CELL)


func _arena_center_cell() -> Vector2i:
	return boss_arena.position + boss_arena.size / 2


func _player_in_arena() -> bool:
	var p := player.global_position
	return boss_arena.has_point(Vector2i(floori(p.x / CELL), floori(p.z / CELL)))


func _start_boss() -> void:
	var dir: Dictionary = Game.run_path[Game.floor_index]
	var is_final := Game.floor_index == Game.run_path.size() - 1
	var spec := MobGen.boss_for_dir(dir, hash([Game.run_seed, Game.floor_index, "boss"]), is_final)
	var info := Game.boss_info(Game.floor_index)
	boss = Node3D.new()
	boss.set_script(BossScript)
	boss.name = "Boss"
	add_child(boss)
	boss.global_position = _cell_pos(_arena_center_cell(), 0.0)
	boss.setup(spec, info, player, projectiles, enemies, _arena_world(), dir,
		hash([Game.run_seed, Game.floor_index, "bossfight"]))
	boss.active = not _shots and not menu.visible
	boss.phase_changed.connect(_on_boss_phase)
	boss.defeated.connect(_on_boss_defeated)
	hud.set_boss(boss)
	hud.show_boss_intro(boss.boss_name, boss.title, boss.color, BossScript.INTRO_TIME)
	_flash = 0.6
	_update_objective()


func _on_boss_phase(phase: int) -> void:
	_flash = 0.8
	hud.show_banner("OVERCLOCK %d" % (phase + 1), NeonPalette.HOT_PINK)


func _on_boss_defeated(pos: Vector3, color: Color) -> void:
	boss_down = true
	shards.register(pos, color, 1000, "BOSS DOWN")
	# Reward: a random weapon the player still lacks; all owned -> shards.
	var drop_rng := RandomNumberGenerator.new()
	drop_rng.seed = hash([Game.run_seed, Game.floor_index, "bossdrop"])
	if not pickups.drop_random_locked(pos, drop_rng):
		shards.drop_at(Vector3(pos.x, 0.0, pos.z), 6, 2.0)
	_flash = 1.0
	_pick_pending = not _over and Game.floor_index < Game.run_length() - 1
	_unlock_portal()
	_update_objective()
	await get_tree().create_timer(1.4).timeout
	if is_instance_valid(boss):
		hud.set_boss(null)
		boss.queue_free()
		boss = null
	# After the burst: choose 1 of 2 abilities (the last floor ends the run, so nothing to equip for).
	if not _over and Game.floor_index < Game.run_length() - 1:
		await _run_ability_pick()
	_pick_pending = false


func _build_ui() -> void:
	# Layer 0: the shared pixel + palette filter over the whole 3D view.
	var post_layer := CanvasLayer.new()
	post_layer.layer = 0
	add_child(post_layer)
	var post := ColorRect.new()
	post.set_anchors_preset(Control.PRESET_FULL_RECT)
	post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pixel_mat = ShaderMaterial.new()
	pixel_mat.shader = PixelShader
	pixel_mat.set_shader_parameter("palette", NeonPalette.as_vec3_array())
	pixel_mat.set_shader_parameter("palette_size", NeonPalette.COLORS.size())
	post.material = pixel_mat
	post_layer.add_child(post)

	# Layer 1: crisp HUD on top.
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 1
	add_child(ui_layer)
	hud = Control.new()
	hud.set_script(HudScript)
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(hud)
	hud.setup(player, shards, enemies)
	hud.set_weapons(weapons)
	hud.set_abilities(abilities)
	hud.set_floor_label(Game.floor_label())
	hud.snap_score()
	shards.collected.connect(_on_shard_collected)

	menu = PanelContainer.new()
	menu.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.HOT_PINK))
	menu.set_anchors_preset(Control.PRESET_CENTER)
	menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	menu.visible = false
	ui_layer.add_child(menu)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(360, 0)
	box.add_theme_constant_override("separation", 12)
	menu.add_child(box)
	var title := UiKit.label("PAUSED", 32, NeonPalette.YELLOW)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 8)
	box.add_child(tabs)
	_tab_gfx = UiKit.button("GRAPHICS", NeonPalette.HOT_PINK)
	_tab_gfx.custom_minimum_size = Vector2(172, 40)
	_tab_gfx.pressed.connect(_show_tab.bind("graphics"))
	tabs.add_child(_tab_gfx)
	_tab_loadout = UiKit.button("LOADOUT", NeonPalette.HOT_PINK)
	_tab_loadout.custom_minimum_size = Vector2(172, 40)
	_tab_loadout.pressed.connect(_show_tab.bind("loadout"))
	tabs.add_child(_tab_loadout)
	var pbox := VBoxContainer.new()
	pbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(pbox)
	_gfx_page = VBoxContainer.new()
	_gfx_page.add_theme_constant_override("separation", 12)
	pbox.add_child(_gfx_page)
	var gl := UiKit.label("GRAPHICS", 16, NeonPalette.VIOLET)
	gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gfx_page.add_child(gl)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	_gfx_page.add_child(row)
	for p in Graphics.PRESET_ORDER:
		var b := UiKit.button(p)
		b.custom_minimum_size = Vector2(104, 40)
		b.pressed.connect(Graphics.set_preset.bind(p))
		row.add_child(b)
	var note := UiKit.label("Presets change sharpness and effects,\nnever the art style.", 16, NeonPalette.CREAM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gfx_page.add_child(note)
	_build_input_settings(_gfx_page)
	_loadout_box = VBoxContainer.new()
	_loadout_box.add_theme_constant_override("separation", 2)
	_loadout_box.visible = false
	pbox.add_child(_loadout_box)
	var resume := UiKit.button("RESUME", NeonPalette.MINT)
	resume.name = "Resume"
	resume.pressed.connect(_toggle_menu)
	box.add_child(resume)
	var quit := UiKit.button("MAIN MENU", NeonPalette.CYAN)
	quit.pressed.connect(func(): Game.goto_menu())
	box.add_child(quit)
	_menu_hint = UiKit.label("", 16, NeonPalette.VIOLET)
	_menu_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_menu_hint)

	# Screenshot-only overlay showing the UI kit.
	kit_demo = _build_kit_demo()
	kit_demo.visible = false
	ui_layer.add_child(kit_demo)


## Look sensitivity (- / +) and the rumble toggle, under the graphics presets. Saved with them.
func _build_input_settings(page: VBoxContainer) -> void:
	var il := UiKit.label("CONTROLS", 16, NeonPalette.VIOLET)
	il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(il)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var minus := UiKit.button("-")
	minus.name = "SensDown"
	minus.custom_minimum_size = Vector2(56, 40)
	minus.pressed.connect(func(): _bump_sensitivity(-Graphics.SENS_STEP))
	row.add_child(minus)
	_sens_label = UiKit.label("", 16, NeonPalette.CREAM)
	_sens_label.custom_minimum_size = Vector2(176, 0)
	_sens_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sens_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_sens_label)
	var plus := UiKit.button("+")
	plus.name = "SensUp"
	plus.custom_minimum_size = Vector2(56, 40)
	plus.pressed.connect(func(): _bump_sensitivity(Graphics.SENS_STEP))
	row.add_child(plus)
	_rumble_btn = UiKit.button("")
	_rumble_btn.name = "Rumble"
	_rumble_btn.custom_minimum_size = Vector2(0, 40)
	_rumble_btn.pressed.connect(func():
		Graphics.set_rumble(not Graphics.rumble)
		_refresh_input_settings())
	page.add_child(_rumble_btn)
	_refresh_input_settings()


func _bump_sensitivity(step: float) -> void:
	Graphics.set_sensitivity(Graphics.sensitivity + step)
	_refresh_input_settings()


func _refresh_input_settings() -> void:
	_sens_label.text = "SENSITIVITY %.2f" % Graphics.sensitivity
	_rumble_btn.text = "RUMBLE  %s" % ("ON" if Graphics.rumble else "OFF")


func _build_kit_demo() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.CYAN))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var box := VBoxContainer.new()
	box.name = "Box"
	box.custom_minimum_size = Vector2(360, 0)
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var t := UiKit.label("UI KIT", 32, NeonPalette.YELLOW)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	for n in ["Start run", "Options", "Quit"]:
		var b := UiKit.button(n)
		b.name = "btn_" + n
		box.add_child(b)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 40)
	bar.draw.connect(func():
		UiKit.draw_segmented_bar(bar, Vector2(12, 8), 4.0, 60, 5, 0.55, 0.8,
			NeonPalette.HOT_PINK, NeonPalette.CREAM, Color("#2a0f45"), 6, true,
			Color("#ff6b6b"), Color("#8a1f5c")))
	box.add_child(bar)
	return panel


func _on_shard_collected(_pos: Vector3, _combo: int, _points: int, _color: Color) -> void:
	_flash = 1.0


# ---------------------------------------------------------------- floor flow

func _update_objective() -> void:
	if hud == null:
		return
	if is_boss_floor:
		if unlocked:
			hud.set_objective("EXIT OPEN  FIND THE PORTAL", NeonPalette.MINT)
		elif boss:
			hud.set_objective("EXIT SEALED  DESTROY %s" % boss.boss_name, NeonPalette.HOT_PINK)
		else:
			hud.set_objective("EXIT SEALED  FIND THE BOSS ARENA", NeonPalette.HOT_PINK)
		return
	if not unlocked and enemies.quota_kills() >= kills_needed:
		_unlock_portal()
	if unlocked:
		hud.set_objective("EXIT OPEN  FIND THE PORTAL", NeonPalette.MINT)
	else:
		hud.set_objective("PURGE %d/%d TO OPEN THE EXIT" % [enemies.quota_kills(), kills_needed], NeonPalette.CREAM)


func _unlock_portal() -> void:
	unlocked = true
	_portal_sprite.texture = _tex_open
	(_portal_ring.material_override as StandardMaterial3D).albedo_color = NeonPalette.MINT
	_portal_light.light_color = NeonPalette.MINT
	_portal_light.light_energy = 2.6
	_portal_light.omni_range = 9.0
	if hud and not _shots:
		hud.show_banner("EXIT OPEN", NeonPalette.MINT)


func _save_run_score() -> void:
	Game.score = shards.score
	Game.best_combo = maxi(Game.best_combo, shards.best_combo)


func _enter_portal() -> void:
	_over = true
	player.input_enabled = false
	enemies.active = false
	projectiles.active = false
	_set_boss_active(false)
	_save_run_score()
	hud.show_banner("FLOOR CLEAR", NeonPalette.MINT)
	_flash = 1.0
	await get_tree().create_timer(0.8).timeout
	if not is_boss_floor:
		await _run_pick("floor", false)
		await get_tree().create_timer(0.5).timeout
	if Game.advance_floor():
		Game.goto_loading()
	else:
		_show_end_screen(Game.last_result)


func _on_player_died() -> void:
	if _over:
		return
	_over = true
	hud.show_banner("CORRUPTED", NeonPalette.HOT_PINK)
	enemies.active = false
	projectiles.active = false
	_set_boss_active(false)
	player.input_enabled = false
	_save_run_score()
	Game.end_run(false)
	await get_tree().create_timer(1.6).timeout
	_show_end_screen(Game.last_result)


func _show_end_screen(result: Dictionary) -> void:
	menu.visible = false
	if end_screen:
		end_screen.queue_free()
	end_screen = Control.new()
	end_screen.set_script(EndScreen)
	ui_layer.add_child(end_screen)
	end_screen.setup(result)
	end_screen.retry_pressed.connect(func():
		Game.retry_run()
		Game.goto_loading())
	end_screen.menu_pressed.connect(func(): Game.goto_menu())
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	end_screen.focus_first()


# ---------------------------------------------------------------- runtime

func _unhandled_input(event: InputEvent) -> void:
	if player == null or _over or pick_open:
		return
	if event.is_action_pressed("pause") or (menu.visible and event.is_action_pressed("ui_cancel")):
		_toggle_menu()
	elif event is InputEventMouseButton and event.pressed and not menu.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_device_changed(_dev: String) -> void:
	if menu != null and menu.visible:
		_menu_hint.text = _menu_hint_text()


func _menu_hint_text() -> String:
	var a := UiKit.prompt_badge("ui_cancel")
	var b := UiKit.prompt_badge("pause")
	return "%s CLOSE" % a if a == b else "%s OR %s CLOSE" % [a, b]


func _toggle_menu() -> void:
	if pick_open:
		return
	menu.visible = not menu.visible
	_set_paused(menu.visible)
	if menu.visible:
		_show_tab("graphics")
		_menu_hint.text = _menu_hint_text()
		(menu.find_child("Resume", true, false) as Control).grab_focus()


## Freezes (or resumes) the whole floor: player input, weapons, abilities, enemies, bolts, boss.
func _set_paused(paused: bool) -> void:
	player.input_enabled = not paused
	if not paused:
		player.swallow_until_release()
	weapons.active = not paused
	abilities.active = not paused
	enemies.active = not paused
	projectiles.active = not paused
	_set_boss_active(not paused)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


func _show_tab(tab: String) -> void:
	var lo := tab == "loadout"
	_gfx_page.visible = not lo
	_loadout_box.visible = lo
	if lo:
		LoadoutPage.build(_loadout_box, Game.loadout)


# ---------------------------------------------------------------- upgrade picks

## Builds the pick screen for a kind ("floor" or "ability") and returns it with its offers rng wired up.
func _make_pick_screen(kind: String, rng: RandomNumberGenerator) -> Control:
	var lo = Game.loadout
	var screen := Control.new()
	screen.set_script(UpgradePick)
	ui_layer.add_child(screen)
	if kind == "ability":
		var held: Array = lo.abilities
		screen.setup("NEW ABILITY", Defs.offer_abilities(rng, held, 2),
			func(): return Defs.offer_abilities(rng, held, 2), lo.rerolls_per_floor(), lo.first_free_slot() < 0)
	else:
		screen.setup("UPGRADE", Defs.offer(rng, lo.charms, 3),
			func(): return Defs.offer(rng, lo.charms, 3), lo.rerolls_per_floor(), false)
	return screen


## Opens the pick screen, waits for the choice, applies it. Same folder, same floor -> same offers.
func _run_pick(kind: String, resume: bool) -> void:
	pick_open = true
	menu.visible = false
	_set_paused(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Game.run_seed, Game.floor_index, "pick_" + kind])
	pick_screen = _make_pick_screen(kind, rng)
	var res: Array = await pick_screen.finished
	pick_screen.queue_free()
	pick_screen = null
	var id: String = res[0]
	if id != "":
		Game.loadout.apply(id, int(res[1]))
		player.apply_loadout()
		_apply_loadout_to_shards()
		var d: Dictionary = Defs.DEFS[id]
		hud.show_banner("%s %s" % [d["name"], "EQUIPPED" if d["kind"] != "item" else "ADDED"], d["color"])
	pick_open = false
	if resume:
		_set_paused(false)


func _run_ability_pick() -> void:
	await _run_pick("ability", true)


func _set_boss_active(on: bool) -> void:
	if boss and is_instance_valid(boss):
		boss.active = on


func _process(delta: float) -> void:
	if player == null:
		return
	if is_boss_floor and boss == null and not boss_down and not _over and not _shots and _player_in_arena():
		_start_boss()
	if not _anim_paused:
		_t += delta
	_animate(_t)
	_push_lights_to_shader()
	_flash = move_toward(_flash, 0.0, delta * 5.0)
	pixel_mat.set_shader_parameter("flash", _flash)
	if unlocked and not _over and not _shots and not _pick_pending and not pick_open:
		var d := Vector2(player.global_position.x - exit_pos.x, player.global_position.z - exit_pos.z)
		if d.length() < PORTAL_RADIUS:
			_enter_portal()


func _animate(t: float) -> void:
	for i in orbs.size():
		var o := orbs[i]
		var ph: float = o.get_meta("phase")
		o.position = o.get_meta("base") + Vector3(cos(t * 0.7 + ph) * 0.8, 0.4 * sin(t + ph), sin(t * 0.7 + ph) * 0.8)
	var spin := 2.4 if unlocked else 0.5
	_portal_ring.rotation = Vector3(PI * 0.5, t * spin, 0.0)
	var pulse := 1.0 + (0.08 if unlocked else 0.03) * sin(t * 5.0)
	_portal_sprite.scale = Vector3(pulse, pulse, pulse)


func _push_lights_to_shader() -> void:
	var max_l: int = Graphics.get_value("max_lights")
	var spill: bool = Graphics.get_value("light_spill")
	var pr := PackedVector4Array()
	var ce := PackedVector4Array()
	pr.resize(32)
	ce.resize(32)
	var n := 0
	for l in lights:
		if n >= max_l:
			break
		var p := l.global_position
		pr[n] = Vector4(p.x, p.y, p.z, l.omni_range)
		ce[n] = Vector4(l.light_color.r, l.light_color.g, l.light_color.b, l.light_energy)
		n += 1
	raycast_mat.set_shader_parameter("light_pos_range", pr)
	raycast_mat.set_shader_parameter("light_color_energy", ce)
	raycast_mat.set_shader_parameter("light_count", n if spill else 0)


## The pixel grid at the window's aspect: the preset's height, width follows the window so pixels stay square.
func _pixel_res() -> Vector2:
	var res := Graphics.effective_raycast_res()
	var vs := get_viewport().get_visible_rect().size
	if vs.y > 0.0:
		res.x = roundf(res.y * vs.x / vs.y)
	return res


func _on_graphics_changed() -> void:
	var res := _pixel_res()
	raycast_mat.set_shader_parameter("pixel_res", res)
	# The shared post filter owns palette + dithering; the raycaster just snaps to the same grid.
	raycast_mat.set_shader_parameter("color_levels", 255.0)
	raycast_mat.set_shader_parameter("dither_amount", 0.0)
	raycast_mat.set_shader_parameter("spill_strength", 1.0)
	if pixel_mat:
		pixel_mat.set_shader_parameter("pixel_res", res)
	var max_l: int = Graphics.get_value("max_lights")
	for i in lights.size():
		lights[i].visible = i < max_l
		lights[i].shadow_enabled = false # retro lighting: no soft shadows


# ---------------------------------------------------------------- screenshots

## A spot 2-3 cells from the exit with a clear straight view of it.
func _portal_view() -> Vector3:
	var e: Vector2i = floor_data["exit"]
	for k in [2, 3]:
		for d in DIRS8.slice(0, 4):
			var ok := true
			for s in range(1, k + 1):
				if not _is_open(e + d * s):
					ok = false
					break
			if ok:
				return _cell_pos(e + d * k, 0.05)
	return spawn_pos


## An open 3-wide, 3-deep stretch ahead of a cell of floor to line up one enemy of each family: [pos, look].
func _families_view() -> Array:
	var best_c: Vector2i = floor_data["spawn"]
	var best_d := Vector2i(1, 0)
	var best_n := -1
	for c in open_cells:
		for d in DIRS8.slice(0, 4):
			var side := Vector2i(-d.y, d.x)
			var n := 0
			for k in range(1, 4):
				for j in [-1, 0, 1]:
					if _is_open(c + d * k + side * j):
						n += 1
			if n > best_n:
				best_n = n
				best_c = c
				best_d = d
			if best_n == 9:
				break
		if best_n == 9:
			break
	return [_cell_pos(best_c, 0.05), _cell_pos(best_c + best_d * 3, 0.9)]


## Boss shots: a cell 3-4 steps from the arena center with a clear line to it: [pos, look].
func _boss_view() -> Array:
	var c := _arena_center_cell()
	var look := _cell_pos(c, 1.6)
	for k in [4, 3, 2]:
		for d in DIRS8.slice(0, 4):
			var cell: Vector2i = c + d * k
			if boss_arena.has_point(cell) and _is_open(cell) and cell != floor_data["exit"]:
				return [_cell_pos(cell, 0.05), look]
	return [spawn_pos, look]


## Screenshot helper: a mid-run loadout (6 items, 3 charms, 2 abilities).
func _debug_loadout() -> void:
	var lo = Game.loadout
	for id in ["cache", "cache", "overclock", "ssd", "checksum", "magnet", "threads", "mirror"]:
		lo.add_item(id)
	for id in ["zoom", "echo", "lucky"]:
		lo.equip_charm(id)
	lo.apply("undo")
	lo.apply("defrag")
	player.apply_loadout()
	_apply_loadout_to_shards()


## A plain glitch for the upgrade smoke tests.
func _smoke_mob(pos: Vector3) -> Node3D:
	var base: Dictionary = MobGen.FAMILIES["glitch"]
	var spec := {"family": "glitch", "hp": 20, "speed": base["speed"], "damage": 0, "points": 25,
		"color": base["color"], "scale": 1.0, "variant": "normal", "sprite_seed": 1}
	return enemies._make_mob(spec, pos, false)


## Runs melee, every ability, GLASS and a pick through the real scene code (prints SMOKE lines).
func _smoke_upgrades() -> void:
	Game.loadout = Loadout.new()
	player.apply_loadout()
	var view := _families_view()
	player.global_position = view[0]
	player.look_at_point(view[1])
	enemies.clear_all()
	weapons.active = true
	var fwd: Vector3 = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var front := _smoke_mob(player.global_position + fwd * 1.8)
	var behind := _smoke_mob(player.global_position - fwd * 1.8)
	var hp0: int = front.hp
	player.heal(0.0)
	weapons.melee_cool = 0.0
	print("SMOKE swing started ", weapons.swing())
	for i in 70:
		await get_tree().physics_frame
	print("SMOKE slice front hp ", hp0, " -> ", front.hp, " behind hp ", behind.hp, " (expect 20 -> 17, 20)")
	Game.loadout.melee = "mallet"
	weapons.melee_cool = 0.0
	weapons.swing()
	for i in 100:
		await get_tree().physics_frame
	print("SMOKE mallet front hp ", front.hp, " behind hp ", behind.hp, " (expect 11 -> ~, shockwave hits behind 20 -> 18)")
	Game.loadout.melee = "slice"
	enemies.clear_all()
	# Melee kill: +50% points and VAMPIRE heal.
	Game.loadout.equip_charm("vampire")
	var weak := _smoke_mob(player.global_position + fwd * 1.8)
	weak.hp = 2
	player.health = 50.0
	var score0: int = shards.score
	weapons.melee_cool = 0.0
	weapons.swing()
	for i in 70:
		await get_tree().physics_frame
	print("SMOKE melee kill score +", shards.score - score0, " (expect 37 x combo) hp ", player.health, " (expect 55)")
	# GLASS: x1.5 damage over many 1-damage hits, -30 max HP.
	Game.loadout.equip_charm("glass")
	player.apply_loadout()
	var dummy := _smoke_mob(player.global_position + fwd * 6.0)
	dummy.hp = 100
	for i in 10:
		apply_damage(dummy, 1, player.global_position)
	print("SMOKE glass dummy hp ", dummy.hp, " (expect 85) max hp ", player.max_health, " (expect 70)")
	Game.loadout = Loadout.new()
	player.apply_loadout()
	enemies.clear_all()
	# Every ability through the real runtime.
	var mob := _smoke_mob(player.global_position + fwd * 5.0)
	for id in Defs.ABILITY_IDS:
		Game.loadout.abilities = [id, ""]
		abilities._cd[0] = 0.0
		var before: Vector3 = player.global_position
		var ok: bool = abilities.use(0)
		for i in 40:
			await get_tree().physics_frame
		print("SMOKE ability ", id, " used ", ok, " moved ", snappedf(before.distance_to(player.global_position), 0.01),
			" cd ", snappedf(abilities.cooldown_left(0), 0.1), " decoy ", enemies.decoy_t > 0.0,
			" slow ", enemies.time_scale, " mob_moved ", snappedf(mob.global_position.distance_to(player.global_position + fwd * 5.0), 0.01))
		player.global_position = view[0]
	abilities.reset_effects()
	for i in 400:
		await get_tree().physics_frame
	print("SMOKE after defrag time_scale ", enemies.time_scale, " (expect 1.0)")
	# A floor pick through the real flow: press the first card.
	get_tree().create_timer(0.3).timeout.connect(func(): pick_screen._cards[0].pressed.emit())
	await _run_pick("floor", true)
	var lo = Game.loadout
	print("SMOKE pick items ", lo.items, " charms ", lo.charms, " pick_open ", pick_open, " input ", player.input_enabled)
	enemies.clear_all()
	# Back to screenshot mode's frozen state.
	player.input_enabled = false
	enemies.active = false
	projectiles.active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## One simulated gamepad tap (press + release) through the real input path.
func _pad_tap(button: JoyButton) -> void:
	for down in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		await get_tree().process_frame
		await get_tree().process_frame


## Gamepad focus + back handling through simulated joypad events (prints SMOKE lines).
func _smoke_pad() -> void:
	Inputs.last_device = "joypad"
	# Pause menu: Start opens it with focus on RESUME, d-pad moves focus, B closes.
	await _pad_tap(JOY_BUTTON_START)
	var f1 := get_viewport().gui_get_focus_owner()
	print("SMOKE pad pause open ", menu.visible, " focus ", f1.name if f1 else "none", " (expect true Resume)")
	await _pad_tap(JOY_BUTTON_DPAD_UP)
	var f2 := get_viewport().gui_get_focus_owner()
	print("SMOKE pad dpad up moved focus ", f2 != f1 and f2 != null, " to ", f2.name if f2 else "none")
	await _pad_tap(JOY_BUTTON_B)
	print("SMOKE pad B closes menu ", not menu.visible, " (expect true)")
	# B held through the close must not dash; a fresh press after release still does.
	await _pad_tap(JOY_BUTTON_START)
	var dashes := [0]
	var on_dash := func(): dashes[0] += 1
	player.dashed.connect(on_dash)
	var bev := InputEventJoypadButton.new()
	bev.button_index = JOY_BUTTON_B
	bev.pressed = true
	Input.parse_input_event(bev)
	for i in 12:
		await get_tree().physics_frame
	print("SMOKE pad B held through close: closed ", not menu.visible, " dashes ", dashes[0], " (expect true 0)")
	bev = InputEventJoypadButton.new()
	bev.button_index = JOY_BUTTON_B
	bev.pressed = false
	Input.parse_input_event(bev)
	for i in 6:
		await get_tree().process_frame
	bev = InputEventJoypadButton.new()
	bev.button_index = JOY_BUTTON_B
	bev.pressed = true
	Input.parse_input_event(bev)
	for i in 6:
		await get_tree().physics_frame
	print("SMOKE pad B after release dashes ", dashes[0], " (expect 1)")
	bev = InputEventJoypadButton.new()
	bev.button_index = JOY_BUTTON_B
	bev.pressed = false
	Input.parse_input_event(bev)
	await get_tree().process_frame
	player.dashed.disconnect(on_dash)
	# Ability pick with full slots: A on a card asks what to replace, B goes back, B again skips.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	Game.loadout.abilities = ["undo", "defrag"]
	pick_open = true
	_set_paused(true)
	pick_screen = _make_pick_screen("ability", rng)
	var res := []
	pick_screen.finished.connect(func(id: String, idx: int): res.append([id, idx]))
	await get_tree().process_frame
	await get_tree().process_frame
	var c0: Control = get_viewport().gui_get_focus_owner()
	print("SMOKE pad pick focus on first card ", c0 == pick_screen._cards[0])
	await _pad_tap(JOY_BUTTON_DPAD_RIGHT)
	print("SMOKE pad pick dpad right to card 2 ", get_viewport().gui_get_focus_owner() == pick_screen._cards[1])
	await _pad_tap(JOY_BUTTON_A)
	await get_tree().process_frame
	print("SMOKE pad pick A opens replace ", pick_screen._in_replace)
	await _pad_tap(JOY_BUTTON_B)
	await get_tree().process_frame
	print("SMOKE pad pick B backs out ", not pick_screen._in_replace, " done ", res.size())
	await _pad_tap(JOY_BUTTON_B)
	print("SMOKE pad pick B skips ", res, " (expect [[\"\", -1]])")
	pick_screen.queue_free()
	pick_screen = null
	pick_open = false
	# Aim assist: crosshair on an enemy -> true, empty wall -> false.
	var fwd: Vector3 = -player.camera.global_transform.basis.z
	var mob := _smoke_mob(player.global_position + fwd * 5.0)
	player.look_at_point(mob.global_position + Vector3(0, 0.8, 0))
	print("SMOKE aim assist on enemy ", weapons.crosshair_on_target(), " scale ", Inputs.assist_scale(true, "joypad"))
	enemies.clear_all()
	print("SMOKE aim assist off enemy ", weapons.crosshair_on_target(), " (expect false)")
	Game.loadout = Loadout.new()
	player.apply_loadout()
	player.input_enabled = false
	enemies.active = false
	projectiles.active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Inputs.last_device = "keyboard"


func _run_screenshots(_dir: String) -> void:
	player.input_enabled = false
	player.invuln = 99999.0
	enemies.active = false
	projectiles.active = false
	_anim_paused = true
	var pv := _portal_view()
	var shots := [
		# name, preset, collect N shards first, anim time, player pos, look target
		["low_spawn", "Low", 0, 1.0, spawn_pos, spawn_look],
		["medium_spawn", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["high_spawn", "High", 0, 1.0, spawn_pos, spawn_look],
		["combo_hud", "Medium", 6, 4.0, spawn_pos, spawn_look],
		["third_person", "Medium", 0, 4.0, spawn_pos, spawn_look],
		["portal", "Medium", 0, 2.0, pv, exit_pos + Vector3(0, 1.4, 0)],
		["theme_1", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["theme_2", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["theme_3", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["ui_kit", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["pause_menu", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["families", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["weapons", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["melee_swing", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["melee_mallet", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["hud_slots", "Medium", 3, 1.0, spawn_pos, spawn_look],
		["loadout_tab", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["upgrade_pick", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["replace_pick", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["ability_pick", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["pad_hud", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["pad_pause", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["pad_pick", "Medium", 0, 1.0, spawn_pos, spawn_look],
		["aspect_4x3", "Medium", 0, 1.0, spawn_pos, spawn_look],
	]
	if is_boss_floor:
		var bv := _boss_view()
		# The intro card covers the screen's middle band, so the camera pitches up to drop the boss below it.
		shots.append(["boss_intro", "Medium", 0, 1.0, bv[0], _cell_pos(_arena_center_cell(), 6.0)])
		shots.append(["boss_fight", "Medium", 0, 1.0, bv[0], bv[1]])
	shots.append(["end_screen", "Medium", 0, 1.0, spawn_pos, spawn_look])
	for s in shots:
		Graphics.set_preset(s[1])
		for i in s[2]:
			shards.debug_collect_one()
		if s[0] == "combo_hud":
			player.invuln = 0.0
			player.take_damage(85)
			player.invuln = 99999.0
		if s[0] == "third_person" and not player.third_person:
			player.toggle_view()
		if s[0] == "portal":
			if player.third_person:
				player.toggle_view()
			_unlock_portal()
			_update_objective()
		# Wall/floor palette variants (normally picked per floor by floorgen).
		var theme: int = int(String(s[0]).get_slice("_", 1)) if String(s[0]).begins_with("theme_") \
			else int(floor_data.get("theme", 0))
		raycast_mat.set_shader_parameter("theme", theme)
		kit_demo.visible = s[0] == "ui_kit"
		Inputs.last_device = "joypad" if String(s[0]).begins_with("pad_") else "keyboard"
		if s[0] == "aspect_4x3":
			get_window().size = Vector2i(1024, 768)
			for i in 10:
				await get_tree().process_frame
		menu.visible = s[0] == "pause_menu" or s[0] == "loadout_tab" or s[0] == "pad_pause" or s[0] == "aspect_4x3"
		if menu.visible:
			_menu_hint.text = _menu_hint_text()
		if menu.visible:
			_show_tab("loadout" if s[0] == "loadout_tab" else "graphics")
		if menu.visible:
			(menu.find_child("Resume", true, false) as Control).grab_focus()
		if kit_demo.visible:
			kit_demo.get_node("Box/btn_Options").grab_focus()
		if s[0] == "boss_intro":
			enemies.clear_all()
			projectiles.clear_all()
			# Earlier shots opened the portal; boss shots show the sealed state.
			unlocked = false
			_portal_sprite.texture = _tex_locked
			_start_boss()
			boss.debug_intro_pose()
		if s[0] == "boss_fight":
			hud.hide_boss_intro()
			boss.debug_fight_pose()
			hud.set_boss(boss, 0.85)
		if s[0] == "end_screen":
			_show_end_screen({"victory": false, "score": shards.score, "best_combo": shards.best_combo,
				"floor_reached": Game.floor_index + 1, "floors_total": Game.run_length(),
				"floor_name": Game.floor_name(Game.floor_index)})
		if s[0] == "melee_swing":
			_debug_loadout()
		if s[0] == "hud_slots":
			abilities.debug_set_cooldowns(0.0, 0.6)
		if s[0] == "upgrade_pick" or s[0] == "ability_pick" or s[0] == "replace_pick" or s[0] == "pad_pick":
			var prng := RandomNumberGenerator.new()
			prng.seed = hash([Game.run_seed, Game.floor_index, "shot_" + String(s[0])])
			if s[0] == "ability_pick" or s[0] == "pad_pick":
				Game.loadout.abilities = ["undo", "defrag"]
			pick_screen = _make_pick_screen("ability" if s[0] in ["ability_pick", "pad_pick"] else "floor", prng)
			if s[0] == "replace_pick":
				pick_screen._show_replace("static")
		_t = s[3]
		player.global_position = s[4]
		player.look_at_point(s[5])
		if s[0] == "families":
			var view := _families_view()
			player.global_position = view[0]
			player.look_at_point(view[1])
			enemies.debug_spawn_families(view[0], view[1] - view[0])
		if s[0] == "weapons":
			var view := _families_view()
			player.global_position = view[0]
			player.look_at_point(view[1])
			enemies.clear_all()
			var lineup: Array = enemies.debug_spawn_families(view[0], view[1] - view[0])
			var fwd: Vector3 = -player.camera.global_transform.basis.z
			var right: Vector3 = player.camera.global_transform.basis.x
			pickups.debug_add("weapon", "compress", view[0] + fwd * 3.2 + right * 1.5 + Vector3(0, 0.7, 0))
			pickups.debug_add("ammo", "", view[0] + fwd * 3.2 - right * 1.5 + Vector3(0, 0.7, 0))
			weapons.debug_showcase(lineup[lineup.size() / 2])
		if s[0] == "melee_swing" or s[0] == "melee_mallet":
			var mview := _families_view()
			player.global_position = mview[0]
			player.look_at_point(mview[1])
			enemies.clear_all()
			enemies.debug_spawn_families(mview[0], mview[1] - mview[0])
			Game.loadout.melee = "slice" if s[0] == "melee_swing" else "mallet"
			weapons.debug_swing_pose(0.7 if s[0] == "melee_swing" else 0.55)
		for i in (30 if s[0] == "third_person" else 8):
			await get_tree().process_frame
		await Game.save_shot(s[0] + ".png")
		if s[0] == "melee_swing" or s[0] == "melee_mallet":
			weapons.debug_swing_clear()
			enemies.clear_all()
		if s[0] == "melee_mallet":
			Game.loadout.melee = "slice"
		if s[0] == "hud_slots":
			abilities.debug_clear()
		if pick_screen != null:
			pick_screen.queue_free()
			pick_screen = null
		if s[0] == "aspect_4x3":
			get_window().size = Vector2i(1280, 720)
			menu.visible = false
			for i in 10:
				await get_tree().process_frame
		if s[0] == "pad_pick":
			Inputs.last_device = "keyboard"
			await _smoke_pad()
		if s[0] == "ability_pick":
			await _smoke_upgrades()
			Game.loadout = Loadout.new()
			player.apply_loadout()
			_apply_loadout_to_shards()
		if s[0] == "weapons":
			weapons.debug_clear()
			pickups.clear_all()
			enemies.clear_all()
		if s[0] == "boss_fight":
			player.invuln = 0.0
			boss.active = true
			projectiles.active = true
			enemies.active = true
			var seen := {}
			for i in 240:
				await get_tree().physics_frame
				seen[boss._current] = true
				player.invuln = 0.0
				player.health = 100.0
			print("SMOKE patterns seen ", seen.keys(), " phase ", boss.phase, " hp ", boss.hp, "/", boss.max_hp, " bolts ", projectiles.live_count(), " enemies ", enemies.enemies.size())
			var shots_fired := 0
			while boss and is_instance_valid(boss) and boss.is_alive() and shots_fired < 1500:
				var o: Vector3 = player.camera.global_position
				_shoot(o, (boss.center() - o).normalized())
				shots_fired += 1
			print("SMOKE killed after ", shots_fired, " shots; unlocked ", unlocked, " score ", shards.score, " boss_down ", boss_down)
			await get_tree().create_timer(1.6).timeout
			print("SMOKE boss freed ", boss == null)
	Graphics.set_preset("Medium")
	get_tree().quit()
