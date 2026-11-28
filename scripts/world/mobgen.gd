extends RefCounted
## Enemy and boss specs from a directory's files. Pure logic, deterministic.

const NeonPalette := preload("res://scripts/palette.gd")

const FAMILIES := {
	"scriptling": {"hp": 3, "speed": 2.6, "damage": 10, "points": 30, "color": NeonPalette.LIME, "behavior": "scriptling"},
	"glint": {"hp": 2, "speed": 3.2, "damage": 8, "points": 30, "color": NeonPalette.CYAN, "behavior": "glint"},
	"echo": {"hp": 4, "speed": 2.2, "damage": 14, "points": 35, "color": NeonPalette.VIOLET, "behavior": "echo"},
	"hoarder": {"hp": 8, "speed": 1.8, "damage": 16, "points": 50, "color": NeonPalette.ORANGE, "behavior": "hoarder"},
	"scribe": {"hp": 3, "speed": 2.4, "damage": 0, "points": 40, "color": NeonPalette.CREAM, "behavior": "scribe"},
	"swarm": {"hp": 1, "speed": 5.0, "damage": 5, "points": 10, "color": NeonPalette.MINT, "behavior": "swarm"},
	"elite": {"hp": 10, "speed": 3.4, "damage": 22, "points": 80, "color": NeonPalette.HOT_PINK, "behavior": "elite"},
	"glitch": {"hp": 3, "speed": 3.6, "damage": 12, "points": 25, "color": NeonPalette.YELLOW, "behavior": "glitch"},
}

const EXT_FAMILY := {
	"scriptling": ["py", "js", "ts", "sh", "cs", "gd", "rb", "go", "rs", "java", "c", "cpp", "h", "lua", "php", "swift", "kt"],
	"glint": ["png", "jpg", "jpeg", "gif", "bmp", "webp", "svg", "psd", "tiff", "heic"],
	"echo": ["mp3", "wav", "ogg", "flac", "m4a", "mp4", "mov", "mkv", "avi", "webm"],
	"hoarder": ["zip", "7z", "tar", "gz", "rar", "dmg", "iso", "jar"],
	"scribe": ["pdf", "doc", "docx", "txt", "md", "rtf", "odt", "pages", "key", "ppt", "pptx", "xls", "xlsx", "numbers"],
	"swarm": ["log", "csv", "json", "xml", "yml", "yaml", "toml", "ini", "cfg", "db", "sqlite", "plist"],
	"elite": ["exe", "app", "dll", "so", "dylib", "bin", "msi", "pkg", "deb", "apk"],
}

const FAMILY_ORDER := ["scriptling", "glint", "echo", "hoarder", "scribe", "swarm", "elite", "glitch"]
const BOSS_PATTERN := {
	"scriptling": "radial", "glint": "spiral", "echo": "radial", "hoarder": "charge",
	"scribe": "summon", "swarm": "summon", "elite": "charge", "glitch": "spiral",
}
const DAY := 86400


static func family_for_ext(ext: String) -> String:
	var e := ext.to_lower()
	for fam in EXT_FAMILY:
		if e in EXT_FAMILY[fam]:
			return fam
	return "glitch"


## 0..1 from file size: 100 B -> 0, 100 MB -> 1 (log10, clamped).
static func _size_t(size: int) -> float:
	return clampf((log(float(maxi(size, 1))) / log(10.0) - 2.0) / 6.0, 0.0, 1.0)


static func roster_for_dir(dir_node: Dictionary, seed: int, count: int, now: int = -1) -> Array[Dictionary]:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var files: Array = dir_node["files"]
	var out: Array[Dictionary] = []
	for i in count:
		var fam := "glitch"
		var size := 0
		var mtime := 0
		if not files.is_empty():
			var f: Dictionary = files[rng.randi() % files.size()]
			fam = family_for_ext(f["ext"])
			size = int(f["size"])
			mtime = int(f["mtime"])
		var base: Dictionary = FAMILIES[fam]
		var t := _size_t(size)
		var hp := float(base["hp"]) * (1.0 + t)
		var speed := float(base["speed"])
		var variant := "normal"
		if mtime > 0 and now - mtime > 730 * DAY:
			variant = "dormant"
			speed *= 0.8
			hp *= 1.3
		elif mtime > 0 and now - mtime < 30 * DAY:
			variant = "fresh"
			speed *= 1.2
		out.append({
			"family": fam, "hp": maxi(1, int(round(hp))), "speed": speed, "damage": base["damage"],
			"points": base["points"], "color": base["color"], "scale": 1.0 + 0.6 * t,
			"variant": variant, "sprite_seed": int(rng.randi()),
		})
	return out


static func boss_for_dir(dir_node: Dictionary, seed: int, is_final: bool) -> Dictionary:
	var counts := {}
	for f in dir_node["files"]:
		var fam := family_for_ext(f["ext"])
		counts[fam] = counts.get(fam, 0) + 1
	var best := "glitch"
	var best_n := 0
	for fam in FAMILY_ORDER:
		if counts.get(fam, 0) > best_n:
			best = fam
			best_n = counts[fam]
	var hp := 400 + int(round(40.0 * log(float(int(dir_node["subtree_files"]) + 1)) / log(2.0)))
	if is_final:
		hp *= 2
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	return {
		"family": best, "hp": hp, "pattern": BOSS_PATTERN[best],
		"color": FAMILIES[best]["color"], "parts_seed": int(rng.randi()),
	}
