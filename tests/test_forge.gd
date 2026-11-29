extends RefCounted
## Gold Scrap and the Floor Forge: prices, affordability, deterministic offers, buying, the right-mouse routing,
## alt-fire / element numbers, gold reset (scripts/world/forge_math.gd, game_state.gd).

const T := preload("res://tests/t.gd")
const FM := preload("res://scripts/world/forge_math.gd")
const GameState := preload("res://scripts/game_state.gd")
const Inputs := preload("res://scripts/input_setup.gd")

const ALL := ["ping", "scatter", "pipe", "compress"]


func test_prices_and_affordability() -> void:
	T.eq(FM.price(FM.ALT), 60, "alt-fire core 60")
	T.eq(FM.price(FM.ELEMENT), 45, "element chamber 45")
	T.eq(FM.price(FM.CAP), 30, "capacity 30")
	T.eq(FM.price("nope"), 0, "unknown kind is free of price")
	T.ok(FM.can_afford(60, FM.ALT), "exactly 60 buys the core")
	T.ok(not FM.can_afford(59, FM.ALT), "59 does not")
	T.ok(FM.can_afford(30, FM.CAP) and not FM.can_afford(29, FM.CAP), "capacity edge")
	T.ok(not FM.can_afford(999, "nope"), "unknown kind never affordable")


func test_offers_are_deterministic_per_seed_and_floor() -> void:
	var a := FM.offers(1234, 2, ALL, {})
	var b := FM.offers(1234, 2, ALL, {})
	T.eq(a, b, "same seed + floor, same offers")
	T.eq(a.size(), FM.OFFER_COUNT, "four lines")
	var differs := false
	for floor_i in range(3, 9):
		if FM.offers(1234, floor_i, ALL, {}) != a:
			differs = true
	T.ok(differs, "other floors show other offers")
	var other := false
	for seed_i in range(1, 9):
		if FM.offers(seed_i, 2, ALL, {}) != a:
			other = true
	T.ok(other, "other seeds show other offers")
	# The element of a weapon is fixed by the seed, whichever floor shows it.
	var el := ""
	for floor_i in 6:
		for o in FM.offers(77, floor_i, ALL, {}, 12):
			if o["kind"] == FM.ELEMENT and o["weapon"] == "scatter":
				if el == "":
					el = o["element"]
				T.eq(o["element"], el, "scatter always gets the same element in a run")
	T.ok(FM.ELEMENTS.has(el), "a real element")


func test_offers_only_what_is_buyable() -> void:
	for o in FM.offers(5, 0, ["ping"], {}, 12):
		T.eq(o["weapon"], "ping", "only owned guns")
		T.ok(o["kind"] != FM.CAP, "PING has infinite ammo: no capacity offer")
	var forge := {"ping": {"alt": true, "element": "", "cap": false}}
	for o in FM.offers(5, 0, ["ping", "pipe"], forge, 12):
		T.ok(not (o["weapon"] == "ping" and o["kind"] == FM.ALT), "bought core is not offered again")
	var full := {}
	for id in ALL:
		full[id] = {"alt": true, "element": "cryo", "cap": true}
	T.eq(FM.offers(5, 0, ALL, full).size(), 0, "everything bought: nothing to offer")
	# sorted by weapon order
	var offs := FM.offers(9, 1, ALL, {}, 12)
	var last := -1
	for o in offs:
		var w: int = FM.WEAPON_ORDER.find(o["weapon"])
		T.ok(w >= last, "offers sorted by weapon")
		last = w


func test_skip_rule() -> void:
	T.ok(FM.should_skip(1, 0, ["ping"], 29, {}), "only PING and under 30 $: skipped")
	T.ok(not FM.should_skip(1, 0, ["ping"], 30, {}), "30 $ opens it")
	T.ok(not FM.should_skip(1, 0, ["ping", "scatter"], 0, {}), "owning another gun opens it even when broke")
	var full := {}
	for id in ALL:
		full[id] = {"alt": true, "element": "volt", "cap": true}
	T.ok(FM.should_skip(1, 0, ALL, 500, full), "nothing left to sell: skipped")


func test_buy() -> void:
	var offer := {"weapon": "pipe", "kind": FM.ALT, "element": "", "price": 60}
	var r := FM.buy(100, {}, offer)
	T.ok(r["ok"], "bought")
	T.eq(r["gold"], 40, "60 spent")
	T.ok(FM.state_of(r["forge"], "pipe")["alt"], "pipe has its core")
	var again := FM.buy(40, r["forge"], offer)
	T.ok(not again["ok"], "cannot buy it twice")
	T.eq(again["gold"], 40, "nothing spent")
	var poor := FM.buy(59, {}, offer)
	T.ok(not poor["ok"] and poor["gold"] == 59, "too poor changes nothing")
	var el := FM.buy(45, {}, {"weapon": "ping", "kind": FM.ELEMENT, "element": "void", "price": 45})
	T.eq(FM.state_of(el["forge"], "ping")["element"], "void", "element stored")
	T.eq(el["gold"], 0, "45 spent")
	var forge := {}
	var before := forge.duplicate(true)
	FM.buy(100, forge, offer)
	T.eq(forge, before, "buy never edits the dictionary it was given")


func test_alt_fire_mapping_and_routing() -> void:
	for id in ALL:
		T.ok(FM.ALT_NAME.has(id) and FM.ALT_LINE.has(id), "alt-fire defined for " + id)
	T.eq(FM.ALT_NAME["ping"], "BURST", "PING burst")
	T.eq(FM.ALT_NAME["scatter"], "SLUG", "SCATTER slug")
	T.eq(FM.ALT_NAME["pipe"], "BOOMERANG", "PIPE boomerang")
	T.eq(FM.ALT_NAME["compress"], "SPLIT ORBS", "COMPRESS split orbs")
	T.eq(FM.secondary_route(true), "alt", "right mouse fires the alt with the core")
	T.eq(FM.secondary_route(false), "melee", "right mouse stays melee without it")
	Inputs.register()
	var has_rmb := false
	for e in InputMap.action_get_events("alt_fire"):
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			has_rmb = true
	T.ok(has_rmb, "alt_fire is on the right mouse button")
	for e in InputMap.action_get_events("melee"):
		T.ok(not (e is InputEventMouseButton), "melee itself is F / RB only; the route sends right mouse to it")
	T.eq(FM.BURST_SHOTS, 3, "burst of 3")
	T.eq(FM.SPLIT_COUNT, 3, "three split orbs")


func test_tags_caps_and_swap() -> void:
	var forge := {"scatter": {"alt": true, "element": "cryo", "cap": true}}
	T.eq(FM.tags(forge, "scatter"), ["ALT SLUG", "CRYO", "CAP +50%"], "build page tags")
	T.eq(FM.tags(forge, "ping"), [], "no tags without upgrades")
	T.near(FM.ammo_cap(48.0, FM.state_of(forge, "scatter")), 72.0, 0.001, "+50% cap")
	T.near(FM.ammo_cap(48.0, FM.blank()), 48.0, 0.001, "base cap")
	T.near(FM.ammo_cap(-1.0, {"cap": true}), -1.0, 0.001, "infinite ammo stays infinite")
	T.near(FM.swap_cooldown({"cap": true}), FM.SWAP_COOL * 0.5, 0.001, "swap time halved")
	T.near(FM.swap_cooldown(FM.blank()), FM.SWAP_COOL, 0.001, "swap time normal")


func test_gold_drops() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 60:
		var k := FM.kill_gold(rng)
		T.ok(k >= 1 and k <= 3, "kill drops 1-3")
		var c := FM.chest_gold(rng)
		T.ok(c >= 15 and c <= 30, "chest holds 15-30")
	T.eq(FM.BOSS_GOLD, 50, "boss drops 50")
	for total in [1, 5, 17, 30, 50]:
		var parts := FM.split_gold(total, 6)
		var sum := 0
		for p in parts:
			sum += int(p)
		T.eq(sum, total, "split keeps the total %d" % total)
		T.ok(parts.size() <= 6 and parts.size() >= 1, "at most 6 coins")
	T.eq(FM.split_gold(0, 6).size(), 0, "no gold, no coins")


func test_elements() -> void:
	var s := FM.cryo_hit(0)
	T.eq(s["stacks"], 1, "first hit: 1 stack")
	T.ok(not s["shatter"], "no shatter yet")
	s = FM.cryo_hit(s["stacks"])
	T.eq(s["stacks"], 2, "2 stacks")
	s = FM.cryo_hit(s["stacks"])
	T.ok(s["shatter"], "third stack shatters")
	T.eq(s["stacks"], 0, "stacks cleared")
	T.near(FM.CRYO_SLOW, 0.6, 0.001, "40% slow")
	T.near(FM.CRYO_TIME, 2.0, 0.001, "for 2 s")
	T.eq(FM.volt_damage(1), 1, "volt arcs never less than 1")
	T.eq(FM.volt_damage(10), 5, "half the hit")
	T.eq(FM.VOLT_TARGETS, 2, "two near enemies, smaller than ARC-WELDER's three")
	var acc := 0.0
	var total := 0
	for i in 60: # 3 s at 20 fps
		var r := FM.void_ticks(acc, 0.05)
		acc = r["acc"]
		total += int(r["ticks"])
	T.eq(total, 6, "VOID burns 6 ticks in 3 s")
	T.near(FM.VOID_TIME, 3.0, 0.001, "3 s DoT")


func test_gold_resets_per_run_and_forge_too() -> void:
	var g: Node = GameState.new()
	g.recent_cfg_path = "/tmp/rootward_forge_recent.cfg"
	g.gold = 120
	g.forge = {"ping": {"alt": true, "element": "volt", "cap": false}}
	g.begin_run("/tmp", {"name": "tmp", "path": "/tmp", "dirs": [], "subtree_files": 0, "depth": 0})
	T.eq(g.gold, 0, "gold resets with the run")
	T.eq(g.forge, {}, "forge upgrades reset with the run")
	g.gold = 100
	T.ok(g.buy_forge({"weapon": "scatter", "kind": FM.ALT, "element": "", "price": 60}), "Game.buy_forge pays")
	T.eq(g.gold, 40, "gold spent")
	T.ok(g.forge_state("scatter")["alt"], "state recorded")
	T.ok(not g.buy_forge({"weapon": "scatter", "kind": FM.ALT, "element": "", "price": 60}), "the same core cannot be bought twice")
	T.eq(g.gold, 40, "a refused buy spends nothing")
	g.free()
