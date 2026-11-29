extends RefCounted
## Task 14a: rarity rolls, notch budget, crits, arc chains, stim window, rail-strike radius, and the
## other pure arsenal rules (scripts/world/item_math.gd).

const T := preload("res://tests/t.gd")
const IM := preload("res://scripts/world/item_math.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
const Loadout := preload("res://scripts/upgrades/loadout.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const StyleRank := preload("res://scripts/world/style_rank.gd")


func test_rarity_weights() -> void:
	T.eq(IM.rarity_from_roll(0), "common", "0 is common")
	T.eq(IM.rarity_from_roll(59), "common", "59 is the last common")
	T.eq(IM.rarity_from_roll(60), "uncommon", "60 starts uncommon")
	T.eq(IM.rarity_from_roll(87), "uncommon", "87 is the last uncommon")
	T.eq(IM.rarity_from_roll(88), "legendary", "88 starts legendary")
	T.eq(IM.rarity_from_roll(96), "legendary", "96 is the last legendary")
	T.eq(IM.rarity_from_roll(97), "void", "97 starts void")
	T.eq(IM.rarity_from_roll(99), "void", "99 is void")
	var total := 0
	for r in IM.RARITY_ORDER:
		total += int(IM.RARITY[r]["weight"])
	T.eq(total, 100, "weights add up to 100")
	T.eq(IM.RARITY["common"]["weight"], 60, "common 60")
	T.eq(IM.RARITY["uncommon"]["weight"], 28, "uncommon 28")
	T.eq(IM.RARITY["legendary"]["weight"], 9, "legendary 9")
	T.eq(IM.RARITY["void"]["weight"], 3, "void 3")
	# 20000 rolls land near the weights.
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var counts := {"common": 0, "uncommon": 0, "legendary": 0, "void": 0}
	for i in 20000:
		counts[IM.roll_rarity(rng)] += 1
	T.near(counts["common"] / 20000.0, 0.60, 0.02, "common share")
	T.near(counts["uncommon"] / 20000.0, 0.28, 0.02, "uncommon share")
	T.near(counts["legendary"] / 20000.0, 0.09, 0.015, "legendary share")
	T.near(counts["void"] / 20000.0, 0.03, 0.01, "void share")


func test_rarity_settle() -> void:
	T.eq(IM.settle_rarity("void", ["common", "legendary"]), "legendary", "falls to the nearest more common")
	T.eq(IM.settle_rarity("common", ["legendary"]), "legendary", "no common: goes rarer")
	T.eq(IM.settle_rarity("uncommon", ["common", "uncommon"]), "uncommon", "exact match wins")
	T.eq(IM.settle_rarity("common", []), "", "nothing at all")


func test_rarity_roll_is_deterministic() -> void:
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = hash([777, 3, "pick_floor"])
	b.seed = hash([777, 3, "pick_floor"])
	for i in 6:
		T.eq(Defs.offer(a, ["zoom"]), Defs.offer(b, ["zoom"]), "offer %d is the same for the same seed" % i)
	# Offers over many seeds only hold known, distinct ids and never a second GLASS OVERDRIVE.
	var seen_rar := {}
	var rng := RandomNumberGenerator.new()
	for sd in 400:
		rng.seed = sd
		var offers := Defs.offer(rng, [], 3, {"overdrive": 1})
		T.eq(offers.size(), 3, "three cards")
		T.ok(not offers.has("overdrive"), "a held one-of-a-kind item is not offered again")
		for id in offers:
			seen_rar[Defs.rarity_of(id)] = true
	T.ok(seen_rar.has("common") and seen_rar.has("uncommon") and seen_rar.has("legendary"), "all main rarities show up")


func test_notch_budget_and_overflow() -> void:
	var lo := Loadout.new()
	T.eq(lo.NOTCHES, 6, "six notches")
	T.eq(lo.notches_free(), 6, "empty grid")
	lo.equip_charm("glass") # 2
	lo.equip_charm("engine") # 3
	T.eq(lo.notches_used(), 5, "2 + 3")
	T.eq(lo.notches_free(), 1, "one left")
	T.ok(lo.charm_fits("zoom"), "a 1-notch charm fits")
	T.ok(not lo.charm_fits("vampire"), "a 2-notch charm does not")
	T.ok(lo.charm_fits("vampire", ["glass"]), "it fits once GLASS is dropped")
	T.ok(lo.needs_replace("vampire"), "overflow asks what to drop")
	T.ok(not lo.needs_replace("zoom"), "no prompt when it fits")
	T.ok(not lo.equip_charm("backup"), "BACKUP (3) overflows")
	T.ok(lo.equip_charm("backup", -1, ["glass", "engine"]), "dropping both makes room")
	T.eq(lo.charms, ["backup"], "only BACKUP remains")
	T.eq(lo.notches_used(), 3, "3 used")
	# A 6-notch build fills the grid exactly.
	lo.equip_charm("glass")
	lo.equip_charm("vampire")
	T.eq(lo.charms, ["backup", "glass"], "BACKUP 3 + GLASS 2 = 5")
	T.ok(not lo.equip_charm("vampire"), "another 2-notch charm does not fit (5 + 2)")
	T.ok(lo.equip_charm("zoom"), "a 1-notch one fills the last notch")
	T.eq(lo.notches_free(), 0, "full grid")


func test_crit_math() -> void:
	T.near(IM.crit_chance(), 0.05, 0.00001, "base crit is 5%")
	T.near(IM.crit_chance(2.0), 1.0, 0.00001, "never above 100%")
	T.eq(IM.crit_damage(3, true), 6, "crit doubles")
	T.eq(IM.crit_damage(3, false), 3, "no crit, no change")
	T.ok(IM.roll_crit_seeded(5, 0, 1.0), "100% always crits")
	T.ok(not IM.roll_crit_seeded(5, 0, 0.0), "0% never crits")
	T.eq(IM.roll_crit_seeded(99, 3, 0.05), IM.roll_crit_seeded(99, 3, 0.05), "same seed, same crit")
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var crits := 0
	for i in 20000:
		if IM.roll_crit(rng, IM.crit_chance()):
			crits += 1
	T.near(crits / 20000.0, 0.05, 0.01, "about 5% of rolls crit")
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 42
	b.seed = 42
	for i in 50:
		T.eq(IM.roll_crit(a, 0.3), IM.roll_crit(b, 0.3), "run RNG is deterministic")


func test_arc_chain_targets() -> void:
	T.near(IM.arc_chance(0), 0.0, 0.0001, "no stacks, no arcs")
	T.near(IM.arc_chance(1), 0.2, 0.0001, "20% for the first")
	T.near(IM.arc_chance(3), 0.4, 0.0001, "+10% per stack")
	T.near(IM.arc_chance(20), 0.8, 0.0001, "capped at 80%")
	var hit := Vector3(0, 0, 0)
	var pos := [Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(0, 0, 5), Vector3(7, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, -4), Vector3(0, 0, 5.9)]
	var t := IM.arc_targets(hit, pos, 0)
	T.eq(t.size(), 3, "at most 3 targets")
	T.eq(t, [4, 1, 5] as Array[int], "the three nearest within 6 m, not the struck one")
	var few := IM.arc_targets(hit, [Vector3(0, 0, 0), Vector3(30, 0, 0), Vector3(1, 0, 1)], 0)
	T.eq(few, [2] as Array[int], "too-far enemies are skipped")
	T.eq(IM.arc_targets(hit, [], -1).size(), 0, "nobody around")
	# 60% damage with a carry: ten 1-damage zaps deal 6 in total.
	var carry := 0.0
	var total := 0
	for i in 10:
		var r := IM.arc_damage(1, carry)
		total += int(r["damage"])
		carry = float(r["carry"])
	T.eq(total, 6, "ten zaps of a 1-damage hit deal 6")
	T.eq(int(IM.arc_damage(10, 0.0)["damage"]), 6, "60% of 10")


func test_stim_heal_window() -> void:
	var log: Array = []
	IM.log_push(log, 1.0, 10.0, 5.0)
	IM.log_push(log, 3.0, 20.0, 0.0)
	var r := IM.recent_damage(log, 5.5)
	T.near(float(r["hp"]), 30.0, 0.0001, "the 4.5 s-old and 2.5 s-old hits count")
	T.near(float(r["shield"]), 5.0, 0.0001, "with the shield damage")
	r = IM.recent_damage(log, 6.0)
	T.near(float(r["hp"]), 30.0, 0.0001, "at the 5 s edge the oldest still counts")
	r = IM.recent_damage(log, 6.2)
	T.near(float(r["hp"]), 20.0, 0.0001, "just past 5 s it drops out")
	T.near(float(r["shield"]), 0.0, 0.0001, "its shield too")
	IM.log_push(log, 7.5, 8.0, 0.0)
	T.eq(log.size(), 2, "pushing prunes the entry older than 5 s")
	r = IM.recent_damage(log, 8.0)
	T.near(float(r["hp"]), 28.0, 0.0001, "5.0 s-old and 0.5 s-old hits")
	for i in 100:
		IM.log_push(log, 10.0 + i * 0.01, 1.0, 0.0)
	T.ok(log.size() <= IM.LOG_MAX, "the log stays small")
	T.near(float(AM.STIM_TIME), 6.0, 0.0001, "STIM lasts 6 s")
	T.near(float(AM.STIM_FIRE), 1.5, 0.0001, "+50% fire rate")
	var lo := Loadout.new()
	T.near(lo.fire_rate_now(false, true), 1.5, 0.0001, "STIM fire rate")
	lo.add_item("overclock")
	T.near(lo.fire_rate_now(false, true), 1.65, 0.0001, "stacks with OVERCLOCK")


func test_rail_strike_radius() -> void:
	var c := Vector3(10, 0, 10)
	T.ok(AM.in_pillar(c, Vector3(10, 0, 10)), "dead center")
	T.ok(AM.in_pillar(c, Vector3(12.4, 0, 10)), "2.4 m is inside the 2.5 m pillar")
	T.ok(not AM.in_pillar(c, Vector3(12.6, 0, 10)), "2.6 m is outside")
	T.ok(AM.in_pillar(c, Vector3(12.9, 1.0, 10), AM.RAIL_RADIUS, 0.65), "a fat target clips the edge")
	T.ok(AM.in_pillar(c, Vector3(10, 5, 12.4)), "height does not matter for the pillar")
	T.near(AM.RAIL_DELAY, 0.8, 0.0001, "0.8 s delay")
	T.near(AM.RAIL_TILE_TIME, 3.0, 0.0001, "tiles last 3 s")
	var p = AM.floor_point(Vector3(0, 1.6, 0), Vector3(0, -1, -1).normalized())
	T.ok(p != null, "aiming down hits the floor")
	T.near(p.z, -1.6, 0.001, "45 degrees down from 1.6 m")
	T.near(p.y, 0.0, 0.0001, "on the floor")
	T.ok(AM.floor_point(Vector3(0, 1.6, 0), Vector3(0, 0.3, -1).normalized()) == null, "aiming up finds no floor")
	T.ok(AM.floor_point(Vector3(0, 1.6, 0), Vector3(0, -0.05, -1).normalized(), 10.0) == null, "too far away")


func test_overdrive_and_orbs() -> void:
	var lo := Loadout.new()
	T.eq(lo.max_health(), 100, "base")
	lo.add_item("overdrive")
	T.eq(lo.max_health(), 50, "half the HP is gone")
	T.eq(lo.max_shield(), 110, "and becomes shield (60 + 50)")
	T.near(lo.damage_mult(), 2.0, 0.0001, "+100% damage")
	lo.equip_charm("glass")
	T.near(lo.damage_mult(), 3.0, 0.0001, "GLASS x1.5 on top of x2")
	T.near(IM.orb_magnet_radius(0), 3.0, 0.0001, "base orb magnet")
	T.near(IM.orb_magnet_radius(2), 3.9, 0.0001, "+15% per stack")
	var p := IM.orb_step(Vector3(2, 0, 0), Vector3.ZERO, 3.0, 0.1)
	T.ok(p.x < 2.0 and p.x > 0.0, "orb moves toward the player")
	T.eq(IM.orb_step(Vector3(9, 0, 0), Vector3.ZERO, 3.0, 0.1), Vector3(9, 0, 0), "out of range stays")
	var l2 := Loadout.new()
	l2.add_item("magnet")
	l2.add_item("magnet")
	T.near(l2.orb_radius(), 3.9, 0.0001, "MAGNET stacks widen the orb magnet")


func test_singularity_and_kinetic() -> void:
	T.near(IM.singularity_chance(0), 0.0, 0.0001, "none")
	T.near(IM.singularity_chance(1), 0.15, 0.0001, "15% of crits")
	T.near(IM.singularity_chance(10), 0.6, 0.0001, "capped")
	T.near(IM.kinetic_mult(2, true), 1.24, 0.0001, "+12% per stack airborne")
	T.near(IM.kinetic_mult(2, false), 1.0, 0.0001, "no bonus on the ground")
	T.eq(IM.SING_MAX_ACTIVE, 3, "black holes are capped")


func test_charm_rules() -> void:
	T.near(IM.barrel_floor(true, 1.0), 1.25, 0.0001, "swapped 1 s ago")
	T.near(IM.barrel_floor(true, 3.0), 1.25, 0.0001, "3 s is still inside")
	T.near(IM.barrel_floor(true, 3.5), 0.0, 0.0001, "3.5 s is not")
	T.near(IM.barrel_floor(false, 0.0), 0.0, 0.0001, "no charm no floor")
	var sr := StyleRank.new()
	T.near(sr.freshness("ping"), 1.0, 0.0001, "fresh is 1.0")
	for i in 12:
		sr.add_event("kill", "ping")
	T.ok(sr.freshness("ping") < 1.0, "worn out")
	sr.note_swap(true)
	T.near(sr.freshness("ping"), 1.25, 0.0001, "BARREL floor after a swap")
	sr.tick(4.0)
	T.ok(sr.freshness("ping") < 1.25, "floor gone after 3 s")
	var sr2 := StyleRank.new()
	sr2.note_swap(false)
	T.near(sr2.freshness("ping"), 1.0, 0.0001, "no charm, no bonus")
	T.near(IM.engine_mult(1.0), 1.4, 0.0001, "BLOOD ENGINE +40%")
	T.near(IM.engine_mult(0.0), 1.0, 0.0001, "and it ends")
	var s := IM.slam(0.5)
	T.eq(int(s["damage"]), 0, "a tiny fall does nothing")
	var s2 := IM.slam(4.0)
	T.ok(float(s2["radius"]) > 2.5 and float(s2["launch"]) > 8.0, "a long fall shocks and launches")
	var s3 := IM.slam(100.0)
	T.ok(float(s3["radius"]) <= 7.0 and float(s3["launch"]) <= 22.0 and int(s3["damage"]) <= 8, "slam is capped")


func test_fields_and_helpers() -> void:
	var fields := [{"pos": Vector3(5, 1, 5), "radius": 3.0}]
	T.near(IM.field_scale(Vector3(6, 1, 5), fields), 0.2, 0.0001, "bolts inside a prism field slow to 20% (80% slower)")
	T.near(IM.field_scale(Vector3(9, 1, 5), fields), 1.0, 0.0001, "outside is normal")
	T.near(IM.field_scale(Vector3(5, 1, 5), []), 1.0, 0.0001, "no fields")
	T.near(IM.ray_point_dist(Vector3.ZERO, Vector3(0, 0, -1), Vector3(0.3, 0, -5), 10.0), 0.3, 0.0001, "near the line")
	T.eq(IM.ray_point_dist(Vector3.ZERO, Vector3(0, 0, -1), Vector3(0, 0, 5), 10.0), INF, "behind the shooter")
	T.eq(IM.ray_point_dist(Vector3.ZERO, Vector3(0, 0, -1), Vector3(0, 0, -15), 10.0), INF, "past the end of the shot")
	T.eq(IM.nearest_index(Vector3.ZERO, [Vector3(5, 0, 0), Vector3(2, 0, 0)], 10.0), 1, "nearest")
	T.eq(IM.nearest_index(Vector3.ZERO, [Vector3(50, 0, 0)], 10.0), -1, "none in range")
	T.eq(AM.symlink_is_light(5, 1.0), true, "a small glitch is light")
	T.eq(AM.symlink_is_light(30, 1.0), false, "a tanky one is heavy")
	T.eq(AM.symlink_is_light(4, 1.6), false, "a big one is heavy")
	T.near(AM.blink_distance(20.0), 7.0, 0.0001, "blink is at most 7 m")
	T.near(AM.blink_distance(4.0), 3.2, 0.0001, "stops short of a wall")
	T.near(AM.blink_distance(0.5), 0.0, 0.0001, "no room")


func test_ultimates_unlock_with_second_boss() -> void:
	# Bosses sit on floors 3, 6, 9 (index 2, 5, 8) and the last floor.
	T.eq(IM.boss_number(2, 9), 1, "first boss")
	T.eq(IM.boss_number(5, 9), 2, "second boss")
	T.ok(not IM.ultimates_open(2, 9), "no R after the 1st boss")
	T.ok(IM.ultimates_open(5, 9), "R after the 2nd boss")
	T.eq(IM.boss_number(3, 4), 2, "a 4-floor run: floor 3 (index 2) and the last floor")
	var rng := RandomNumberGenerator.new()
	var got_r := false
	for i in 80:
		rng.seed = i
		for id in Defs.offer_abilities(rng, [], 2, true):
			if Defs.slot_of(id) == 2:
				got_r = true
	T.ok(got_r, "R abilities can be offered once open")
