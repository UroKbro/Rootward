extends Node
## Autoload `Profile`: the player's meta progression (bits, unlocks, cosmetics, talents), saved to
## user://profile.cfg. The logic lives in profile_core.gd (RefCounted, unit-tested with a temp path).
## In screenshot mode (--shots=) it never reads or writes the real file: it starts from a fixed showcase profile.

const ProfileCore := preload("res://scripts/meta/profile_core.gd")
const Skins := preload("res://scripts/meta/skins.gd")

const SAVE_PATH := "user://profile.cfg"

signal changed

var core: RefCounted = ProfileCore.new(SAVE_PATH)
var persist := true


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			persist = false
	if persist:
		core.load_file()
	else:
		core.bits = 240
		core.owned["skin"] = ["mono"]
		core.owned["tint"] = ["sunset"]
		core.owned["crosshair"] = ["ring"]
		core.achievements = {"boss": true}


func save() -> void:
	if persist:
		core.save_file()
	changed.emit()


func bits() -> int:
	return core.bits


func effects() -> Dictionary:
	return core.effects()


## What the run uses: {"skin", "tint", "crosshair"} ids.
func cosmetics() -> Dictionary:
	return core.selected.duplicate()


func award_run(bits_earned: int) -> void:
	core.award_bits(bits_earned)
	core.runs += 1
	save()


## Game events (floor reached, boss beaten, combo, run won). Returns names of newly unlocked achievements.
func record_event(kind: String, value := 0) -> Array:
	var got: Array = core.record_event(kind, value)
	if not got.is_empty():
		save()
	return got
