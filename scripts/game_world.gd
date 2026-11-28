extends Node3D

const NeonPalette := preload("res://scripts/palette.gd")
## One floor of a run (game.tscn), built from Game.current_floor():
## - The level grid is drawn by the raycast shader (writes depth); colliders match it.
## - Rasterized layer: player body, shards, glitches, decorative orbs/crystals, the exit portal.
## - One shared pixel + palette filter (shaders/pixel_palette.gdshader) styles everything.
## - Exit portal unlocks at ceil(70%) of the floor's enemies killed; touching it goes up a floor.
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
const GameState := preload("res://scripts/game_state.gd")

const CELL := 3.0
const WALL_H := 3.0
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
	Graphics.set_era(float(Game.floor_index) / maxf(1.0, Game.run_length() - 1.0))

	_build_environment()
	_build_raycast_layer()
	_build_colliders()
	_build_decor()
	_build_portal()
	_build_player()
	_build_shards()
	_build_enemies()
	UiKit.apply_theme()
	_build_ui()
	Graphics.changed.connect(_on_graphics_changed)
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
	raycast_mat.set_shader_parameter("wall_height", WALL_H)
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
	box_mesh.size = Vector3(CELL, WALL_H, CELL)
	var shape := BoxShape3D.new()
	shape.size = Vector3(CELL, WALL_H, CELL)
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
			var center := Vector3((x + 0.5) * CELL, WALL_H * 0.5, (z + 0.5) * CELL)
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
	for y in [-0.5, WALL_H + 0.5]:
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
	enemies.killed.connect(func(pos: Vector3, col: Color, points: int, family: String):
		shards.register(pos, col, points, family.to_upper() + " DOWN")
		_flash = 1.0
		_update_objective())
	player.shoot_handler = _shoot
	player.died.connect(_on_player_died)
	player.damaged.connect(func(_a): _flash = 0.6)


## Hitscan: walls (level collision) stop the shot, then the nearest glitch along the ray takes it.
func _shoot(origin: Vector3, dir: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 80.0, 1, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var wall_dist := 80.0
	if hit:
		wall_dist = origin.distance_to(hit.position)
	return enemies.shoot(origin, dir, wall_dist)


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
	var gl := UiKit.label("GRAPHICS", 16, NeonPalette.VIOLET)
	gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(gl)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	for p in Graphics.PRESET_ORDER:
		var b := UiKit.button(p)
		b.custom_minimum_size = Vector2(104, 40)
		b.pressed.connect(Graphics.set_preset.bind(p))
		row.add_child(b)
	var note := UiKit.label("Presets change sharpness and effects,\nnever the art style.", 16, NeonPalette.CREAM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(note)
	var resume := UiKit.button("RESUME", NeonPalette.MINT)
	resume.name = "Resume"
	resume.pressed.connect(_toggle_menu)
	box.add_child(resume)
	var quit := UiKit.button("MAIN MENU", NeonPalette.CYAN)
	quit.pressed.connect(func(): Game.goto_menu())
	box.add_child(quit)

	# Screenshot-only overlay showing the UI kit.
	kit_demo = _build_kit_demo()
	kit_demo.visible = false
	ui_layer.add_child(kit_demo)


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
	_save_run_score()
	hud.show_banner("FLOOR CLEAR", NeonPalette.MINT)
	_flash = 1.0
	await get_tree().create_timer(0.8).timeout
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
	if player == null or _over:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			_toggle_menu()
	elif event is InputEventMouseButton and event.pressed and not menu.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _toggle_menu() -> void:
	menu.visible = not menu.visible
	player.input_enabled = not menu.visible
	enemies.active = not menu.visible
	projectiles.active = not menu.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu.visible else Input.MOUSE_MODE_CAPTURED
	if menu.visible:
		(menu.find_child("Resume", true, false) as Control).grab_focus()


func _process(delta: float) -> void:
	if player == null:
		return
	if not _anim_paused:
		_t += delta
	_animate(_t)
	_push_lights_to_shader()
	_flash = move_toward(_flash, 0.0, delta * 5.0)
	pixel_mat.set_shader_parameter("flash", _flash)
	if unlocked and not _over and not _shots:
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


func _on_graphics_changed() -> void:
	var res := Graphics.effective_raycast_res()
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
		["end_screen", "Medium", 0, 1.0, spawn_pos, spawn_look],
	]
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
		menu.visible = s[0] == "pause_menu"
		if menu.visible:
			(menu.find_child("Resume", true, false) as Control).grab_focus()
		if kit_demo.visible:
			kit_demo.get_node("Box/btn_Options").grab_focus()
		if s[0] == "end_screen":
			_show_end_screen({"victory": false, "score": shards.score, "best_combo": shards.best_combo,
				"floor_reached": Game.floor_index + 1, "floors_total": Game.run_length(),
				"floor_name": Game.floor_name(Game.floor_index)})
		_t = s[3]
		player.global_position = s[4]
		player.look_at_point(s[5])
		if s[0] == "families":
			var view := _families_view()
			player.global_position = view[0]
			player.look_at_point(view[1])
			enemies.debug_spawn_families(view[0], view[1] - view[0])
		for i in (30 if s[0] == "third_person" else 8):
			await get_tree().process_frame
		await Game.save_shot(s[0] + ".png")
	Graphics.set_preset("Medium")
	get_tree().quit()
