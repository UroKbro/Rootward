extends Control
## The start screen and the menu's living backdrop: a slow raycast fly-through of a demo floor (floorgen with a
## fixed seed, drawn by the real raycast shader and the shared pixel filter), procedural file-name glyph rain,
## and the ROOTWARD logo that boots in letter by letter with palette cycling.
##   phase "title": logo + PRESS ANY BUTTON (signal `pressed` on key / pad button / click)
##   phase "menu":  just the fly-through, dimmed, with the rain
## The glyph rain is made of syllables, never real file names. Cheap: one quad, no physics, one 3D camera.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Floorgen := preload("res://scripts/world/floorgen.gd")
const RaycastShader := preload("res://shaders/raycast_world.gdshader")
const PixelShader := preload("res://shaders/pixel_palette.gdshader")
const Inputs := preload("res://scripts/input_setup.gd")

signal pressed

const DEMO_SEED := 20260428
const CELL := 3.0
const CAM_Y := 1.45
const SPEED := 2.2 ## m/s along the path
const LOOK_AHEAD := 5.0 ## m
const LOGO := "ROOTWARD"
const LETTER_STEP := 0.16 ## seconds between letters
const BOOT_DELAY := 0.35
const LOGO_SIZE := 112
const CYCLE := [NeonPalette.HOT_PINK, NeonPalette.ORANGE, NeonPalette.YELLOW, NeonPalette.MINT,
		NeonPalette.CYAN, NeonPalette.VIOLET]
const GLITCH := "01#$%&@?<>/\\"
const SYL_A := ["ka", "zo", "mi", "tru", "vex", "nol", "bru", "qua", "sel", "dor", "pix", "lum"]
const SYL_B := ["ro", "ta", "ne", "xi", "mo", "lu", "ba", "ke", "fi", "zu"]
const EXTS := ["dat", "bin", "pk", "obj", "log", "tmp", "sys", "nfo"]

var phase := "title"
var logo_alpha := 1.0
var logo_center := Vector2(640, 110) ## where the logo is drawn (main_menu sets it to its title label)
var t := 0.0

var _mat: ShaderMaterial
var _cam: Camera3D
var _path: Array[Vector3] = []
var _seg: Array[float] = [] ## cumulative length at each path point
var _s := 0.0
var _yaw := 0.0
var _dim: ColorRect
var _overlay: Control
var _rain: Array = []
var _gate := true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_world()
	_dim = ColorRect.new() # under the pixel filter, so the dimmed picture still lands on palette colors
	_dim.color = Color(NeonPalette.NIGHT, 0.25)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)
	_build_post()
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 22:
		_rain.append({"x": rng.randf(), "y": rng.randf() * 2.0, "speed": 40.0 + rng.randf() * 90.0,
			"text": _fake_name(rng), "c": rng.randi() % 3})
	set_phase("title")


## A made-up file name from syllables ("kozo.bin"): procedural, so it can never match a real file.
static func _fake_name(rng: RandomNumberGenerator) -> String:
	return "%s%s%s.%s" % [SYL_A[rng.randi() % SYL_A.size()], SYL_B[rng.randi() % SYL_B.size()],
		SYL_A[rng.randi() % SYL_A.size()], EXTS[rng.randi() % EXTS.size()]]


# ------------------------------------------------------------------ the demo world

func _build_world() -> void:
	var f := Floorgen.generate({"file_count": 60}, 0, 3, DEMO_SEED)
	var map: PackedStringArray = f["map"]
	var ms: Vector2i = f["size"]
	var img := Image.create(ms.x, ms.y, false, Image.FORMAT_R8)
	for z in map.size():
		for x in map[z].length():
			var ch: String = map[z][x]
			img.set_pixel(x, z, Color8(0 if ch == "." else int(ch), 0, 0))
	_mat = ShaderMaterial.new()
	_mat.shader = RaycastShader
	_mat.set_shader_parameter("map_tex", ImageTexture.create_from_image(img))
	_mat.set_shader_parameter("map_size", ms)
	_mat.set_shader_parameter("cell_size", CELL)
	_mat.set_shader_parameter("wall_height", 3.0)
	_mat.set_shader_parameter("wall_tile_height", 3.0)
	_mat.set_shader_parameter("theme", 0)
	_mat.set_shader_parameter("color_levels", 255.0)
	_mat.set_shader_parameter("dither_amount", 0.0)
	_mat.set_shader_parameter("light_count", 0)
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0
	add_child(mi)
	_cam = Camera3D.new()
	_cam.fov = 80.0
	_cam.far = 120.0
	add_child(_cam)
	_cam.make_current()
	var route := _route(map, f["spawn"], f["exit"])
	for c in route:
		_path.append(Vector3((c.x + 0.5) * CELL, CAM_Y, (c.y + 0.5) * CELL))
	# Forward and back, so the loop never jumps.
	for i in range(route.size() - 2, 0, -1):
		_path.append(_path[i])
	var acc := 0.0
	_seg.append(0.0)
	for i in range(1, _path.size()):
		acc += _path[i].distance_to(_path[i - 1])
		_seg.append(acc)
	_place(0.0, true)


## Shortest open-cell route (BFS) from a to b.
static func _route(map: PackedStringArray, a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var prev := {a: a}
	var q: Array[Vector2i] = [a]
	var head := 0
	while head < q.size():
		var c := q[head]
		head += 1
		if c == b:
			break
		for d in Floorgen.DIRS:
			var n: Vector2i = c + d
			if n.y < 0 or n.y >= map.size() or n.x < 0 or n.x >= map[n.y].length() or prev.has(n) or map[n.y][n.x] != ".":
				continue
			prev[n] = c
			q.append(n)
	var out: Array[Vector2i] = []
	if not prev.has(b):
		return [a, a + Vector2i(0, 0)]
	var cur := b
	while cur != a:
		out.push_front(cur)
		cur = prev[cur]
	out.push_front(a)
	return out


func _at(s: float) -> Vector3:
	var total: float = _seg[_seg.size() - 1]
	if total <= 0.01:
		return _path[0]
	s = fposmod(s, total)
	var i := 1
	while i < _seg.size() - 1 and _seg[i] < s:
		i += 1
	var k := inverse_lerp(_seg[i - 1], _seg[i], s)
	return _path[i - 1].lerp(_path[i], clampf(k, 0.0, 1.0))


func _place(delta: float, snap := false) -> void:
	_s += delta * SPEED
	var p := _at(_s)
	var look := _at(_s + LOOK_AHEAD)
	var want := atan2(-(look.x - p.x), -(look.z - p.z))
	_yaw = want if snap else lerp_angle(_yaw, want, clampf(delta * 1.6, 0.0, 1.0))
	_cam.position = p + Vector3(0, 0.06 * sin(_s * 2.0), 0)
	_cam.rotation = Vector3(0.0, _yaw, 0.0)
	var res := Graphics.effective_raycast_res()
	var vs := get_viewport().get_visible_rect().size
	if vs.y > 0.0:
		res.x = roundf(res.y * vs.x / vs.y)
	_mat.set_shader_parameter("pixel_res", res)
	var pm := _overlay_mat
	if pm:
		pm.set_shader_parameter("pixel_res", res)


var _overlay_mat: ShaderMaterial


func _build_post() -> void:
	var post := ColorRect.new()
	post.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_mat = ShaderMaterial.new()
	_overlay_mat.shader = PixelShader
	_overlay_mat.set_shader_parameter("palette", NeonPalette.as_vec3_array())
	_overlay_mat.set_shader_parameter("palette_size", NeonPalette.COLORS.size())
	post.material = _overlay_mat
	add_child(post)


# ------------------------------------------------------------------ phases and input

func set_phase(p: String) -> void:
	phase = p
	_dim.color = Color(NeonPalette.NIGHT, 0.25 if p == "title" else 0.55)
	if p == "title":
		Audio.sfx("title_boot")
		logo_alpha = 1.0
		t = 0.0
		_gate = true


## All letters in (skips the boot-in).
func boot_done() -> void:
	t = maxf(t, BOOT_DELAY + LETTER_STEP * LOGO.length() + 0.4)


func press() -> void:
	if phase != "title":
		return
	pressed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if phase != "title" or _gate:
		return
	var hit := false
	if event is InputEventKey:
		hit = event.pressed and not event.echo
	elif event is InputEventJoypadButton or event is InputEventMouseButton or event is InputEventScreenTouch:
		hit = event.pressed
	if hit:
		get_viewport().set_input_as_handled()
		press()


func _process(delta: float) -> void:
	t += delta
	_place(delta)
	if _gate:
		# Ignore a button that is still held from before the screen opened.
		var held := Input.is_action_pressed("ui_accept") or Input.is_action_pressed("ui_cancel") \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		_gate = Inputs.gate_step(true, held) or t < 0.2
	for r in _rain:
		r["y"] = float(r["y"]) + delta * float(r["speed"]) / 720.0
	_overlay.queue_redraw()


# ------------------------------------------------------------------ drawing

func _font() -> Font:
	return ThemeDB.fallback_font


## Letters of the logo that are in by now (0..8) and the glitch phase of the newest one.
static func letters_in(time: float) -> int:
	return clampi(int((time - BOOT_DELAY) / LETTER_STEP) + 1, 0, LOGO.length())


func _draw_overlay() -> void:
	var sz := _overlay.size
	var font := _font()
	_draw_rain(sz, font)
	if phase != "title" or logo_alpha <= 0.01:
		return
	var n := letters_in(t)
	var fs := LOGO_SIZE
	var widths: Array[float] = []
	var total := 0.0
	for ch in LOGO:
		var w := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 4.0
		widths.append(w)
		total += w
	var x := logo_center.x - total * 0.5
	var base_y := logo_center.y + fs * 0.35
	var shift := int(t * 6.0)
	for i in n:
		var age := t - (BOOT_DELAY + LETTER_STEP * i)
		var ch := String(LOGO[i])
		var col: Color = CYCLE[(i + shift) % CYCLE.size()]
		var yoff := 0.0
		if age < 0.18:
			ch = String(GLITCH[(int(t * 40.0) + i * 3) % GLITCH.length()]) # decoding
			col = NeonPalette.CREAM
			yoff = -10.0 * (1.0 - age / 0.18)
		var a := logo_alpha
		draw_string_outline_at(font, Vector2(x, base_y + yoff), ch, fs, Color(NeonPalette.NIGHT, a), 24)
		draw_string_at(font, Vector2(x + 4, base_y + yoff + 6), ch, fs, Color(UiKit.PURPLE, a))
		draw_string_at(font, Vector2(x, base_y + yoff), ch, fs, Color(col, a))
		x += widths[i]
	var done := n >= LOGO.length() and t > BOOT_DELAY + LETTER_STEP * LOGO.length() + 0.3
	if done:
		var sub := "fight your way to the root"
		var k := clampf((t - (BOOT_DELAY + LETTER_STEP * LOGO.length() + 0.3)) / 0.5, 0.0, 1.0)
		var sw := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		draw_string_outline_at(font, Vector2(logo_center.x - sw * 0.5, logo_center.y + fs * 0.35 + 44), sub, 24, Color(NeonPalette.NIGHT, k * logo_alpha), 8)
		draw_string_at(font, Vector2(logo_center.x - sw * 0.5, logo_center.y + fs * 0.35 + 44), sub, 24, Color(NeonPalette.CREAM, k * logo_alpha))
		if int(t * 2.2) % 2 == 0:
			var msg := "PRESS ANY BUTTON"
			var mw := font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x
			var p := Vector2(sz.x * 0.5 - mw * 0.5, sz.y * 0.82)
			draw_string_outline_at(font, p, msg, 32, Color(NeonPalette.NIGHT, logo_alpha), 12)
			draw_string_at(font, p, msg, 32, Color(NeonPalette.YELLOW, logo_alpha))
		var priv := "Read-only. Nothing leaves this computer."
		var pw := font.get_string_size(priv, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string_outline_at(font, Vector2(sz.x * 0.5 - pw * 0.5, sz.y - 28), priv, 16, Color(NeonPalette.NIGHT, logo_alpha), 6)
		draw_string_at(font, Vector2(sz.x * 0.5 - pw * 0.5, sz.y - 28), priv, 16, Color(NeonPalette.MINT, logo_alpha))


func draw_string_at(font: Font, p: Vector2, s: String, fs: int, c: Color) -> void:
	_overlay.draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func draw_string_outline_at(font: Font, p: Vector2, s: String, fs: int, c: Color, outline: int) -> void:
	_overlay.draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, c)


## Falling columns of made-up file names, one character per 20 px, bright head and a fading trail.
func _draw_rain(sz: Vector2, font: Font) -> void:
	var cols := [NeonPalette.VIOLET, NeonPalette.CYAN, NeonPalette.HOT_PINK]
	for r in _rain:
		var txt: String = r["text"]
		var x: float = floorf(float(r["x"]) * (sz.x - 24.0) / 24.0) * 24.0 + 8.0
		var head: float = fposmod(float(r["y"]), 2.0) * (sz.y + 400.0) - 200.0
		for i in txt.length():
			var y := head - (txt.length() - 1 - i) * 20.0
			if y < -20.0 or y > sz.y + 20.0:
				continue
			var fade := float(i + 1) / txt.length()
			var c: Color = NeonPalette.CREAM if i == txt.length() - 1 else cols[r["c"]]
			_overlay.draw_string(font, Vector2(x, y), String(txt[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(c, 0.18 + 0.4 * fade))
