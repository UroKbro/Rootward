extends RefCounted
## Named InputMap actions for melee and abilities (keyboard + mouse). Task 10 adds pad events to the same actions.
##   melee      F, right mouse
##   ability_1  Q
##   ability_2  E


static func ensure() -> void:
	_add_key("melee", KEY_F)
	_add_mouse("melee", MOUSE_BUTTON_RIGHT)
	_add_key("ability_1", KEY_Q)
	_add_key("ability_2", KEY_E)


static func _add_key(action: String, keycode: Key) -> void:
	_ensure_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and (e as InputEventKey).physical_keycode == keycode:
			return
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


static func _add_mouse(action: String, button: MouseButton) -> void:
	_ensure_action(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == button:
			return
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


static func _ensure_action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
