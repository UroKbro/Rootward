extends RefCounted
const T := preload("res://tests/t.gd")
const StyleRank := preload("res://scripts/world/style_rank.gd")


func test_rank_names_and_order() -> void:
	var ids := []
	for r in StyleRank.RANKS:
		ids.append(r["id"])
	T.eq(ids, ["D", "C", "B", "A", "S", "SS", "SSS", "R"], "rank letters")
	T.eq(StyleRank.RANKS[7]["name"], "ROOTKILL", "top rank name")
	var names := []
	for r in StyleRank.RANKS:
		names.append(r["name"])
	T.eq(names, ["DORMANT", "CACHED", "BUFFERED", "ANARCHIC", "SUPERUSER", "SYSADMIN", "SUPERSCALAR", "ROOTKILL"],
		"rank name table (Task 13c)")
	for i in range(1, StyleRank.RANKS.size()):
		T.ok(float(StyleRank.RANKS[i]["at"]) > float(StyleRank.RANKS[i - 1]["at"]), "thresholds rise %d" % i)
		T.ok(float(StyleRank.RANKS[i]["mult"]) > float(StyleRank.RANKS[i - 1]["mult"]), "multipliers rise %d" % i)
	for r in StyleRank.RANKS:
		T.ok(not String(r["name"]).contains("ULTRA"), "own rank names only")


func test_thresholds() -> void:
	T.eq(StyleRank.rank_for(0.0), 0, "0 -> D")
	T.eq(StyleRank.rank_for(24.9), 0, "just under C")
	T.eq(StyleRank.rank_for(25.0), 1, "C at 25")
	T.eq(StyleRank.rank_for(100.0), 3, "A at 100")
	T.eq(StyleRank.rank_for(359.0), 6, "SSS under 360")
	T.eq(StyleRank.rank_for(360.0), 7, "ROOTKILL at 360")
	T.eq(StyleRank.rank_for(9999.0), 7, "caps at ROOTKILL")
	var s := StyleRank.new()
	s.meter = 150.0
	T.eq(s.rank_id(), "S", "S id")
	T.near(s.score_mult(), 1.5, 0.0001, "S multiplies score x1.5")
	s.meter = 180.0
	T.near(s.progress(), 0.5, 0.0001, "halfway S -> SS")
	s.meter = 400.0
	T.near(s.progress(), 1.0, 0.0001, "top rank progress full")


func test_event_points_and_combo() -> void:
	var s := StyleRank.new()
	T.eq(s.add_event("kill", "ping"), 20, "plain kill 20")
	T.eq(s.add_event("melee_kill", "slice"), 30, "melee kill 30")
	T.eq(s.add_event("kill", "pipe", 3), 24, "combo x3 adds 20%")
	T.eq(s.add_event("kill", "scatter", 50), 40, "combo bonus caps at +100%")
	T.eq(s.total, 114, "total style points")
	T.near(s.meter, 114.0, 0.001, "meter follows points")
	T.eq(s.feed.size(), 4, "feed keeps 4")
	T.eq(s.feed[0]["pts"], 40, "newest first")
	s.add_event("shard")
	T.eq(s.feed.size(), 4, "feed capped at 4")
	T.eq(s.feed[0]["text"], "SHARD", "default event name")


func test_kill_kind_precedence() -> void:
	T.eq(StyleRank.kill_kind(false, false, false, false), "kill", "plain")
	T.eq(StyleRank.kill_kind(false, true, false, false), "airborne_kill", "air")
	T.eq(StyleRank.kill_kind(false, true, true, false), "dash_kill", "dash beats air")
	T.eq(StyleRank.kill_kind(true, true, true, false), "melee_kill", "melee beats dash")
	T.eq(StyleRank.kill_kind(true, true, true, true), "ability_kill", "ability beats all")


func test_multikill() -> void:
	var s := StyleRank.new()
	var a := s.add_kill("kill", "ping")
	s.tick(0.1)
	var b := s.add_kill("kill", "ping")
	s.tick(0.1)
	var c := s.add_kill("kill", "ping")
	T.eq(a, 20, "first kill alone")
	T.eq(b, 20 + 15, "second kill: MULTIKILL X2 +15")
	T.eq(c, 20 + 30, "third kill: MULTIKILL X3 +30")
	T.eq(s.feed[0]["text"], "MULTIKILL X3", "multikill in feed")
	s.tick(1.0)
	T.eq(s.add_kill("kill", "pipe"), 20, "window passed: no multikill")


func test_freshness_goes_stale_and_switching_restores() -> void:
	var s := StyleRank.new()
	var mults := []
	for i in 9:
		mults.append(s.freshness("ping"))
		s.add_event("kill", "ping")
	var want := [1.0, 1.0, 1.0, 1.0, 0.9, 0.8, 0.7, 0.6, 0.5]
	for i in want.size():
		T.near(mults[i], want[i], 0.0001, "repeat %d decays toward 0.5" % i)
	T.near(s.freshness("ping"), 0.5, 0.0001, "floors at 0.5")
	T.ok(s.is_stale("ping"), "ping is STALE")
	T.ok(not s.is_stale("pipe"), "another weapon is fresh")
	T.eq(s.add_event("kill", "ping"), 10, "stale kill is worth half")
	var s2 := StyleRank.new()
	for i in 6:
		s2.add_event("kill", "ping")
	T.near(s2.freshness("ping"), 0.7, 0.0001, "6 uses -> 0.70")
	s2.add_event("kill", "pipe")
	T.near(s2.freshness("ping"), 0.9, 0.0001, "switching restores the old weapon")
	s2.add_event("kill", "slice")
	T.ok(not s2.is_stale("ping"), "another switch makes it fresh again")
	T.ok(not s2.is_stale("pipe"), "the switched-to weapon is fresh")


func test_passive_events_do_not_reset_freshness() -> void:
	var s := StyleRank.new()
	for i in 6:
		s.add_event("kill", "ping")
	s.add_event("shard", "shard")
	s.add_event("pickup", "pickup")
	s.add_event("boss", "boss")
	T.near(s.freshness("ping"), 0.7, 0.0001, "passive events do not forgive ping")
	s.add_event("kill", "ping")
	s.add_event("shard", "shard")
	s.add_event("kill", "ping")
	s.add_event("shard", "shard")
	s.add_event("kill", "ping")
	s.add_event("shard", "shard")
	s.add_event("kill", "ping")
	T.ok(s.is_stale("ping"), "ping + shards between kills still goes STALE")
	T.near(s.freshness("ping"), 0.5, 0.0001, "and floors at 0.5")


func test_freshness_regens_over_time() -> void:
	var s := StyleRank.new()
	for i in 8:
		s.add_event("kill", "ping")
	T.ok(s.is_stale("ping"), "stale after spam")
	for i in 20:
		s.tick(0.5)
	T.ok(not s.is_stale("ping"), "fresh again after idling")


func test_idle_decay_and_hurt() -> void:
	var s := StyleRank.new()
	s.meter = 200.0
	s.tick(1.0)
	T.near(s.meter, 200.0, 0.0001, "no decay inside the grace period")
	s.tick(1.0)
	T.ok(s.meter < 200.0, "decays once idle")
	var before := s.meter
	s.tick(0.1)
	var high_drop := before - s.meter
	s.meter = 30.0
	s.tick(0.1)
	var low_drop := 30.0 - s.meter
	T.ok(high_drop > low_drop, "high ranks drain faster")
	for i in 200:
		s.tick(0.1)
	T.near(s.meter, 0.0, 0.0001, "drains to D")
	T.eq(s.rank_id(), "D", "back to D")
	s.meter = 50.0
	s.hurt(10)
	T.near(s.meter, 35.0, 0.0001, "damage costs 1.5x meter")
	T.eq(s.feed[0]["pts"], -15, "hit shows in the feed")
	s.meter = 4.0
	s.hurt(85)
	T.eq(s.feed[0]["pts"], -4, "feed shows the meter actually lost")
	var v := s.version
	s.hurt(10)
	T.eq(s.version, v, "nothing to lose at 0: no feed line")
	s.add_event("kill", "ping")
	T.eq(s.idle, 0.0, "event resets idle")


func test_meter_caps_and_reset() -> void:
	var s := StyleRank.new()
	for i in 40:
		s.add_event("ability_kill", "id%d" % i)
	T.near(s.meter, StyleRank.METER_MAX, 0.0001, "meter caps")
	T.eq(s.rank_name(), "ROOTKILL", "ROOTKILL reached")
	var v := s.version
	s.reset()
	T.eq(s.total, 0, "reset total")
	T.eq(s.rank_id(), "D", "reset rank")
	T.ok(s.version > v, "reset bumps version")
