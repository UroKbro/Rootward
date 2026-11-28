extends Node
## Graphics presets (Low / Medium / High) plus per-option overrides.
## Autoloaded as `Graphics`. Anything that renders listens to `changed`.

signal changed

const SAVE_PATH := "user://settings.cfg"

const PRESETS := {
	"Low": {
		"raycast_res": Vector2(320, 180),
		"render_scale": 0.5,
		"max_lights": 4,
		"shadows": "off",
		"particles": 0.5,
		"glow": false,
		"aa": "off",
		"light_spill": false,
		"fps_cap": 60,
	},
	"Medium": {
		"raycast_res": Vector2(480, 270),
		"render_scale": 0.75,
		"max_lights": 12,
		"shadows": "bosses",
		"particles": 1.0,
		"glow": true,
		"aa": "fxaa",
		"light_spill": true,
		"fps_cap": 60,
	},
	"High": {
		"raycast_res": Vector2(640, 360),
		"render_scale": 1.0,
		"max_lights": 32,
		"shadows": "all",
		"particles": 1.5,
		"glow": true,
		"aa": "msaa4",
		"light_spill": true,
		"fps_cap": 120,
	},
}
const PRESET_ORDER := ["Low", "Medium", "High"]

var preset: String = "Medium"
## Per-option overrides on top of the preset ("Custom" in the menu).
var overrides: Dictionary = {}
## 0.0 = deepest, most retro floor; 1.0 = root, most modern. Set by the game per floor.
var era: float = 0.0


func _ready() -> void:
	_load()
	apply()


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


## Retro pixel grid after the era gradient: deep floors run at 60% of the preset's
## raycast resolution, the root at 100%. Works the same on every preset.
func effective_raycast_res() -> Vector2:
	var base: Vector2 = get_value("raycast_res")
	return (base * lerpf(0.6, 1.0, era)).round()


## Palette size after the era gradient: 8 levels per channel deep, 32 at the root.
func effective_color_levels() -> float:
	return lerpf(8.0, 32.0, era * era)


func apply() -> void:
	var vp := get_tree().root.get_viewport() if get_tree() else null
	if vp:
		vp.scaling_3d_scale = float(get_value("render_scale"))
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		match String(get_value("aa")):
			"off":
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			"fxaa":
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			"msaa4":
				vp.msaa_3d = Viewport.MSAA_4X
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	Engine.max_fps = int(get_value("fps_cap"))
	changed.emit()


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		preset = _default_preset()
		return
	preset = cfg.get_value("graphics", "preset", _default_preset())
	if not PRESETS.has(preset):
		preset = "Medium"
	overrides = cfg.get_value("graphics", "overrides", {})


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "preset", preset)
	cfg.set_value("graphics", "overrides", overrides)
	cfg.save(SAVE_PATH)


## First-launch guess from the GPU name. Apple Pro/Max/Ultra chips get High.
func _default_preset() -> String:
	var gpu := RenderingServer.get_video_adapter_name()
	for tier in ["Pro", "Max", "Ultra"]:
		if gpu.contains("Apple") and gpu.contains(tier):
			return "High"
	return "Medium"
