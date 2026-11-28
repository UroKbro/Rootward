extends Node
const Inputs := preload("res://scripts/input_setup.gd")
## Graphics presets (Low / Medium / High) plus per-option overrides.
## Autoloaded as `Graphics`. Anything that renders listens to `changed`.

signal changed

const SAVE_PATH := "user://settings.cfg"

const PRESETS := {
	"Low": {
		"raycast_res": Vector2(320, 180),
		"max_lights": 4,
		"light_spill": false,
		"particles": 0.5,
		"fps_cap": 60,
	},
	"Medium": {
		"raycast_res": Vector2(480, 270),
		"max_lights": 12,
		"light_spill": true,
		"particles": 1.0,
		"fps_cap": 60,
	},
	"High": {
		"raycast_res": Vector2(640, 360),
		"max_lights": 24,
		"light_spill": true,
		"particles": 1.5,
		"fps_cap": 120,
	},
}
const PRESET_ORDER := ["Low", "Medium", "High"]

var preset: String = "Medium"
## Per-option overrides on top of the preset ("Custom" in the menu).
var overrides: Dictionary = {}
## 0.0 = deepest floor, 1.0 = root. Drives the per-floor palette mood later (M6), never the art style.
var era: float = 0.0
## Look sensitivity multiplier (mouse and stick), gamepad rumble toggle, fullscreen state. Persisted with the preset.
const SENS_MIN := 0.5
const SENS_MAX := 2.0
const SENS_STEP := 0.25
var sensitivity := 1.0
var rumble := true
var fullscreen := false


func _ready() -> void:
	_load()
	apply()
	apply_window()


func get_value(key: String) -> Variant:
	if overrides.has(key):
		return overrides[key]
	return PRESETS[preset][key]


func set_preset(name: String) -> void:
	if not PRESETS.has(name):
		push_warning("Unknown graphics preset: %s" % name)
		return
	preset = name
	overrides.clear()
	apply()
	_save()


func set_override(key: String, value: Variant) -> void:
	overrides[key] = value
	apply()
	_save()


func set_era(value: float) -> void:
	era = clampf(value, 0.0, 1.0)
	changed.emit()


## Pixel grid for the whole view (the shared pixel filter). Same art style on every preset.
func effective_raycast_res() -> Vector2:
	return get_value("raycast_res")


func apply() -> void:
	var vp := get_tree().root.get_viewport() if get_tree() else null
	if vp:
		# The pixel filter does the anti-aliasing job; smoothing would blur the pixel art.
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		vp.scaling_3d_scale = 1.0
	Engine.max_fps = int(get_value("fps_cap"))
	changed.emit()


func set_sensitivity(v: float) -> void:
	sensitivity = clampf(snappedf(v, SENS_STEP), SENS_MIN, SENS_MAX)
	_save()


func set_rumble(on: bool) -> void:
	rumble = on
	Inputs.rumble_enabled = on
	_save()


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	apply_window()
	_save()


static func mode_is_fullscreen(mode: int) -> bool:
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


## Toggles from the real window mode, not the stored flag (which can be stale).
func toggle_fullscreen() -> void:
	set_fullscreen(not mode_is_fullscreen(DisplayServer.window_get_mode()))


## Adopts the real window mode into the flag and persists it when they differ.
func sync_from_window() -> void:
	var real := mode_is_fullscreen(DisplayServer.window_get_mode())
	if real != fullscreen:
		fullscreen = real
		_save()


func apply_window() -> void:
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		preset = _default_preset()
		return
	preset = cfg.get_value("graphics", "preset", _default_preset())
	if not PRESETS.has(preset):
		preset = "Medium"
	overrides = cfg.get_value("graphics", "overrides", {})
	sensitivity = clampf(float(cfg.get_value("input", "sensitivity", 1.0)), SENS_MIN, SENS_MAX)
	rumble = bool(cfg.get_value("input", "rumble", true))
	Inputs.rumble_enabled = rumble
	fullscreen = bool(cfg.get_value("window", "fullscreen", false))


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH) # keep sections other systems may add
	cfg.set_value("graphics", "preset", preset)
	cfg.set_value("graphics", "overrides", overrides)
	cfg.set_value("input", "sensitivity", sensitivity)
	cfg.set_value("input", "rumble", rumble)
	cfg.set_value("window", "fullscreen", fullscreen)
	cfg.save(SAVE_PATH)


## First-launch guess from the GPU name. Apple Pro/Max/Ultra chips get High.
func _default_preset() -> String:
	var gpu := RenderingServer.get_video_adapter_name()
	for tier in ["Pro", "Max", "Ultra"]:
		if gpu.contains("Apple") and gpu.contains(tier):
			return "High"
	return "Medium"
