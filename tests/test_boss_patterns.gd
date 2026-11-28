extends RefCounted

const T := preload("res://tests/t.gd")
const P := preload("res://scripts/world/boss_patterns.gd")


func test_phase_thresholds() -> void:
	T.eq(P.PHASE_THRESHOLDS, [1.0, 0.66, 0.33], "thresholds 100/66/33")
	T.eq(P.phase_for(1.0), 0, "full hp phase 0")
	T.eq(P.phase_for(0.67), 0, "67% phase 0")
	T.eq(P.phase_for(0.66), 1, "66% phase 1")
	T.eq(P.phase_for(0.34), 1, "34% phase 1")
	T.eq(P.phase_for(0.33), 2, "33% phase 2")
	T.eq(P.phase_for(0.0), 2, "0% phase 2")


func test_phase_speed_increases() -> void:
	T.near(P.phase_speed(0), 1.0, 0.0001, "phase 0 speed")
	T.ok(P.phase_speed(1) > P.phase_speed(0), "phase 1 faster")
	T.ok(P.phase_speed(2) > P.phase_speed(1), "phase 2 faster")
	T.ok(P.attack_cooldown(2) < P.attack_cooldown(0), "phase 2 attacks more often")


func test_patterns_per_phase() -> void:
	T.eq(P.patterns_for_phase("radial", 0), ["radial"], "phase 0 primary only")
	T.eq(P.patterns_for_phase("radial", 1), ["radial", "spiral"], "phase 1 adds one")
	T.eq(P.patterns_for_phase("radial", 2), ["radial", "spiral", "charge"], "phase 2 adds two")
	T.eq(P.patterns_for_phase("summon", 2), ["summon", "radial", "spiral"], "wraps around")
	T.eq(P.patterns_for_phase("charge", 1), ["charge", "summon"], "charge then summon")


func test_radial_directions() -> void:
	for ph in 3:
		var n := P.radial_count(ph)
		var dirs := P.radial_dirs(n, 0.0)
		T.eq(dirs.size(), n, "radial count phase %d" % ph)
		for d in dirs:
			T.near(d.length(), 1.0, 0.0001, "unit dir")
		T.near(dirs[0].angle(), 0.0, 0.0001, "first dir at offset")
		T.near(dirs[0].angle_to(dirs[1]), TAU / n, 0.0001, "even spacing")
	T.eq(P.radial_count(0), 12, "12 bolts in phase 0")
	T.eq(P.radial_count(1), 16, "16 bolts in phase 1")
	T.eq(P.radial_count(2), 20, "20 bolts in phase 2")
	var off := P.radial_dirs(4, PI / 4.0)
	T.near(off[0].angle(), PI / 4.0, 0.0001, "offset applies")
	var sum := Vector2.ZERO
	for d in P.radial_dirs(12, 0.3):
		sum += d
	T.near(sum.length(), 0.0, 0.0001, "ring is balanced")


func test_spiral_advance() -> void:
	T.near(P.spiral_next(0.0, 0), P.SPIRAL_STEP, 0.0001, "advances one step")
	T.near(P.spiral_next(1.0, 2), 1.0 + P.SPIRAL_STEP * P.phase_speed(2), 0.0001, "faster in later phases")
	T.near(P.spiral_next(TAU - 0.01, 0), fmod(TAU - 0.01 + P.SPIRAL_STEP, TAU), 0.0001, "wraps to [0, TAU)")
	var arms := P.spiral_dirs(0.5, 3)
	T.eq(arms.size(), 3, "3 arms")
	T.near(arms[0].angle(), 0.5, 0.0001, "arm 0 at angle")
	T.near(arms[0].angle_to(arms[1]), TAU / 3.0, 0.0001, "arms evenly spaced")
	T.eq(P.spiral_arms(0), 2, "2 arms phase 0")
	T.eq(P.spiral_arms(2), 4, "4 arms phase 2")


func test_charge_path_stays_in_arena() -> void:
	var arena := Rect2(0, 0, 30, 30)
	var path := P.charge_path(Vector2(15, 15), Vector2(20, 15), arena, 2.0)
	T.near(path["end"].x, 28.0, 0.0001, "runs to the far wall minus margin")
	T.near(path["end"].y, 15.0, 0.0001, "straight line")
	T.near(path["dir"].x, 1.0, 0.0001, "dir toward target")
	T.near(path["length"], 13.0, 0.0001, "length")
	var diag := P.charge_path(Vector2(15, 15), Vector2(16, 16), arena, 2.0)
	T.near(diag["end"].x, 28.0, 0.0001, "diagonal x")
	T.near(diag["end"].y, 28.0, 0.0001, "diagonal y")
	var same := P.charge_path(Vector2(15, 15), Vector2(15, 15), arena, 2.0)
	T.near(same["length"], 0.0, 0.0001, "no target, no charge")
	var pts := P.telegraph_points(Vector2(0, 0), Vector2(10, 0), 2.0)
	T.eq(pts.size(), 6, "points every 2 m including both ends")
	T.near(pts[5].x, 10.0, 0.0001, "last point at end")


func test_effective_hp() -> void:
	# PING does 1 dmg per 0.22 s (~4.5 dps): 120..190 HP is a 26-42 s fight.
	T.eq(P.BOSS_HP_SCALE, 3.0, "scale constant")
	T.eq(P.effective_hp(400), 133, "400/3")
	T.eq(P.effective_hp(560), 187, "560/3")
	T.eq(P.effective_hp(100), 120, "never below 120")


func test_ray_hits_cylinder() -> void:
	var c := Vector3(10, 0, 0)
	var t := P.ray_cylinder(Vector3(0, 1.5, 0), Vector3(1, 0, 0), c, 1.0, 0.0, 3.0)
	T.near(t, 9.0, 0.0001, "hit front of cylinder")
	T.near(P.ray_cylinder(Vector3(0, 1.5, 3), Vector3(1, 0, 0), c, 1.0, 0.0, 3.0), -1.0, 0.0001, "miss to the side")
	T.near(P.ray_cylinder(Vector3(0, 5.0, 0), Vector3(1, 0, 0), c, 1.0, 0.0, 3.0), -1.0, 0.0001, "miss above")
	T.near(P.ray_cylinder(Vector3(0, 1.5, 0), Vector3(-1, 0, 0), c, 1.0, 0.0, 3.0), -1.0, 0.0001, "behind")
