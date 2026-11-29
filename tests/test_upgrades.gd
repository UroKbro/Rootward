extends RefCounted

const T := preload("res://tests/t.gd")
const Defs := preload("res://scripts/upgrades/defs.gd")
const Loadout := preload("res://scripts/upgrades/loadout.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const ItemMath := preload("res://scripts/world/item_math.gd")


func test_defs_counts_and_lines() -> void:
	T.eq(Defs.ITEM_IDS.size(), 13, "13 items")
	T.eq(Defs.CHARM_IDS.size(), 12, "12 charms")
	T.eq(Defs.ABILITY_IDS.size(), 9, "9 abilities")
	for id in Defs.ITEM_IDS + Defs.CHARM_IDS + Defs.ABILITY_IDS:
		var d: Dictionary = Defs.DEFS[id]
		T.ok(String(d["line"]).length() > 0 and String(d["line"]).length() <= 34, "%s line is one short line" % id)
		T.eq((d["icon"] as Array).size(), 7, "%s icon rows" % id)
		for row in d["icon"]:
			T.eq(String(row).length(), 7, "%s icon width" % id)
		T.eq(Defs.kind_of(id), d["kind"], "%s kind" % id)
	for id in Defs.ABILITY_IDS:
		var cd := Defs.ability_cooldown(id)
		if Defs.slot_of(id) == 2:
			T.ok(cd >= 40.0 and cd <= 60.0, "%s (R) cooldown 40-60 s" % id)
		else:
			T.ok(cd >= 8.0 and cd <= 20.0, "%s cooldown 8-20 s" % id)


func test_item_stacking() -> void:
	var lo := Loadout.new()
	T.eq(lo.max_health(), 100, "base hp")
	lo.add_item("cache")
	lo.add_item("cache")
	T.eq(lo.max_health(), 130, "two CACHE = +30")
	lo.add_item("firewall")
	T.eq(lo.max_shield(), 80, "FIREWALL +20")
	lo.add_item("overclock")
	lo.add_item("overclock")
	T.near(lo.fire_rate_mult(), 1.2, 0.0001, "OVERCLOCK stacks")
	lo.add_item("ssd")
	T.near(lo.move_speed_mult(), 1.08, 0.0001, "SSD +8%")
	lo.add_item("checksum")
	lo.add_item("checksum")
	T.eq(lo.heal_on_kill(), 6, "CHECKSUM stacks")
	lo.add_item("threads")
	T.eq(lo.dash_charges(), 2, "THREADS +1 charge")
	lo.add_item("magnet")
	T.near(lo.magnet_mult(), 1.6, 0.0001, "MAGNET +60%")
	for i in 7:
		lo.add_item("mirror")
	T.near(lo.mirror_chance(), 0.5, 0.0001, "MIRROR is capped at 50%")


func test_charm_notches_and_swap() -> void:
	var lo := Loadout.new()
	T.ok(lo.equip_charm("zoom"), "1st")
	T.ok(lo.equip_charm("echo"), "2nd")
	T.ok(lo.equip_charm("lucky"), "3rd")
	T.ok(not lo.equip_charm("zoom"), "no duplicates")
	T.eq(lo.notches_used(), 3, "three 1-notch charms")
	T.ok(not lo.needs_replace("vampire"), "a 2-notch charm still fits (5/6)")
	T.ok(lo.equip_charm("vampire"), "4th charm fits")
	T.eq(lo.notches_used(), 5, "5 of 6")
	T.ok(lo.needs_replace("static"), "another 2-notch charm overflows")
	T.ok(not lo.equip_charm("static"), "refused without dropping something")
	T.eq(lo.charms.size(), 4, "still four")
	T.ok(not lo.equip_charm("backup", 0), "dropping one 1-notch charm is not enough for a 3-notch one (4+3)")
	T.ok(lo.equip_charm("backup", -1, ["zoom", "echo"]), "dropping two 1-notch charms makes room for BACKUP")
	T.eq(lo.charms, ["lucky", "vampire", "backup"], "dropped ones are gone, the new one is appended")
	T.eq(lo.notches_used(), 6, "BACKUP fills the grid")
	lo.charms = ["zoom", "echo", "lucky", "vampire"]
	T.ok(lo.equip_charm("static", 3), "swap out the 2-notch VAMPIRE one for one")
	T.eq(lo.charms, ["zoom", "echo", "lucky", "static"], "swap keeps its place")
	T.ok(not lo.needs_replace("zoom"), "owned charm never needs a swap")
	T.eq(lo.rerolls_per_floor(), 1, "LUCKY gives a reroll")
	T.near(lo.projectile_mult(), 1.25, 0.0001, "ZOOM")
	T.eq(lo.echo_every(), 5, "ECHO still equipped")
	T.eq(lo.melee_kill_heal(), 0, "VAMPIRE swapped out")


func test_glass() -> void:
	var lo := Loadout.new()
	T.near(lo.damage_mult(), 1.0, 0.0001, "no glass")
	lo.equip_charm("glass")
	T.near(lo.damage_mult(), 1.5, 0.0001, "GLASS x1.5")
	T.eq(lo.max_health(), 70, "GLASS -30 max HP")
	lo.add_item("cache")
	T.eq(lo.max_health(), 85, "GLASS + CACHE")
	lo.equip_charm("killstreak")
	T.near(lo.combo_window(), 3.5, 0.0001, "KILL STREAK +1 s")


func test_backup_once() -> void:
	var lo := Loadout.new()
	T.ok(not lo.try_backup(), "no charm, no revive")
	lo.equip_charm("backup")
	T.ok(lo.try_backup(), "first revive")
	T.ok(not lo.try_backup(), "only once per run")


func test_abilities_slots() -> void:
	var lo := Loadout.new()
	T.ok(not lo.needs_replace("undo"), "free slot")
	T.ok(lo.apply("undo"), "Q slot")
	T.ok(lo.apply("mine"), "E slot")
	T.eq(lo.abilities, ["undo", "mine", ""], "abilities go to their own slot")
	T.ok(lo.apply("rail"), "R slot")
	T.eq(lo.abilities, ["undo", "mine", "rail"], "all three")
	T.ok(lo.needs_replace("symlink"), "Q is taken")
	T.ok(lo.apply("symlink", 0), "replace Q")
	T.eq(lo.abilities, ["symlink", "mine", "rail"], "replaced")
	T.ok(lo.apply("readonly"), "old READ-ONLY id maps to STASIS PRISM")
	T.eq(lo.abilities, ["symlink", "prism", "rail"], "alias resolved")
	T.ok(lo.apply("fork"), "old FORK id maps to PHASE BLINK")
	T.eq(lo.abilities, ["blink", "prism", "rail"], "alias resolved (Q)")
	T.eq(Defs.canon("siphon"), "vampire", "VAMPIRIC SIPHON folds into VAMPIRE")
	T.eq(Defs.kind_of("fork"), "ability", "kind through an alias")


func test_arsenal_defs() -> void:
	for id in Defs.ITEM_IDS + Defs.CHARM_IDS + Defs.ABILITY_IDS:
		var d: Dictionary = Defs.DEFS[id]
		T.ok(ItemMath.RARITY.has(d["rarity"]), "%s has a rarity" % id)
	for id in Defs.CHARM_IDS:
		var c := Defs.charm_cost(id)
		T.ok(c >= 1 and c <= 3, "%s costs 1-3 notches" % id)
	T.eq(Defs.charm_cost("killstreak"), 1, "KILL STREAK 1")
	T.eq(Defs.charm_cost("glass"), 2, "GLASS 2")
	T.eq(Defs.charm_cost("backup"), 3, "BACKUP 3")
	T.eq(Defs.charm_cost("engine"), 3, "BLOOD ENGINE 3")
	T.eq(Defs.charm_cost("barrel"), 1, "OVERHEATED BARREL 1")
	T.eq(Defs.rarity_of("overdrive"), "void", "GLASS OVERDRIVE is void")
	T.eq(Defs.rarity_of("singularity"), "legendary", "SINGULARITY CORE is legendary")
	T.eq(Defs.slot_of("rail"), 2, "RAIL-STRIKE is an R ability")
	T.eq(Defs.slot_of("mine"), 1, "MAG-MINE is an E ability")


func test_offers_deterministic() -> void:
	var a := RandomNumberGenerator.new()
	a.seed = hash([1234, 2, "pick"])
	var b := RandomNumberGenerator.new()
	b.seed = hash([1234, 2, "pick"])
	var oa := Defs.offer(a, [])
	var ob := Defs.offer(b, [])
	T.eq(oa, ob, "same seed, same offers")
	T.eq(oa.size(), 3, "three cards")
	var seen := {}
	for id in oa:
		T.ok(not seen.has(id), "distinct cards")
		seen[id] = true
	var kinds := {}
	for id in oa:
		kinds[Defs.kind_of(id)] = true
	T.ok(kinds.has("item") and kinds.has("charm"), "a mix of item and charm")
	# A reroll is the next draw from the same rng, also deterministic.
	T.eq(Defs.offer(a, []), Defs.offer(b, []), "same reroll")
	# Equipped charms are never offered again.
	var c := RandomNumberGenerator.new()
	c.seed = 5
	for i in 20:
		for id in Defs.offer(c, ["zoom", "echo"]):
			T.ok(id != "zoom" and id != "echo", "owned charm not offered")
	var held := Defs.offer_abilities(c, ["undo", "fork"])
	T.eq(held.size(), 2, "two ability cards")
	T.ok(not held.has("undo") and not held.has("blink"), "held abilities not offered (an alias counts)")
	for i in 30:
		for id in Defs.offer_abilities(c, [], 2, false):
			T.ok(Defs.slot_of(id) != 2, "no R ability before the 2nd boss")


func test_mallet_floor_is_stable() -> void:
	T.eq(Defs.mallet_floor(99, 5), Defs.mallet_floor(99, 5), "stable")
	for s in [1, 2, 3, 77, 123456]:
		var f := Defs.mallet_floor(s, 4)
		T.ok(f >= 0 and f < 4, "inside the run")


func test_cooldown_logic() -> void:
	var r := AM.try_use(0.0, 8.0)
	T.ok(r["used"], "ready ability fires")
	T.near(r["remaining"], 8.0, 0.0001, "cooldown starts")
	var r2 := AM.try_use(r["remaining"], 8.0)
	T.ok(not r2["used"], "cooling ability refuses")
	T.near(r2["remaining"], 8.0, 0.0001, "refusal changes nothing")
	var rem := 8.0
	rem = AM.cooldown_tick(rem, 3.0)
	T.near(rem, 5.0, 0.0001, "ticks down")
	T.near(AM.cooldown_ratio(rem, 8.0), 0.625, 0.0001, "wipe ratio")
	rem = AM.cooldown_tick(rem, 99.0)
	T.near(rem, 0.0, 0.0001, "never below zero")
	T.ok(AM.is_ready(rem), "ready again")
	T.near(AM.cooldown_ratio(0.0, 0.0), 0.0, 0.0001, "no divide by zero")


func test_dash_charges() -> void:
	var u := AM.dash_use(2, 0.0, 1.5)
	T.ok(u["ok"], "dash with a charge")
	T.eq(u["charges"], 1, "one left")
	T.near(u["timer"], 1.5, 0.0001, "recharge starts")
	var u2 := AM.dash_use(u["charges"], u["timer"], 1.5)
	T.eq(u2["charges"], 0, "second dash")
	T.near(u2["timer"], 1.5, 0.0001, "timer keeps running")
	T.ok(not AM.dash_use(0, 1.0, 1.5)["ok"], "no charge, no dash")
	var t := AM.dash_tick(0, 2, 1.5, 1.5, 1.0)
	T.eq(t["charges"], 0, "not yet")
	t = AM.dash_tick(t["charges"], 2, t["timer"], 1.5, 0.6)
	T.eq(t["charges"], 1, "one charge back")
	T.near(t["timer"], 1.5, 0.0001, "second recharge starts")
	t = AM.dash_tick(1, 2, 0.2, 1.5, 0.3)
	T.eq(t["charges"], 2, "full")
	T.near(t["timer"], 0.0, 0.0001, "timer idle at full")


func test_dash_gap() -> void:
	var gap := 0.0
	var dashes := 0
	for i in 6: # a 6-frame Shift tap at 60 fps
		gap = AM.dash_gap_tick(gap, 1.0 / 60.0)
		if gap <= 0.0:
			dashes += 1
			gap = AM.DASH_GAP
	T.eq(dashes, 1, "a tap spends one dash")
	T.near(AM.dash_gap_tick(0.1, 5.0), 0.0, 0.0001, "gap never negative")
	gap = AM.DASH_GAP
	for i in 16:
		gap = AM.dash_gap_tick(gap, 1.0 / 60.0)
	T.ok(gap <= 0.0, "gap clears after 0.25 s")


func test_rewind_buffer() -> void:
	var buf: Array = []
	for i in 60:
		AM.rewind_push(buf, i * 0.1, Vector3(i, 0, 0), 100.0 - i)
	T.ok(buf.size() <= 36, "ring is bounded (%d)" % buf.size())
	var now := 5.9
	var s := AM.rewind_target(buf, now)
	T.ok(not s.is_empty(), "has a sample")
	T.near(float(s["t"]), 2.9, 0.11, "about 3 s back")
	T.ok(AM.rewind_target([], 1.0).is_empty(), "empty buffer, nothing to undo")


func test_melee_arc_hit() -> void:
	var o := Vector3.ZERO
	var fwd := Vector3(0, 0, -1)
	T.ok(AM.arc_hit(o, fwd, Vector3(0, 0, -2.0), 2.6, 100.0, 0.65), "dead ahead in range")
	T.ok(AM.arc_hit(o, fwd, Vector3(0, 0, -3.2), 2.6, 100.0, 0.65), "edge counts the enemy radius")
	T.ok(not AM.arc_hit(o, fwd, Vector3(0, 0, -3.4), 2.6, 100.0, 0.65), "too far")
	T.ok(not AM.arc_hit(o, fwd, Vector3(0, 0, 2.0), 2.6, 100.0, 0.65), "behind")
	var side := Vector3(sin(deg_to_rad(45.0)), 0, -cos(deg_to_rad(45.0))) * 2.0
	T.ok(AM.arc_hit(o, fwd, side, 2.6, 100.0, 0.0), "45 deg is inside the 50 deg half arc")
	var wide := Vector3(sin(deg_to_rad(70.0)), 0, -cos(deg_to_rad(70.0))) * 2.0
	T.ok(not AM.arc_hit(o, fwd, wide, 2.6, 100.0, 0.0), "70 deg is outside")
	T.ok(AM.arc_hit(o, fwd, wide, 2.6, 100.0, 0.9), "a fat target at 70 deg still clips the arc")
	T.ok(AM.arc_hit(o, fwd, Vector3(0.2, 0, 0.1), 2.6, 100.0, 0.65), "overlapping always hits")
	T.ok(not AM.arc_hit(o, Vector3.ZERO, Vector3(0, 0, -1), 2.6, 100.0, 0.5), "no facing, no hit")
	T.eq(AM.melee_points(50), 75, "melee kills +50%")


func test_damage_carry_and_smear() -> void:
	var carry := 0.0
	var total := 0
	for i in 10:
		var r := AM.scale_damage(1, 1.5, carry)
		total += int(r["damage"])
		carry = float(r["carry"])
	T.eq(total, 15, "ten 1-damage ticks at x1.5 = 15")
	T.eq(AM.scale_damage(3, 1.0, 0.0)["damage"], 3, "no multiplier, no change")
	T.eq(AM.scale_damage(0, 1.5, 0.3)["damage"], 0, "zero stays zero")
	var d0 := AM.smear_dots(0.0, 100.0)
	T.eq(d0.size(), 1, "smear starts as a single dot")
	var d1 := AM.smear_dots(1.0, 100.0)
	T.ok(d1.size() > 8, "smear fills out")
	T.near(float(d1[0]["angle"]), 50.0, 0.001, "head at the arc end")
	for d in d1:
		T.ok(float(d["angle"]) >= -50.001 and float(d["angle"]) <= 50.001, "inside the arc")


func test_trail_and_symlink() -> void:
	var pts := [Vector3(0, 0, 0), Vector3(2, 0, 0)]
	T.ok(AM.trail_hit(pts, Vector3(2.5, 0.5, 0.5), 1.2), "near a trail point")
	T.ok(not AM.trail_hit(pts, Vector3(6, 0, 0), 1.2), "far away")
	T.ok(AM.symlink_point(Vector3.ZERO, Vector3(0, 0, -1), 10.0, 18.0) != null, "wall in reach")
	T.ok(AM.symlink_point(Vector3.ZERO, Vector3(0, 0, -1), 18.0, 18.0) == null, "no wall in reach")
	T.ok(AM.symlink_point(Vector3.ZERO, Vector3(0, 0, -1), 1.0, 18.0) == null, "wall already adjacent")
	var p: Vector3 = AM.symlink_point(Vector3.ZERO, Vector3(0, 0, -1), 10.0, 18.0)
	T.near(p.z, -9.1, 0.001, "stops short of the wall")


func test_unseen_flag_for_items_chip() -> void:
	var lo := Loadout.new()
	T.ok(not lo.unseen, "fresh loadout has nothing new")
	lo.apply("cache")
	T.ok(lo.unseen, "a pick marks something new")
	lo.unseen = false
	lo.apply("zoom")
	T.ok(lo.unseen, "charms count too")


func test_unseen_only_set_when_apply_succeeds() -> void:
	var lo := Loadout.new()
	lo.apply("zoom")
	lo.apply("killstreak")
	lo.apply("glass")
	lo.apply("echo")
	lo.unseen = false
	T.ok(lo.needs_replace("vampire"), "notches are full (5/6, needs 2)")
	T.ok(not lo.apply("vampire"), "an overflowing pick without a replace index is refused")
	T.ok(not lo.unseen, "a refused charm pick marks nothing new")
	T.ok(not lo.apply("zoom"), "an already equipped charm is refused")
	T.ok(not lo.unseen, "a duplicate charm marks nothing new")
	T.ok(lo.apply("vampire", 0), "a replace index frees a notch")
	T.ok(lo.unseen, "a successful replace marks something new")
