extends RefCounted
## Pure weapon helpers (no scene tree): pellet spread, beam chain selection, charge curve, ammo
## accounting. Stats live in scripts/weapons.gd; tests in tests/test_weapons.gd.

const SCATTER_PELLETS := 7
const SCATTER_CONE_DEG := 10.0 ## full cone angle
const PIPE_CHAIN_MAX := 3
const PIPE_LINK_RANGE := 6.0
const CHARGE_MAX_T := 1.2
const CHARGE_MIN_T := 0.15 ## releasing earlier than this fizzles
const COMPRESS_MIN_DMG := 1
const COMPRESS_MAX_DMG := 6


## Pellet directions inside a cone of full angle `cone_deg` around `forward`:
## one centered pellet, the rest on a staggered ring (deterministic, so tests and replays agree).
static func pellet_dirs(forward: Vector3, count: int, cone_deg: float, phase := 0.0) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var f := forward.normalized()
	var up := Vector3.UP if absf(f.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var right := f.cross(up).normalized()
	var true_up := right.cross(f).normalized()
	var half := deg_to_rad(cone_deg) * 0.5
	for i in count:
		if i == 0:
			out.append(f)
			continue
		var k := i - 1
		var n := maxi(count - 1, 1)
		var a := phase + TAU * k / n
		var r := half * (1.0 if k % 2 == 0 else 0.55)
		var off := (right * cos(a) + true_up * sin(a)) * tan(r)
		out.append((f + off).normalized())
	return out


## Indices into `positions` for the beam chain: starts at `first`, then repeatedly hops to the
## nearest unused target within `link_range` of the previous one, up to `max_count` in all.
static func chain_targets(first: int, positions: Array, max_count := PIPE_CHAIN_MAX, link_range := PIPE_LINK_RANGE) -> Array[int]:
	var out: Array[int] = []
	if first < 0 or first >= positions.size():
		return out
	out.append(first)
	while out.size() < max_count:
		var last: Vector3 = positions[out[out.size() - 1]]
		var best := -1
		var best_d := link_range
		for i in positions.size():
			if out.has(i):
				continue
			var d := last.distance_to(positions[i])
			if d <= best_d:
				best_d = d
				best = i
		if best < 0:
			break
		out.append(best)
	return out


static func charge_ratio(t: float) -> float:
	return clampf(t / CHARGE_MAX_T, 0.0, 1.0)


## Orb explosion damage: 1 at a quick tap, 6 at a full 1.2 s charge.
static func charge_damage(t: float) -> int:
	return int(round(lerpf(COMPRESS_MIN_DMG, COMPRESS_MAX_DMG, charge_ratio(t))))


static func charge_ready(t: float) -> bool:
	return t >= CHARGE_MIN_T


## Spend whole units of ammo. Returns {"ok": bool, "ammo": remaining}; a failed spend changes nothing.
static func spend(ammo: float, cost: float) -> Dictionary:
	if ammo + 0.0001 < cost:
		return {"ok": false, "ammo": ammo}
	return {"ok": true, "ammo": maxf(ammo - cost, 0.0)}


static func add_ammo(ammo: float, amount: float, cap: float) -> float:
	return minf(ammo + amount, cap)


## Continuous drain: how much energy is left after `delta` seconds at `rate` per second (never below 0).
static func drain(energy: float, rate: float, delta: float) -> float:
	return maxf(energy - rate * delta, 0.0)
