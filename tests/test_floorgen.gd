extends RefCounted

const T := preload("res://tests/t.gd")
const FloorGen := preload("res://scripts/world/floorgen.gd")

func _dir(files: int) -> Dictionary:
	var fl: Array = []
	for i in files:
		fl.append({"name": "f%d.py" % i, "ext": "py", "size": 100, "mtime": 0, "hidden": false})
	return {"name": "d", "path": "/x/d", "is_dir": true, "depth": 0, "files": fl, "dirs": [],
		"file_count": files, "subtree_files": files, "hidden": false, "truncated": false, "links": 0}

func _open_cells(f: Dictionary) -> Array:
	var out: Array = []
	var m: PackedStringArray = f["map"]
	for y in m.size():
		for x in m[y].length():
			if m[y][x] == ".":
				out.append(Vector2i(x, y))
	return out

func _bfs(f: Dictionary, start: Vector2i) -> Dictionary:
	var m: PackedStringArray = f["map"]
	var dist := {start: 0}
	var q: Array = [start]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n.x < 0 or n.y < 0 or n.y >= m.size() or n.x >= m[n.y].length():
				continue
			if m[n.y][n.x] == "." and not dist.has(n):
				dist[n] = dist[c] + 1
				q.append(n)
	return dist

func test_determinism() -> void:
	var a := FloorGen.generate(_dir(30), 1, 5, 12345)
	var b := FloorGen.generate(_dir(30), 1, 5, 12345)
	T.eq(a, b, "same inputs same floor")
	var c := FloorGen.generate(_dir(30), 1, 5, 999)
	T.ok(a["map"] != c["map"], "different seed differs")

func test_size() -> void:
	T.eq(FloorGen.generate(_dir(0), 0, 5, 1)["size"], Vector2i(16, 16), "min size")
	var big := FloorGen.generate(_dir(100000), 0, 5, 1)
	T.eq(big["size"], Vector2i(40, 40), "max size")
	var f := FloorGen.generate(_dir(15), 0, 5, 1)
	T.eq(f["size"], Vector2i(32, 32), "15 files -> 16+16")
	T.eq(f["map"].size(), 32, "rows")
	T.eq(f["map"][0].length(), 32, "cols")

func test_connectivity_border_open_cells() -> void:
	for files in [0, 5, 40, 500]:
		for seed in [1, 2, 3, 77]:
			var f := FloorGen.generate(_dir(files), seed % 4, 6, seed)
			var m: PackedStringArray = f["map"]
			var w: int = f["size"].x
			for x in w:
				T.ok(m[0][x] != "." and m[m.size() - 1][x] != ".", "border row solid")
			for y in m.size():
				T.ok(m[y][0] != "." and m[y][w - 1] != ".", "border col solid")
			for row in m:
				for ch in row:
					T.ok(ch in [".", "1", "2", "3"], "valid char")
			var open := _open_cells(f)
			var dist := _bfs(f, f["spawn"])
			T.eq(dist.size(), open.size(), "all open reachable files=%d seed=%d" % [files, seed])
			T.ok(m[f["spawn"].y][f["spawn"].x] == ".", "spawn open")
			T.ok(m[f["exit"].y][f["exit"].x] == ".", "exit open")
			var mx := 0
			for k in dist:
				mx = maxi(mx, dist[k])
			T.ok(dist[f["exit"]] >= 0.6 * mx, "exit far")
			T.ok(f["spawn"] != f["exit"], "distinct")

func test_wall_ids_and_theme() -> void:
	var f := FloorGen.generate(_dir(300), 0, 5, 42)
	var seen := {}
	for row in f["map"]:
		for ch in row:
			if ch != ".":
				seen[ch] = true
	T.ok(seen.size() >= 2, "multiple wall ids")
	T.ok(f["theme"] >= 0 and f["theme"] <= 3, "theme range")

func test_shards_and_enemies() -> void:
	var f := FloorGen.generate(_dir(60), 0, 5, 7)
	T.ok(f["shard_cells"].size() >= 12 and f["shard_cells"].size() <= 30, "shard count")
	for c in f["shard_cells"]:
		T.eq(f["map"][c.y][c.x], ".", "shard on open")
	T.eq(f["enemy_count"], 14, "4 + 60/6")
	T.eq(FloorGen.generate(_dir(0), 0, 5, 7)["enemy_count"], 4, "min")
	T.eq(FloorGen.generate(_dir(1000), 0, 5, 7)["enemy_count"], 18, "max")

func test_boss_rule() -> void:
	T.ok(not FloorGen.generate(_dir(60), 0, 6, 7)["is_boss"], "0 no")
	T.ok(not FloorGen.generate(_dir(60), 1, 6, 7)["is_boss"], "1 no")
	T.ok(FloorGen.generate(_dir(60), 2, 6, 7)["is_boss"], "2 yes")
	T.ok(not FloorGen.generate(_dir(60), 3, 6, 7)["is_boss"], "3 no")
	T.ok(FloorGen.generate(_dir(60), 5, 6, 7)["is_boss"], "5 yes")
	T.ok(FloorGen.generate(_dir(60), 3, 4, 7)["is_boss"], "final yes")
	var b := FloorGen.generate(_dir(60), 2, 6, 7)
	T.eq(b["enemy_count"], 11, "boss -3")
	T.eq(FloorGen.generate(_dir(0), 2, 6, 7)["enemy_count"], 2, "boss min 2")

func test_boss_arena() -> void:
	for seed in [1, 2, 3, 4, 5, 6]:
		var f := FloorGen.generate(_dir(seed * 20), 2, 6, seed)
		var r: Rect2i = f["boss_arena"]
		T.ok(r.size.x >= 8 and r.size.y >= 8, "arena >= 8x8")
		T.ok(r.has_point(f["exit"]), "arena contains exit")
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				T.eq(f["map"][y][x], ".", "arena open")
	var n := FloorGen.generate(_dir(20), 0, 6, 1)
	T.ok(not n.has("boss_arena") or n["boss_arena"] == Rect2i(), "no arena on normal")
