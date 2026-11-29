extends CharacterBody3D

const NeonPalette := preload("res://scripts/palette.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const Inputs := preload("res://scripts/input_setup.gd")
const Pace := preload("res://scripts/world/pace.gd")
const Talents := preload("res://scripts/meta/talents.gd")
const IM := preload("res://scripts/world/item_math.gd")
const SkinBody := preload("res://scripts/meta/skin_body.gd")
const ForgeMath := preload("res://scripts/world/forge_math.gd")
## Player: momentum movement, jump, dash, mouse look, and a first/third-person camera (V).
## M1 adds the full move set (slide, double jump, wall-kick, coyote time).

## Pace numbers live in one block: scripts/world/pace.gd (PACE TUNABLES).
const BASE_SPEED := Pace.PLAYER_SPEED
@export var max_speed := BASE_SPEED
@export var accel := Pace.GROUND_ACCEL
@export var air_accel := Pace.AIR_ACCEL
@export var jump_velocity := Pace.JUMP_VELOCITY
@export var gravity := Pace.GRAVITY
@export var dash_speed := Pace.DASH_SPEED
@export var dash_cooldown := Pace.DASH_COOLDOWN ## seconds per charge
@export var mouse_sensitivity := 0.0025
const STICK_LOOK_RATE := 3.4 ## rad/s at full right-stick deflection, before the sensitivity setting
const ASSIST_PERIOD := 0.08 ## aim assist re-checks the crosshair this often (one ray, not per frame)
var _assist_t := 0.0
var _assist_on := false
var _wish_mag := 1.0

@export var third_person_distance := 3.6

var camera: Camera3D
var pivot: Node3D ## pitch lives here; the spring arm hangs off it
var arm: SpringArm3D
var body_visual: Node3D
var third_person := false
var _pitch := 0.0
var _dash_timer := 0.0 ## recharge timer for the next dash charge
var _dash_charges := 1
var _dash_gap := 0.0 ## seconds until the next dash is allowed
var max_dash := 1
var _bob_t := 0.0
var _since_landed := 99.0 ## seconds on the ground since the last landing (bunny-hop window)
var _was_on_floor := true
var _dash_carry := 0.0 ## seconds left of the drag-free window after a dash starts
var input_enabled := true
var _swallow := false ## after a menu closes, jump/dash/shoot/melee/abilities stay dead until released

signal dashed
signal damaged(amount: int)
signal died
signal fired(hit: bool)
signal backed_up ## the BACKUP charm revived the player
signal barrier_raised ## EMERGENCY BARRIER kicked in

const MAX_HEALTH := 100
const MAX_SHIELD := 60
const SHIELD_REGEN_DELAY := 3.0
const SHIELD_REGEN_RATE := 20.0 # per second

## MAX_HEALTH / MAX_SHIELD are the base values; upgrades change max_health / max_shield (apply_loadout).
var max_health := MAX_HEALTH
var max_shield := MAX_SHIELD
var health := float(MAX_HEALTH)
var shield := float(MAX_SHIELD)
var _since_hit := 99.0
var invuln := 0.0
var barrier_used := false ## EMERGENCY BARRIER: once per floor (the player is rebuilt every floor)
var _kicks := 0 ## WALL-KICK jumps used since last touching the ground
var damage_log: Array = [] ## recent hits {t, hp, shield} for OVERCLOCK STIM (last 5 s)
var _clock := 0.0
var _engine_t := 0.0 ## BLOOD ENGINE: seconds of +40% move speed left
var _slamming := false ## SLAM BOOTS dive in progress
var _air_top := 0.0 ## highest point of the current jump (slam fall distance)
const SLAM_SPEED := 26.0
## The weapon system (scripts/weapons.gd), set by game_world. Fires on the trigger, 1-4 / wheel switch.
var weapons: Node
## The ability runtime (scripts/abilities.gd), set by game_world. ability_1 / ability_2 use the two slots.
var abilities: Node


func take_damage(amount: int) -> void:
	if invuln > 0.0 or health <= 0.0:
		return
	_since_hit = 0.0
	invuln = 0.35
	var to_shield := minf(shield, amount)
	var had_shield := shield > 0.0
	shield -= to_shield
	if had_shield and shield <= 0.0:
		Audio.sfx("shield_break")
	else:
		Audio.sfx("player_hurt")
	health -= amount - to_shield
	IM.log_push(damage_log, _clock, float(amount) - to_shield, to_shield)
	if Game.loadout.has_charm("engine"):
		_engine_t = IM.ENGINE_TIME
	damaged.emit(amount)
	# EMERGENCY BARRIER outranks death and BACKUP: a hit that would drop HP under 20% (even to 0) leaves 1 HP.
	var bar := Talents.barrier_after_hit(health, max_health, barrier_used, Game.loadout.fx.get("barrier", false))
	if bar["triggered"]:
		health = bar["health"]
		barrier_used = true
		invuln = Talents.BARRIER_TIME
		barrier_raised.emit()
	if health <= 0.0:
		if Game.loadout.try_backup():
			health = maxf(1.0, round(max_health * 0.3))
			shield = 0.0
			invuln = 1.5
			backed_up.emit()
			return
		health = 0.0
		Audio.sfx("player_die")
		died.emit()


func heal(amount: float) -> void:
	if health > 0.0:
		health = minf(health + amount, float(max_health))


## Seconds since the player node was built (the damage log's clock).
func clock() -> float:
	return _clock


## True during a dash's drag-free window (KINETIC COIL counts it as "in motion").
func is_dashing() -> bool:
	return _dash_carry > 0.0


## PARRY RESONATOR: a parry refills one dash charge.
func refill_dash() -> void:
	_dash_charges = mini(_dash_charges + 1, max_dash)
	if _dash_charges >= max_dash:
		_dash_timer = 0.0


func engine_left() -> float:
	return _engine_t


## PARRY VENT: a parry heals 10. PARRY RESONATOR calls this when it reflects a bolt.
func on_parry() -> void:
	if Game.loadout.fx.get("parry_vent", false):
		heal(Talents.PARRY_VENT_HEAL)


## PARRY VENT: a kill made while airborne heals 10 too.
func on_airborne_kill() -> void:
	on_parry()


func revive() -> void:
	health = max_health
	shield = max_shield
	invuln = 1.5


## Reads the run's loadout: max HP and shield, move speed, dash charges. Raising a max also fills
## the new points (CACHE heals 15); lowering it (GLASS) clamps current values.
func apply_loadout() -> void:
	var lo = Game.loadout
	var old_hp := max_health
	var old_sh := max_shield
	max_health = lo.max_health()
	max_shield = lo.max_shield()
	health = clampf(health + maxf(max_health - old_hp, 0.0), minf(health, 1.0), float(max_health))
	shield = clampf(shield + maxf(max_shield - old_sh, 0.0), 0.0, float(max_shield))
	max_speed = BASE_SPEED * lo.move_speed_mult()
	var new_max: int = lo.dash_charges()
	_dash_charges = clampi(_dash_charges + maxi(new_max - max_dash, 0), 0, new_max)
	max_dash = new_max


func _on_weapon_fired(hit: bool, kick: float) -> void:
	camera.fov -= kick # tiny recoil punch, eased back by the FOV lerp
	fired.emit(hit)


func set_weapons(w: Node) -> void:
	weapons = w
	w.fired.connect(_on_weapon_fired)


## 0.0 right after a dash, 1.0 when the dash is ready again (for the HUD meter).
func dash_ready_ratio() -> float:
	if _dash_charges > 0:
		return 1.0
	return 1.0 - _dash_timer / dash_cooldown


## 0..1 refill of the next dash charge still recharging (1.0 when every charge is ready).
func dash_refill_ratio() -> float:
	if _dash_charges >= max_dash:
		return 1.0
	return clampf(1.0 - _dash_timer / dash_cooldown, 0.0, 1.0)


func dash_charges() -> int:
	return _dash_charges


func _ready() -> void:
	apply_loadout()
	health = float(max_health)
	shield = float(max_shield)
	_dash_charges = max_dash
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	add_child(shape)

	pivot = Node3D.new()
	pivot.position.y = 1.6
	add_child(pivot)
	arm = SpringArm3D.new()
	arm.spring_length = 0.0
	var probe := SphereShape3D.new()
	probe.radius = 0.25
	arm.shape = probe
	arm.add_excluded_object(get_rid())
	pivot.add_child(arm)
	camera = Camera3D.new()
	camera.fov = Graphics.fov
	camera.near = 0.05
	camera.far = 200.0
	arm.add_child(camera)
	camera.make_current()
	_build_body()
	_apply_view(Graphics.third_person)


## Chunky low-poly runner in the selected skin (scripts/meta/skins.gd). Only shown in third person.
func _build_body() -> void:
	body_visual = SkinBody.build(String(Game.cosmetics.get("skin", "default")))
	add_child(body_visual)


## Swaps the body for another skin (the locker and the screenshots use it).
func set_skin(id: String) -> void:
	var vis := body_visual.visible
	body_visual.queue_free()
	body_visual = SkinBody.build(id)
	body_visual.visible = vis
	add_child(body_visual)


func toggle_view() -> void:
	_apply_view(not third_person)
	Graphics.set_third_person(third_person)


func _apply_view(tp: bool) -> void:
	third_person = tp
	body_visual.visible = tp
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(arm, "spring_length", third_person_distance if tp else 0.0, 0.25)
	# Over-the-shoulder offset in third person so the crosshair isn't blocked by the body.
	tw.tween_property(pivot, "position", Vector3(0.95 if tp else 0.0, 1.6 if not tp else 2.0, 0.0), 0.25)


## Called when input comes back (menu / pick closed): held buttons must not fire until released.
func swallow_until_release() -> void:
	_swallow = true


func _gated_held() -> bool:
	for a in ["jump", "dash", "shoot", "melee", "alt_fire", "ability_1", "ability_2", "ability_3"]:
		if Input.is_action_pressed(a):
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(event.relative * mouse_sensitivity * Graphics.sensitivity)
	if event.is_action_pressed("camera_toggle"):
		toggle_view()
	elif weapons != null:
		for i in 4:
			if event.is_action_pressed("weapon_%d" % (i + 1)):
				weapons.select(weapons.ORDER[i])
		if event.is_action_pressed("weapon_prev"):
			weapons.cycle(-1)
		elif event.is_action_pressed("weapon_next"):
			weapons.cycle(1)
	if abilities != null and not _swallow and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if event.is_action_pressed("ability_1"):
			abilities.use(0)
		elif event.is_action_pressed("ability_2"):
			abilities.use(1)
		elif event.is_action_pressed("ability_3"):
			abilities.use(2)


## Turns the view by a yaw/pitch delta in radians (mouse motion, right stick and look keys share it).
func _look(d: Vector2) -> void:
	rotate_y(-d.x)
	_pitch = clampf(_pitch - d.y, -1.4, 1.4)
	pivot.rotation.x = _pitch


func _process(delta: float) -> void:
	if not input_enabled or pivot == null:
		return
	var lv := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if lv == Vector2.ZERO:
		return
	lv *= lv.length() # response curve: fine aim near the center, full speed at the edge
	var slow := 1.0
	if Inputs.last_device == "joypad" and weapons != null:
		_assist_t -= delta
		if _assist_t <= 0.0:
			_assist_t = ASSIST_PERIOD
			_assist_on = weapons.crosshair_on_target()
		slow = Inputs.assist_scale(_assist_on, "joypad")
	_look(lv * STICK_LOOK_RATE * Graphics.sensitivity * slow * delta)


func look_at_point(target: Vector3) -> void:
	var flat := Vector3(target.x, global_position.y, target.z)
	look_at(flat, Vector3.UP)
	var eye := pivot.global_position
	_pitch = atan2(target.y - eye.y, Vector2(target.x - eye.x, target.z - eye.z).length())
	pivot.rotation.x = _pitch


func _physics_process(delta: float) -> void:
	_clock += delta
	# Timers, dash recharge and shield regen only run while the player has control (a pause / pick screen freezes them).
	var ticking := input_enabled
	if ticking:
		_engine_t = maxf(_engine_t - delta, 0.0)
		if abilities != null and abilities.stim_active():
			_dash_charges = max_dash # OVERCLOCK STIM: infinite dash
			_dash_timer = 0.0
		var dt := AM.dash_tick(_dash_charges, max_dash, _dash_timer, dash_cooldown, delta)
		_dash_charges = dt["charges"]
		_dash_timer = dt["timer"]
		invuln = maxf(invuln - delta, 0.0)
		_since_hit += delta
		if _since_hit > SHIELD_REGEN_DELAY:
			shield = minf(max_shield, shield + SHIELD_REGEN_RATE * delta)
	_swallow = Inputs.gate_step(_swallow, _gated_held())
	var acting := input_enabled and not _swallow
	if weapons != null:
		var live := acting and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		weapons.trigger(live and Input.is_action_pressed("shoot"), delta)
		# Right mouse / R3 is resolved here, in one place: the held gun's alt-fire when it has an ALT-FIRE CORE,
		# otherwise melee. F / RB are always melee.
		var alt_down := live and Input.is_action_pressed("alt_fire")
		var alt_route: String = ForgeMath.secondary_route(weapons.has_alt())
		weapons.alt_trigger(alt_down and alt_route == "alt", delta)
		var melee_pressed := Input.is_action_pressed("melee") or (alt_down and alt_route == "melee")
		var melee_just := Input.is_action_just_pressed("melee") or (Input.is_action_just_pressed("alt_fire") and alt_route == "melee")
		var want_melee := live and melee_pressed and not Inputs.melee_blocked
		if live and not is_on_floor() and not _slamming and melee_just \
				and Game.loadout.has_charm("slam"):
			_slamming = true # SLAM BOOTS: melee in the air dives instead of swinging
		if _slamming:
			want_melee = false
		weapons.melee_tick(want_melee, delta)

	var wish := Vector3.ZERO
	if input_enabled:
		var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		wish = (transform.basis * Vector3(iv.x, 0.0, iv.y))
		wish.y = 0.0
		_wish_mag = clampf(iv.length(), 0.0, 1.0)
		wish = wish.normalized()

	_dash_carry = maxf(_dash_carry - delta, 0.0)
	var speed_cap := max_speed * IM.engine_mult(_engine_t)
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var on_floor := is_on_floor()
	_since_landed = Pace.landed_tick(_since_landed, on_floor, _was_on_floor, delta)
	if on_floor and not _was_on_floor:
		Audio.sfx("land")
	_was_on_floor = on_floor
	if on_floor:
		# No speed loss right after landing (bunny-hop window); then friction / overspeed drag.
		hv = Pace.ground_velocity(hv, wish, _wish_mag, speed_cap, _since_landed, delta, accel, _dash_carry)
	else:
		hv = Pace.air_velocity(hv, wish, _wish_mag, speed_cap, delta, air_accel)

	_dash_gap = AM.dash_gap_tick(_dash_gap, delta)
	if acting and Input.is_action_pressed("dash") and _dash_charges > 0 and _dash_gap <= 0.0:
		_dash_gap = AM.DASH_GAP
		var dir := wish if wish != Vector3.ZERO else -transform.basis.z
		hv = dir * dash_speed
		_dash_carry = Pace.DASH_CARRY
		if Game.loadout.fx.get("dash_cancel", false) and weapons != null:
			weapons.dash_cancel()
		var du := AM.dash_use(_dash_charges, _dash_timer, dash_cooldown)
		_dash_charges = du["charges"]
		_dash_timer = du["timer"]
		Audio.sfx("dash")
		dashed.emit()

	# WALL-KICK: jump off a wall in mid-air, up to 3 times until you land.
	if on_floor:
		_kicks = 0
	elif acting and Game.loadout.fx.get("wall_kick", false) and _kicks < Talents.WALL_KICKS \
			and is_on_wall() and Input.is_action_just_pressed("jump"):
		_kicks += 1
		Audio.sfx("jump", 1.2)
		var kv := Talents.wall_kick_velocity(velocity, get_wall_normal(), jump_velocity)
		hv = Vector3(kv.x, 0.0, kv.z)
		velocity.y = kv.y
		_dash_carry = 0.2

	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		if acting and Input.is_action_pressed("jump"):
			velocity.y = jump_velocity
			Audio.sfx("jump")
	elif _slamming:
		velocity.y = -SLAM_SPEED
		velocity.x *= 0.9
		velocity.z *= 0.9
	else:
		velocity.y -= gravity * delta

	if is_on_floor():
		_air_top = global_position.y
	else:
		_air_top = maxf(_air_top, global_position.y)
	move_and_slide()
	if _slamming and is_on_floor():
		_slamming = false
		if weapons != null:
			var fwd := -transform.basis.z
			fwd.y = 0.0
			var launch: float = weapons.slam_impact(_air_top - global_position.y, global_position)
			if launch > 0.0:
				velocity.x = fwd.normalized().x * launch
				velocity.z = fwd.normalized().z * launch
				_dash_carry = 0.5

	# Light head bob and a FOV kick while dashing.
	var speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and speed > 0.5:
		var step_before := floorf(_bob_t / PI)
		_bob_t += delta * speed * 1.4
		if floorf(_bob_t / PI) != step_before:
			Audio.sfx("footstep", randf_range(0.9, 1.1))
	camera.position.y = sin(_bob_t) * 0.04 * clampf(speed / max_speed, 0.0, 1.0) * (0.0 if third_person else 1.0)
	# Simple run lean on the third-person body.
	body_visual.rotation.x = lerpf(body_visual.rotation.x, -clampf(speed / max_speed, 0.0, 1.5) * 0.12, 1.0 - exp(-8.0 * delta))
	var target_fov := Graphics.fov + clampf((speed - max_speed) * 1.2, 0.0, 14.0)
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-10.0 * delta))
