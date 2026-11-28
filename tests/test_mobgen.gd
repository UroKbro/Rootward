extends RefCounted

const T := preload("res://tests/t.gd")
const MobGen := preload("res://scripts/world/mobgen.gd")

const NOW := 1_800_000_000
const DAY := 86400

func _file(ext: String, size := 1000, mtime := NOW - 200 * DAY) -> Dictionary:
	return {"name": "f." + ext, "ext": ext, "size": size, "mtime": mtime, "hidden": false}

func _dir(files: Array, subtree := -1) -> Dictionary:
	return {"name": "d", "path": "/x/d", "is_dir": true, "depth": 0, "files": files, "dirs": [],
		"file_count": files.size(), "subtree_files": files.size() if subtree < 0 else subtree,
		"hidden": false, "truncated": false, "links": 0}

func test_families_table() -> void:
	var expect := {"scriptling": [3, 2.6, 10, 30], "glint": [2, 3.2, 8, 30], "echo": [4, 2.2, 14, 35],
		"hoarder": [8, 1.8, 16, 50], "scribe": [3, 2.4, 0, 40], "swarm": [1, 5.0, 5, 10],
		"elite": [10, 3.4, 22, 80], "glitch": [3, 3.6, 12, 25]}
	T.eq(MobGen.FAMILIES.size(), 8, "8 families")
	for k in expect:
		var f: Dictionary = MobGen.FAMILIES[k]
		T.eq(f["hp"], expect[k][0], k + " hp")
		T.near(f["speed"], expect[k][1], 0.0001, k + " speed")
		T.eq(f["damage"], expect[k][2], k + " dmg")
		T.eq(f["points"], expect[k][3], k + " pts")
		T.eq(f["behavior"], k, k + " behavior")
		T.ok(f["color"] is Color, k + " color")

func test_family_for_ext() -> void:
	T.eq(MobGen.family_for_ext("py"), "scriptling", "py")
	T.eq(MobGen.family_for_ext("kt"), "scriptling", "kt")
	T.eq(MobGen.family_for_ext("png"), "glint", "png")
	T.eq(MobGen.family_for_ext("mp3"), "echo", "mp3")
	T.eq(MobGen.family_for_ext("zip"), "hoarder", "zip")
	T.eq(MobGen.family_for_ext("pdf"), "scribe", "pdf")
	T.eq(MobGen.family_for_ext("json"), "swarm", "json")
	T.eq(MobGen.family_for_ext("exe"), "elite", "exe")
	T.eq(MobGen.family_for_ext("xyz"), "glitch", "unknown")
	T.eq(MobGen.family_for_ext(""), "glitch", "empty")
	T.eq(MobGen.family_for_ext("PY"), "scriptling", "case")

func test_roster_proportional() -> void:
	var files: Array = []
	for i in 90:
		files.append(_file("py"))
	for i in 10:
		files.append(_file("png"))
	var r := MobGen.roster_for_dir(_dir(files), 5, 200, NOW)
	T.eq(r.size(), 200, "count")
	var py := 0
	for e in r:
		if e["family"] == "scriptling":
			py += 1
		T.ok(e["family"] in ["scriptling", "glint"], "only present families")
		for k in ["hp", "speed", "damage", "points", "color", "scale", "variant", "sprite_seed"]:
			T.ok(e.has(k), "key " + k)
	T.ok(py >= 150 and py <= 195, "mostly scriptling: %d" % py)
	T.eq(r, MobGen.roster_for_dir(_dir(files), 5, 200, NOW), "deterministic")

func test_roster_empty_dir_glitch() -> void:
	for e in MobGen.roster_for_dir(_dir([]), 1, 10, NOW):
		T.eq(e["family"], "glitch", "glitch")

func test_variants_and_size() -> void:
	var base: Dictionary = MobGen.FAMILIES["scriptling"]
	var normal := MobGen.roster_for_dir(_dir([_file("py", 1000, NOW - 200 * DAY)]), 1, 1, NOW)[0]
	T.eq(normal["variant"], "normal", "normal")
	T.near(normal["speed"], base["speed"], 0.0001, "normal speed")
	var dormant := MobGen.roster_for_dir(_dir([_file("py", 1000, NOW - 800 * DAY)]), 1, 1, NOW)[0]
	T.eq(dormant["variant"], "dormant", "dormant")
	T.near(dormant["speed"], normal["speed"] * 0.8, 0.0001, "dormant slower")
	T.ok(dormant["hp"] >= normal["hp"], "dormant hp >=")
	var big_d := MobGen.roster_for_dir(_dir([_file("exe", 1000, NOW - 800 * DAY)]), 1, 1, NOW)[0]
	var big_n := MobGen.roster_for_dir(_dir([_file("exe", 1000, NOW - 200 * DAY)]), 1, 1, NOW)[0]
	T.ok(big_d["hp"] > big_n["hp"], "dormant has more hp")
	var fresh := MobGen.roster_for_dir(_dir([_file("py", 1000, NOW - 5 * DAY)]), 1, 1, NOW)[0]
	T.eq(fresh["variant"], "fresh", "fresh")
	T.near(fresh["speed"], normal["speed"] * 1.2, 0.0001, "fresh faster")
	var tiny := MobGen.roster_for_dir(_dir([_file("hdr", 10)]), 1, 1, NOW)[0]
	var huge := MobGen.roster_for_dir(_dir([_file("hdr", 10_000_000_000)]), 1, 1, NOW)[0]
	T.near(tiny["scale"], 1.0, 0.0001, "min scale")
	T.near(huge["scale"], 1.6, 0.0001, "max scale")
	T.ok(huge["hp"] >= tiny["hp"] * 2 - 1, "hp doubles")
	var mid := MobGen.roster_for_dir(_dir([_file("hdr", 100_000)]), 1, 1, NOW)[0]
	T.ok(mid["scale"] > 1.0 and mid["scale"] < 1.6, "mid scale")

func test_boss() -> void:
	var files: Array = []
	for i in 7:
		files.append(_file("zip"))
	var d := _dir(files, 63)
	var b := MobGen.boss_for_dir(d, 3, false)
	T.eq(b["family"], "hoarder", "dominant")
	T.eq(b["hp"], 400 + 40 * 6, "63 files -> log2(64)=6 -> 640")
	T.eq(MobGen.boss_for_dir(d, 3, true)["hp"], 1280, "final x2")
	T.ok(b["pattern"] in ["radial", "charge", "summon", "spiral"], "pattern")
	T.ok(b.has("color") and b.has("parts_seed"), "keys")
	T.eq(b, MobGen.boss_for_dir(d, 3, false), "deterministic")
	T.eq(MobGen.boss_for_dir(_dir([], 0), 1, false)["family"], "glitch", "empty dir glitch")
	T.eq(MobGen.boss_for_dir(_dir([], 0), 1, false)["hp"], 400, "empty hp")
