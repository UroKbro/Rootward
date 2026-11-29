extends RefCounted

const T := preload("res://tests/t.gd")
const MobMesh := preload("res://scripts/world/mob_mesh.gd")
const MobGen := preload("res://scripts/world/mobgen.gd")
const NeonPalette := preload("res://scripts/palette.gd")


func test_parts_deterministic_per_family_and_seed() -> void:
	for fam in MobGen.FAMILY_ORDER:
		for seed in [1, 7, 99, -12345]:
			T.eq(MobMesh.parts(fam, seed), MobMesh.parts(fam, seed), "%s seed %d deterministic" % [fam, seed])
		T.ok(MobMesh.parts(fam, 1).size() >= 6, fam + " has at least 6 parts")


func test_seeds_vary_details() -> void:
	for fam in ["scriptling", "glint", "hoarder", "elite", "glitch"]:
		var seen := {}
		for seed in 24:
			seen[str(MobMesh.parts(fam, seed))] = true
		T.ok(seen.size() >= 2, fam + " seeds change details")


func test_parts_valid() -> void:
	for fam in MobGen.FAMILY_ORDER:
		for seed in [3, 4]:
			for p in MobMesh.parts(fam, seed):
				T.ok(p["shape"] in MobMesh.SHAPES, "%s shape %s" % [fam, p["shape"]])
				T.ok(p["slot"] in MobMesh.SLOTS, "%s slot %s" % [fam, p["slot"]])
				T.ok(p["role"] in MobMesh.ROLES, "%s role %s" % [fam, p["role"]])
				T.ok(p["size"] is Vector3 and p["pos"] is Vector3 and p["pivot"] is Vector3, fam + " vectors")
				T.ok(int(p["lod"]) == 0 or int(p["lod"]) == 1, fam + " lod")


func test_family_signatures() -> void:
	var shapes := func(fam: String) -> Array:
		return MobMesh.parts(fam, 5).map(func(p: Dictionary) -> String: return p["shape"])
	var roles := func(fam: String) -> Array:
		return MobMesh.parts(fam, 5).map(func(p: Dictionary) -> String: return p["role"])
	T.ok("antenna" in roles.call("scriptling"), "scriptling antenna")
	T.ok("oct" in shapes.call("glint"), "glint octahedron")
	T.ok(shapes.call("echo").count("ring") >= 3, "echo stacked rings")
	T.ok("lid" in roles.call("hoarder"), "hoarder lid")
	T.ok("arm" in roles.call("scribe"), "scribe quill arm")
	T.ok("crown" in roles.call("elite"), "elite crown")
	T.ok(roles.call("glitch").count("jitter") >= 2, "glitch split halves jitter")
	T.ok("wing" in roles.call("swarm"), "swarm wings")
	for fam in MobGen.FAMILY_ORDER:
		var slots: Array = MobMesh.parts(fam, 5).map(func(p: Dictionary) -> String: return p["slot"])
		T.ok("eye" in slots, fam + " has eyes")


func test_low_detail_drops_parts() -> void:
	for fam in MobGen.FAMILY_ORDER:
		var full := MobMesh.parts(fam, 9)
		var low := MobMesh.parts(fam, 9, true)
		T.ok(low.size() < full.size(), fam + " low has fewer parts")
		T.ok(low.size() >= 4, fam + " low still a body")
		for p in low:
			T.eq(int(p["lod"]), 0, fam + " low keeps only lod 0")


## The body fits its footprint and is centered on the hitscan center (rest pose, 1.5 voxel slack).
func test_bounds_fit_footprint_and_center() -> void:
	for fam in MobGen.FAMILY_ORDER:
		var fp: Vector2i = MobMesh.FOOTPRINT[fam]
		for seed in [1, 2, 3]:
			var b := MobMesh.bounds(MobMesh.parts(fam, seed))
			var lo: Vector3 = b[0]
			var hi: Vector3 = b[1]
			T.ok(hi.x - lo.x <= fp.x + 1.5, "%s width %.1f <= %d" % [fam, hi.x - lo.x, fp.x])
			T.ok(hi.y - lo.y <= fp.y + 1.5, "%s height %.1f <= %d" % [fam, hi.y - lo.y, fp.y])
			T.ok(absf((lo.y + hi.y) * 0.5) <= 1.0, "%s vertical center %.2f near hitscan center" % [fam, (lo.y + hi.y) * 0.5])
			T.ok(hi.y - lo.y >= fp.y * 0.75, "%s fills its height" % fam)


## Same numbers as the old billboard critters: collision/hitscan radius and center height unchanged.
func test_metrics_match_old_critters() -> void:
	var m := MobMesh.metrics("hoarder", 1.0)
	T.near(m["radius"], 13 * 0.11 * 0.55, 0.0001, "hoarder radius")
	T.near(m["base_y"], 11 * 0.11 * 0.5 + 0.1, 0.0001, "hoarder center")
	var s := MobMesh.metrics("swarm", 1.0)
	T.near(s["radius"], 0.35, 0.0001, "swarm radius floor")
	T.near(s["px"], 0.088, 0.0001, "swarm voxel")
	var g := MobMesh.metrics("glitch", 1.6)
	T.near(g["radius"], 9 * 0.11 * 1.6 * 0.55, 0.0001, "scaled glitch radius")


func test_slot_colors_on_palette() -> void:
	for fam in MobGen.FAMILY_ORDER:
		var main: Color = MobGen.FAMILIES[fam]["color"]
		var acc := MobMesh.accent_for(fam, 3)
		for slot in MobMesh.SLOTS:
			var c := MobMesh.slot_color(slot, main, acc)
			T.ok(c in NeonPalette.COLORS, "%s %s on palette" % [fam, slot])
		T.ok(MobMesh.slot_color("dark", main, acc) != main, fam + " dark differs")


func test_shatter_pieces() -> void:
	var a := MobMesh.shatter_pieces(5, 42, 1.0)
	T.eq(a.size(), 5, "5 pieces")
	T.eq(str(a), str(MobMesh.shatter_pieces(5, 42, 1.0)), "deterministic")
	for p in a:
		T.ok((p["vel"] as Vector3).y > 0.0, "pops up")
		T.ok(float(p["size"]) > 0.1 and float(p["size"]) < 0.35, "small cubes")
	# Fall time from the pop: lands well inside the 0.6 s budget at 18 m/s^2 gravity.
	for p in a:
		var vy: float = (p["vel"] as Vector3).y
		T.ok(2.0 * vy / 18.0 < 0.6, "up-and-down within 0.6 s")


func test_plate_image() -> void:
	var img := MobMesh.plate_image(2, 4, NeonPalette.LIME)
	T.eq(img.get_size(), Vector2i(4 * 4 + 3, MobMesh.PLATE_H), "4 segments + gaps + frame")
	T.eq(img.get_pixel(0, 0), NeonPalette.NIGHT, "night frame")
	T.eq(img.get_pixel(2, 3), NeonPalette.LIME, "first segment filled")
	T.ok(img.get_pixel(2 + 3 * 4, 3) != NeonPalette.LIME, "last segment empty")
