extends RefCounted
## Pure boss math (no scene tree): phases, attack pattern selection, bolt directions,
## charge paths and the boss hitscan volume. Angles are in the XZ plane (Vector2(x, z)).

## Phase starts as a fraction of max HP: phase 0 at 100%, phase 1 at 66%, phase 2 at 33%.
const PHASE_THRESHOLDS := [1.0, 0.66, 0.33]
const PATTERN_ORDER := ["radial", "spiral", "charge", "summon"]
## boss_for_dir HP is divided by this. PING does 1 dmg per 0.22 s (~4.5 dps), so a 400-560 raw HP
## boss is 133-187 HP: about 29-41 s of steady PING hits (final boss doubles that).
const BOSS_HP_SCALE := 3.0
const MIN_HP := 120
const SPIRAL_STEP := 0.32 ## radians per spiral volley in phase 0
const BASE_COOLDOWN := 2.2 ## seconds between attacks in phase 0


static func phase_for(hp_frac: float) -> int:
	var phase := 0
	for i in range(1, PHASE_THRESHOLDS.size()):
		if hp_frac <= PHASE_THRESHOLDS[i] + 0.00001:
			phase = i
	return phase


## Each phase is faster: animation, bolt speed and attack rate scale with this.
static func phase_speed(phase: int) -> float:
	return [1.0, 1.35, 1.7][clampi(phase, 0, 2)]


static func attack_cooldown(phase: int) -> float:
	return BASE_COOLDOWN / phase_speed(phase)


## The primary pattern plus one more per phase (next ones in PATTERN_ORDER after the primary).
static func patterns_for_phase(primary: String, phase: int) -> Array:
	var start := PATTERN_ORDER.find(primary)
	if start < 0:
		start = 0
	var out := []
	for i in clampi(phase, 0, 2) + 1:
		out.append(PATTERN_ORDER[(start + i) % PATTERN_ORDER.size()])
	return out


static func radial_count(phase: int) -> int:
	return 12 + 4 * clampi(phase, 0, 2)


## n unit directions evenly spaced around the circle, the first at `offset` radians.
static func radial_dirs(n: int, offset: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in n:
		out.append(Vector2.from_angle(offset + TAU * i / n))
	return out


static func spiral_arms(phase: int) -> int:
	return 2 + clampi(phase, 0, 2)


static func spiral_next(angle: float, phase: int) -> float:
	return fmod(angle + SPIRAL_STEP * phase_speed(phase), TAU)


static func spiral_dirs(angle: float, arms: int) -> Array[Vector2]:
	return radial_dirs(arms, angle)


## Dash from `start` toward `target`, continued until it meets the arena (shrunk by `margin`).
## Returns {end: Vector2, dir: Vector2, length: float}. Zero length if target == start.
static func charge_path(start: Vector2, target: Vector2, arena: Rect2, margin: float) -> Dictionary:
	var d := target - start
	if d.length() < 0.0001:
		return {"end": start, "dir": Vector2.ZERO, "length": 0.0}
	d = d.normalized()
	var r := arena.grow(-margin)
	var t := INF
	if d.x > 0.0001:
		t = minf(t, (r.end.x - start.x) / d.x)
	elif d.x < -0.0001:
		t = minf(t, (r.position.x - start.x) / d.x)
	if d.y > 0.0001:
		t = minf(t, (r.end.y - start.y) / d.y)
	elif d.y < -0.0001:
		t = minf(t, (r.position.y - start.y) / d.y)
	t = maxf(t, 0.0)
	return {"end": start + d * t, "dir": d, "length": t}


## Evenly spaced points from a to b (both included), about `spacing` apart: the warning line.
static func telegraph_points(a: Vector2, b: Vector2, spacing: float) -> Array[Vector2]:
	var n := maxi(1, int(ceil(a.distance_to(b) / spacing - 0.0001)))
	var out: Array[Vector2] = []
	for i in n + 1:
		out.append(a.lerp(b, float(i) / n))
	return out


static func effective_hp(raw_hp: int) -> int:
	return maxi(MIN_HP, int(round(raw_hp / BOSS_HP_SCALE)))


## Distance along a ray to a vertical cylinder (axis through `center`, y in [y0, y1]), or -1.
static func ray_cylinder(origin: Vector3, dir: Vector3, center: Vector3, radius: float, y0: float, y1: float) -> float:
	var o := Vector2(origin.x - center.x, origin.z - center.z)
	var d := Vector2(dir.x, dir.z)
	var a := d.dot(d)
	if a < 0.000001:
		return -1.0
	var b := 2.0 * o.dot(d)
	var c := o.dot(o) - radius * radius
	var disc := b * b - 4.0 * a * c
	if disc < 0.0:
		return -1.0
	var s := sqrt(disc)
	for t in [(-b - s) / (2.0 * a), (-b + s) / (2.0 * a)]:
		if t < 0.0:
			continue
		var y: float = origin.y + dir.y * t
		if y >= y0 and y <= y1:
			return t
	return -1.0
