extends Control
## Base for the HUD panels: redraws only when signature() changes (or while animating()).
## Panels read live state through `hud` (scripts/hud.gd: player, shards, weapons, abilities, world).

const NeonPalette := preload("res://scripts/palette.gd")
const UiKit := preload("res://scripts/ui/ui_kit.gd")
const HD := preload("res://scripts/ui/hud/hud_draw.gd")

var hud: Control
var _sig: Array = []
var _forced := true


func setup(h: Control) -> void:
	hud = h
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = panel_size()


func panel_size() -> Vector2:
	return Vector2.ZERO


## Values the panel shows; a change triggers one redraw.
func signature() -> Array:
	return []


func animating() -> bool:
	return false


## Next tick redraws (device change, resize).
func force() -> void:
	_forced = true


func tick(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var s := signature()
	if _forced or animating() or s != _sig:
		_forced = false
		_sig = s
		queue_redraw()
