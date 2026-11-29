extends RefCounted
## Pure rules for Gold Scrap ($) and the Floor Forge (no scene tree): prices, deterministic offers, buying,
## the right-mouse routing, and the numbers behind the alt-fires and elements. Runtime lives in
## scripts/weapons.gd, scripts/elements.gd and scripts/ui/forge.gd. Tests: tests/test_forge.gd.
## Loaded with: const FM := preload("res://scripts/world/forge_math.gd")

const NeonPalette := preload("res://scripts/palette.gd")

# ------------------------------------------------------------------ gold scrap

const KILL_GOLD_MIN := 1
const KILL_GOLD_MAX := 3
const CHEST_GOLD_MIN := 15
const CHEST_GOLD_MAX := 30
const BOSS_GOLD := 50

# ------------------------------------------------------------------ forge upgrades

const ALT := "alt"
const ELEMENT := "element"
const CAP := "cap"
const KINDS := [ALT, ELEMENT, CAP]
const PRICES := {ALT: 60, ELEMENT: 45, CAP: 30}
const MIN_PRICE := 30 ## the cheapest upgrade: under this (and no guns but PING) the forge never opens
const OFFER_COUNT := 4
const WEAPON_ORDER := ["ping", "scatter", "pipe", "compress"]
const FINITE := ["scatter", "pipe", "compress"] ## PING has infinite ammo, so CAPACITY has nothing to raise
const KIND_NAME := {ALT: "ALT-FIRE", ELEMENT: "ELEMENT", CAP: "CAPACITY"}
const ALT_NAME := {"ping": "BURST", "scatter": "SLUG", "pipe": "BOOMERANG", "compress": "SPLIT ORBS"}
const ALT_LINE := {
	"ping": "3 FAST SHOTS", "scatter": "1 HEAVY SLUG, 2 SHELLS",
	"pipe": "THROWN DISC RETURNS", "compress": "3 SMALL ORBS",
}
const ELEMENTS := ["cryo", "volt", "void"]
const ELEMENT_DEF := {
	"cryo": {"name": "CRYO", "color": NeonPalette.CYAN, "line": "SLOW 40%, SHATTER AT 3"},
	"volt": {"name": "VOLT", "color": NeonPalette.YELLOW, "line": "ARCS TO 2 NEAR"},
	"void": {"name": "VOID", "color": NeonPalette.VIOLET, "line": "3 S DAMAGE, IGNORES SHIELDS"},
}
const CAP_MULT := 1.5 ## +50% ammo cap
const SWAP_COOL := 0.12
const SWAP_COOL_VENTED := 0.06 ## half

# Alt-fire numbers (scripts/weapons.gd reads these).
const BURST_SHOTS := 3
const BURST_GAP := 0.06
const BURST_DAMAGE := 2
const BURST_COOL := 0.7
const SLUG_DAMAGE := 5
const SLUG_COST := 2.0
const SLUG_COOL := 1.0
const BOOM_DAMAGE := 3
const BOOM_COST := 15.0
const BOOM_RANGE := 12.0
const BOOM_SPEED := 18.0
const BOOM_COOL := 0.9
const BOOM_LIFE := 3.0
const SPLIT_COUNT := 3
const SPLIT_SPREAD_DEG := 14.0
const SPLIT_DAMAGE := 2
const SPLIT_COST := 1.0
const SPLIT_COOL := 0.6

# Elements.
const CRYO_SLOW := 0.6 ## speed multiplier while chilled (-40%)
const CRYO_TIME := 2.0
const CRYO_SHATTER_AT := 3
const CRYO_SHATTER_DAMAGE := 4
const CRYO_STACK_GAP := 0.12 ## one volley (SCATTER's 7 pellets) adds one stack
const VOLT_TARGETS := 2
const VOLT_RANGE := 4.0
const VOLT_FRACTION := 0.5
const VOLT_GAP := 0.15 ## seconds between two VOLT arcs (the PIPE ticks fast)
const VOID_TIME := 3.0
const VOID_TICK := 0.5
const VOID_DAMAGE := 1


static func blank() -> Dictionary:
	return {"alt": false, "element": "", "cap": false}


## The upgrades bought for weapon `id` (a blank state when none).
static func state_of(forge: Dictionary, id: String) -> Dictionary:
	var s: Dictionary = forge.get(id, {})
	var out := blank()
	out["alt"] = bool(s.get("alt", false))
	out["element"] = String(s.get("element", ""))
	out["cap"] = bool(s.get("cap", false))
	return out


static func price(kind: String) -> int:
	return int(PRICES.get(kind, 0))


static func can_afford(gold: int, kind: String) -> bool:
	return PRICES.has(kind) and gold >= price(kind)


# ------------------------------------------------------------------ offers

static func _owned_kind(forge: Dictionary, id: String, kind: String) -> bool:
	var s := state_of(forge, id)
	match kind:
		ALT: return s["alt"]
		ELEMENT: return s["element"] != ""
		CAP: return s["cap"]
	return true


## Every upgrade still buyable for the owned guns: [{weapon, kind, element, price}] (element only on ELEMENT).
## The element for a weapon is fixed by the run seed, so a floor always shows the same offer.
static func pool(run_seed: int, owned: Array, forge: Dictionary) -> Array:
	var out: Array = []
	for id in WEAPON_ORDER:
		if not owned.has(id):
			continue
		for kind in KINDS:
			if _owned_kind(forge, id, kind):
				continue
			if kind == CAP and not FINITE.has(id):
				continue
			var el := ""
			if kind == ELEMENT:
				el = ELEMENTS[posmod(hash([run_seed, id, "element"]), ELEMENTS.size())]
			out.append({"weapon": id, "kind": kind, "element": el, "price": price(kind)})
	return out


## Up to OFFER_COUNT upgrades for this run + floor: same seed and floor give the same list (weapon order, then kind).
static func offers(run_seed: int, floor_index: int, owned: Array, forge: Dictionary, n := OFFER_COUNT) -> Array:
	var p := pool(run_seed, owned, forge)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, floor_index, "forge"])
	var picked: Array = []
	while picked.size() < n and not p.is_empty():
		picked.append(p.pop_at(rng.randi_range(0, p.size() - 1)))
	picked.sort_custom(func(a, b):
		var wa := WEAPON_ORDER.find(a["weapon"])
		var wb := WEAPON_ORDER.find(b["weapon"])
		return wa < wb or (wa == wb and KINDS.find(a["kind"]) < KINDS.find(b["kind"])))
	return picked


## The forge stays shut when the player owns no gun besides PING and has under MIN_PRICE $, or nothing is left to sell.
static func should_skip(run_seed: int, floor_index: int, owned: Array, gold: int, forge: Dictionary) -> bool:
	var guns := 0
	for id in owned:
		if id != "ping":
			guns += 1
	if guns == 0 and gold < MIN_PRICE:
		return true
	return offers(run_seed, floor_index, owned, forge).is_empty()


## Buys one offer. {ok, gold, forge}: a failed buy (too poor, already owned, weapon not owned) changes nothing.
static func buy(gold: int, forge: Dictionary, offer: Dictionary) -> Dictionary:
	var id: String = offer["weapon"]
	var kind: String = offer["kind"]
	var cost := price(kind)
	if not can_afford(gold, kind) or _owned_kind(forge, id, kind):
		return {"ok": false, "gold": gold, "forge": forge}
	var f := forge.duplicate(true)
	var s := state_of(f, id)
	match kind:
		ALT: s["alt"] = true
		ELEMENT: s["element"] = String(offer["element"])
		CAP: s["cap"] = true
	f[id] = s
	return {"ok": true, "gold": gold - cost, "forge": f}


## One line for an offer: "PING  ALT-FIRE BURST" / "SCATTER  CRYO" / "PIPE  CAPACITY +50%".
static func offer_name(offer: Dictionary) -> String:
	match String(offer["kind"]):
		ALT: return "ALT-FIRE %s" % ALT_NAME[offer["weapon"]]
		ELEMENT: return "%s CHAMBER" % ELEMENT_DEF[offer["element"]]["name"]
		CAP: return "AMMO +50%  FAST SWAP"
	return ""


static func offer_line(offer: Dictionary) -> String:
	match String(offer["kind"]):
		ALT: return String(ALT_LINE[offer["weapon"]])
		ELEMENT: return String(ELEMENT_DEF[offer["element"]]["line"])
		CAP: return "BIGGER CLIP, HALF SWAP TIME"
	return ""


## Short tags for the BUILD page: ["ALT BURST", "CRYO", "CAP"] (empty when nothing was bought).
static func tags(forge: Dictionary, id: String) -> Array:
	var s := state_of(forge, id)
	var out: Array = []
	if s["alt"]:
		out.append("ALT %s" % ALT_NAME[id])
	if s["element"] != "":
		out.append(String(ELEMENT_DEF[s["element"]]["name"]))
	if s["cap"]:
		out.append("CAP +50%")
	return out


# ------------------------------------------------------------------ weapon numbers

static func ammo_cap(base_cap: float, state: Dictionary) -> float:
	return base_cap * CAP_MULT if base_cap > 0.0 and state.get("cap", false) else base_cap


static func swap_cooldown(state: Dictionary) -> float:
	return SWAP_COOL_VENTED if state.get("cap", false) else SWAP_COOL


## Right mouse / R3: the alt-fire when the held gun has an ALT-FIRE CORE, else melee (melee also stays on F / RB).
static func secondary_route(has_alt: bool) -> String:
	return "alt" if has_alt else "melee"


# ------------------------------------------------------------------ gold

static func kill_gold(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(KILL_GOLD_MIN, KILL_GOLD_MAX)


static func chest_gold(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(CHEST_GOLD_MIN, CHEST_GOLD_MAX)


## Splits `total` $ into at most `max_coins` coin values that add up to it.
static func split_gold(total: int, max_coins: int) -> Array:
	var out: Array = []
	if total <= 0:
		return out
	var n := clampi(max_coins, 1, total)
	var base := total / n
	var extra := total - base * n
	for i in n:
		out.append(base + (1 if i < extra else 0))
	return out


# ------------------------------------------------------------------ elements

## One CRYO hit on a mob holding `stacks`: {stacks, shatter}. The third stack shatters and clears them.
static func cryo_hit(stacks: int) -> Dictionary:
	var n := stacks + 1
	if n >= CRYO_SHATTER_AT:
		return {"stacks": 0, "shatter": true}
	return {"stacks": n, "shatter": false}


## VOLT arc damage: half the hit, never less than 1.
static func volt_damage(amount: int) -> int:
	return maxi(1, int(round(amount * VOLT_FRACTION)))


## VOID DoT: whole ticks owed after `delta` more seconds. {ticks, acc}.
static func void_ticks(acc: float, delta: float) -> Dictionary:
	acc += delta
	var n := int(floor(acc / VOID_TICK + 0.0001))
	return {"ticks": n, "acc": acc - n * VOID_TICK}
