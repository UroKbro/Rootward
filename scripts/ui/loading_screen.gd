extends Control
## Loading screen (loading.tscn). New run: 1 SCANNING (threaded, live entry count),
## 2 MAPPING FLOORS, 3 WRITING THE STORY (Game.generate_bible hook), 4 BUILDING FLOOR.
## Between floors: just "BUILDING FLOOR n". Heavy work runs on a Thread; the main thread
## only polls, so the window never freezes. --shots=DIR saves loading.png on a new run.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Backdrop := preload("res://scripts/ui/backdrop.gd")
const Scanner := preload("res://scripts/world/scanner.gd")

const TIPS := [
	"TIP: CHAIN SHARDS AND KILLS WITHIN 2.5 S TO GROW YOUR COMBO",
	"TIP: THE EXIT PORTAL OPENS ONCE 70% OF THE FLOOR IS PURGED",
	"TIP: EVERY THIRD FLOOR AND THE ROOT HOLD A BOSS",
	"TIP: SAME FOLDER, SAME LAYOUT. NEW FOLDER, NEW RUN",
	"TIP: ROOTWARD ONLY READS NAMES AND SIZES, NEVER YOUR FILES",
	"TIP: SHIFT DASHES. IT RECHARGES IN 1.5 S",
	"TIP: PRESS V FOR THE THIRD PERSON CAMERA",
]
const MIN_STEP := 0.35 # seconds each step stays on screen, so it can be read
const SHARD := [
	"....X....",
	"...XHX...",
	"..XHXXX..",
	".XHXXXXX.",
	"XHXXXXXXX",
	".XXXXXXX.",
	"..XXXXX..",
	"...XXX...",
	"....X....",
]

var _folder: Label
var _step: Label
var _step_no: Label
var _tip: Label
var _bar: Control
var _sprite: Control
var _target := 0.0
var _shown := 0.0
var _t := 0.0
var _tip_i := 0
var _thread: Thread
var _mutex := Mutex.new()
var _scan_count := 0


func _ready() -> void:
	UiKit.apply_theme()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(Backdrop.new())
	_build()
	_tip_i = int(Time.get_ticks_msec() / 1000) % TIPS.size()
	_tip.text = TIPS[_tip_i]
	if Game.needs_scan:
		await _new_run()
	else:
		await _next_floor()
	Game.needs_scan = false
	Game.goto_game()


func _exit_tree() -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()


func _build() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.CYAN))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(720, 0)
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	box.add_child(head)
	_sprite = Control.new()
	_sprite.custom_minimum_size = Vector2(9 * 6, 9 * 6)
	_sprite.draw.connect(_draw_shard)
	head.add_child(_sprite)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	_folder = UiKit.label(_folder_name(), 32, NeonPalette.YELLOW)
	_folder.clip_text = true
	titles.add_child(_folder)
	_step_no = UiKit.label("", 16, NeonPalette.VIOLET)
	titles.add_child(_step_no)

	_step = UiKit.label("", 24, NeonPalette.CREAM)
	box.add_child(_step)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(0, 32)
	_bar.draw.connect(_draw_bar)
	box.add_child(_bar)
	_tip = UiKit.label("", 16, NeonPalette.MINT)
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_tip)


func _folder_name() -> String:
	var p: String = Game.root_path
	var n := p.get_file() if p.get_file() != "" else p
	if n.begins_with("."):
		return "HIDDEN"
	return n.to_upper()


func _process(delta: float) -> void:
	_t += delta
	_shown = move_toward(_shown, _target, delta * 1.5)
	_tip.text = TIPS[(_tip_i + int(_t / 2.5)) % TIPS.size()]
	_bar.queue_redraw()
	_sprite.queue_redraw()


# ------------------------------------------------------------------ pipeline

func _new_run() -> void:
	var path: String = Game.root_path
	# 1: scan in a worker thread (Scanner is pure static code).
	_set_step(1, 4, "SCANNING")
	var t0 := _now()
	_thread = Thread.new()
	_thread.start(func(): return Scanner.scan_with_progress(path, _on_scan_progress))
	while _thread.is_alive():
		_mutex.lock()
		var n := _scan_count
		_mutex.unlock()
		_step.text = "SCANNING  %d ENTRIES" % n
		_target = 0.5 * (1.0 - exp(-float(n) / 4000.0))
		await get_tree().process_frame
	var tree: Dictionary = _thread.wait_to_finish()
	_thread = null
	_step.text = "SCANNING  %d ENTRIES" % _scan_count
	_target = 0.5
	await _hold(t0)

	# 2: pick the run path (deepest folder -> root).
	_set_step(2, 4, "MAPPING FLOORS")
	t0 = _now()
	Game.begin_run(path, tree)
	Game.apply_start_floor()
	_step.text = "MAPPING FLOORS  %d FLOORS TO THE ROOT" % Game.run_length()
	_target = 0.65
	await _hold(t0)

	# 3: flavor text (Task 7 replaces the hook's body with the local model).
	_set_step(3, 4, "WRITING THE STORY")
	t0 = _now()
	Game.generate_bible()
	_target = 0.8
	if Game.shots_dir != "":
		for i in 12:
			await get_tree().process_frame
		await Game.save_shot("loading.png")
	await _hold(t0)

	# 4: generate the first floor off the main thread.
	_set_step(4, 4, "BUILDING FLOOR")
	t0 = _now()
	await _build_floor_threaded()
	_target = 1.0
	await _hold(t0)
	await _settle()


func _next_floor() -> void:
	_set_step(0, 0, "BUILDING FLOOR %d" % (Game.floor_index + 1))
	_step_no.text = Game.floor_label()
	var t0 := _now()
	_target = 0.6
	await _build_floor_threaded()
	_target = 1.0
	await _hold(t0, 0.6)
	await _settle()


func _build_floor_threaded() -> void:
	_thread = Thread.new()
	_thread.start(Game.floor_at.bind(Game.floor_index))
	while _thread.is_alive():
		await get_tree().process_frame
	_thread.wait_to_finish()
	_thread = null


func _on_scan_progress(n: int) -> void:
	_mutex.lock()
	_scan_count = n
	_mutex.unlock()


func _set_step(i: int, n: int, text: String) -> void:
	_step.text = text
	_step_no.text = "STEP %d/%d" % [i, n] if n > 0 else ""


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _hold(t0: float, min_s := MIN_STEP) -> void:
	while _now() - t0 < min_s:
		await get_tree().process_frame


## Let the bar finish filling before switching scenes.
func _settle() -> void:
	var t0 := _now()
	while _shown < _target - 0.01 and _now() - t0 < 1.0:
		await get_tree().process_frame


# ------------------------------------------------------------------ drawing

func _draw_bar() -> void:
	var px := 4.0
	var w := int((_bar.size.x - 4 * px) / px)
	UiKit.draw_segmented_bar(_bar, Vector2(px, 1 * px), px, w, 5, _shown, _shown,
		NeonPalette.CYAN, NeonPalette.CREAM, Color("#2a0f45"), 6, true,
		Color("#2ef2a8"), Color("#3a6bff"))


## Spinning pixel shard: horizontal squash steps through cos(t), color cycles the loot colors.
func _draw_shard() -> void:
	var px := 6.0
	var sx := absf(cos(_t * 3.0))
	sx = maxf(1.0 / 9.0, floorf(sx * 4.0 + 0.5) / 4.0)
	var col: Color = NeonPalette.LOOT[int(_t * 2.0) % NeonPalette.LOOT.size()]
	var bob := floorf(sin(_t * 4.0) * 1.5 + 0.5)
	for y in SHARD.size():
		for x in SHARD[y].length():
			var ch: String = SHARD[y][x]
			if ch == ".":
				continue
			var cx: float = 4.0 + (x - 4.0) * sx
			var c := Color.WHITE if ch == "H" else (col if absf(x - 4.0) < 3.0 else col.darkened(0.35))
			_sprite.draw_rect(Rect2(Vector2(floorf(cx) * px, (y + bob) * px), Vector2(px * maxf(sx, 0.34), px)).abs(), c)
