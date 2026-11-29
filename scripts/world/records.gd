extends RefCounted
## Best run per folder, saved in a ConfigFile (user://records.cfg in the game; tests pass a temp path).
## The key is a hash of the folder path, so no path is written to the file. Pure file logic, no scene tree.
## Loaded with: const Records := preload("res://scripts/world/records.gd")

const CfgSafe := preload("res://scripts/world/cfg_safe.gd")
const MAX_ENTRIES := 200

var path: String
var _cfg := ConfigFile.new()


func _init(save_path: String) -> void:
	path = save_path
	CfgSafe.load_or_backup(_cfg, path)


static func key_for(folder_path: String) -> String:
	return "f%d" % absi(hash(folder_path.simplify_path()))


## {total, grade, floors, time, victory} or {} when this folder has no record yet.
func best(folder_path: String) -> Dictionary:
	var k := key_for(folder_path)
	if not _cfg.has_section(k):
		return {}
	return {
		"total": CfgSafe.get_int(_cfg, k, "total", 0),
		"grade": CfgSafe.get_string(_cfg, k, "grade", "D"),
		"floors": CfgSafe.get_int(_cfg, k, "floors", 0),
		"time": CfgSafe.get_float(_cfg, k, "time", 0.0),
		"victory": CfgSafe.get_bool(_cfg, k, "victory", false),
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
		res["new_best"] = false
		return res # a full file keeps its old records; the run still shows on the end screen
	_cfg.set_value(k, "total", total)
	_cfg.set_value(k, "grade", String(run.get("grade", "D")))
	_cfg.set_value(k, "floors", int(run.get("floors", 0)))
	_cfg.set_value(k, "time", float(run.get("time", 0.0)))
	_cfg.set_value(k, "victory", bool(run.get("victory", false)))
	_cfg.save(path)
	return res
