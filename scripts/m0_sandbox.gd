extends Node3D
## Milestone M0: hybrid renderer test.
## - The level is a grid drawn by the raycast shader (old layer) which writes depth.
## - Bosses / orbs / props are ordinary meshes (new layer) occluded by raycast walls.
## - Graphics presets switch live from the Esc menu or keys 1/2/3; [ and ] scrub the era gradient.
##
## Screenshot mode (used for automated checks):
##   godot --path . -- --shots=/abs/output/dir

const RaycastShader := preload("res://shaders/raycast_world.gdshader")
const PlayerScript := preload("res://scripts/player.gd")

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
var hud: Label
var menu: Control
var _t := 0.0
var _anim_paused := false


func _ready() -> void:
	_build_environment()
	_build_raycast_layer()
	_build_colliders()
	_build_modern_layer()
	_build_player()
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
	env.background_color = Color(0.02, 0.01, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.3, 0.4)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# Glow threshold is high so only emissive modern-layer objects bloom,
	# keeping the raycast layer crisp.
	env.glow_hdr_threshold = 1.2
	env.glow_intensity = 0.9
	env.glow_bloom = 0.05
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
	# Boss core: a full-res, lit, glowing mesh that orbits the central pillar,
	# so it keeps passing behind raycast geometry (the main thing M0 has to prove).
	boss_core = Node3D.new()
	boss_core.name = "BossCore"
	add_child(boss_core)
	var torus := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.45
	tm.outer_radius = 0.9
	tm.rings = 48
	tm.ring_segments = 24
	torus.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.2, 0.35)
	mat.metallic = 0.8
	mat.roughness = 0.25
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.25, 0.4)
	mat.emission_energy_multiplier = 1.6
	mat.rim_enabled = true
	mat.rim = 0.6
	torus.material_override = mat
	boss_core.add_child(torus)
	var inner := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.7
	inner.mesh = sm
	var imat := StandardMaterial3D.new()
	imat.albedo_color = Color(1, 0.9, 0.6)
	imat.emission_enabled = true
	imat.emission = Color(1, 0.8, 0.4)
	imat.emission_energy_multiplier = 3.0
	inner.material_override = imat
	boss_core.add_child(inner)
	var core_light := _make_light(Color(1.0, 0.35, 0.45), 2.5, 9.0, true)
	boss_core.add_child(core_light)

	# Ability-style light orbs: smaller lights that wander through the level.
	var colors := [Color(0.3, 0.8, 1.0), Color(0.5, 1.0, 0.4), Color(1.0, 0.7, 0.2),
		Color(0.8, 0.4, 1.0), Color(0.3, 1.0, 0.9), Color(1.0, 0.4, 0.2)]
	for i in colors.size():
		var orb := Node3D.new()
		var om := MeshInstance3D.new()
		var osm := SphereMesh.new()
		osm.radius = 0.18
		osm.height = 0.36
		om.mesh = osm
		var omat := StandardMaterial3D.new()
		omat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		omat.albedo_color = colors[i] * 2.5
		om.material_override = omat
		orb.add_child(om)
		orb.add_child(_make_light(colors[i], 1.6, 6.0, false))
		add_child(orb)
		orbs.append(orb)

	# A few lit props on the floor, to show modern meshes sitting in the retro world.
	var prop_mat := StandardMaterial3D.new()
	prop_mat.albedo_color = Color(0.55, 0.6, 0.7)
	prop_mat.metallic = 0.6
	prop_mat.roughness = 0.35
	for pos in [Vector3(9.0, 0.0, 35.0), Vector3(39.0, 0.0, 35.0), Vector3(24.0, 0.0, 9.0)]:
		var crystal := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.8, 1.6, 0.8)
		crystal.mesh = pm
		crystal.material_override = prop_mat
		crystal.position = pos + Vector3(0, 0.8, 0)
		add_child(crystal)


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


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(12, 8)
	hud.add_theme_color_override("font_color", Color(1, 1, 1))
	hud.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(hud)

	menu = PanelContainer.new()
	menu.set_anchors_preset(Control.PRESET_CENTER)
	menu.visible = false
	layer.add_child(menu)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 10)
	menu.add_child(box)
	var title := Label.new()
	title.text = "Graphics"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	for p in Graphics.PRESET_ORDER:
		var b := Button.new()
		b.text = p
		b.custom_minimum_size = Vector2(90, 36)
		b.pressed.connect(Graphics.set_preset.bind(p))
		row.add_child(b)
	var era_label := Label.new()
	era_label.text = "Era preview (retro to modern)"
	box.add_child(era_label)
	var era := HSlider.new()
	era.min_value = 0.0
	era.max_value = 1.0
	era.step = 0.01
	era.value = Graphics.era
	era.value_changed.connect(Graphics.set_era)
	Graphics.changed.connect(func(): era.set_value_no_signal(Graphics.era))
	box.add_child(era)
	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(_toggle_menu)
	box.add_child(resume)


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
			KEY_BRACKETLEFT:
				Graphics.set_era(Graphics.era - 0.1)
			KEY_BRACKETRIGHT:
				Graphics.set_era(Graphics.era + 0.1)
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
	hud.text = "Rootward M0   Graphics: %s   FPS %d   Era %.1f\nWASD move  Space jump  Shift dash  1/2/3 preset  [ ] era  Esc menu" % [
		Graphics.preset, Engine.get_frames_per_second(), Graphics.era]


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
	raycast_mat.set_shader_parameter("pixel_res", Graphics.effective_raycast_res())
	raycast_mat.set_shader_parameter("color_levels", Graphics.effective_color_levels())
	raycast_mat.set_shader_parameter("dither_amount", lerpf(0.55, 0.15, Graphics.era))
	raycast_mat.set_shader_parameter("spill_strength", lerpf(0.6, 1.4, Graphics.era))
	env.glow_enabled = Graphics.get_value("glow")
	var shadows: String = Graphics.get_value("shadows")
	var max_l: int = Graphics.get_value("max_lights")
	for i in lights.size():
		var l := lights[i]
		l.visible = i < max_l
		var is_boss: bool = l.get_meta("boss")
		l.shadow_enabled = shadows == "all" or (shadows == "bosses" and is_boss)
		l.shadow_blur = 1.5 if shadows == "all" else 0.5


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
		# name, preset, era, anim time, player pos, look target
		["low_spawn", "Low", 0.0, 1.0, Vector3(24, 0.05, 40.5), Vector3(24, 1.6, 19.5)],
		["medium_spawn", "Medium", 0.0, 1.0, Vector3(24, 0.05, 40.5), Vector3(24, 1.6, 19.5)],
		["high_spawn", "High", 0.0, 1.0, Vector3(24, 0.05, 40.5), Vector3(24, 1.6, 19.5)],
		# The occlusion test: boss core in front of, half behind, and fully behind the pillar.
		["occlusion_in_front", "High", 0.0, 2.6, Vector3(24, 0.05, 30.0), Vector3(24, 1.6, 19.5)],
		["occlusion_half_hidden", "High", 0.0, 6.33, Vector3(24, 0.05, 30.0), Vector3(24, 1.6, 19.5)],
		["occlusion_fully_hidden", "High", 0.0, 7.85, Vector3(24, 0.05, 30.0), Vector3(24, 1.6, 19.5)],
		["era_retro", "Medium", 0.0, 4.0, Vector3(6, 0.05, 6), Vector3(30, 1.4, 25)],
		["era_modern", "Medium", 1.0, 4.0, Vector3(6, 0.05, 6), Vector3(30, 1.4, 25)],
	]
	for s in shots:
		Graphics.set_preset(s[1])
		Graphics.set_era(s[2])
		_t = s[3]
		player.global_position = s[4]
		player.look_at_point(s[5])
		for i in 8:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path: String = dir.path_join(s[0] + ".png")
		img.save_png(path)
		print("SHOT ", path)
	Graphics.set_preset("Medium")
	get_tree().quit()
