extends CharacterBody3D

const NeonPalette := preload("res://scripts/palette.gd")
const AM := preload("res://scripts/world/ability_math.gd")
const Inputs := preload("res://scripts/input_setup.gd")
## Player: momentum movement, jump, dash, mouse look, and a first/third-person camera (V).
## M1 adds the full move set (slide, double jump, wall-kick, coyote time).

const BASE_SPEED := 9.0
@export var max_speed := BASE_SPEED
@export var accel := 70.0
@export var air_accel := 25.0
@export var friction := 10.0
@export var jump_velocity := 6.5
@export var gravity := 20.0
@export var dash_speed := 22.0
@export var dash_cooldown := 1.5 ## seconds; longer per your review, upgrades can shorten it later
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
var input_enabled := true
var _swallow := false ## after a menu closes, jump/dash/shoot/melee/abilities stay dead until released

signal dashed
signal damaged(amount: int)
signal died
signal fired(hit: bool)
signal backed_up ## the BACKUP charm revived the player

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
	shield -= to_shield
	health -= amount - to_shield
	damaged.emit(amount)
	if health <= 0.0:
		if Game.loadout.try_backup():
			health = maxf(1.0, round(max_health * 0.3))
			shield = 0.0
			invuln = 1.5
			backed_up.emit()
			return
		health = 0.0
		died.emit()


func heal(amount: float) -> void:
	if health > 0.0:
		health = minf(health + amount, float(max_health))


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
	camera.fov = 90.0
	camera.near = 0.05
	camera.far = 200.0
	arm.add_child(camera)
	camera.make_current()
	_build_body()
	_apply_view(false)


## Chunky low-poly runner in the Neon Arcade palette. Only shown in third person.
func _build_body() -> void:
	body_visual = Node3D.new()
	add_child(body_visual)
	var parts := [
		# mesh, size/radius, position, color
		["capsule", Vector2(0.38, 1.3), Vector3(0, 0.75, 0), NeonPalette.VIOLET],
		["box", Vector3(0.62, 0.42, 0.5), Vector3(0, 1.55, 0), NeonPalette.CYAN],
		["box", Vector3(0.5, 0.14, 0.12), Vector3(0, 1.58, -0.26), NeonPalette.YELLOW],
		["box", Vector3(0.36, 0.5, 0.18), Vector3(0, 1.05, 0.32), NeonPalette.HOT_PINK],
	]
	for part in parts:
		var mi := MeshInstance3D.new()
		if part[0] == "capsule":
			var cm := CapsuleMesh.new()
			cm.radius = part[1].x
			cm.height = part[1].y
			cm.radial_segments = 6
			cm.rings = 2
			mi.mesh = cm
		else:
			var bm := BoxMesh.new()
			bm.size = part[1]
			mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = part[3]
		mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		mat.roughness = 1.0
		mi.material_override = mat
		mi.position = part[2]
		body_visual.add_child(mi)


func toggle_view() -> void:
	_apply_view(not third_person)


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
	for a in ["jump", "dash", "shoot", "melee", "ability_1", "ability_2"]:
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
		weapons.melee_tick(live and Input.is_action_pressed("melee") and not Inputs.melee_blocked, delta)

	var wish := Vector3.ZERO
	if input_enabled:
		var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		wish = (transform.basis * Vector3(iv.x, 0.0, iv.y))
		wish.y = 0.0
		_wish_mag = clampf(iv.length(), 0.0, 1.0)
		wish = wish.normalized()

	var hv := Vector3(velocity.x, 0.0, velocity.z)
	if is_on_floor():
		# Friction only when not pushing in the move direction, so stops feel crisp.
		if wish == Vector3.ZERO or hv.dot(wish) < 0.0:
			hv = hv.move_toward(Vector3.ZERO, friction * max_speed * delta)
		hv = _accelerate(hv, wish, accel, delta)
	else:
		hv = _accelerate(hv, wish, air_accel, delta)

	_dash_gap = AM.dash_gap_tick(_dash_gap, delta)
	if acting and Input.is_action_pressed("dash") and _dash_charges > 0 and _dash_gap <= 0.0:
		_dash_gap = AM.DASH_GAP
		var dir := wish if wish != Vector3.ZERO else -transform.basis.z
		hv = dir * dash_speed
		var du := AM.dash_use(_dash_charges, _dash_timer, dash_cooldown)
		_dash_charges = du["charges"]
		_dash_timer = du["timer"]
		dashed.emit()

	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		if acting and Input.is_action_pressed("jump"):
			velocity.y = jump_velocity
	else:
		velocity.y -= gravity * delta

	move_and_slide()

	# Light head bob and a FOV kick while dashing.
	var speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and speed > 0.5:
		_bob_t += delta * speed * 1.4
	camera.position.y = sin(_bob_t) * 0.04 * clampf(speed / max_speed, 0.0, 1.0) * (0.0 if third_person else 1.0)
	# Simple run lean on the third-person body.
	body_visual.rotation.x = lerpf(body_visual.rotation.x, -clampf(speed / max_speed, 0.0, 1.5) * 0.12, 1.0 - exp(-8.0 * delta))
	var target_fov := 90.0 + clampf((speed - max_speed) * 1.2, 0.0, 14.0)
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-10.0 * delta))


func _accelerate(hv: Vector3, wish: Vector3, a: float, delta: float) -> Vector3:
	if wish == Vector3.ZERO:
		return hv
	# Only cap speed along the wish direction, so dashes keep their momentum.
	var along := hv.dot(wish)
	var add := clampf(max_speed * _wish_mag - along, 0.0, a * delta)
	return hv + wish * add
