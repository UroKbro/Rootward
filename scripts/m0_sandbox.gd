extends Node3D

const NeonPalette := preload("res://scripts/palette.gd")
## Sandbox (M0 + M0.5): hybrid renderer in one retro "Neon Arcade" art style,
## plus the first taste of the loop: collect data shards, chain combos, chase score.
## - The level is a grid drawn by the raycast shader, which writes depth.
## - Boss core, orbs, crystals and shards are rasterized meshes/sprites occluded by raycast walls.
## - One shared pixel + palette filter (shaders/pixel_palette.gdshader) styles everything.
## - Graphics presets switch live from the Esc menu or keys 1/2/3.
##
## Screenshot mode (used for automated checks):
##   godot --path . -- --shots=/abs/output/dir

const RaycastShader := preload("res://shaders/raycast_world.gdshader")
const PlayerScript := preload("res://scripts/player.gd")
const PixelShader := preload("res://shaders/pixel_palette.gdshader")
const HudScript := preload("res://scripts/hud.gd")
const ShardsScript := preload("res://scripts/shards.gd")
const EnemiesScript := preload("res://scripts/enemies.gd")
const PixelFont := preload("res://fonts/Silkscreen-Regular.ttf")

const CELL := 3.0
const WALL_H := 3.0
# Digits are wall materials (1 brick, 2 metal, 3 data), "." is open floor.
const MAP := [
	"1111111111111111",
	"1..............1",
	"1..2..2....3...1",
	"1..............1",
	"1...111..111...1",
	"1...1......1...1",
	"1......22......1",
	"1...1......1...1",
	"1...111..111...1",
	"1..............1",
	"1..3....2....3.1",
	"1..............1",
	"1.11.33..33.11.1",
	"1..............1",
	"1..............1",
	"1111111111111111",
]

var player: CharacterBody3D
var raycast_mat: ShaderMaterial
var env: Environment
var boss_core: Node3D
var orbs: Array[Node3D] = []
var lights: Array[OmniLight3D] = []
var hud: Control
var menu: Control
var pixel_mat: ShaderMaterial
var shards: Node3D
var enemies: Node3D
const SPAWN_POS := Vector3(24.0, 0.05, 40.5)
var _t := 0.0
var _flash := 0.0
var _anim_paused := false


func _ready() -> void:
	_build_environment()
	_build_raycast_layer()
	_build_colliders()
	_build_modern_layer()
	_build_player()
	_build_shards()
	_build_enemies()
	_apply_pixel_font()
	_build_ui()
	Graphics.changed.connect(_on_graphics_changed)
	_on_graphics_changed()

	var shots_dir := _arg_value("--shots")
	if shots_dir != "":
		_run_screenshots(shots_dir)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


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
	var img := Image.create(MAP[0].length(), MAP.size(), false, Image.FORMAT_R8)
	for z in MAP.size():
		for x in MAP[z].length():
			var ch: String = MAP[z][x]
			var id := 0 if ch == "." else int(ch)
			img.set_pixel(x, z, Color8(id, 0, 0))
	var tex := ImageTexture.create_from_image(img)

	raycast_mat = ShaderMaterial.new()
	raycast_mat.shader = RaycastShader
	raycast_mat.set_shader_parameter("map_tex", tex)
	raycast_mat.set_shader_parameter("map_size", Vector2i(img.get_width(), img.get_height()))
	raycast_mat.set_shader_parameter("cell_size", CELL)
	raycast_mat.set_shader_parameter("wall_height", WALL_H)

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
	# Physics + shadow casters for the raycast walls. Colliders are invisible;
	# the shadow-only boxes let modern lights cast wall shadows onto modern meshes.
	var body := StaticBody3D.new()
	body.name = "LevelCollision"
	add_child(body)
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(CELL, WALL_H, CELL)
	for z in MAP.size():
		for x in MAP[z].length():
			if MAP[z][x] == ".":
				continue
			var center := Vector3((x + 0.5) * CELL, WALL_H * 0.5, (z + 0.5) * CELL)
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = Vector3(CELL, WALL_H, CELL)
			cs.shape = shape
			cs.position = center
			body.add_child(cs)
			var caster := MeshInstance3D.new()
			caster.mesh = box_mesh
			caster.position = center
			caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			add_child(caster)
	var size := Vector3(MAP[0].length() * CELL, 1.0, MAP.size() * CELL)
	for y in [-0.5, WALL_H + 0.5]:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		cs.position = Vector3(size.x * 0.5, y, size.z * 0.5)
		body.add_child(cs)


func _build_modern_layer() -> void:
	# Boss core: chunky low-poly shapes in flat palette colors with toon (banded)
	# lighting. It orbits the central pillar, so it keeps passing behind raycast walls.
	boss_core = Node3D.new()
	boss_core.name = "BossCore"
	add_child(boss_core)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.5
	tm.outer_radius = 0.95
	tm.rings = 8
	tm.ring_segments = 4
	ring.mesh = tm
	ring.material_override = _toon(NeonPalette.YELLOW)
	boss_core.add_child(ring)
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.42
	sm.height = 0.84
	sm.radial_segments = 6
	sm.rings = 3
	core.mesh = sm
	core.material_override = _toon(NeonPalette.HOT_PINK)
	boss_core.add_child(core)
	for i in 3:
		var eye := MeshInstance3D.new()
		var em := BoxMesh.new()
		em.size = Vector3(0.14, 0.14, 0.14)
		eye.mesh = em
		eye.material_override = _flat(NeonPalette.CREAM)
		eye.position = Vector3(cos(i * TAU / 3.0), 0.0, sin(i * TAU / 3.0)) * 0.45
		core.add_child(eye)
	boss_core.add_child(_make_light(NeonPalette.HOT_PINK, 2.5, 9.0, true))

	# Light orbs: pixel sprites that still tint the raycast walls in stepped bands.
	for i in NeonPalette.LOOT.size():
		var col: Color = NeonPalette.LOOT[i]
		var orb := Node3D.new()
		orb.add_child(NeonPalette.pixel_sprite(col, 0.06, "orb"))
		orb.add_child(_make_light(col, 1.8, 6.0, false))
		add_child(orb)
		orbs.append(orb)

	# Flat-shaded low-poly crystals.
	for pos in [Vector3(9.0, 0.0, 35.0), Vector3(39.0, 0.0, 35.0), Vector3(24.0, 0.0, 9.0)]:
		var crystal := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.9, 1.7, 0.9)
		crystal.mesh = pm
		crystal.material_override = _toon(NeonPalette.MINT)
		crystal.position = pos + Vector3(0, 0.85, 0)
		add_child(crystal)


## Flat color with hard two-tone (toon) lighting: no shine, no glow.
static func _toon(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = 1.0
	m.metallic = 0.0
	return m


static func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


func _make_light(color: Color, energy: float, range_m: float, boss: bool) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.set_meta("boss", boss)
	lights.append(l)
	return l


func _build_player() -> void:
	player = CharacterBody3D.new()
	player.set_script(PlayerScript)
	player.name = "Player"
	add_child(player)
	player.global_position = Vector3(24.0, 0.05, 40.5)
	player.look_at_point(Vector3(24.0, 1.6, 19.5))


func _build_shards() -> void:
	var open_cells: Array[Vector2i] = []
	for z in MAP.size():
		for x in MAP[z].length():
			if MAP[z][x] == ".":
				open_cells.append(Vector2i(x, z))
	shards = Node3D.new()
	shards.set_script(ShardsScript)
	shards.name = "Shards"
	add_child(shards)
	shards.setup(player, open_cells, CELL)


func _build_enemies() -> void:
	var open_cells: Array[Vector2i] = []
	for z in MAP.size():
		for x in MAP[z].length():
			if MAP[z][x] == ".":
				open_cells.append(Vector2i(x, z))
	enemies = Node3D.new()
	enemies.set_script(EnemiesScript)
	enemies.name = "Glitches"
	add_child(enemies)
	enemies.setup(player, open_cells, CELL)
	enemies.killed.connect(func(pos: Vector3, col: Color):
		shards.register(pos, col, 25, "GLITCH POP")
		_flash = 1.0)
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


func _on_player_died() -> void:
	hud.show_banner("CORRUPTED", NeonPalette.HOT_PINK)
	enemies.active = false
	player.input_enabled = false
	await get_tree().create_timer(1.6).timeout
	enemies.clear_all()
	shards.reset_run()
	player.global_position = SPAWN_POS
	player.velocity = Vector3.ZERO
	player.revive()
	player.input_enabled = not menu.visible
	enemies.active = true
	hud.show_banner("REBOOTED", NeonPalette.MINT)


## Silkscreen (OFL pixel font) as the default UI font, with smoothing off so it stays crisp.
func _apply_pixel_font() -> void:
	var font: FontFile = PixelFont.duplicate()
	font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	font.hinting = TextServer.HINTING_NONE
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	# The default theme reaches every Control, including ones under CanvasLayers.
	var theme := ThemeDB.get_default_theme()
	theme.default_font = font
	theme.default_font_size = 16
	ThemeDB.fallback_font = font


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
	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 1
	add_child(ui_layer)
	hud = Control.new()
	hud.set_script(HudScript)
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(hud)
	hud.setup(player, shards, enemies)
	shards.collected.connect(_on_shard_collected)

	menu = PanelContainer.new()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(NeonPalette.NIGHT, 0.92)
	panel_style.border_color = NeonPalette.HOT_PINK
	panel_style.set_border_width_all(4)
	panel_style.set_content_margin_all(20)
	menu.add_theme_stylebox_override("panel", panel_style)
	menu.set_anchors_preset(Control.PRESET_CENTER)
	menu.visible = false
	ui_layer.add_child(menu)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(340, 0)
	box.add_theme_constant_override("separation", 12)
	menu.add_child(box)
	var title := Label.new()
	title.text = "GRAPHICS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", NeonPalette.YELLOW)
	box.add_child(title)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	for p in Graphics.PRESET_ORDER:
		var b := Button.new()
		b.text = p
		b.custom_minimum_size = Vector2(96, 40)
		b.pressed.connect(Graphics.set_preset.bind(p))
		_style_button(b)
		row.add_child(b)
	var note := Label.new()
	note.text = "Presets change sharpness and effects,\nnever the art style."
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_color_override("font_color", NeonPalette.CREAM)
	box.add_child(note)
	var resume := Button.new()
	resume.text = "Resume"
	resume.custom_minimum_size = Vector2(0, 40)
	resume.pressed.connect(_toggle_menu)
	_style_button(resume)
	box.add_child(resume)


static func _style_button(b: Button) -> void:
	for state in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = NeonPalette.HOT_PINK if state == "hover" else (NeonPalette.YELLOW if state == "pressed" else Color("#4b1d7a"))
		sb.border_color = NeonPalette.CYAN
		sb.set_border_width_all(2 if state != "focus" else 3)
		sb.set_content_margin_all(8)
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", NeonPalette.NIGHT)
	b.add_theme_color_override("font_pressed_color", NeonPalette.NIGHT)


func _on_shard_collected(_pos: Vector3, _combo: int, _points: int, _color: Color) -> void:
	_flash = 1.0


# ---------------------------------------------------------------- runtime

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				_toggle_menu()
			KEY_1:
				Graphics.set_preset("Low")
			KEY_2:
				Graphics.set_preset("Medium")
			KEY_3:
				Graphics.set_preset("High")
	elif event is InputEventMouseButton and event.pressed and not menu.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _toggle_menu() -> void:
	menu.visible = not menu.visible
	player.input_enabled = not menu.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu.visible else Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if not _anim_paused:
		_t += delta
	_animate(_t)
	_push_lights_to_shader()
	_flash = move_toward(_flash, 0.0, delta * 5.0)
	pixel_mat.set_shader_parameter("flash", _flash)


func _animate(t: float) -> void:
	var pillar := Vector3(24.0, 1.6, 19.5)
	boss_core.position = pillar + Vector3(cos(t * 0.6) * 6.0, sin(t * 1.3) * 0.3, sin(t * 0.6) * 4.5)
	boss_core.rotation = Vector3(t * 0.9, t * 1.7, 0.0)
	for i in orbs.size():
		var a := t * (0.35 + 0.07 * i) + i * TAU / orbs.size()
		var r := 10.0 + 4.0 * sin(t * 0.3 + i)
		orbs[i].position = Vector3(24.0 + cos(a) * r, 1.2 + 0.6 * sin(t + i), 24.0 + sin(a) * r * 0.9)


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
	# The shared post filter now owns palette + dithering; the raycaster just snaps to the same grid.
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

func _arg_value(key: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return ""


func _run_screenshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	player.input_enabled = false
	_anim_paused = true
	var shots := [
		# name, preset, collect N shards first, anim time, player pos, look target
		["low_spawn", "Low", 0, 1.0, Vector3(24, 0.05, 40.5), Vector3(24, 1.6, 19.5)],
		["medium_spawn", "Medium", 0, 1.0, Vector3(24, 0.05, 40.5), Vector3(24, 1.6, 19.5)],
		["high_spawn", "High", 0, 1.0, Vector3(24, 0.05, 40.5), Vector3(24, 1.6, 19.5)],
		["occlusion_in_front", "High", 0, 2.6, Vector3(24, 0.05, 30.0), Vector3(24, 1.6, 19.5)],
		["occlusion_half_hidden", "High", 0, 6.33, Vector3(24, 0.05, 30.0), Vector3(24, 1.6, 19.5)],
		["combo_hud", "Medium", 6, 4.0, Vector3(6, 0.05, 6), Vector3(30, 1.4, 25)],
		["third_person", "Medium", 0, 4.0, Vector3(24, 0.05, 36), Vector3(24, 1.2, 19.5)],
	]
	for s in shots:
		Graphics.set_preset(s[1])
		for i in s[2]:
			shards.debug_collect_one()
		if s[0] == "combo_hud":
			player.invuln = 0.0
			player.take_damage(85)
			enemies.active = false
		if s[0] == "third_person" and not player.third_person:
			player.toggle_view()
		_t = s[3]
		player.global_position = s[4]
		player.look_at_point(s[5])
		for i in (30 if s[0] == "third_person" else 8):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path: String = dir.path_join(s[0] + ".png")
		img.save_png(path)
		print("SHOT ", path)
	Graphics.set_preset("Medium")
	get_tree().quit()
