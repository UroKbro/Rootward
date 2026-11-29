extends RefCounted
## Pure rules for the arsenal items and charms (no scene tree): rarity rolls, crits, arc chains,
## singularity odds, orb magnets, damage log, slam and field maths. Tests: tests/test_arsenal.gd.
## The scene side lives in scripts/arsenal.gd (coins, mines, arcs, black holes) and scripts/game_world.gd.

# ------------------------------------------------------------------ rarity

const RARITY_ORDER := ["common", "uncommon", "legendary", "void"]
## weight: share out of 100 (60 / 28 / 9 / 3). color is a palette hex; tag is the small card label.
const RARITY := {
	"common": {"tag": "COMMON", "color": "#fff3b0", "weight": 60},
	"uncommon": {"tag": "UNCOMMON", "color": "#2ef2a8", "weight": 28},
	"legendary": {"tag": "LEGENDARY", "color": "#ff2e88", "weight": 9},
	"void": {"tag": "VOID", "color": "#c43bff", "weight": 3},
}


static func rarity_color(r: String) -> Color:
	return Color(String(RARITY.get(r, RARITY["common"])["color"]))


static func rarity_tag(r: String) -> String:
	return String(RARITY.get(r, RARITY["common"])["tag"])


static func rarity_index(r: String) -> int:
	return maxi(RARITY_ORDER.find(r), 0)


## Maps a number 0..99 to a rarity by the weights. One rng draw per card keeps offers deterministic.
static func rarity_from_roll(v: int) -> String:
	var acc := 0
	for r in RARITY_ORDER:
		acc += int(RARITY[r]["weight"])
		if v < acc:
			return r
	return "void"


static func roll_rarity(rng: RandomNumberGenerator) -> String:
	return rarity_from_roll(rng.randi_range(0, 99))


## The rarity actually used for a pool: the rolled one if it has entries, else the nearest more
## common one, else the nearest rarer one. `have` = rarities that have at least one entry.
static func settle_rarity(rolled: String, have: Array) -> String:
	var i := rarity_index(rolled)
	for k in range(i, -1, -1):
		if have.has(RARITY_ORDER[k]):
			return RARITY_ORDER[k]
	for k in range(i + 1, RARITY_ORDER.size()):
		if have.has(RARITY_ORDER[k]):
			return RARITY_ORDER[k]
	return ""


# ------------------------------------------------------------------ crits

const CRIT_BASE := 0.05
const CRIT_MULT := 2


static func crit_chance(bonus := 0.0) -> float:
	return clampf(CRIT_BASE + bonus, 0.0, 1.0)


## `rng` is the run's crit RNG (seeded from the run seed), so a test seed gives the same crits.
static func roll_crit(rng: RandomNumberGenerator, chance: float) -> bool:
	return rng.randf() < chance


## A one-off seeded roll, for tests: crit number `n` of a stream seeded with `rng_seed`.
static func roll_crit_seeded(rng_seed: int, n: int, chance: float) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var v := 1.0
	for i in n + 1:
		v = rng.randf()
	return v < chance


static func crit_damage(amount: int, crit: bool) -> int:
	return amount * CRIT_MULT if crit else amount


# ------------------------------------------------------------------ ARC-WELDER

const ARC_BASE_CHANCE := 0.2
const ARC_PER_STACK := 0.1
const ARC_MAX_CHANCE := 0.8
const ARC_TARGETS := 3
const ARC_RANGE := 6.0
const ARC_DAMAGE := 0.6


static func arc_chance(stacks: int) -> float:
	if stacks <= 0:
		return 0.0
	return minf(ARC_BASE_CHANCE + ARC_PER_STACK * (stacks - 1), ARC_MAX_CHANCE)


## Indices of the nearest `max_count` positions within `link_range` of the struck enemy (not the enemy itself).
static func arc_targets(hit_pos: Vector3, positions: Array, hit_index := -1, max_count := ARC_TARGETS, link_range := ARC_RANGE) -> Array[int]:
	var cand: Array = []
	for i in positions.size():
		if i == hit_index:
			continue
		var d := hit_pos.distance_to(positions[i])
		if d <= link_range:
			cand.append([d, i])
	cand.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array[int] = []
	for c in cand:
		if out.size() >= max_count:
			break
		out.append(c[1])
	return out


## 60% of the hit with a fractional carry (a 1-damage shot arcs for 1 on 6 of every 10 zaps). {damage, carry}.
static func arc_damage(amount: int, carry: float) -> Dictionary:
	var total := amount * ARC_DAMAGE + carry
	var d := int(floor(total + 0.0001))
	return {"damage": d, "carry": maxf(total - d, 0.0)}


# ------------------------------------------------------------------ KINETIC COIL / OVERDRIVE / ORBS

static func kinetic_mult(stacks: int, active: bool) -> float:
	return 1.0 + 0.12 * stacks if active else 1.0


## GLASS OVERDRIVE: half of the max HP becomes shield. {hp, shield}.
static func overdrive_split(hp_total: int, stacks: int) -> Dictionary:
	if stacks <= 0:
		return {"hp": hp_total, "shield": 0}
	var conv := int(hp_total / 2)
	return {"hp": maxi(hp_total - conv, 10), "shield": conv}


const ORB_BASE_RADIUS := 3.0
const ORB_MAGNET_PER_STACK := 0.15
const ORB_HEAL := 3
const ORB_PULL_SPEED := 9.0


static func orb_magnet_radius(stacks: int) -> float:
	return ORB_BASE_RADIUS * (1.0 + ORB_MAGNET_PER_STACK * maxi(stacks, 0))


## Next position of an orb pulled toward the player when inside the magnet radius.
static func orb_step(orb: Vector3, player: Vector3, radius: float, delta: float) -> Vector3:
	var to := player - orb
	var d := to.length()
	if d > radius or d < 0.01:
		return orb
	var speed := ORB_PULL_SPEED * (1.0 + (1.0 - d / radius))
	return orb + to / d * minf(speed * delta, d)


# ------------------------------------------------------------------ SINGULARITY CORE

const SING_CHANCE := 0.15
const SING_MAX_CHANCE := 0.6
const SING_RADIUS := 5.0
const SING_TIME := 1.2
const SING_POP_RADIUS := 3.5
const SING_POP_DAMAGE := 4
const SING_MAX_ACTIVE := 3


static func singularity_chance(stacks: int) -> float:
	return minf(SING_CHANCE * maxi(stacks, 0), SING_MAX_CHANCE)


# ------------------------------------------------------------------ damage log (OVERCLOCK STIM)

const STIM_WINDOW := 5.0
const LOG_MAX := 32


## Records damage taken: {t, hp, shield}. Entries older than the window are dropped.
static func log_push(log: Array, now: float, hp: float, shield: float, window := STIM_WINDOW) -> void:
	log.append({"t": now, "hp": hp, "shield": shield})
	while log.size() > LOG_MAX or (not log.is_empty() and now - float(log[0]["t"]) > window):
		log.pop_front()


## Total damage taken in the last `window` seconds. {hp, shield}.
static func recent_damage(log: Array, now: float, window := STIM_WINDOW) -> Dictionary:
	var hp := 0.0
	var sh := 0.0
	for e in log:
		if now - float(e["t"]) <= window + 0.0001:
			hp += float(e["hp"])
			sh += float(e["shield"])
	return {"hp": hp, "shield": sh}


# ------------------------------------------------------------------ charms

const ENGINE_TIME := 2.0
const ENGINE_BOOST := 0.4


static func engine_mult(time_left: float) -> float:
	return 1.0 + ENGINE_BOOST if time_left > 0.0 else 1.0


const PARRY_SPEED_MULT := 3.0
const PARRY_BLAST_RADIUS := 2.5
const PARRY_BLAST_DAMAGE := 3
const BARREL_FLOOR := 1.25
const BARREL_WINDOW := 3.0


## OVERHEATED BARREL: the freshness floor while the last weapon swap was within 3 s.
static func barrel_floor(has_charm: bool, since_swap: float) -> float:
	return BARREL_FLOOR if has_charm and since_swap <= BARREL_WINDOW else 0.0


## SLAM BOOTS: what a fall of `fall` metres does. {radius, damage, launch}; nothing under 1.5 m.
static func slam(fall: float) -> Dictionary:
	if fall < 1.5:
		return {"radius": 0.0, "damage": 0, "launch": 0.0}
	return {"radius": clampf(2.5 + fall * 0.5, 0.0, 7.0), "damage": clampi(2 + int(fall / 2.0), 2, 8),
		"launch": clampf(8.0 + fall * 1.5, 0.0, 22.0)}


# ------------------------------------------------------------------ geometry

## Distance from point `p` to the ray segment origin + dir * max_t (dir normalised). INF when behind.
static func ray_point_dist(origin: Vector3, dir: Vector3, p: Vector3, max_t: float) -> float:
	var t := (p - origin).dot(dir)
	if t < 0.0 or t > max_t:
		return INF
	return (origin + dir * t).distance_to(p)


## Index of the nearest position within `max_range` of `from`, or -1.
static func nearest_index(from: Vector3, positions: Array, max_range: float) -> int:
	var best := -1
	var best_d := max_range
	for i in positions.size():
		var d := from.distance_to(positions[i])
		if d <= best_d:
			best_d = d
			best = i
	return best


## STASIS PRISM: 0.2 inside any field {pos, radius}, else 1.0 (flat circle test).
static func field_scale(p: Vector3, fields: Array, slow := 0.2) -> float:
	for f in fields:
		var c: Vector3 = f["pos"]
		if Vector2(p.x - c.x, p.z - c.z).length() <= float(f["radius"]) and absf(p.y - c.y) <= float(f["radius"]) + 1.0:
			return slow
	return 1.0


## Run-wide boss count up to and including floor `floor_index` (bosses on floors 3, 6, ... and the last).
static func boss_number(floor_index: int, run_length: int) -> int:
	var n := 0
	for i in floor_index + 1:
		if i % 3 == 2 or i == run_length - 1:
			n += 1
	return n


## R abilities are only offered from the 2nd boss on.
static func ultimates_open(floor_index: int, run_length: int) -> bool:
	return boss_number(floor_index, run_length) >= 2
