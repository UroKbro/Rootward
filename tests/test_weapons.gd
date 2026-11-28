extends RefCounted

const T := preload("res://tests/t.gd")
const W := preload("res://scripts/world/weapon_math.gd")


func test_pellets_stay_in_cone() -> void:
	var fwd := Vector3(0.3, 0.2, -1.0).normalized()
	var dirs := W.pellet_dirs(fwd, 7, 10.0)
	T.eq(dirs.size(), 7, "seven pellets")
	var spread := false
	for d in dirs:
		T.near(d.length(), 1.0, 0.0001, "unit length")
		var ang := rad_to_deg(fwd.angle_to(d))
		T.ok(ang <= 5.0 + 0.01, "inside half angle (%s)" % ang)
		if ang > 1.0:
			spread = true
	T.ok(spread, "pellets actually fan out")
	T.near(rad_to_deg(fwd.angle_to(dirs[0])), 0.0, 0.0001, "first pellet is dead center")
	var straight := W.pellet_dirs(Vector3.UP, 7, 10.0)
	for d in straight:
		T.ok(rad_to_deg(Vector3.UP.angle_to(d)) <= 5.01, "works looking straight up")


func test_chain_selection() -> void:
	var pos := [Vector3(0, 0, 0), Vector3(4, 0, 0), Vector3(9, 0, 0), Vector3(20, 0, 0), Vector3(2, 0, 3)]
	# From 0: nearest is 4 at (2,0,3) dist 3.6 -> then 1 at (4,0,0) dist 3.6 from it (cap 3 total).
	var chain := W.chain_targets(0, pos)
	T.eq(chain.size(), 3, "capped at three")
	T.eq(chain[0], 0, "starts at the primary")
	T.eq(chain[1], 4, "hops to the nearest in range")
	T.eq(chain[2], 1, "then the nearest to that one")
	T.eq(W.chain_targets(3, pos), [3], "isolated target chains to nothing (> 6 m)")
	T.eq(W.chain_targets(-1, pos), [], "no primary, no chain")
	var far := [Vector3(0, 0, 0), Vector3(7, 0, 0)]
	T.eq(W.chain_targets(0, far).size(), 1, "7 m is out of link range")
	T.eq(W.chain_targets(0, [Vector3.ZERO, Vector3(6, 0, 0)]).size(), 2, "exactly 6 m links")
	T.eq(W.chain_targets(0, pos, 2), [0, 4], "max_count respected")


func test_charge_damage_curve() -> void:
	T.eq(W.charge_damage(0.0), 1, "tap does 1")
	T.eq(W.charge_damage(1.2), 6, "full charge does 6")
	T.eq(W.charge_damage(5.0), 6, "overcharge clamps")
	T.eq(W.charge_damage(0.6), 4, "half charge (3.5 rounds up)")
	var prev := 0
	for i in 13:
		var d := W.charge_damage(i * 0.1)
		T.ok(d >= prev, "monotonic")
		prev = d
	T.near(W.charge_ratio(0.6), 0.5, 0.0001, "ratio")
	T.ok(not W.charge_ready(0.05), "tiny charge fizzles")
	T.ok(W.charge_ready(0.2), "charge ready")


func test_ammo_accounting() -> void:
	var r := W.spend(24.0, 1.0)
	T.ok(r["ok"], "spend ok")
	T.near(r["ammo"], 23.0, 0.0001, "spent one")
	var f := W.spend(0.5, 1.0)
	T.ok(not f["ok"], "can't overspend")
	T.near(f["ammo"], 0.5, 0.0001, "failed spend keeps ammo")
	T.near(W.add_ammo(20.0, 12.0, 48.0), 32.0, 0.0001, "pickup adds")
	T.near(W.add_ammo(45.0, 12.0, 48.0), 48.0, 0.0001, "pickup caps")
	T.near(W.drain(100.0, 20.0, 1.0), 80.0, 0.0001, "20 per second")
	T.near(W.drain(100.0, 20.0, 5.0), 0.0, 0.0001, "5 s empties the tank")
	T.near(W.drain(3.0, 20.0, 1.0), 0.0, 0.0001, "never below zero")
