extends Node
## Autoload `InputSetup`: registers every game action in code (keyboard + mouse + gamepad), tracks the
## last-used device for prompts, toggles fullscreen (F11, Cmd+Ctrl+F) and sets the window minimum size.
## Static members hold the shared state so pure code (UiKit, tests) can use this script via preload.

signal device_changed(device: String)

const MIN_WINDOW := Vector2i(960, 540)
const STICK_DEAD := 0.15
const AIM_ASSIST_SLOWDOWN := 0.15 ## look speed is cut by 15% while the crosshair is over an enemy (pad only)

## action -> {keys: [Key...], mouse: [MouseButton...], pad: [JoyButton...], axes: [[JoyAxis, sign]...], dead: float}
const ACTIONS := {
	"move_forward": {"keys": [KEY_W], "axes": [[JOY_AXIS_LEFT_Y, -1.0]], "dead": 0.2},
	"move_back": {"keys": [KEY_S], "axes": [[JOY_AXIS_LEFT_Y, 1.0]], "dead": 0.2},
	"move_left": {"keys": [KEY_A], "axes": [[JOY_AXIS_LEFT_X, -1.0]], "dead": 0.2},
	"move_right": {"keys": [KEY_D], "axes": [[JOY_AXIS_LEFT_X, 1.0]], "dead": 0.2},
	"look_up": {"keys": [KEY_UP], "axes": [[JOY_AXIS_RIGHT_Y, -1.0]], "dead": STICK_DEAD},
	"look_down": {"keys": [KEY_DOWN], "axes": [[JOY_AXIS_RIGHT_Y, 1.0]], "dead": STICK_DEAD},
	"look_left": {"keys": [KEY_LEFT], "axes": [[JOY_AXIS_RIGHT_X, -1.0]], "dead": STICK_DEAD},
	"look_right": {"keys": [KEY_RIGHT], "axes": [[JOY_AXIS_RIGHT_X, 1.0]], "dead": STICK_DEAD},
	"jump": {"keys": [KEY_SPACE], "pad": [JOY_BUTTON_A]},
	"dash": {"keys": [KEY_SHIFT], "pad": [JOY_BUTTON_B, JOY_BUTTON_LEFT_STICK]},
	"shoot": {"mouse": [MOUSE_BUTTON_LEFT], "axes": [[JOY_AXIS_TRIGGER_RIGHT, 1.0]], "dead": 0.4},
	"melee": {"keys": [KEY_F], "pad": [JOY_BUTTON_RIGHT_SHOULDER]},
	## Right mouse / R3: the held gun's ALT-FIRE when it has an ALT-FIRE CORE, otherwise melee (ForgeMath.secondary_route;
	## player.gd resolves it in one place). The pad has no spare face button, so it takes R3 (the camera keeps D-PAD UP).
	"alt_fire": {"mouse": [MOUSE_BUTTON_RIGHT], "pad": [JOY_BUTTON_RIGHT_STICK]},
	"ability_1": {"keys": [KEY_Q], "pad": [JOY_BUTTON_LEFT_SHOULDER]},
	"ability_2": {"keys": [KEY_E], "pad": [JOY_BUTTON_Y]},
	"interact": {"keys": [KEY_G], "pad": [JOY_BUTTON_X]},
	"weapon_next": {"mouse": [MOUSE_BUTTON_WHEEL_DOWN], "pad": [JOY_BUTTON_DPAD_RIGHT]},
	"weapon_prev": {"mouse": [MOUSE_BUTTON_WHEEL_UP], "pad": [JOY_BUTTON_DPAD_LEFT]},
	"weapon_1": {"keys": [KEY_1], "pad": []},
	"weapon_2": {"keys": [KEY_2], "pad": []},
	"weapon_3": {"keys": [KEY_3], "pad": []},
	"weapon_4": {"keys": [KEY_4], "pad": []},
	"camera_toggle": {"keys": [KEY_V], "pad": [JOY_BUTTON_DPAD_UP]},
	"pause": {"keys": [KEY_ESCAPE], "pad": [JOY_BUTTON_START]},
	"pick_1": {"keys": [KEY_1], "pad": []},
	"pick_2": {"keys": [KEY_2], "pad": []},
	"pick_3": {"keys": [KEY_3], "pad": []},
	"fullscreen_toggle": {"keys": [KEY_F11], "pad": []},
	"hide_hud": {"keys": [KEY_H], "pad": [JOY_BUTTON_BACK]},
	"loadout": {"keys": [KEY_TAB], "pad": [JOY_BUTTON_DPAD_DOWN]},
	## Third ability slot: shown LOCKED on the HUD until Task 14 wires it.
	"ability_3": {"keys": [KEY_R], "axes": [[JOY_AXIS_TRIGGER_LEFT, 1.0]], "dead": 0.4},
}
## Actions every player-facing control needs: at least one key/mouse event AND one gamepad event.
## (weapon_1-4, pick_1-3 and fullscreen_toggle are keyboard shortcuts only.)
const PAD_EXEMPT := ["weapon_1", "weapon_2", "weapon_3", "weapon_4", "pick_1", "pick_2", "pick_3", "fullscreen_toggle"]

## Prompt labels. Xbox naming for pads; PlayStation naming when the pad name says so.
const KEY_LABEL := {
	"move": "WASD", "look": "MOUSE", "jump": "SPACE", "dash": "SHIFT", "shoot": "CLICK", "melee": "F",
	"ability_1": "Q", "ability_2": "E", "interact": "G", "weapon_next": "WHEEL", "weapon_prev": "WHEEL",
	"weapon_select": "1-4", "camera_toggle": "V", "pause": "ESC", "ui_accept": "ENTER", "ui_cancel": "ESC",
	"fullscreen_toggle": "F11", "hide_hud": "H", "loadout": "TAB", "ability_3": "R", "alt_fire": "R-CLICK",
	"weapon_1": "1", "weapon_2": "2", "weapon_3": "3", "weapon_4": "4",
}
const PAD_LABEL := {
	"move": "LS", "look": "RS", "jump": "A", "dash": "B", "shoot": "RT", "melee": "RB",
	"ability_1": "LB", "ability_2": "Y", "interact": "X", "weapon_next": "D-PAD R", "weapon_prev": "D-PAD L",
	"weapon_select": "D-PAD", "camera_toggle": "D-PAD U", "pause": "START", "ui_accept": "A", "ui_cancel": "B",
	"hide_hud": "SELECT", "loadout": "D-PAD D", "ability_3": "LT", "alt_fire": "R3",
}
const PS_LABEL := {"A": "X", "B": "O", "X": "SQ", "Y": "TRI", "RT": "R2", "RB": "R1", "LB": "L1", "LT": "L2",
	"START": "OPTIONS", "SELECT": "SHARE"}

static var last_device := "keyboard" ## "keyboard" or "joypad"
static var pad_ps := false ## the last-used pad is a PlayStation-style one
static var pad_id := 0
static var melee_blocked := false ## true while the Cmd+Ctrl+F chord's F key is held (F alone is melee)
static var rumble_enabled := true ## mirrors Graphics.rumble (kept here so this script has no autoload dependency)
var _sync_timer: Timer


# ------------------------------------------------------------------ input gates

## One step of the release gate: a gate armed on resume stays closed until nothing gated is held any more.
static func gate_step(gated: bool, any_held: bool) -> bool:
	return gated and any_held


## Tracks whether F is part of the fullscreen chord (Ctrl+Meta held), so melee can ignore it until F is released.
static func track_melee_chord(ev: InputEventKey) -> void:
	if ev.physical_keycode != KEY_F:
		return
	if not ev.pressed:
		melee_blocked = false
	elif ev.meta_pressed and ev.ctrl_pressed:
		melee_blocked = true


# ------------------------------------------------------------------ registration

static func register() -> void:
	for action in ACTIONS:
		var d: Dictionary = ACTIONS[action]
		if not InputMap.has_action(action):
			InputMap.add_action(action, float(d.get("dead", 0.5)))
		for k in d.get("keys", []):
			_add_key(action, k)
		for m in d.get("mouse", []):
			_add_mouse(action, m)
		for b in d.get("pad", []):
			_add_button(action, b)
		for a in d.get("axes", []):
			_add_axis(action, a[0], a[1])
	# ui_accept / ui_cancel: A / B (the engine defaults already; this makes sure on any build).
	_add_button("ui_accept", JOY_BUTTON_A)
	_add_button("ui_cancel", JOY_BUTTON_B)
	for pair in [["ui_up", JOY_BUTTON_DPAD_UP], ["ui_down", JOY_BUTTON_DPAD_DOWN],
			["ui_left", JOY_BUTTON_DPAD_LEFT], ["ui_right", JOY_BUTTON_DPAD_RIGHT]]:
		_add_button(pair[0], pair[1])
	_add_axis("ui_up", JOY_AXIS_LEFT_Y, -1.0)
	_add_axis("ui_down", JOY_AXIS_LEFT_Y, 1.0)
	_add_axis("ui_left", JOY_AXIS_LEFT_X, -1.0)
	_add_axis("ui_right", JOY_AXIS_LEFT_X, 1.0)
	# Cmd+Ctrl+F toggles fullscreen on macOS.
	var has_combo := false
	for e in InputMap.action_get_events("fullscreen_toggle"):
		if e is InputEventKey and (e as InputEventKey).meta_pressed:
			has_combo = true
	if not has_combo:
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_F
		ev.meta_pressed = true
		ev.ctrl_pressed = true
		InputMap.action_add_event("fullscreen_toggle", ev)


static func _add_key(action: String, keycode: Key) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and (e as InputEventKey).physical_keycode == keycode and not (e as InputEventKey).meta_pressed:
			return
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


static func _add_mouse(action: String, button: MouseButton) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == button:
			return
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


static func _add_button(action: String, button: JoyButton) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == button:
			return
	var ev := InputEventJoypadButton.new()
	ev.device = -1
	ev.button_index = button
	InputMap.action_add_event(action, ev)


static func _add_axis(action: String, axis: JoyAxis, value: float) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion and (e as InputEventJoypadMotion).axis == axis \
				and signf((e as InputEventJoypadMotion).axis_value) == signf(value):
			return
	var ev := InputEventJoypadMotion.new()
	ev.device = -1
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)


static func has_key_event(action: String) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey or e is InputEventMouseButton:
			return true
	return false


static func has_pad_event(action: String) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton or e is InputEventJoypadMotion:
			return true
	return false


# ------------------------------------------------------------------ prompts

## True for a joypad name that looks like a PlayStation pad.
static func is_ps_name(joy_name: String) -> bool:
	var n := joy_name.to_upper()
	return n.contains("PS3") or n.contains("PS4") or n.contains("PS5") or n.contains("DUALSHOCK") \
		or n.contains("DUALSENSE") or n.contains("PLAYSTATION") or n.contains("SONY")


## Raw label (no brackets) for an action. device: "keyboard" or "joypad".
static func label_for(action: String, device: String, ps: bool) -> String:
	if device == "joypad":
		if PAD_LABEL.has(action):
			var base: String = PAD_LABEL[action]
			return PS_LABEL.get(base, base) if ps else base
	elif KEY_LABEL.has(action):
		return KEY_LABEL[action]
	return action.to_upper()


static func current_label(action: String) -> String:
	return label_for(action, last_device, pad_ps)


## The bottom-line control hint for the HUD.
static func hint_text(device: String, ps: bool) -> String:
	var L := func(a: String) -> String: return label_for(a, device, ps)
	if device == "joypad":
		return "%s MOVE  %s LOOK  %s JUMP  %s DASH  %s SHOOT  %s MELEE  %s %s ABILITY  %s WEAPON  %s CAMERA  %s MENU" % [
			L.call("move"), L.call("look"), L.call("jump"), L.call("dash"), L.call("shoot"), L.call("melee"),
			L.call("ability_1"), L.call("ability_2"), L.call("weapon_select"), L.call("camera_toggle"), L.call("pause")]
	return "%s MOVE  %s JUMP  %s DASH  %s SHOOT  %s MELEE  %s %s ABILITY  %s WEAPON  %s CAMERA  %s MENU" % [
		L.call("move"), L.call("jump"), L.call("dash"), L.call("shoot"), L.call("melee"),
		L.call("ability_1"), L.call("ability_2"), L.call("weapon_select"), L.call("camera_toggle"), L.call("pause")]


## Look speed multiplier from aim assist.
static func assist_scale(on_target: bool, device: String) -> float:
	return 1.0 - AIM_ASSIST_SLOWDOWN if (on_target and device == "joypad") else 1.0


## Light rumble, only when a pad was the last device and the setting is on.
static func rumble(weak: float, strong: float, seconds: float) -> void:
	if last_device == "joypad" and rumble_enabled and not Input.get_connected_joypads().is_empty():
		Input.start_joy_vibration(pad_id, weak, strong, seconds)


# ------------------------------------------------------------------ node side

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	register()
	get_window().min_size = MIN_WINDOW
	if not Input.get_connected_joypads().is_empty():
		pad_id = Input.get_connected_joypads()[0]
		pad_ps = is_ps_name(Input.get_joy_name(pad_id))
	Input.joy_connection_changed.connect(_on_joy_connection)
	# The window can leave fullscreen without us (macOS green button): resync the flag once things settle.
	_sync_timer = Timer.new()
	_sync_timer.one_shot = true
	_sync_timer.wait_time = 0.4
	_sync_timer.timeout.connect(func(): get_node("/root/Graphics").sync_from_window())
	add_child(_sync_timer)
	get_window().size_changed.connect(_sync_timer.start)


func _notification(what: int) -> void:
	if (what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN) and _sync_timer != null:
		_sync_timer.start()


func _on_joy_connection(device: int, connected: bool) -> void:
	if connected:
		pad_id = device
		pad_ps = is_ps_name(Input.get_joy_name(device))


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		track_melee_chord(event)
	if event is InputEventKey and event.pressed and not event.echo and event.is_action_pressed("fullscreen_toggle"):
		var g = get_node("/root/Graphics")
		g.toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return
	var dev := ""
	if event is InputEventJoypadButton:
		dev = "joypad"
		pad_id = event.device
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.4:
		dev = "joypad"
		pad_id = event.device
	elif event is InputEventKey or event is InputEventMouseButton \
			or (event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > 2.0):
		dev = "keyboard"
	if dev != "" and dev != last_device:
		last_device = dev
		if dev == "joypad":
			pad_ps = is_ps_name(Input.get_joy_name(pad_id))
		device_changed.emit(dev)
	elif dev == "joypad":
		pad_ps = is_ps_name(Input.get_joy_name(pad_id))
