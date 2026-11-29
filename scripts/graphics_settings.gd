extends Node
const Inputs := preload("res://scripts/input_setup.gd")
const CfgSafe := preload("res://scripts/world/cfg_safe.gd")
## Graphics presets (Low / Medium / High) plus per-option overrides.
## Autoloaded as `Graphics`. Anything that renders listens to `changed`.

signal changed

const SAVE_PATH := "user://settings.cfg"
## Where this instance reads and writes (tests point it at a temp file).
var save_path := SAVE_PATH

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
## Volumes 0..1 (master / music / sfx), field of view in degrees, and the 1st/3rd person camera preference.
const VOL_STEP := 0.1
const FOV_MIN := 70.0
const FOV_MAX := 110.0
const FOV_STEP := 5.0
const FOV_DEFAULT := 90.0
var master_vol := 0.8
var music_vol := 0.7
var sfx_vol := 0.9
var fov := FOV_DEFAULT
var third_person := false


var persist := true ## false in screenshot mode (--shots=): nothing is written to settings.cfg


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			persist = false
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


static func clamp_vol(v: float) -> float:
	return clampf(snappedf(v, VOL_STEP), 0.0, 1.0)


## bus is "master", "music" or "sfx".
func set_volume(bus: String, v: float) -> void:
	v = clamp_vol(v)
	match bus:
		"master": master_vol = v
		"music": music_vol = v
		"sfx": sfx_vol = v
		_: return
	_save()
	changed.emit()


func volume(bus: String) -> float:
	match bus:
		"master": return master_vol
		"music": return music_vol
		_: return sfx_vol


func set_fov(v: float) -> void:
	fov = clampf(snappedf(v, FOV_STEP), FOV_MIN, FOV_MAX)
	_save()
	changed.emit()


func set_third_person(on: bool) -> void:
	third_person = on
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
	var err: int = CfgSafe.load_or_backup(cfg, save_path) if persist else cfg.load(save_path)
	if err != OK:
		preset = _default_preset()
		return
	preset = CfgSafe.get_string(cfg, "graphics", "preset", _default_preset())
	if not PRESETS.has(preset):
		preset = "Medium"
	overrides = {}
	var ov = cfg.get_value("graphics", "overrides", {})
	if ov is Dictionary:
		for k in ov:
			# Only known keys of the same type as the preset value; anything else is dropped.
			if k is String and PRESETS["Medium"].has(k) and typeof(ov[k]) == typeof(PRESETS["Medium"][k]):
				overrides[k] = ov[k]
	sensitivity = clampf(CfgSafe.get_float(cfg, "input", "sensitivity", 1.0), SENS_MIN, SENS_MAX)
	rumble = CfgSafe.get_bool(cfg, "input", "rumble", true)
	Inputs.rumble_enabled = rumble
	fullscreen = CfgSafe.get_bool(cfg, "window", "fullscreen", false)
	master_vol = clamp_vol(CfgSafe.get_float(cfg, "audio", "master", 0.8))
	music_vol = clamp_vol(CfgSafe.get_float(cfg, "audio", "music", 0.7))
	sfx_vol = clamp_vol(CfgSafe.get_float(cfg, "audio", "sfx", 0.9))
	fov = clampf(snappedf(CfgSafe.get_float(cfg, "view", "fov", FOV_DEFAULT), FOV_STEP), FOV_MIN, FOV_MAX)
	third_person = CfgSafe.get_bool(cfg, "view", "third_person", false)


func _save() -> void:
	if not persist:
		return # --shots= never writes the real settings file
	var cfg := ConfigFile.new()
	CfgSafe.load_or_backup(cfg, save_path) # keep sections other systems may add
	cfg.set_value("graphics", "preset", preset)
	cfg.set_value("graphics", "overrides", overrides)
	cfg.set_value("input", "sensitivity", sensitivity)
	cfg.set_value("input", "rumble", rumble)
	cfg.set_value("window", "fullscreen", fullscreen)
	cfg.set_value("audio", "master", master_vol)
	cfg.set_value("audio", "music", music_vol)
	cfg.set_value("audio", "sfx", sfx_vol)
	cfg.set_value("view", "fov", fov)
	cfg.set_value("view", "third_person", third_person)
	cfg.save(save_path)


## First-launch guess from the GPU name. Apple Pro/Max/Ultra chips get High.
func _default_preset() -> String:
	var gpu := RenderingServer.get_video_adapter_name()
	for tier in ["Pro", "Max", "Ultra"]:
		if gpu.contains("Apple") and gpu.contains(tier):
			return "High"
	return "Medium"
