extends Control
## Main menu (boot.tscn): pick a folder (native dialog, pasted path or a recent one) and go.
## --autostart=/abs/path skips straight to the loading screen; --shots=DIR saves menu.png.

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const TitleScene := preload("res://scripts/ui/title_scene.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const Locker := preload("res://scripts/ui/locker.gd")
const TalentsMenu := preload("res://scripts/ui/talents_menu.gd")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")

var _choose: Button
var _path_edit: LineEdit
var _error: Label
var _dialog: FileDialog
var _locker_btn: Button
var _talents_btn: Button
var _settings_btn: Button
var _settings: Control ## the shared settings panel (scripts/ui/pause_menu.gd), null until first opened
var _bits_chip: HBoxContainer
var _title_scene: Control ## fly-through backdrop + start screen (scripts/ui/title_scene.gd)
var _col: VBoxContainer ## the menu column; hidden while the start screen shows
var _logo: Control
var _wait_release := false


func _ready() -> void:
	UiKit.apply_theme()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Audio.music("menu")
	_title_scene = TitleScene.new()
	add_child(_title_scene)
	_build()
	_title_scene.pressed.connect(_leave_title)
	var show_title: bool = not Game.title_seen and (Game.autostart_path == "" or Game.shots_dir != "")
	if show_title:
		_enter_title.call_deferred()
	else:
		_title_scene.set_phase("menu")
		_choose.grab_focus()

	if Game.shots_dir != "":
		if show_title:
			# The start screen at two moments: letters still decoding, then the full logo and the prompt.
			await get_tree().create_timer(0.7).timeout
			await Game.save_shot("title_boot.png")
			await get_tree().create_timer(2.3).timeout
			await Game.save_shot("title_ready.png")
			_title_scene.press()
		for i in 30:
			await get_tree().process_frame
		await Game.save_shot("menu.png")
		await _shots_meta()
		if Game.autostart_path == "":
			get_tree().quit()
			return
	if Game.autostart_path != "":
		var p := Game.autostart_path
		Game.autostart_path = "" # only once; the menu is shown normally afterwards
		_start(p)


func _build() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var col := VBoxContainer.new()
	_col = col
	col.add_theme_constant_override("separation", 8)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(col)

	var title: Label = UiKit.title("ROOTWARD")
	title.add_theme_font_size_override("font_size", 112)
	title.add_theme_constant_override("outline_size", 24)
	col.add_child(title)
	_logo = title
	var sub := UiKit.label("fight your way to the root", 24, NeonPalette.CREAM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	col.add_child(gap)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style(NeonPalette.HOT_PINK))
	col.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(560, 0)
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	_choose = UiKit.button("CHOOSE FOLDER", NeonPalette.HOT_PINK)
	_choose.pressed.connect(_open_dialog)
	box.add_child(_choose)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	_path_edit = UiKit.line_edit("or paste a folder path")
	_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_path_edit.text_submitted.connect(func(t: String): _start(t))
	row.add_child(_path_edit)
	var go := UiKit.button("GO", NeonPalette.MINT)
	go.custom_minimum_size = Vector2(112, 48)
	go.pressed.connect(func(): _start(_path_edit.text))
	row.add_child(go)

	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", 8)
	box.add_child(meta)
	_locker_btn = UiKit.button("LOCKER", NeonPalette.CYAN)
	_locker_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_locker_btn.pressed.connect(func(): _open_overlay(Locker, _locker_btn))
	meta.add_child(_locker_btn)
	_talents_btn = UiKit.button("TALENTS", NeonPalette.YELLOW)
	_talents_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_talents_btn.pressed.connect(func(): _open_overlay(TalentsMenu, _talents_btn))
	meta.add_child(_talents_btn)
	var chip_row := HBoxContainer.new()
	chip_row.alignment = BoxContainer.ALIGNMENT_END
	var bl := UiKit.label("BITS", 16, NeonPalette.VIOLET)
	chip_row.add_child(bl)
	_bits_chip = UiKit.bits_chip(Profile.bits(), 24)
	chip_row.add_child(_bits_chip)
	meta.add_child(chip_row)

	_error = UiKit.label("", 16, NeonPalette.HOT_PINK)
	_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error.visible = false
	box.add_child(_error)

	if not Game.recent_folders.is_empty():
		var rl := UiKit.label("RECENT", 16, NeonPalette.VIOLET)
		box.add_child(rl)
		for p in Game.recent_folders:
			var b := UiKit.button(_recent_text(p), NeonPalette.CYAN)
			b.add_theme_font_size_override("font_size", 16)
			b.custom_minimum_size = Vector2(0, 40)
			b.tooltip_text = p
			b.clip_text = true
			b.pressed.connect(_start.bind(p))
			box.add_child(b)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	box.add_child(bottom)
	_settings_btn = UiKit.button("SETTINGS", NeonPalette.VIOLET)
	_settings_btn.name = "Settings"
	_settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_btn.pressed.connect(open_settings)
	bottom.add_child(_settings_btn)
	var quit := UiKit.button("QUIT", NeonPalette.ORANGE)
	quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit.pressed.connect(func(): get_tree().quit())
	bottom.add_child(quit)

	var privacy := UiKit.label("Read-only. Nothing leaves this computer.", 16, NeonPalette.MINT)
	privacy.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(privacy)


## SETTINGS: the same pages as the pause menu, minus the in-run BUILD tab. B / Esc / BACK closes it.
func open_settings() -> void:
	if _settings != null:
		return
	_settings = PauseMenu.new()
	_settings.setup(false)
	add_child(_settings)
	_settings.resume_pressed.connect(close_settings)
	_col.visible = false
	_settings.open(UiKit.prompt_badge("ui_cancel") + " BACK")
	Audio.sfx("menu_open")


func close_settings() -> void:
	if _settings == null:
		return
	_settings.queue_free()
	_settings = null
	_col.visible = true
	_settings_btn.grab_focus()
	Audio.sfx("ui_back")


## LOCKER / TALENTS: a full-screen page over the menu; closing it returns focus to the button that opened it.
func _open_overlay(script: Script, from: Control) -> Control:
	var o := Control.new()
	o.set_script(script)
	add_child(o)
	o.setup()
	o.closed.connect(func():
		o.queue_free()
		UiKit.set_bits(_bits_chip, Profile.bits())
		from.grab_focus())
	return o


## Screenshot mode: the locker (skins, crosshair tab) and the talents page, with a showcase profile.
func _shots_meta() -> void:
	var lk := _open_overlay(Locker, _locker_btn)
	for i in 20:
		await get_tree().process_frame
	lk._show_preview("skin", "archivist")
	for i in 10:
		await get_tree().process_frame
	await Game.save_shot("locker.png")
	lk._show_tab("crosshair")
	lk._show_preview("crosshair", "ring")
	for i in 6:
		await get_tree().process_frame
	await Game.save_shot("locker_crosshair.png")
	lk.close()
	await get_tree().process_frame
	var saved: Dictionary = Profile.core.talents.duplicate()
	Profile.core.talents = {"speed": 2, "wall_kick": 1, "recycler": 1, "max_hp": 3, "bits_up": 1}
	var tm := _open_overlay(TalentsMenu, _talents_btn)
	for i in 10:
		await get_tree().process_frame
	await Game.save_shot("talents.png")
	tm.close()
	Profile.core.talents = saved
	await get_tree().process_frame
	open_settings()
	for i in 6:
		await get_tree().process_frame
	await Game.save_shot("menu_settings.png")
	_settings.show_tab("audio")
	await get_tree().process_frame
	await Game.save_shot("menu_settings_audio.png")
	close_settings()
	await get_tree().process_frame


static func _recent_text(p: String) -> String:
	var name := p.get_file() if p.get_file() != "" else p
	var parent := p.get_base_dir()
	if parent.length() > 28:
		parent = "..." + parent.right(25)
	return "%s   %s" % [name.to_upper(), parent]


func _open_dialog() -> void:
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.use_native_dialog = true
		_dialog.title = "Choose a folder to play"
		_dialog.dir_selected.connect(_start)
		add_child(_dialog)
	_dialog.current_dir = OS.get_environment("HOME")
	_dialog.popup_centered_ratio(0.6)


func _start(raw: String) -> void:
	var p := raw.strip_edges()
	# Paths dragged from Finder/Terminal may come quoted or with escaped spaces.
	if p.length() >= 2 and (p[0] == "'" or p[0] == "\"") and p[p.length() - 1] == p[0]:
		p = p.substr(1, p.length() - 2)
	p = p.replace("\\ ", " ")
	if p.begins_with("~"):
		p = OS.get_environment("HOME") + p.substr(1)
	if p == "" or not p.is_absolute_path() or not DirAccess.dir_exists_absolute(p):
		_error.text = "FOLDER NOT FOUND"
		_error.visible = true
		return
	Game.request_run(p)


## The start screen: the menu column is hidden (so no button can take the press) and the logo boots in
## where the menu's own logo sits, so the hand-over is seamless.
func _enter_title() -> void:
	_col.visible = false
	_title_scene.set_phase("title")
	var r := _logo.get_global_rect()
	_title_scene.logo_center = r.get_center()


func _leave_title() -> void:
	Game.title_seen = true
	_title_scene.set_phase("menu")
	_col.visible = true
	_col.modulate.a = 0.0
	create_tween().tween_property(_col, "modulate:a", 1.0, 0.3)
	_wait_release = true # focus only once the pressed button is up, so a held A cannot press CHOOSE FOLDER


func _process(_delta: float) -> void:
	if _wait_release:
		var held := Input.is_action_pressed("ui_accept") or Input.is_action_pressed("ui_cancel") \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		if not Inputs.gate_step(true, held):
			_wait_release = false
			_choose.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or _title_scene.phase == "title":
		return
	if _settings != null:
		close_settings()
		get_viewport().set_input_as_handled()
		return
	# B / Esc: first back to the main button, then back to the start screen.
	if _choose.has_focus() and not _wait_release:
		Game.title_seen = false
		_enter_title()
		get_viewport().set_input_as_handled()
	else:
		_choose.grab_focus()
