extends RefCounted
## Best run per folder, saved in a ConfigFile (user://records.cfg in the game; tests pass a temp path).
## The key is a hash of the folder path, so no path is written to the file. Pure file logic, no scene tree.
## Loaded with: const Records := preload("res://scripts/world/records.gd")

const MAX_ENTRIES := 200

var path: String
var _cfg := ConfigFile.new()


func _init(save_path: String) -> void:
	path = save_path
	_cfg.load(path)


static func key_for(folder_path: String) -> String:
	return "f%d" % absi(hash(folder_path.simplify_path()))


## {total, grade, floors, time, victory} or {} when this folder has no record yet.
func best(folder_path: String) -> Dictionary:
	var k := key_for(folder_path)
	if not _cfg.has_section(k):
		return {}
	return {
		"total": int(_cfg.get_value(k, "total", 0)),
		"grade": String(_cfg.get_value(k, "grade", "D")),
		"floors": int(_cfg.get_value(k, "floors", 0)),
		"time": float(_cfg.get_value(k, "time", 0.0)),
		"victory": bool(_cfg.get_value(k, "victory", false)),
	}


## Stores the run when it beats the folder's record. Returns {"new_best": bool, "previous": int, "best": int}.
func submit(folder_path: String, run: Dictionary) -> Dictionary:
	var prev := best(folder_path)
	var prev_total: int = prev.get("total", 0)
	var total := int(run.get("total", 0))
	var res := {"new_best": total > prev_total, "previous": prev_total, "best": maxi(total, prev_total)}
	if not res["new_best"]:
		return res
	var k := key_for(folder_path)
	if not _cfg.has_section(k) and _cfg.get_sections().size() >= MAX_ENTRIES:
		return res # a full file keeps its old records; the run still shows on the end screen
	_cfg.set_value(k, "total", total)
	_cfg.set_value(k, "grade", String(run.get("grade", "D")))
	_cfg.set_value(k, "floors", int(run.get("floors", 0)))
	_cfg.set_value(k, "time", float(run.get("time", 0.0)))
	_cfg.set_value(k, "victory", bool(run.get("victory", false)))
	_cfg.save(path)
	return res
