extends Control
## Loading screen (loading.tscn). New run: 1 SCANNING (threaded, live entry count),
## 2 MAPPING FLOORS, 3 WRITING THE STORY (local Ollama model, or the offline template), 4 BUILDING FLOOR.
## Between floors: just "BUILDING FLOOR n". Heavy work runs on a Thread; the main thread
## only polls, so the window never freezes. --shots=DIR saves loading_scanning, _mapping, _story and _building on a new run.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Backdrop := preload("res://scripts/ui/backdrop.gd")
const Scanner := preload("res://scripts/world/scanner.gd")
const Bible := preload("res://scripts/world/bible.gd")
const LlmClient := preload("res://scripts/llm_client.gd")
const LoadingArt := preload("res://scripts/ui/loading_art.gd")
const Story := preload("res://scripts/world/story.gd")
## Shots mode never talks to a real model server: it points at a closed local port to prove the fallback.
const SHOTS_ENDPOINT := "http://127.0.0.1:1/api/generate"
const FALLBACK_BUDGET_S := 10.0 # the offline fallback must beat this by a wide margin (timeout is 45 s)

const TIPS := [
	"TIP: CHAIN SHARDS AND KILLS WITHIN 2.5 S TO GROW YOUR COMBO",
	"TIP: THE EXIT PORTAL OPENS ONCE 70% OF THE FLOOR IS PURGED",
	"TIP: EVERY THIRD FLOOR AND THE ROOT HOLD A BOSS",
	"TIP: SAME FOLDER, SAME LAYOUT. NEW FOLDER, NEW RUN",
	"TIP: ROOTWARD ONLY READS NAMES AND SIZES, NEVER YOUR FILES",
	"TIP: SHIFT DASHES. IT RECHARGES IN 1.5 S",
	"TIP: PRESS V FOR THE THIRD PERSON CAMERA",
	"TIP: NO DAMAGE ON A FLOOR EARNS THE NO-HIT BONUS",
	"TIP: BEAT THE PAR TIME FOR POINTS. EVERY SECOND UNDER IS WORTH 20",
	"LORE: YOU ARE A PROCESS. YOUR ONLY JOB IS TO REACH ROOT",
	"LORE: EVERY FOLDER KEEPS A WARDEN. THE DEEPER, THE LONGER IT HAS WAITED",
	"LORE: THE FILES DO NOT HATE YOU. THEY JUST CANNOT STOP RUNNING",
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
var _model_box: VBoxContainer
var _model_tag: Label
var _model_text: Label
var _model_scroll: ScrollContainer
var _art: Control
var _story: Label
var _story_text := ""
var _story_t := 0.0
var _typed_len := 0
## The map print / beat typing may hold the screen at most this long beyond the real build time.
const REVEAL_CAP_S := 1.5
var _bar: Control
var _sprite: Control
var _target := 0.0
var _shown := 0.0
var _t := 0.0
var _tip_i := 0
var _thread: Thread
var _mutex := Mutex.new()
var _scan_count := 0
## Waiting for a slow local model: after SKIP_HINT_AFTER_S a hint shows and any key uses the offline story.
const SKIP_HINT_AFTER_S := 3.0
signal _story_finished
var _skip_hint: Label
var _waiting_model := false
var _skip_requested := false
var _wait_t := 0.0
var _gen_result := {}


func _ready() -> void:
	UiKit.apply_theme()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(Backdrop.new())
	Audio.music("loading")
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
	_art = LoadingArt.new()
	_art.custom_minimum_size = Vector2(0, 144)
	box.add_child(_art)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(0, 32)
	_bar.draw.connect(_draw_bar)
	box.add_child(_bar)
	_story = UiKit.label("", 16, NeonPalette.CREAM)
	_story.autowrap_mode = TextServer.AUTOWRAP_WORD
	_story.custom_minimum_size = Vector2(0, 48)
	box.add_child(_story)
	_tip = UiKit.label("", 16, NeonPalette.MINT)
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_tip)
	_skip_hint = UiKit.label("", 16, NeonPalette.VIOLET)
	_skip_hint.custom_minimum_size = Vector2(0, 24) # keeps its row, so the layout does not jump when it appears
	box.add_child(_skip_hint)
	_build_model_panel(box)


## "WHAT THE MODEL SEES": the exact digest JSON the prompt carries, in a small scrollable pixel panel.
func _build_model_panel(box: VBoxContainer) -> void:
	_model_box = VBoxContainer.new()
	_model_box.visible = false
	_model_box.add_theme_constant_override("separation", 4)
	box.add_child(_model_box)
	var head := HBoxContainer.new()
	_model_box.add_child(head)
	var title := UiKit.label("WHAT THE MODEL SEES", 16, NeonPalette.CYAN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_model_tag = UiKit.label("CHECKING OLLAMA", 16, NeonPalette.YELLOW)
	head.add_child(_model_tag)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiKit.card_style(Color("#14081f"), NeonPalette.VIOLET))
	_model_box.add_child(frame)
	_model_scroll = ScrollContainer.new()
	_model_scroll.custom_minimum_size = Vector2(0, 104)
	_model_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(_model_scroll)
	_model_text = UiKit.label("", 16, NeonPalette.MINT)
	_model_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_model_text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_model_scroll.add_child(_model_text)


func _folder_name() -> String:
	var p: String = Game.root_path
	var n := p.get_file() if p.get_file() != "" else p
	if n.begins_with("."):
		return "HIDDEN"
	return n.to_upper()


func _input(event: InputEvent) -> void:
	# Any button finishes the typewriter and the map print at once (never leaves the screen by itself).
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventJoypadButton and event.pressed) \
		or (event is InputEventMouseButton and event.pressed)
	if pressed and _waiting_model and _wait_t >= SKIP_HINT_AFTER_S and not _skip_requested:
		_skip_requested = true
		_story_finished.emit()
	if pressed and _story_text != "":
		_story_t = 1.0e6
	if pressed and _art != null:
		_art.skip_reveal()


func _process(delta: float) -> void:
	_t += delta
	if _waiting_model:
		_wait_t += delta
		_skip_hint.text = "PRESS ANY KEY TO SKIP" if _wait_t >= SKIP_HINT_AFTER_S and not _skip_requested else ""
	_shown = move_toward(_shown, _target, delta * 1.5)
	_tip.text = TIPS[(_tip_i + int(_t / 2.5)) % TIPS.size()]
	_story_t += delta
	var typed := Story.typed(_story_text, _story_t)
	if typed.length() > _typed_len and _story_text != "":
		Audio.sfx("story_type", randf_range(0.95, 1.1))
	_typed_len = typed.length() if _story_text != "" else 0
	_story.text = typed + ("_" if typed.length() < _story_text.length() or int(_t * 3.0) % 2 == 0 else "") if _story_text != "" else ""
	if _model_box.visible:
		# Slow auto-scroll so the whole digest passes by; the wheel still works.
		var bar := _model_scroll.get_v_scroll_bar()
		_model_scroll.scroll_vertical = int(fmod(_t * 24.0, maxf(bar.max_value - bar.page, 1.0)))
	_bar.queue_redraw()
	_sprite.queue_redraw()


# ------------------------------------------------------------------ pipeline

func _new_run() -> void:
	var path: String = Game.root_path
	# 1: scan in a worker thread (Scanner is pure static code).
	_set_step(1, 4, "SCANNING")
	_art.reset("scan")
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
	await _hold(t0, MIN_STEP, "loading_scanning.png")

	# 2: pick the run path (deepest folder -> root).
	_set_step(2, 4, "MAPPING FLOORS")
	_art.reset("map")
	t0 = _now()
	Game.begin_run(path, tree)
	Game.apply_start_floor()
	_art.floors = Game.run_length()
	_step.text = "MAPPING FLOORS  %d FLOORS TO THE ROOT" % Game.run_length()
	_target = 0.65
	await _hold(t0, MIN_STEP, "loading_mapping.png")

	# 3: story. Ask the local model (localhost only); any failure falls back to the offline template.
	_set_step(3, 4, "WRITING THE STORY")
	_art.reset("story")
	t0 = _now()
	await _write_story()
	_target = 0.8
	_say(Game.story_intro())
	await _typed_hold("loading_story.png")
	await _hold(t0)

	# 4: generate the first floor off the main thread.
	_set_step(4, 4, "BUILDING FLOOR")
	_model_box.visible = false
	_art.reset("build")
	_say(Game.floor_beat(Game.floor_index))
	t0 = _now()
	await _build_floor_threaded()
	_target = 1.0
	await _hold(t0)
	await _reveal_hold("loading_building.png")
	await _settle()


## Starts the typewriter on the story line.
func _say(text: String) -> void:
	_story_text = text
	_story_t = 0.0


## Waits until the story line has typed out (capped), saving a shot when it is part-way through.
func _typed_hold(shot_name := "") -> void:
	var t0 := _now()
	var shot_done := shot_name == "" or Game.shots_dir == ""
	var total := float(_story_text.length()) / Story.TYPE_CPS
	while _story_t < total + 0.25 and _now() - t0 < 4.0:
		if not shot_done and _story_t > total * 0.6:
			shot_done = true
			await Game.save_shot(shot_name)
			if shot_name == "loading_story.png":
				await Game.save_shot("loading.png")
		await get_tree().process_frame


## Waits for the floor map to finish printing (and the beat to finish typing), shooting it part-way through.
func _reveal_hold(shot_name := "") -> void:
	var t0 := _now()
	var shot_done := shot_name == "" or Game.shots_dir == ""
	var total := float(_story_text.length()) / Story.TYPE_CPS
	while (_art.reveal_ratio() < 1.0 or _story_t < total) and _now() - t0 < REVEAL_CAP_S:
		if not shot_done and _art.reveal_ratio() > 0.5:
			shot_done = true
			await Game.save_shot(shot_name)
		await get_tree().process_frame


func _write_story() -> void:
	var digest: Dictionary = Game.digest()
	_model_text.text = Bible.digest_json(digest)
	_model_box.visible = true
	var shots: bool = Game.shots_dir != ""
	if not shots:
		LlmClient.ensure_config(Graphics.SAVE_PATH)
	var cfg := LlmClient.load_config(Graphics.SAVE_PATH)
	var endpoint: String = SHOTS_ENDPOINT if shots else cfg["endpoint"]
	var model: String = cfg["model"]
	var client := LlmClient.new()
	add_child(client)
	client.tags_checked.connect(func(ok: bool) -> void:
		_model_tag.text = model.to_upper() if ok else "OFFLINE STORY"
		_model_tag.add_theme_color_override("font_color", NeonPalette.MINT if ok else NeonPalette.ORANGE))
	var t0 := _now()
	_gen_result = {}
	_wait_t = 0.0
	_skip_requested = false
	_waiting_model = true
	_run_generate(client, endpoint, Bible.request_body(model, digest))
	if _gen_result.is_empty(): # generate may return at once (bad endpoint) before we start waiting
		await _story_finished
	_waiting_model = false
	_skip_hint.text = ""
	var res: Dictionary = _gen_result if not _skip_requested else {"ok": false, "reason": "skipped"}
	var elapsed := _now() - t0
	client.queue_free() # also cancels a request still in flight
	if res["ok"]:
		Game.apply_story(res["bible"], model)
	else:
		Game.apply_story(null)
		_model_tag.text = "OFFLINE STORY"
		_model_tag.add_theme_color_override("font_color", NeonPalette.ORANGE)
	if shots:
		var fast: bool = elapsed < FALLBACK_BUDGET_S and not res["ok"] and Game.bible.get("source", "") == "offline"
		print("SMOKE story fallback (closed port) in ", snappedf(elapsed, 0.001), " s source ", Game.bible.get("source", ""),
			" reason '", res["reason"], "' ", "OK" if fast else "FAIL (expect offline in < %s s)" % FALLBACK_BUDGET_S)


func _run_generate(client: Node, endpoint: String, body: Dictionary) -> void:
	var r: Dictionary = await client.generate(endpoint, body)
	if not _skip_requested:
		_gen_result = r
		_story_finished.emit()


func _next_floor() -> void:
	_set_step(0, 0, "BUILDING FLOOR %d" % (Game.floor_index + 1))
	_step_no.text = Game.floor_label()
	_art.reset("build")
	_art.floors = Game.run_length()
	_say(Game.floor_beat(Game.floor_index))
	var t0 := _now()
	_target = 0.6
	await _build_floor_threaded()
	_target = 1.0
	await _hold(t0, 0.4)
	await _reveal_hold()
	await _settle()


func _build_floor_threaded() -> void:
	_thread = Thread.new()
	_thread.start(Game.floor_at.bind(Game.floor_index))
	while _thread.is_alive():
		await get_tree().process_frame
	_thread.wait_to_finish()
	_thread = null
	_art.set_floor(Game.floor_at(Game.floor_index))


func _on_scan_progress(n: int) -> void:
	_mutex.lock()
	_scan_count = n
	_mutex.unlock()


func _set_step(i: int, n: int, text: String) -> void:
	_step.text = text
	_step_no.text = "STEP %d/%d" % [i, n] if n > 0 else ""


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _hold(t0: float, min_s := MIN_STEP, shot_name := "") -> void:
	var want := maxf(min_s, 0.9) if shot_name != "" and Game.shots_dir != "" else min_s
	while _now() - t0 < want:
		await get_tree().process_frame
	if shot_name != "" and Game.shots_dir != "":
		await Game.save_shot(shot_name)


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
