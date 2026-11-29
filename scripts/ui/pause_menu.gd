extends PanelContainer
## The pause menu (in a run) and the SETTINGS page (main menu): one panel, one style.
## Tabs: GRAPHICS (presets, window mode, FOV, camera), AUDIO (master / music / sfx), INPUT (sensitivity, rumble),
## BUILD (in a run only: the loadout page), CONTROLS (prompts follow the last-used device).
## The owner decides what "paused" means (game_world._set_paused and the per-module `active` flags); this
## panel only shows the pages and emits `resume_pressed` / `quit_pressed` / `camera_changed`.
##   var m := PauseMenu.new(); m.setup(in_run); add_child(m)   -> it starts hidden

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const LoadoutPage := preload("res://scripts/ui/loadout_page.gd")

signal resume_pressed
signal quit_pressed
## The CAMERA row changed the 1st/3rd person preference (the world applies it to the live player).
signal camera_changed(third_person: bool)

## [label, action] rows of the CONTROLS page; badges come from UiKit.prompt_badge (follow the device).
const CONTROL_ROWS := [
	["MOVE", "move"], ["LOOK", "look"], ["JUMP", "jump"], ["DASH", "dash"],
	["SHOOT", "shoot"], ["MELEE", "melee"], ["ABILITY 1", "ability_1"], ["ABILITY 2", "ability_2"], ["ALT FIRE", "alt_fire"],
	["WEAPON", "weapon_select"], ["NEXT WEAPON", "weapon_next"], ["CAMERA", "camera_toggle"], ["ABILITY 3", "ability_3"],
	["BUILD", "loadout"], ["HIDE HUD", "hide_hud"], ["PAUSE", "pause"], ["FULLSCREEN", "fullscreen_toggle"],
]
const TABS := [["graphics", "GRAPHICS"], ["audio", "AUDIO"], ["input", "INPUT"], ["loadout", "BUILD"], ["controls", "CONTROLS"]]

var in_run := true
var loadout_box: VBoxContainer
var tab := "graphics"
var _title: Label
var _hint: Label
var _pages := {}
var _tab_buttons := {}
var _refreshers: Array[Callable] = []
var _controls_page: VBoxContainer
var _resume: Button
var _quit: Button


func setup(run: bool) -> void:
	in_run = run
	add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.HOT_PINK))
	set_anchors_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	visible = false
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(520, 0)
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	_title = UiKit.label("PAUSED" if run else "SETTINGS", 32, NeonPalette.YELLOW)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 6)
	box.add_child(tabs)
	var pbox := VBoxContainer.new()
	pbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(pbox)
	for t in TABS:
		if t[0] == "loadout" and not run:
			continue
		var b := UiKit.button(t[1], NeonPalette.HOT_PINK)
		b.name = "Tab_" + t[0]
		b.custom_minimum_size = Vector2(100, 40)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(show_tab.bind(t[0]))
		tabs.add_child(b)
		_tab_buttons[t[0]] = b
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 10)
		page.visible = false
		pbox.add_child(page)
		_pages[t[0]] = page
	_build_graphics(_pages["graphics"])
	_build_audio(_pages["audio"])
	_build_input(_pages["input"])
	if run:
		loadout_box = _pages["loadout"]
		loadout_box.add_theme_constant_override("separation", 2)
	_controls_page = _pages["controls"]
	_controls_page.add_theme_constant_override("separation", 8)
	_resume = UiKit.button("RESUME" if run else "BACK", NeonPalette.MINT)
	_resume.name = "Resume"
	_resume.pressed.connect(func(): resume_pressed.emit())
	box.add_child(_resume)
	if run:
		_quit = UiKit.button("QUIT TO MENU", NeonPalette.CYAN)
		_quit.name = "QuitToMenu"
		_quit.pressed.connect(func(): quit_pressed.emit())
		box.add_child(_quit)
	_hint = UiKit.label("", 16, NeonPalette.VIOLET)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hint)
	show_tab("graphics")


# ------------------------------------------------------------------ pages

func _heading(page: VBoxContainer, text: String) -> void:
	var l := UiKit.label(text, 16, NeonPalette.VIOLET)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(l)


## "-  LABEL VALUE  +" row. text_fn() gives the label, bump(dir) changes the setting (dir is -1 or +1).
func _stepper(page: VBoxContainer, id: String, text_fn: Callable, bump: Callable) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var minus := UiKit.button("-")
	minus.name = id + "Down"
	minus.custom_minimum_size = Vector2(56, 40)
	row.add_child(minus)
	var lab := UiKit.label("", 16, NeonPalette.CREAM)
	lab.name = id + "Label"
	lab.custom_minimum_size = Vector2(240, 0)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lab)
	var plus := UiKit.button("+")
	plus.name = id + "Up"
	plus.custom_minimum_size = Vector2(56, 40)
	row.add_child(plus)
	var refresh := func(): lab.text = text_fn.call()
	minus.pressed.connect(func():
		bump.call(-1)
		refresh.call())
	plus.pressed.connect(func():
		bump.call(1)
		refresh.call())
	_refreshers.append(refresh)
	refresh.call()


## One button whose text shows the current state; pressing it flips the setting.
func _toggle(page: VBoxContainer, id: String, text_fn: Callable, flip: Callable) -> void:
	var b := UiKit.button("")
	b.name = id
	b.custom_minimum_size = Vector2(0, 40)
	page.add_child(b)
	var refresh := func(): b.text = text_fn.call()
	b.pressed.connect(func():
		flip.call()
		refresh.call())
	_refreshers.append(refresh)
	refresh.call()


func _build_graphics(page: VBoxContainer) -> void:
	_heading(page, "GRAPHICS")
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	for p in Graphics.PRESET_ORDER:
		var b := UiKit.button(p)
		b.name = "Preset_" + p
		b.custom_minimum_size = Vector2(104, 40)
		b.pressed.connect(func():
			Graphics.set_preset(p)
			refresh_all())
		row.add_child(b)
	var note := UiKit.label("Presets change sharpness and effects,\nnever the art style.", 16, NeonPalette.CREAM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(note)
	_toggle(page, "WindowMode", func(): return "WINDOW MODE  %s" % ("FULLSCREEN" if Graphics.fullscreen else "WINDOWED"),
		func(): Graphics.set_fullscreen(not Graphics.fullscreen))
	_stepper(page, "Fov", func(): return "FOV %d" % int(Graphics.fov),
		func(d: int): Graphics.set_fov(Graphics.fov + d * Graphics.FOV_STEP))
	_toggle(page, "Camera", func(): return "CAMERA  %s PERSON" % ("3RD" if Graphics.third_person else "1ST"),
		func():
			Graphics.set_third_person(not Graphics.third_person)
			camera_changed.emit(Graphics.third_person))


func _build_audio(page: VBoxContainer) -> void:
	_heading(page, "VOLUME")
	for bus in ["master", "music", "sfx"]:
		_stepper(page, bus.capitalize(), func(): return "%s %d%%" % [bus.to_upper(), roundi(Graphics.volume(bus) * 100.0)],
			func(d: int): Graphics.set_volume(bus, Graphics.volume(bus) + d * Graphics.VOL_STEP))


func _build_input(page: VBoxContainer) -> void:
	_heading(page, "INPUT")
	_stepper(page, "Sens", func(): return "SENSITIVITY %.2f" % Graphics.sensitivity,
		func(d: int): Graphics.set_sensitivity(Graphics.sensitivity + d * Graphics.SENS_STEP))
	_toggle(page, "Rumble", func(): return "RUMBLE  %s" % ("ON" if Graphics.rumble else "OFF"),
		func(): Graphics.set_rumble(not Graphics.rumble))


func build_controls_page() -> void:
	for c in _controls_page.get_children():
		_controls_page.remove_child(c)
		c.queue_free()
	var head := UiKit.label("CONTROLS", 16, NeonPalette.VIOLET)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_page.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_page.add_child(grid)
	var pad := Inputs.last_device == "joypad"
	for row in CONTROL_ROWS:
		if pad and row[1] == "fullscreen_toggle":
			continue
		var b := UiKit.label(UiKit.prompt_badge(row[1]), 16, NeonPalette.YELLOW)
		b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		b.custom_minimum_size = Vector2(112, 0)
		grid.add_child(b)
		var n := UiKit.label(row[0], 16, NeonPalette.CREAM)
		n.custom_minimum_size = Vector2(150, 0)
		grid.add_child(n)


# ------------------------------------------------------------------ api

func show_tab(t: String) -> void:
	if not _pages.has(t):
		t = "graphics"
	tab = t
	for k in _pages:
		(_pages[k] as Control).visible = k == t
	if t == "loadout":
		Game.loadout.unseen = false
		LoadoutPage.build(loadout_box, Game.loadout)
	elif t == "controls":
		build_controls_page()
	else:
		refresh_all()


func refresh_all() -> void:
	for r in _refreshers:
		r.call()


## Called when the menu opens: first page, current values, device-matched hint, focus on RESUME / BACK.
func open(hint_text := "") -> void:
	visible = true
	show_tab("graphics")
	set_hint(hint_text)
	_resume.grab_focus()


func set_hint(text: String) -> void:
	_hint.text = text


func on_device_changed() -> void:
	if visible and tab == "controls":
		build_controls_page()


func page_visible(t: String) -> bool:
	return _pages.has(t) and (_pages[t] as Control).visible
