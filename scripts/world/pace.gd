extends RefCounted
## Game pace: every movement and aggro tunable in one block, plus the pure ground/air movement
## rules (bunny-hop included) that scripts/player.gd runs each physics frame. Pure, no scene tree.

# ================================================================ PACE TUNABLES (Task 13b)
# Player (was -> now)
const PLAYER_SPEED := 10.35 ## m/s top run speed (9.0 -> 10.35, +15%); loadout multipliers apply on top
const GROUND_ACCEL := 80.0 ## m/s^2 (70 -> 80): reaches the faster top speed as quickly as before
const AIR_ACCEL := 40.0 ## m/s^2 air control (25 -> 40)
const FRICTION := 10.0 ## x max speed per second when not pushing forward (unchanged)
const OVERSPEED_DRAG := 8.0 ## m/s^2: ground speed above top speed eases back at this rate (was 20 in the first 13b pass)
const DASH_CARRY := 0.35 ## s after a dash starts with no overspeed drag at all (the dash keeps its momentum)
const BHOP_WINDOW := 0.1 ## s after landing with no ground speed loss: jump inside it to keep the speed (new)
const JUMP_VELOCITY := 6.5 ## m/s (unchanged)
const GRAVITY := 20.0 ## m/s^2 (unchanged)
const DASH_SPEED := 24.0 ## m/s (22 -> 24, keeps the dash ahead of the faster run)
const DASH_COOLDOWN := 1.5 ## s per charge (unchanged; the 0.18 s gap lives in ability_math DASH_GAP)
# Enemies
const ENEMY_FIRST_ACTION := Vector2(0.25, 0.7) ## s before a new mob's first shot/blink/pulse (0.6-1.6 -> 0.25-0.7)
const ENEMY_LOS_EVERY := 0.12 ## s between line-of-sight checks: they notice you sooner (0.2 -> 0.12)
const ENEMY_SPAWN_EVERY := 2.4 ## s between staggered roster spawns (3.0 -> 2.4)
const ENEMY_FIRST_SPAWN := 0.5 ## s until the first staggered spawn after the opening wave (1.0 -> 0.5)
# ================================================================


## Flat ground velocity for one frame. Inside the bunny-hop window (since_landed < BHOP_WINDOW)
## nothing is lost, so a jump there carries the full landing speed into the next hop. Outside it,
## friction stops you when you let go or push backwards, and speed above max bleeds off (unless
## dash_carry > 0: the seconds left of a dash's drag-free window).
static func ground_velocity(hv: Vector3, wish: Vector3, wish_mag: float, max_speed: float,
		since_landed: float, delta: float, accel := GROUND_ACCEL, dash_carry := 0.0) -> Vector3:
	if since_landed >= BHOP_WINDOW:
		if wish == Vector3.ZERO or hv.dot(wish) < 0.0:
			hv = hv.move_toward(Vector3.ZERO, FRICTION * max_speed * delta)
		var sp := hv.length()
		if sp > max_speed and dash_carry <= 0.0:
			hv = hv * (maxf(max_speed, sp - OVERSPEED_DRAG * delta) / sp)
	return accelerate(hv, wish, wish_mag, max_speed, accel, delta)


static func air_velocity(hv: Vector3, wish: Vector3, wish_mag: float, max_speed: float, delta: float,
		accel := AIR_ACCEL) -> Vector3:
	return accelerate(hv, wish, wish_mag, max_speed, accel, delta)


## Adds speed along wish up to max_speed * wish_mag; never removes speed (dashes keep momentum).
static func accelerate(hv: Vector3, wish: Vector3, wish_mag: float, max_speed: float, a: float, delta: float) -> Vector3:
	if wish == Vector3.ZERO:
		return hv
	var along := hv.dot(wish)
	var add := clampf(max_speed * wish_mag - along, 0.0, a * delta)
	return hv + wish * add


## Seconds on the ground since the last landing: 0 on the landing frame, counting up after.
static func landed_tick(since_landed: float, on_floor: bool, was_on_floor: bool, delta: float) -> float:
	if not on_floor:
		return 0.0
	if not was_on_floor:
		return 0.0
	return since_landed + delta

