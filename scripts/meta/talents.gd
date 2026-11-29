extends RefCounted
## Talent tree data and rules (pure, no scene tree): 9 nodes in 3 branches, 1-3 ranks each, paid in bits.
## Every talent has one plain line. effects(ranks) turns bought ranks into the numbers the game reads
## (Loadout.apply_talents at run start). Loaded with const Talents := preload("res://scripts/meta/talents.gd")

const BRANCHES := [
	{"id": "mobility", "name": "MOBILITY", "color": Color("#19d3ff")},
	{"id": "style", "name": "STYLE + ECONOMY", "color": Color("#ffd23f")},
	{"id": "survival", "name": "SURVIVAL", "color": Color("#2ef2a8")},
]

## cost: bits for rank 1, 2, 3 (its length is the rank cap).
const TALENTS := [
	{"id": "wall_kick", "branch": "mobility", "name": "WALL-KICK", "line": "JUMP OFF WALLS, 3 TIMES IN THE AIR", "cost": [60]},
	{"id": "dash_cancel", "branch": "mobility", "name": "DASH-CANCEL", "line": "DASH CUTS MELEE AND CHARGE LOCK", "cost": [60]},
	{"id": "speed", "branch": "mobility", "name": "SPEED", "line": "+4% MOVE SPEED PER RANK", "cost": [20, 40, 60]},
	{"id": "dividend", "branch": "style", "name": "STYLE DIVIDEND", "line": "GOLD SCRAP +25/50/100% AT S/SS/SSS", "cost": [80]},
	{"id": "recycler", "branch": "style", "name": "RECYCLER", "line": "+1 CARD REROLL PER RUN", "cost": [50]},
	{"id": "bits_up", "branch": "style", "name": "BITS", "line": "+10% BITS PER RANK", "cost": [30, 60, 90]},
	{"id": "barrier", "branch": "survival", "name": "EMERGENCY BARRIER", "line": "UNDER 20% HP: 3 S SAFE, ONCE A FLOOR", "cost": [80]},
	{"id": "parry_vent", "branch": "survival", "name": "PARRY VENT", "line": "PARRY OR MID-AIR KILL HEALS 10", "cost": [60]},
	{"id": "max_hp", "branch": "survival", "name": "MAX HP", "line": "+5 MAX HP PER RANK", "cost": [20, 40, 60]},
]

const WALL_KICKS := 3 ## wall jumps per time in the air
const WALL_PUSH := 7.0 ## m/s pushed away from the wall
const BARRIER_HP := 0.2 ## triggers below this share of max HP
const BARRIER_TIME := 3.0 ## seconds invulnerable
const PARRY_VENT_HEAL := 10
const SPEED_PER_RANK := 0.04
const HP_PER_RANK := 5
const BITS_PER_RANK := 0.10
## Style rank id -> extra Gold Scrap share (STYLE DIVIDEND). Ranks below S give nothing.
const DIVIDEND := {"S": 0.25, "SS": 0.5, "SSS": 1.0, "R": 1.0}


static func get_talent(id: String) -> Dictionary:
	for t in TALENTS:
		if t["id"] == id:
			return t
	return {}


static func max_rank(id: String) -> int:
	var t := get_talent(id)
	return (t["cost"] as Array).size() if not t.is_empty() else 0


## Bits for the next rank, or -1 when maxed or unknown.
static func next_cost(id: String, rank: int) -> int:
	var t := get_talent(id)
	if t.is_empty() or rank >= (t["cost"] as Array).size():
		return -1
	return int(t["cost"][rank])


static func in_branch(branch_id: String) -> Array:
	var out: Array = []
	for t in TALENTS:
		if t["branch"] == branch_id:
			out.append(t)
	return out


## ranks: id -> bought rank. Returns the numbers the game reads at run start.
static func effects(ranks: Dictionary) -> Dictionary:
	return {
		"hp": HP_PER_RANK * int(ranks.get("max_hp", 0)),
		"speed": 1.0 + SPEED_PER_RANK * int(ranks.get("speed", 0)),
		"bits_mult": 1.0 + BITS_PER_RANK * int(ranks.get("bits_up", 0)),
		"wall_kick": int(ranks.get("wall_kick", 0)) > 0,
		"dash_cancel": int(ranks.get("dash_cancel", 0)) > 0,
		"dividend": int(ranks.get("dividend", 0)) > 0,
		"recycler": int(ranks.get("recycler", 0)) > 0,
		"barrier": int(ranks.get("barrier", 0)) > 0,
		"parry_vent": int(ranks.get("parry_vent", 0)) > 0,
	}


## Bits a run earns: score / 100 (rounded down), times the BITS talent.
static func bits_for(score: int, bits_mult := 1.0) -> int:
	return int(floor(float(maxi(score, 0)) / 100.0 * bits_mult + 0.0001))


## Gold Scrap multiplier for a style rank id ("D".."R") with STYLE DIVIDEND active or not.
static func dividend_mult(fx: Dictionary, rank_id: String) -> float:
	if not fx.get("dividend", false):
		return 1.0
	return 1.0 + float(DIVIDEND.get(rank_id, 0.0))


static func barrier_ready(health: float, max_health: float, used: bool, enabled: bool) -> bool:
	return enabled and not used and health < max_health * BARRIER_HP


## EMERGENCY BARRIER applied to the health left after a hit (may be <= 0): {"triggered", "health"}.
## A hit from above the threshold to dead leaves 1 HP and raises the barrier.
static func barrier_after_hit(health_after: float, max_health: float, used: bool, enabled: bool) -> Dictionary:
	if barrier_ready(health_after, max_health, used, enabled):
		return {"triggered": true, "health": maxf(health_after, 1.0)}
	return {"triggered": false, "health": health_after}


## Velocity after a wall-kick: pushed off the wall (keeps sliding speed along it) and up at jump speed.
static func wall_kick_velocity(vel: Vector3, wall_normal: Vector3, jump_v: float) -> Vector3:
	var n := Vector3(wall_normal.x, 0.0, wall_normal.z)
	if n.length() < 0.001:
		return Vector3(vel.x, jump_v, vel.z)
	n = n.normalized()
	var flat := Vector3(vel.x, 0.0, vel.z)
	var along := flat - n * flat.dot(n)
	var out := along + n * WALL_PUSH
	return Vector3(out.x, jump_v, out.z)
