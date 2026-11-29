extends RefCounted
## Safe ConfigFile helpers: typed readers that fall back per key, and a .bad backup for files that fail to parse.
## Loaded with: const CfgSafe := preload("res://scripts/world/cfg_safe.gd")

## Loads `path` into `cfg`. A file that exists but does not parse is copied to "<path>.bad" first,
## so a later save cannot destroy it. Returns the load error (ERR_FILE_NOT_FOUND etc. when absent).
static func load_or_backup(cfg: ConfigFile, path: String) -> int:
	var err := cfg.load(path)
	if err != OK and FileAccess.file_exists(path):
		var src := FileAccess.open(path, FileAccess.READ)
		if src != null:
			var data := src.get_buffer(src.get_length())
			src.close()
			var dst := FileAccess.open(path + ".bad", FileAccess.WRITE)
			if dst != null:
				dst.store_buffer(data)
				dst.close()
	return err


static func get_int(cfg: ConfigFile, section: String, key: String, d: int) -> int:
	return to_int(cfg.get_value(section, key, d), d)


static func to_int(v, d: int) -> int:
	if v is int:
		return v
	if v is float and is_finite(v):
		return int(v)
	if v is String and (v as String).is_valid_int():
		return (v as String).to_int()
	return d


static func get_float(cfg: ConfigFile, section: String, key: String, d: float) -> float:
	var v = cfg.get_value(section, key, d)
	if v is int or (v is float and is_finite(v)):
		return float(v)
	if v is String and (v as String).is_valid_float():
		return (v as String).to_float()
	return d


static func get_bool(cfg: ConfigFile, section: String, key: String, d: bool) -> bool:
	var v = cfg.get_value(section, key, d)
	return v if v is bool else d


static func get_string(cfg: ConfigFile, section: String, key: String, d: String) -> String:
	var v = cfg.get_value(section, key, d)
	return v if v is String else d
