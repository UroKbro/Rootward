extends RefCounted
## Per-family enemy behaviors. Each sets `m.velocity` (flat) and fires the family's action
## on `m.timer`. `sp` is the spawner (scripts/enemies.gd), `m` one of its Mob bodies.
## The spawner moves the body, applies knockback and contact damage afterwards.

const B := preload("res://scripts/world/behavior_math.gd")

const SCRIPTLING_NEAR := 6.0
const SCRIPTLING_FAR := 10.0
const SCRIPTLING_FIRE := 1.6
const SCRIPTLING_RANGE := 20.0
const BOLT_SPEED := 9.0
const GLINT_BLINK := 2.5
const GLINT_STEP := 4.0
const ECHO_HOLD := 5.0
const ECHO_PULSE := 2.4
const SCRIBE_NEAR := 7.0
const SCRIBE_FAR := 9.0
const SCRIBE_RADIUS := 6.0
const SCRIBE_SHIELD := 4.0
const ELITE_LUNGE := 3.0
const ELITE_LUNGE_TIME := 0.35
const ELITE_LUNGE_RANGE := 9.0


static func update(sp, m, delta: float, t: float) -> void:
	var p: Vector3 = sp.player().global_position
	var to: Vector3 = p - m.global_position
	to.y = 0.0
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)
	match m.family:
		"scriptling":
			_scriptling(sp, m, delta, t, p, dir, dist)
		"glint":
			_glint(sp, m, delta, p, dir, dist)
		"echo":
			_echo(sp, m, delta, p, dir, dist)
		"hoarder":
			m.velocity = _chase(m, dir, dist)
		"scribe":
			_scribe(sp, m, delta, p, dir, dist)
		"swarm":
			var side: Vector3 = Vector3(-dir.z, 0, dir.x) * sin(t * 9.0 + m.phase) * 0.35
			m.velocity = (dir + side).normalized() * m.speed * (1.0 if dist > 0.8 else 0.0)
		"elite":
			_elite(m, delta, dir, dist)
		_:
			_glitch(m, t, dir, dist)


static func _chase(m, dir: Vector3, dist: float) -> Vector3:
	return dir * m.speed * (1.0 if dist > 1.0 else 0.0)


## Classic glitch: jittery chase with a sideways wobble.
static func _glitch(m, t: float, dir: Vector3, dist: float) -> void:
	var side: Vector3 = Vector3(-dir.z, 0, dir.x) * sin(t * 5.0 + m.phase) * 0.6
	m.velocity = (dir + side).normalized() * m.speed * (1.0 if dist > 1.0 else 0.0)


## Ranged: holds 6-10 m, strafes, fires a slow bolt every 1.6 s with line of sight.
## Without line of sight it walks in to find the player.
static func _scriptling(sp, m, delta: float, t: float, p: Vector3, dir: Vector3, dist: float) -> void:
	if not m.los:
		m.velocity = _chase(m, dir, dist)
	else:
		var v := B.keep_distance_velocity(m.global_position, p, SCRIPTLING_NEAR, SCRIPTLING_FAR, m.speed)
		var strafe: Vector3 = Vector3(-dir.z, 0, dir.x) * sin(t * 1.3 + m.phase) * m.speed * 0.45
		m.velocity = v + strafe
	var r := B.tick(m.timer, delta, SCRIPTLING_FIRE)
	m.timer = r[0]
	if r[1]:
		if m.los and dist <= SCRIPTLING_RANGE:
			sp.fire_bolt(m, sp.player_center(), BOLT_SPEED)
		else:
			m.timer = 0.3 # retry soon once the player is visible


## Chases, and every 2.5 s blinks 4 m sideways (if the spot is open and reachable).
static func _glint(sp, m, delta: float, p: Vector3, dir: Vector3, dist: float) -> void:
	m.velocity = _chase(m, dir, dist)
	var r := B.tick(m.timer, delta, GLINT_BLINK)
	m.timer = r[0]
	if not r[1]:
		return
	for s in [m.side, -m.side]:
		var target: Vector3 = m.global_position + B.side_offset(m.global_position, p, s, GLINT_STEP)
		var up := Vector3(0, m.base_y, 0)
		if sp.is_open_pos(target) and sp.has_los(m.global_position + up, target + up):
			sp.puff(m.center(), m.color)
			m.global_position = target
			sp.puff(m.center(), m.color)
			m.side = -s # zig-zag
			return


## Walks in to 5 m, then pulses a floor ring every 2.4 s while it can see the player.
static func _echo(sp, m, delta: float, p: Vector3, dir: Vector3, dist: float) -> void:
	m.velocity = B.keep_distance_velocity(m.global_position, p, 0.0, ECHO_HOLD, m.speed) if m.los \
		else _chase(m, dir, dist)
	var r := B.tick(m.timer, delta, ECHO_PULSE)
	m.timer = r[0]
	if r[1]:
		if m.los and dist <= ECHO_HOLD + 1.5:
			sp.emit_ring(m)
		else:
			m.timer = 0.4


## Keeps 8 m away and every 4 s shields allies within 6 m (absorbs one hit).
static func _scribe(sp, m, delta: float, p: Vector3, dir: Vector3, dist: float) -> void:
	m.velocity = B.keep_distance_velocity(m.global_position, p, SCRIBE_NEAR, SCRIBE_FAR, m.speed) if m.los \
		else _chase(m, dir, dist) * 0.6
	var r := B.tick(m.timer, delta, SCRIBE_SHIELD)
	m.timer = r[0]
	if r[1]:
		shield_allies(sp, m)


## Shields every non-scribe ally within 6 m of the scribe. Returns how many got a new shield.
static func shield_allies(sp, m) -> int:
	var others := []
	var pts := []
	for e in sp.enemies:
		if e != m and e.family != "scribe" and not e.shielded:
			others.append(e)
			pts.append(e.global_position)
	var n := 0
	for i in B.in_radius(pts, m.global_position, SCRIBE_RADIUS):
		sp.set_shield(others[i], true)
		n += 1
	if n > 0:
		sp.puff(m.center(), m.color)
	return n


## Strong chaser: every 3 s, when close, lunges at 3.5x speed for 0.35 s.
static func _elite(m, delta: float, dir: Vector3, dist: float) -> void:
	if m.lunge > 0.0:
		m.lunge -= delta
		m.velocity = m.lunge_dir * m.speed * 3.5
		return
	m.velocity = _chase(m, dir, dist)
	var r := B.tick(m.timer, delta, ELITE_LUNGE)
	m.timer = r[0]
	if r[1]:
		if dist <= ELITE_LUNGE_RANGE and m.los:
			m.lunge = ELITE_LUNGE_TIME
			m.lunge_dir = dir
			m.flash = 0.12 # tell before it hits
		else:
			m.timer = 0.3
