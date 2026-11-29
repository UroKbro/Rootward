extends RefCounted

const T := preload("res://tests/t.gd")
const Core := preload("res://scripts/meta/profile_core.gd")
const Skins := preload("res://scripts/meta/skins.gd")
const Talents := preload("res://scripts/meta/talents.gd")
const Loadout := preload("res://scripts/upgrades/loadout.gd")
const GameState := preload("res://scripts/game_state.gd")

const TMP := "/tmp/rootward_test_profile.cfg"


func _clean() -> void:
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(TMP)


func test_data_shape() -> void:
	T.eq(Skins.SKINS.size(), 8, "8 skins")
	T.eq(Skins.TINTS.size(), 4, "4 tints")
	T.eq(Skins.CROSSHAIRS.size(), 4, "4 crosshairs")
	T.eq(Talents.TALENTS.size(), 9, "9 talents")
	for b in Talents.BRANCHES:
		T.eq(Talents.in_branch(b["id"]).size(), 3, "3 talents in %s" % b["id"])
	for t in Talents.TALENTS:
		T.ok(String(t["line"]).length() <= 38, "%s line is one short line" % t["id"])
		T.ok(Talents.max_rank(t["id"]) >= 1 and Talents.max_rank(t["id"]) <= 3, "%s 1-3 ranks" % t["id"])
	for s in Skins.SKINS:
		T.ok(Skins.parts(s["id"]).size() >= 3, "%s has parts" % s["id"])
	T.ok(Skins.item("skin", "ghost")["ghost"], "ghost skin is translucent")
	T.eq(Skins.skin_for_achievement("win"), "GOLD BYTE", "win unlocks GOLD BYTE")


func test_save_load_round_trip() -> void:
	_clean()
	var a := Core.new(TMP)
	a.award_bits(500)
	T.ok(a.buy("skin", "mono")["ok"], "buy mono")
	T.ok(a.select("skin", "mono"), "select mono")
	T.ok(a.buy("crosshair", "ring")["ok"], "buy ring")
	T.ok(a.buy_talent("speed")["ok"], "buy speed 1")
	T.ok(a.buy_talent("speed")["ok"], "buy speed 2")
	a.record_event("boss")
	T.ok(a.save_file(), "saved")
	var b := Core.new(TMP)
	T.ok(b.load_file(), "loaded")
	T.eq(b.bits, a.bits, "bits")
	T.eq(b.selected["skin"], "mono", "selected skin")
	T.ok(b.is_unlocked("crosshair", "ring"), "ring owned")
	T.eq(b.talent_rank("speed"), 2, "speed rank")
	T.ok(b.achievements.has("boss"), "achievement kept")
	T.ok(b.is_unlocked("skin", "corrupted"), "boss achievement unlocks CORRUPTED")
	_clean()
	T.ok(not Core.new(TMP).load_file(), "missing file is not an error")


func test_load_sanitizes() -> void:
	_clean()
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "bits", -5)
	cfg.set_value("profile", "talents", {"speed": 99, "nope": 2})
	cfg.set_value("profile", "selected", {"skin": "ghost", "tint": "void"})
	cfg.set_value("profile", "owned", {"skin": ["mono", "bogus"]})
	cfg.save(TMP)
	var c := Core.new(TMP)
	c.load_file()
	T.eq(c.bits, 0, "negative bits clamped")
	T.eq(c.talent_rank("speed"), 3, "rank clamped to cap")
	T.ok(not c.talents.has("nope"), "unknown talent dropped")
	T.eq(c.selected["skin"], "default", "locked skin selection refused")
	T.eq(c.selected["tint"], "stock", "unowned tint selection refused")
	T.eq((c.owned["skin"] as Array).size(), 1, "unknown skin dropped")
	_clean()


func test_purchase_rules() -> void:
	var c := Core.new("")
	c.award_bits(50)
	var r := c.buy("skin", "archivist")
	T.ok(not r["ok"], "cannot overspend")
	T.eq(c.bits, 50, "bits untouched on failure")
	T.eq(r["reason"], "NEED 70 MORE BITS", "plain reason")
	T.ok(not c.buy("skin", "rootkit")["ok"], "achievement skin cannot be bought")
	T.ok(not c.select("skin", "mono"), "cannot equip what you do not own")
	T.ok(c.buy("skin", "mono")["ok"], "mono costs 40")
	T.eq(c.bits, 10, "paid 40")
	T.ok(not c.buy("skin", "mono")["ok"], "no double purchase")
	# Rank caps
	c.award_bits(1000)
	T.ok(c.buy_talent("wall_kick")["ok"], "one-rank talent")
	T.eq(c.buy_talent("wall_kick")["reason"], "MAXED", "rank cap 1")
	for i in 3:
		T.ok(c.buy_talent("max_hp")["ok"], "max_hp rank %d" % (i + 1))
	T.ok(not c.buy_talent("max_hp")["ok"], "rank cap 3")
	T.eq(c.talent_rank("max_hp"), 3, "stays at 3")
	var broke := Core.new("")
	T.ok(not broke.buy_talent("speed")["ok"], "talent needs bits")
	T.eq(broke.talent_rank("speed"), 0, "no rank without bits")


func test_achievement_events() -> void:
	var c := Core.new("")
	T.eq(c.record_event("floor", 4), [], "floor 4 earns nothing")
	T.eq(c.record_event("floor", 5), ["floor5"], "floor 5")
	T.eq(c.record_event("floor", 6), [], "only once")
	T.eq(c.record_event("combo", 19), [], "x19 is not enough")
	T.eq(c.record_event("combo", 20), ["combo20"], "x20 combo")
	T.eq(c.record_event("boss"), ["boss"], "boss")
	T.eq(c.record_event("win"), ["win"], "win")
	T.ok(c.is_unlocked("skin", "gold_byte") and c.is_unlocked("skin", "ghost") and c.is_unlocked("skin", "rootkit"), "ach skins open")


func test_talent_application() -> void:
	var c := Core.new("")
	c.award_bits(2000)
	for id in ["max_hp", "max_hp", "speed", "speed", "speed", "recycler", "wall_kick", "bits_up"]:
		c.buy_talent(id)
	var lo := Loadout.new()
	lo.apply_talents(c.effects())
	T.eq(lo.max_health(), 110, "+5 HP x2")
	T.near(lo.move_speed_mult(), 1.12, 0.0001, "+4% x3")
	lo.add_item("ssd")
	T.near(lo.move_speed_mult(), 1.08 * 1.12, 0.0001, "stacks with SSD")
	T.eq(lo.bonus_rerolls, 1, "RECYCLER gives one reroll")
	T.ok(lo.fx["wall_kick"] and not lo.fx["barrier"], "flags")
	T.eq(Loadout.new().max_health(), 100, "no talents: base")


func test_recycler_rerolls() -> void:
	var lo := Loadout.new()
	lo.apply_talents({"recycler": true})
	lo.consume_rerolls(0)
	T.eq(lo.bonus_rerolls, 1, "nothing used")
	lo.consume_rerolls(1)
	T.eq(lo.bonus_rerolls, 0, "recycler reroll spent")
	lo.apply_talents({"recycler": true})
	lo.equip_charm("lucky")
	lo.consume_rerolls(1)
	T.eq(lo.bonus_rerolls, 1, "LUCKY's free reroll goes first")
	lo.consume_rerolls(2)
	T.eq(lo.bonus_rerolls, 0, "second one is the recycler's")


func test_talent_rules() -> void:
	T.eq(Talents.bits_for(12345), 123, "bits = score / 100")
	T.eq(Talents.bits_for(1000, 1.3), 13, "BITS talent +30%")
	T.eq(Talents.bits_for(99), 0, "rounds down")
	T.near(Talents.dividend_mult({"dividend": true}, "S"), 1.25, 0.0001, "S +25%")
	T.near(Talents.dividend_mult({"dividend": true}, "SS"), 1.5, 0.0001, "SS +50%")
	T.near(Talents.dividend_mult({"dividend": true}, "SSS"), 2.0, 0.0001, "top +100%")
	T.near(Talents.dividend_mult({"dividend": true}, "A"), 1.0, 0.0001, "A nothing")
	T.near(Talents.dividend_mult({}, "R"), 1.0, 0.0001, "no talent")
	T.ok(Talents.barrier_ready(19.0, 100.0, false, true), "below 20%")
	T.ok(not Talents.barrier_ready(20.0, 100.0, false, true), "20% is not below")
	T.ok(not Talents.barrier_ready(10.0, 100.0, true, true), "once per floor")
	T.ok(not Talents.barrier_ready(10.0, 100.0, false, false), "needs the talent")
	T.ok(Talents.barrier_ready(-10.0, 100.0, false, true), "a lethal hit from above 20% still counts")
	var hit := Talents.barrier_after_hit(30.0 - 40.0, 100.0, false, true)
	T.ok(hit["triggered"] and hit["health"] == 1.0, "30 HP, 40 damage -> 1 HP with the barrier")
	T.ok(not Talents.barrier_after_hit(-10.0, 100.0, true, true)["triggered"], "used barrier does not save")
	T.ok(Talents.barrier_after_hit(-10.0, 100.0, false, true)["health"] == 1.0, "clamped to 1 so BACKUP stays unspent")
	T.ok(Talents.barrier_after_hit(50.0, 100.0, false, true)["health"] == 50.0, "healthy hit untouched")

func test_wrong_typed_profile_values() -> void:
	_clean()
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "bits", [1, 2])
	cfg.set_value("profile", "runs", 7)
	cfg.set_value("profile", "talents", {"bits": {"x": 1}, "barrier": 1})
	cfg.set_value("profile", "owned", "nope")
	cfg.save(TMP)
	var p = Core.new()
	p.path = TMP
	T.ok(p.load_file(), "loads")
	T.eq(p.bits, 0, "bad bits falls back to default")
	T.eq(p.runs, 7, "good key kept")
	T.ok(not p.talents.has("bits"), "bad rank dropped")
	_clean()

func test_unparseable_profile_is_backed_up() -> void:
	_clean()
	var bad := TMP + ".bad"
	if FileAccess.file_exists(bad):
		DirAccess.remove_absolute(bad)
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string("[profile\nbits = = =\n")
	f.close()
	var p = Core.new()
	p.path = TMP
	T.ok(not p.load_file(), "parse failure")
	T.ok(FileAccess.file_exists(bad), "copied to .bad")
	T.eq(FileAccess.get_file_as_string(bad), "[profile\nbits = = =\n", "backup is the original text")
	DirAccess.remove_absolute(bad)
	_clean()
	var v := Talents.wall_kick_velocity(Vector3(0, -3, -8), Vector3(0, 0, 1), 6.5)
	T.near(v.y, 6.5, 0.0001, "kick jumps")
	T.ok(v.z > 0.0, "pushed off the wall")


func test_end_run_awards_bits_without_profile() -> void:
	var g: Node = GameState.new()
	g.recent_cfg_path = "/tmp/rootward_meta_recent.cfg"
	g.run_path = [{"name": "x", "path": "/x"}]
	g.score = 12345
	g.end_run(false)
	T.eq(g.last_result["bits"], 123, "bits in the result")
	g.gold = 0
	T.eq(g.add_gold(100), 100, "no dividend: base gold")
	g.gold = 0
	g.gold_carry = 0.0
	g.loadout.fx["dividend"] = true
	g.style.meter = 150.0
	var paid := 0
	for i in 4:
		paid += g.add_gold(1)
	T.eq(paid, 5, "four 1 $ coins at +25% pay 5 $")
	T.eq(g.gold, 5, "gold matches")
	g.free()
