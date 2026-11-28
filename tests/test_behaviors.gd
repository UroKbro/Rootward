extends RefCounted

const T := preload("res://tests/t.gd")
const B := preload("res://scripts/world/behavior_math.gd")
const Art := preload("res://scripts/world/critter_art.gd")
const NeonPalette := preload("res://scripts/palette.gd")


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


func test_art_deterministic() -> void:
	for fam in Art.SIZES:
		var a := Art.critter_image(fam, NeonPalette.LIME, 99)
		var b := Art.critter_image(fam, NeonPalette.LIME, 99)
		T.eq(a.get_data(), b.get_data(), fam + " deterministic")
		T.eq(a.get_size(), Art.SIZES[fam], fam + " size")


func test_art_silhouettes() -> void:
	var hoarder: Vector2i = Art.SIZES["hoarder"]
	var swarm: Vector2i = Art.SIZES["swarm"]
	for fam in Art.SIZES:
		var s: Vector2i = Art.SIZES[fam]
		T.ok(hoarder.x * hoarder.y >= s.x * s.y, "hoarder is the biggest (" + fam + ")")
		T.ok(swarm.x * swarm.y <= s.x * s.y, "swarm is the tiniest (" + fam + ")")
	# Scriptling: bracket columns on both sides, full height-ish.
	var sc := Art.critter_image("scriptling", NeonPalette.LIME, 7)
	var w := sc.get_width()
	var n_left := 0
	var n_right := 0
	for y in sc.get_height():
		if sc.get_pixel(0, y).a > 0.5:
			n_left += 1
		if sc.get_pixel(w - 1, y).a > 0.5:
			n_right += 1
	T.ok(n_left >= sc.get_height() - 2, "left bracket")
	T.ok(n_right >= sc.get_height() - 2, "right bracket")
	# Glint: diamond, corners empty, center filled.
	var gl := Art.critter_image("glint", NeonPalette.CYAN, 7)
	T.ok(gl.get_pixel(0, 0).a < 0.5 and gl.get_pixel(8, 8).a < 0.5, "diamond corners empty")
	T.ok(gl.get_pixel(4, 0).a > 0.5 and gl.get_pixel(4, 8).a > 0.5, "diamond tips")
	# Echo: ring with a hole between ring and core.
	var ec := Art.critter_image("echo", NeonPalette.VIOLET, 7)
	T.ok(ec.get_pixel(5, 0).a > 0.5, "ring top")
	T.ok(ec.get_pixel(5, 2).a < 0.5, "gap inside ring")
	# Elite: horns above the head on both sides.
	var el := Art.critter_image("elite", NeonPalette.HOT_PINK, 7)
	T.ok(el.get_pixel(1, 0).a > 0.5 and el.get_pixel(el.get_width() - 2, 0).a > 0.5, "horns")
	T.ok(el.get_pixel(5, 0).a < 0.5, "gap between horns")
	# Scribe: page lines (dark rows) inside the page.
	var sb := Art.critter_image("scribe", NeonPalette.CREAM, 7)
	var dark_rows := 0
	for y in sb.get_height():
		var p := sb.get_pixel(4, y)
		if p.a > 0.5 and p.v < 0.3:
			dark_rows += 1
	T.ok(dark_rows >= 2, "page lines")


func test_outline_image() -> void:
	var img := Image.create(3, 3, false, Image.FORMAT_RGBA8)
	img.set_pixel(1, 1, Color.WHITE)
	var o := Art.outline_image(img, NeonPalette.CYAN)
	T.eq(o.get_size(), Vector2i(5, 5), "grown by 1 px each side")
	T.ok(o.get_pixel(2, 2).a < 0.5, "inside left empty (no z-fight)")
	T.ok(o.get_pixel(1, 2).a > 0.5 and o.get_pixel(2, 1).a > 0.5, "border")
	T.ok(o.get_pixel(0, 0).a < 0.5, "far corner empty")


func test_pip_image() -> void:
	var img := Art.pip_image(2, 4, NeonPalette.LIME)
	T.eq(img.get_size(), Vector2i(4 * 3 + 1, 4), "4 pips of 2 px + gaps + frame")
	T.eq(img.get_pixel(2, 1), NeonPalette.LIME, "first pip filled")
	T.ok(img.get_pixel(11, 1) != NeonPalette.LIME, "last pip empty")


func test_swarm_group_quota() -> void:
	T.ok(not B.kill_counts_for_quota(true, 1, [[true, 1], [true, 1]]), "groupmates alive: no count")
	T.ok(B.kill_counts_for_quota(true, 1, [[true, 2]]), "last of its group counts")
	T.ok(B.kill_counts_for_quota(true, 1, []), "sole member counts")
	T.ok(B.kill_counts_for_quota(true, 0, [[true, 0]]), "ungrouped counts")
	T.ok(not B.kill_counts_for_quota(false, 0, []), "extras never count")


func test_quota_alive_count() -> void:
	T.eq(B.quota_alive_count([[true, 0], [true, 1], [true, 1], [true, 1], [false, 0], [false, 0]]), 2, "group once, extras skipped")
	T.eq(B.quota_alive_count([]), 0, "empty")
