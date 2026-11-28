extends RefCounted
## Procedural rooms-and-corridors floor from a directory node. Pure logic, deterministic.

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


static func generate(dir_node: Dictionary, floor_index: int, run_length: int, seed: int) -> Dictionary:
	var files: int = int(dir_node["file_count"])
	var side := clampi(int(round(16.0 + 4.0 * log(float(files + 1)) / log(2.0))), 16, 40)
	var is_boss := (floor_index % 3 == 2) or (floor_index == run_length - 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, floor_index])

	# grid[y][x]: 0 = wall, >0 = open cell owned by room id (1-based wall id 1..3)
	var grid: Array = []
	for y in side:
		var row: Array = []
		row.resize(side)
		row.fill(0)
		grid.append(row)

	var rooms: Array[Rect2i] = []
	var arena := Rect2i()
	if is_boss:
		var aw := rng.randi_range(8, 10)
		var ah := rng.randi_range(8, 10)
		arena = Rect2i(rng.randi_range(1, side - 1 - aw), rng.randi_range(1, side - 1 - ah), aw, ah)
		rooms.append(arena)
		_carve(grid, arena, 1)
	var target := clampi(4 + files / 8, 4, 14)
	var attempts := 0
	while rooms.size() < target + (1 if is_boss else 0) and attempts < 200:
		attempts += 1
		var w := rng.randi_range(3, 7)
		var h := rng.randi_range(3, 7)
		var r := Rect2i(rng.randi_range(1, side - 1 - w), rng.randi_range(1, side - 1 - h), w, h)
		var ok := true
		for o in rooms:
			if r.grow(1).intersects(o):
				ok = false
				break
		if not ok:
			continue
		_carve(grid, r, 1 + rooms.size() % 3)
		if not rooms.is_empty():
			var prev: Rect2i = rooms[rooms.size() - 1]
			_corridor(grid, _center(prev), _center(r), 1 + (rooms.size() - 1) % 3, rng)
		rooms.append(r)
	if rooms.size() < 2:
		# degenerate (should not happen): force a second room
		var r2 := Rect2i(1, 1, 4, 4) if not rooms[0].intersects(Rect2i(1, 1, 4, 4)) else Rect2i(side - 5, side - 5, 4, 4)
		_carve(grid, r2, 2)
		_corridor(grid, _center(rooms[0]), _center(r2), 2, rng)
		rooms.append(r2)

	var spawn: Vector2i
	var exit_cell: Vector2i
	if is_boss:
		exit_cell = _center(arena)
		spawn = _farthest(grid, exit_cell)[0]
		for _i in 6:
			var dist := _bfs(grid, spawn)
			var mx := 0
			for k in dist:
				mx = maxi(mx, dist[k])
			var best := exit_cell
			var bd := -1
			for y in range(arena.position.y, arena.end.y):
				for x in range(arena.position.x, arena.end.x):
					var c := Vector2i(x, y)
					if dist[c] > bd:
						bd = dist[c]
						best = c
			exit_cell = best
			if float(bd) >= 0.6 * mx:
				break
			spawn = _farthest(grid, exit_cell)[0]
	else:
		spawn = _center(rooms[0])
		var dist := _bfs(grid, spawn)
		var mx := 0
		for k in dist:
			mx = maxi(mx, dist[k])
		var cands: Array[Vector2i] = []
		for k in dist:
			if float(dist[k]) >= 0.6 * mx and k != spawn:
				cands.append(k)
		cands.sort_custom(func(a: Vector2i, b: Vector2i): return a.y < b.y or (a.y == b.y and a.x < b.x))
		exit_cell = cands[rng.randi() % cands.size()]

	# shards on open cells (not spawn/exit)
	var open: Array[Vector2i] = []
	for y in side:
		for x in side:
			if grid[y][x] > 0 and Vector2i(x, y) != spawn and Vector2i(x, y) != exit_cell:
				open.append(Vector2i(x, y))
	var n_shards := mini(clampi(12 + files / 6, 12, 30), open.size())
	var shards: Array[Vector2i] = []
	for i in n_shards:
		var j := rng.randi_range(i, open.size() - 1)
		var tmp := open[i]
		open[i] = open[j]
		open[j] = tmp
		shards.append(open[i])

	var map := PackedStringArray()
	for y in side:
		var s := ""
		for x in side:
			if grid[y][x] > 0:
				s += "."
			else:
				s += str(_wall_id(grid, x, y, side))
		map.append(s)

	var enemies := clampi(4 + files / 6, 4, 18)
	if is_boss:
		enemies = maxi(2, enemies - 3)
	var out := {
		"map": map, "size": Vector2i(side, side), "spawn": spawn, "exit": exit_cell,
		"shard_cells": shards, "enemy_count": enemies, "is_boss": is_boss,
		"theme": rng.randi() % 4,
	}
	if is_boss:
		out["boss_arena"] = arena
	assert(_bfs(grid, spawn).size() == open.size() + 2, "floor must be fully connected")
	return out


static func _center(r: Rect2i) -> Vector2i:
	return r.position + r.size / 2


static func _carve(grid: Array, r: Rect2i, id: int) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			grid[y][x] = id


static func _corridor(grid: Array, a: Vector2i, b: Vector2i, id: int, rng: RandomNumberGenerator) -> void:
	var horiz_first := rng.randi() % 2 == 0
	var c := a
	var step_x := signi(b.x - a.x)
	var step_y := signi(b.y - a.y)
	var legs: Array = ["x", "y"] if horiz_first else ["y", "x"]
	for leg in legs:
		if leg == "x":
			while c.x != b.x:
				if grid[c.y][c.x] == 0:
					grid[c.y][c.x] = id
				c.x += step_x
		else:
			while c.y != b.y:
				if grid[c.y][c.x] == 0:
					grid[c.y][c.x] = id
				c.y += step_y
	if grid[c.y][c.x] == 0:
		grid[c.y][c.x] = id


static func _bfs(grid: Array, start: Vector2i) -> Dictionary:
	var dist := {start: 0}
	var q: Array[Vector2i] = [start]
	var head := 0
	while head < q.size():
		var c: Vector2i = q[head]
		head += 1
		for d in DIRS:
			var n: Vector2i = c + d
			if n.y < 0 or n.x < 0 or n.y >= grid.size() or n.x >= grid.size():
				continue
			if grid[n.y][n.x] > 0 and not dist.has(n):
				dist[n] = dist[c] + 1
				q.append(n)
	return dist


## Returns [cell, distance] of the farthest cell (ties broken by scan order).
static func _farthest(grid: Array, from: Vector2i) -> Array:
	var dist := _bfs(grid, from)
	var best := from
	var bd := -1
	for y in grid.size():
		for x in grid.size():
			var c := Vector2i(x, y)
			if dist.has(c) and dist[c] > bd:
				bd = dist[c]
				best = c
	return [best, bd]


static func _wall_id(grid: Array, x: int, y: int, side: int) -> int:
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var nx: int = x + dx
			var ny: int = y + dy
			if nx >= 0 and ny >= 0 and nx < side and ny < side and grid[ny][nx] > 0:
				return grid[ny][nx]
	return 1
