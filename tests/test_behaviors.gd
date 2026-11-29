extends RefCounted

const T := preload("res://tests/t.gd")
const B := preload("res://scripts/world/behavior_math.gd")


func test_ring_hits_band() -> void:
	T.ok(B.ring_hits(5.0, 0.05, 5.0, 0.6), "on the ring")
	T.ok(B.ring_hits(5.5, 0.05, 5.0, 0.6), "inside band")
	T.ok(not B.ring_hits(5.7, 0.05, 5.0, 0.6), "outside band (far)")
	T.ok(not B.ring_hits(4.3, 0.05, 5.0, 0.6), "outside band (near)")


func test_ring_is_jumpable() -> void:
	T.ok(B.ring_hits(5.0, 0.8, 5.0, 0.6), "y == 0.8 still hit")
	T.ok(not B.ring_hits(5.0, 0.81, 5.0, 0.6), "y > 0.8 jumps over")
	T.ok(not B.ring_hits(5.0, 2.0, 5.0, 0.6), "high jump")


func test_keep_distance() -> void:
	T.eq(B.keep_distance(12.0, 6.0, 10.0), 1.0, "too far: approach")
	T.eq(B.keep_distance(4.0, 6.0, 10.0), -1.0, "too close: back off")
	T.eq(B.keep_distance(8.0, 6.0, 10.0), 0.0, "in band: hold")
	T.eq(B.keep_distance(6.0, 6.0, 10.0), 0.0, "band edge near")
	T.eq(B.keep_distance(10.0, 6.0, 10.0), 0.0, "band edge far")
	T.eq(B.keep_distance(3.0, 0.0, 5.0), 0.0, "echo holds at 5 m and closer")


func test_keep_distance_velocity() -> void:
	var v := B.keep_distance_velocity(Vector3(0, 0, 0), Vector3(0, 0, 20), 6.0, 10.0, 2.0)
	T.near(v.z, 2.0, 0.0001, "approach toward player")
	T.near(v.y, 0.0, 0.0001, "flat")
	v = B.keep_distance_velocity(Vector3(0, 0, 0), Vector3(3, 1, 0), 6.0, 10.0, 2.0)
	T.near(v.x, -2.0, 0.0001, "retreat away from player")
	v = B.keep_distance_velocity(Vector3(0, 0, 0), Vector3(8, 0, 0), 6.0, 10.0, 2.0)
	T.near(v.length(), 0.0, 0.0001, "hold")


func test_side_offset() -> void:
	var o := B.side_offset(Vector3(0, 0, 0), Vector3(0, 0, 10), 1.0, 4.0)
	T.near(o.length(), 4.0, 0.0001, "4 m")
	T.near(o.dot(Vector3(0, 0, 1)), 0.0, 0.0001, "perpendicular to the player direction")
	var o2 := B.side_offset(Vector3(0, 0, 0), Vector3(0, 0, 10), -1.0, 4.0)
	T.near((o + o2).length(), 0.0, 0.0001, "other side mirrors")
	T.near(o.y, 0.0, 0.0001, "flat")


func test_segment_point_dist() -> void:
	T.near(B.segment_point_dist(Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(5, 0.5, 0)), 0.5, 0.0001, "middle")
	T.near(B.segment_point_dist(Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(-2, 0, 0)), 2.0, 0.0001, "before a")
	T.near(B.segment_point_dist(Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(13, 4, 0)), 5.0, 0.0001, "after b")
	T.near(B.segment_point_dist(Vector3(1, 1, 1), Vector3(1, 1, 1), Vector3(1, 2, 1)), 1.0, 0.0001, "zero-length")


func test_bolt_hits_player() -> void:
	T.ok(B.bolt_hits(Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(0, 0.9, 0.5), 0.6), "passes through")
	T.ok(not B.bolt_hits(Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 0.5), 0.6), "misses by 1 m")


func test_in_radius() -> void:
	var pts := [Vector3(0, 0, 0), Vector3(5.9, 0, 0), Vector3(6.1, 0, 0), Vector3(0, 3, 5.5)]
	T.eq(B.in_radius(pts, Vector3.ZERO, 6.0), [0, 1, 3], "flat distance, inclusive")


func test_pips() -> void:
	T.eq(B.pip_fill(3, 3, 3), 3, "full")
	T.eq(B.pip_fill(0, 3, 3), 0, "empty")
	T.eq(B.pip_fill(1, 10, 5), 1, "a sliver rounds up to one pip")
	T.eq(B.pip_fill(5, 10, 5), 3, "half of 5 -> ceil")
	T.eq(B.pip_count(3), 3, "one pip per hp when small")
	T.eq(B.pip_count(40), 8, "capped")
	T.eq(B.pip_count(0), 1, "at least one")


func test_split_children() -> void:
	var kids := B.split_children(Vector3(3, 0.05, 3), Vector3(0, 0, 1))
	T.eq(kids.size(), 2, "two children")
	for k in kids:
		T.eq(k["family"], "glitch", "child family")
		T.ok(float(k["scale"]) < 1.0, "small")
		T.eq(k["quota"], false, "children are not quota kills")
	var d: float = (kids[0]["pos"] as Vector3).distance_to(kids[1]["pos"])
	T.ok(d > 0.5, "spread apart")


func test_swarm_group_offsets() -> void:
	var offs := B.group_offsets(3, 0.8)
	T.eq(offs.size(), 3, "3 per group")
	T.near((offs[0] as Vector3).length(), 0.0, 0.0001, "leader at the spawn point")
	for o in offs:
		T.ok((o as Vector3).length() <= 0.8 + 0.0001, "stays inside the cell")


func test_tick_timer() -> void:
	var r := B.tick(0.5, 0.2, 1.6)
	T.near(r[0], 0.3, 0.0001, "counts down")
	T.eq(r[1], false, "not fired")
	r = B.tick(0.1, 0.2, 1.6)
	T.eq(r[1], true, "fires")
	T.near(r[0], 1.5, 0.0001, "reloads with carry-over")


func test_swarm_group_quota() -> void:
	T.ok(not B.kill_counts_for_quota(true, 1, [[true, 1], [true, 1]]), "groupmates alive: no count")
	T.ok(B.kill_counts_for_quota(true, 1, [[true, 2]]), "last of its group counts")
	T.ok(B.kill_counts_for_quota(true, 1, []), "sole member counts")
	T.ok(B.kill_counts_for_quota(true, 0, [[true, 0]]), "ungrouped counts")
	T.ok(not B.kill_counts_for_quota(false, 0, []), "extras never count")


func test_quota_alive_count() -> void:
	T.eq(B.quota_alive_count([[true, 0], [true, 1], [true, 1], [true, 1], [false, 0], [false, 0]]), 2, "group once, extras skipped")
	T.eq(B.quota_alive_count([]), 0, "empty")
