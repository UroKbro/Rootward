extends RefCounted
## Pure enemy-behavior math (no scene tree). Used by scripts/enemy_behaviors.gd,
## scripts/enemies.gd and scripts/projectiles.gd.

const JUMP_CLEAR_Y := 0.8 ## an echo ring cannot hit a player whose feet are above this


## True if an expanding echo ring of `ring_radius` (band = half-thickness) catches the
## player at flat distance `player_dist` with feet height `player_y`. Jumping clears it.
static func ring_hits(player_dist: float, player_y: float, ring_radius: float, band: float) -> bool:
	if player_y > JUMP_CLEAR_Y:
		return false
	return absf(player_dist - ring_radius) <= band


## +1 approach (too far), -1 back off (too close), 0 hold (inside [near, far]).
static func keep_distance(dist: float, near: float, far: float) -> float:
	if dist > far:
		return 1.0
	if dist < near:
		return -1.0
	return 0.0


## Flat velocity that keeps `from` between near and far metres of `target`.
static func keep_distance_velocity(from: Vector3, target: Vector3, near: float, far: float, speed: float) -> Vector3:
	var to := target - from
	to.y = 0.0
	var dist := to.length()
	if dist < 0.0001:
		return Vector3.ZERO
	return to / dist * keep_distance(dist, near, far) * speed


## A flat sideways offset of `dist` metres, perpendicular to the line from -> target.
## side = +1 or -1 picks the side.
static func side_offset(from: Vector3, target: Vector3, side: float, dist: float) -> Vector3:
	var to := target - from
	to.y = 0.0
	if to.length() < 0.0001:
		to = Vector3(0, 0, 1)
	to = to.normalized()
	return Vector3(-to.z, 0.0, to.x) * signf(side if side != 0.0 else 1.0) * dist


## Shortest distance from point p to segment a-b.
static func segment_point_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return a.distance_to(p)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return (a + ab * t).distance_to(p)


## True if a bolt moving a -> b this step passes within `radius` of the player center.
static func bolt_hits(a: Vector3, b: Vector3, player_center: Vector3, radius: float) -> bool:
	return segment_point_dist(a, b, player_center) <= radius


## Indices of points within `radius` (flat XZ distance, inclusive) of center.
static func in_radius(points: Array, center: Vector3, radius: float) -> Array:
	var out := []
	for i in points.size():
		var d: Vector3 = points[i] - center
		if Vector2(d.x, d.z).length() <= radius:
			out.append(i)
	return out


## How many pips the health bar shows (one per hp, capped at 8).
static func pip_count(max_hp: int) -> int:
	return clampi(max_hp, 1, 8)


## Filled pips for hp out of max_hp across n pips (any hp left shows at least one).
static func pip_fill(hp: int, max_hp: int, n: int) -> int:
	if hp <= 0 or max_hp <= 0:
		return 0
	return clampi(ceili(float(hp) / float(max_hp) * n), 1, n)


## Hoarder death: two small glitches, side by side across the facing direction.
## They do not count toward the floor's kill quota.
static func split_children(pos: Vector3, facing: Vector3) -> Array:
	var f := Vector3(facing.x, 0.0, facing.z)
	if f.length() < 0.0001:
		f = Vector3(0, 0, 1)
	f = f.normalized()
	var side := Vector3(-f.z, 0.0, f.x) * 0.5
	var out := []
	for s in [-1.0, 1.0]:
		out.append({"family": "glitch", "hp": 1, "speed": 4.2, "damage": 6, "points": 10,
			"scale": 0.6, "quota": false, "pos": pos + side * s})
	return out


## Spawn offsets for a group (swarm = 3): the leader at 0, the rest on a small circle.
static func group_offsets(count: int, radius: float) -> Array:
	var out := [Vector3.ZERO]
	for i in range(1, count):
		var a := TAU * float(i - 1) / float(maxi(1, count - 1))
		out.append(Vector3(cos(a), 0.0, sin(a)) * radius)
	return out


## Countdown timer: [new_time, fired]. Fires when it crosses zero, reloading with the period.
static func tick(t: float, delta: float, period: float) -> Array:
	t -= delta
	if t <= 0.0:
		return [t + period, true]
	return [t, false]


## `members` = [[quota: bool, group: int], ...] of LIVING mobs (the dying one already removed).
## A grouped mob (group > 0) counts for the quota only when no groupmate is still alive;
## ungrouped mobs count iff `quota`.
static func kill_counts_for_quota(quota: bool, group: int, members: Array) -> bool:
	if not quota:
		return false
	if group <= 0:
		return true
	for m in members:
		if int(m[1]) == group:
			return false
	return true


## Living quota enemies for the spawn cap: non-quota extras are skipped, a group counts once.
static func quota_alive_count(members: Array) -> int:
	var n := 0
	var seen := {}
	for m in members:
		if not bool(m[0]):
			continue
		var g := int(m[1])
		if g > 0:
			if seen.has(g):
				continue
			seen[g] = true
		n += 1
	return n
