extends RefCounted
const T := preload("res://tests/t.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")


func _reg() -> void:
	Inputs.register()


func test_every_action_has_key_and_pad() -> void:
	_reg()
	for action in Inputs.ACTIONS:
		T.ok(InputMap.has_action(action), "registered " + action)
		T.ok(Inputs.has_key_event(action), "key/mouse event on " + action)
		if not Inputs.PAD_EXEMPT.has(action):
			T.ok(Inputs.has_pad_event(action), "joypad event on " + action)


func test_required_actions_present() -> void:
	_reg()
	for a in ["move_forward", "move_back", "move_left", "move_right", "look_left", "look_right", "look_up", "look_down",
			"jump", "dash", "shoot", "melee", "ability_1", "ability_2", "interact", "weapon_next", "weapon_prev",
			"camera_toggle", "pause", "ui_accept", "ui_cancel"]:
		T.ok(InputMap.has_action(a), "has " + a)
		T.ok(Inputs.has_pad_event(a), "pad on " + a)


func _has_button(action: String, b: JoyButton) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == b:
			return true
	return false


func test_button_map() -> void:
	_reg()
	T.ok(_has_button("jump", JOY_BUTTON_A), "jump A")
	T.ok(_has_button("dash", JOY_BUTTON_B), "dash B")
	T.ok(_has_button("dash", JOY_BUTTON_LEFT_STICK), "dash L3")
	T.ok(_has_button("melee", JOY_BUTTON_RIGHT_SHOULDER), "melee RB")
	T.ok(_has_button("ability_1", JOY_BUTTON_LEFT_SHOULDER), "ability_1 LB")
	T.ok(_has_button("ability_2", JOY_BUTTON_Y), "ability_2 Y")
	T.ok(_has_button("interact", JOY_BUTTON_X), "interact X")
	T.ok(_has_button("weapon_next", JOY_BUTTON_DPAD_RIGHT), "next d-pad right")
	T.ok(_has_button("weapon_prev", JOY_BUTTON_DPAD_LEFT), "prev d-pad left")
	T.ok(_has_button("camera_toggle", JOY_BUTTON_DPAD_UP), "camera d-pad up")
	T.ok(_has_button("alt_fire", JOY_BUTTON_RIGHT_STICK), "alt fire R3 (the camera keeps D-PAD UP)")
	T.ok(_has_button("pause", JOY_BUTTON_START), "pause Start")
	T.ok(_has_button("ui_accept", JOY_BUTTON_A), "ui_accept A")
	T.ok(_has_button("ui_cancel", JOY_BUTTON_B), "ui_cancel B")


func test_look_deadzone_and_register_twice() -> void:
	_reg()
	T.near(InputMap.action_get_deadzone("look_left"), 0.15, 0.001, "right stick deadzone")
	var n := InputMap.action_get_events("jump").size()
	_reg()
	T.eq(InputMap.action_get_events("jump").size(), n, "register is idempotent")


func test_prompt_badge_mapping() -> void:
	T.eq(Inputs.label_for("jump", "keyboard", false), "SPACE", "key jump")
	T.eq(Inputs.label_for("jump", "joypad", false), "A", "xbox jump")
	T.eq(Inputs.label_for("shoot", "joypad", false), "RT", "xbox shoot")
	T.eq(Inputs.label_for("shoot", "joypad", true), "R2", "ps shoot")
	T.eq(Inputs.label_for("jump", "joypad", true), "X", "ps jump")
	T.eq(Inputs.label_for("melee", "joypad", false), "RB", "xbox melee")
	T.eq(Inputs.label_for("melee", "joypad", true), "R1", "ps melee")
	T.eq(Inputs.label_for("melee", "keyboard", false), "F", "key melee")
	T.eq(Inputs.label_for("ability_2", "joypad", false), "Y", "xbox ability 2")
	T.eq(Inputs.label_for("ability_2", "joypad", true), "TRI", "ps ability 2")
	T.eq(Inputs.label_for("pause", "joypad", false), "START", "xbox pause")


func test_prompt_badge_follows_last_device() -> void:
	var dev: String = Inputs.last_device
	var ps: bool = Inputs.pad_ps
	Inputs.last_device = "keyboard"
	T.eq(UiKit.prompt_badge("dash"), "[SHIFT]", "keyboard badge")
	Inputs.last_device = "joypad"
	Inputs.pad_ps = false
	T.eq(UiKit.prompt_badge("dash"), "[B]", "xbox badge")
	T.eq(UiKit.prompt_badge("ability_1"), "[LB]", "xbox LB badge")
	Inputs.pad_ps = true
	T.eq(UiKit.prompt_badge("dash"), "[O]", "ps badge")
	Inputs.last_device = dev
	Inputs.pad_ps = ps


func test_ps_name_detection() -> void:
	T.ok(Inputs.is_ps_name("PS5 Controller"), "PS5")
	T.ok(Inputs.is_ps_name("Sony DualSense"), "dualsense")
	T.ok(Inputs.is_ps_name("DualShock 4"), "ds4")
	T.ok(not Inputs.is_ps_name("Xbox 360 Controller"), "xbox")
	T.ok(not Inputs.is_ps_name(""), "empty")


func test_aim_assist_scale() -> void:
	T.near(Inputs.assist_scale(true, "joypad"), 0.85, 0.0001, "15 percent slower on target")
	T.near(Inputs.assist_scale(false, "joypad"), 1.0, 0.0001, "off target")
	T.near(Inputs.assist_scale(true, "keyboard"), 1.0, 0.0001, "never for mouse/keys")


func test_hint_text_by_device() -> void:
	T.ok(Inputs.hint_text("keyboard", false).contains("SPACE JUMP"), "keyboard hint")
	T.ok(Inputs.hint_text("joypad", false).contains("A JUMP"), "pad hint")
	T.ok(Inputs.hint_text("joypad", true).contains("R2 SHOOT"), "ps hint")


func test_release_gate() -> void:
	T.ok(Inputs.gate_step(true, true), "gate stays closed while held")
	T.ok(not Inputs.gate_step(true, false), "gate opens on release")
	T.ok(not Inputs.gate_step(false, true), "unarmed gate stays open")
	T.ok(not Inputs.gate_step(false, false), "unarmed gate, nothing held")


func _fkey(pressed: bool, meta: bool, ctrl: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_F
	e.pressed = pressed
	e.meta_pressed = meta
	e.ctrl_pressed = ctrl
	return e


func test_melee_chord_block() -> void:
	Inputs.melee_blocked = false
	Inputs.track_melee_chord(_fkey(true, false, false))
	T.ok(not Inputs.melee_blocked, "plain F swings")
	Inputs.track_melee_chord(_fkey(true, true, true))
	T.ok(Inputs.melee_blocked, "Cmd+Ctrl+F does not swing")
	Inputs.track_melee_chord(_fkey(false, false, false))
	T.ok(not Inputs.melee_blocked, "released F clears the block")


func test_fullscreen_mode_mapping() -> void:
	const G := preload("res://scripts/graphics_settings.gd")
	T.ok(G.mode_is_fullscreen(DisplayServer.WINDOW_MODE_FULLSCREEN), "fullscreen mode")
	T.ok(G.mode_is_fullscreen(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN), "exclusive fullscreen mode")
	T.ok(not G.mode_is_fullscreen(DisplayServer.WINDOW_MODE_WINDOWED), "windowed mode")
	T.ok(not G.mode_is_fullscreen(DisplayServer.WINDOW_MODE_MAXIMIZED), "maximized is not fullscreen")


func test_hud_actions() -> void:
	_reg()
	T.ok(_has_button("hide_hud", JOY_BUTTON_BACK), "hide hud on Select/Back")
	T.ok(_has_button("loadout", JOY_BUTTON_DPAD_DOWN), "build page on d-pad down")
	T.eq(Inputs.label_for("hide_hud", "keyboard", false), "H", "H key")
	T.eq(Inputs.label_for("hide_hud", "joypad", false), "SELECT", "pad select")
	T.eq(Inputs.label_for("loadout", "keyboard", false), "TAB", "tab key")
	T.eq(Inputs.label_for("ability_3", "keyboard", false), "R", "R slot key")
	T.eq(Inputs.label_for("ability_3", "joypad", true), "L2", "PS L2")
	var saved := Inputs.last_device
	Inputs.last_device = "keyboard"
	T.eq(UiKit.prompt_badge("hide_hud"), "[H]", "badge")
	Inputs.last_device = saved
