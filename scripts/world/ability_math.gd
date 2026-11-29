extends RefCounted
## Pure helpers for melee, abilities and dash charges (no scene tree). Scene code is in
## scripts/weapons.gd (melee), scripts/abilities.gd, scripts/player.gd. Tests: tests/test_upgrades.gd.

const MELEE_KILL_BONUS := 1.5 ## melee kills score +50%
const REWIND_WINDOW := 3.0
const REWIND_STEP := 0.1


# ------------------------------------------------------------------ cooldowns

static func cooldown_tick(remaining: float, delta: float) -> float:
	return maxf(remaining - delta, 0.0)


static func is_ready(remaining: float) -> bool:
	return remaining <= 0.0


## 1.0 right after use, 0.0 when ready (the HUD cooldown wipe).
static func cooldown_ratio(remaining: float, total: float) -> float:
	if total <= 0.0:
		return 0.0
	return clampf(remaining / total, 0.0, 1.0)


## {"used": bool, "remaining": float}: a ready ability starts its cooldown, a cooling one changes nothing.
static func try_use(remaining: float, total: float) -> Dictionary:
	if not is_ready(remaining):
		return {"used": false, "remaining": remaining}
	return {"used": true, "remaining": total}


# ------------------------------------------------------------------ dash charges

## Recharges one charge at a time. Returns {"charges": int, "timer": float}.
static func dash_tick(charges: int, max_charges: int, timer: float, cooldown: float, delta: float) -> Dictionary:
	if charges >= max_charges:
		return {"charges": max_charges, "timer": 0.0}
	timer -= delta
	if timer <= 0.0:
		charges += 1
		timer = cooldown if charges < max_charges else 0.0
	return {"charges": charges, "timer": maxf(timer, 0.0)}


const DASH_GAP := 0.25 ## min seconds between two dashes (a Shift tap spans several frames)


## Counts the between-dash gap down to zero.
static func dash_gap_tick(gap: float, delta: float) -> float:
	return maxf(gap - delta, 0.0)


## Spends a charge. The recharge timer starts only if it was not already running.
static func dash_use(charges: int, timer: float, cooldown: float) -> Dictionary:
	if charges <= 0:
		return {"ok": false, "charges": charges, "timer": timer}
	return {"ok": true, "charges": charges - 1, "timer": cooldown if timer <= 0.0 else timer}


# ------------------------------------------------------------------ UNDO ring buffer

## Appends a sample {t, pos, hp} when `step` seconds passed since the last one; drops samples older than `window`.
static func rewind_push(buf: Array, now: float, pos: Vector3, hp: float, step := REWIND_STEP, window := REWIND_WINDOW + 0.3) -> void:
	if buf.is_empty() or now - float(buf[buf.size() - 1]["t"]) >= step:
		buf.append({"t": now, "pos": pos, "hp": hp})
	while buf.size() > 1 and now - float(buf[0]["t"]) > window:
		buf.pop_front()


## The sample to rewind to: the oldest one within `window` seconds. {} when the buffer is empty.
static func rewind_target(buf: Array, now: float, window := REWIND_WINDOW) -> Dictionary:
	for s in buf:
		if now - float(s["t"]) <= window + 0.0001:
			return s
	return {}


# ------------------------------------------------------------------ melee

## Flat (XZ) arc test: is `target` (a circle of `radius`) inside the swing sector in front of `origin`?
static func arc_hit(origin: Vector3, forward: Vector3, target: Vector3, reach: float, arc_deg: float, radius := 0.0) -> bool:
	var to := Vector2(target.x - origin.x, target.z - origin.z)
	var f := Vector2(forward.x, forward.z)
	if f.length() < 0.0001:
		return false
	var d := to.length()
	if d > reach + radius:
		return false
	if d <= radius:
		return true # standing on top of it
	var ang := absf(rad_to_deg(f.angle_to(to)))
	var slack := rad_to_deg(asin(clampf(radius / d, 0.0, 1.0)))
	return ang <= arc_deg * 0.5 + slack


static func melee_points(base: int) -> int:
	return int(round(base * MELEE_KILL_BONUS))


## Damage multiplier with a fractional carry, so x1.5 on 1-damage ticks averages 1.5.
## Returns {"damage": int, "carry": float}.
static func scale_damage(amount: int, mult: float, carry: float) -> Dictionary:
	if amount <= 0:
		return {"damage": 0, "carry": carry}
	var total := amount * mult + carry
	var dmg := int(floor(total + 0.0001))
	return {"damage": maxi(dmg, 1), "carry": maxf(total - dmg, 0.0)}


## Smear arc: `count` dots trailing the swing head. Each {"angle": deg offset from straight ahead,
## "w": 0..1 strength (1 at the head)}. Dots that would sit before the swing's start are dropped.
static func smear_dots(progress: float, arc_deg: float, count := 14, trail := 0.55) -> Array:
	var out: Array = []
	var head := -arc_deg * 0.5 + arc_deg * clampf(progress, 0.0, 1.0)
	for i in count:
		var f := float(i) / maxf(count - 1, 1)
		var a := head - arc_deg * trail * f
		if a < -arc_deg * 0.5 - 0.001:
			continue
		out.append({"angle": a, "w": 1.0 - f})
	return out


# ------------------------------------------------------------------ misc ability geometry

## True if any trail point is within `radius` of `p` (flat distance, with a height tolerance).
static func trail_hit(points: Array, p: Vector3, radius: float) -> bool:
	for q in points:
		var v: Vector3 = q
		if Vector2(v.x - p.x, v.z - p.z).length() <= radius and absf(v.y - p.y) < 2.0:
			return true
	return false


## SYMLINK landing point: stop `stop_short` before the wall hit at `wall_dist`. Needs a real wall in reach.
static func symlink_point(origin: Vector3, dir: Vector3, wall_dist: float, max_reach: float, stop_short := 0.9) -> Variant:
	if wall_dist >= max_reach - 0.01 or wall_dist <= stop_short + 0.5:
		return null
	return origin + dir.normalized() * (wall_dist - stop_short)


# ------------------------------------------------------------------ SYMLINK / PHASE BLINK / RAIL-STRIKE

## SYMLINK pulls an enemy to you when it is light; heavy ones (big or tanky) pull you to them.
static func symlink_is_light(hp: int, scale_f: float) -> bool:
	return hp <= 10 and scale_f < 1.3


const BLINK_DIST := 7.0
const BLINK_MARGIN := 0.8


## How far PHASE BLINK goes: up to 7 m, stopping `BLINK_MARGIN` short of a wall at `wall_dist`.
static func blink_distance(wall_dist: float, max_dist := BLINK_DIST) -> float:
	return clampf(minf(wall_dist - BLINK_MARGIN, max_dist), 0.0, max_dist)


const RAIL_DELAY := 0.8
const RAIL_RADIUS := 2.5
const RAIL_DAMAGE := 15
const RAIL_BOSS_DAMAGE := 25
const RAIL_TILE_TIME := 3.0
const RAIL_TILE_TICK := 0.5
const RAIL_MAX_REACH := 40.0


## Flat circle test for the rail pillar and its shock tiles (radius includes the target's own radius).
static func in_pillar(center: Vector3, p: Vector3, radius := RAIL_RADIUS, target_radius := 0.0) -> bool:
	return Vector2(p.x - center.x, p.z - center.z).length() <= radius + target_radius


## Where the camera ray meets the floor (y = 0) within `reach`; null when aiming at the sky.
static func floor_point(origin: Vector3, dir: Vector3, reach := RAIL_MAX_REACH) -> Variant:
	if dir.y >= -0.02:
		return null
	var t := -origin.y / dir.y
	if t <= 0.0 or t > reach:
		return null
	var p := origin + dir * t
	p.y = 0.0
	return p


const STIM_TIME := 6.0
const STIM_FIRE := 1.5
