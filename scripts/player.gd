extends CharacterBody3D

const NeonPalette := preload("res://scripts/palette.gd")
## Player: momentum movement, jump, dash, mouse look, and a first/third-person camera (V).
## M1 adds the full move set (slide, double jump, wall-kick, coyote time).

@export var max_speed := 9.0
@export var accel := 70.0
@export var air_accel := 25.0
@export var friction := 10.0
@export var jump_velocity := 6.5
@export var gravity := 20.0
@export var dash_speed := 22.0
@export var dash_cooldown := 1.5 ## seconds; longer per your review, upgrades can shorten it later
@export var mouse_sensitivity := 0.0025

@export var third_person_distance := 3.6

var camera: Camera3D
var pivot: Node3D ## pitch lives here; the spring arm hangs off it
var arm: SpringArm3D
var body_visual: Node3D
var third_person := false
var _pitch := 0.0
var _dash_timer := 0.0
var _bob_t := 0.0
var input_enabled := true

signal dashed
signal damaged(amount: int)
signal died
signal fired(hit: bool)

const MAX_HEALTH := 100
const MAX_SHIELD := 60
const SHIELD_REGEN_DELAY := 3.0
const SHIELD_REGEN_RATE := 20.0 # per second
const FIRE_COOLDOWN := 0.22

var health := float(MAX_HEALTH)
var shield := float(MAX_SHIELD)
var _since_hit := 99.0
var _fire_timer := 0.0
var invuln := 0.0
## Set by the sandbox: a Callable(origin, dir) -> bool that applies a shot and says if it hit.
var shoot_handler: Callable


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
		health = 0.0
		died.emit()


func revive() -> void:
	health = MAX_HEALTH
	shield = MAX_SHIELD
	invuln = 1.5


func _try_fire() -> void:
	if _fire_timer > 0.0 or not shoot_handler.is_valid():
		return
	_fire_timer = FIRE_COOLDOWN
	var origin := camera.global_position
	var dir := -camera.global_transform.basis.z
	var hit: bool = shoot_handler.call(origin, dir)
	camera.fov -= 3.0 # tiny recoil punch, eased back by the FOV lerp
	fired.emit(hit)


## 0.0 right after a dash, 1.0 when the dash is ready again (for the HUD meter).
func dash_ready_ratio() -> float:
	return 1.0 - _dash_timer / dash_cooldown


func _ready() -> void:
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


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, -1.4, 1.4)
		pivot.rotation.x = _pitch
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_V:
		toggle_view()


func look_at_point(target: Vector3) -> void:
	var flat := Vector3(target.x, global_position.y, target.z)
	look_at(flat, Vector3.UP)
	var eye := pivot.global_position
	_pitch = atan2(target.y - eye.y, Vector2(target.x - eye.x, target.z - eye.z).length())
	pivot.rotation.x = _pitch


func _physics_process(delta: float) -> void:
	_dash_timer = maxf(_dash_timer - delta, 0.0)
	_fire_timer = maxf(_fire_timer - delta, 0.0)
	invuln = maxf(invuln - delta, 0.0)
	_since_hit += delta
	if _since_hit > SHIELD_REGEN_DELAY:
		shield = minf(MAX_SHIELD, shield + SHIELD_REGEN_RATE * delta)
	if input_enabled and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_try_fire()

	var wish := Vector3.ZERO
	if input_enabled:
		var iv := Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
		wish = (transform.basis * Vector3(iv.x, 0.0, iv.y))
		wish.y = 0.0
		wish = wish.normalized()

	var hv := Vector3(velocity.x, 0.0, velocity.z)
	if is_on_floor():
		# Friction only when not pushing in the move direction, so stops feel crisp.
		if wish == Vector3.ZERO or hv.dot(wish) < 0.0:
			hv = hv.move_toward(Vector3.ZERO, friction * max_speed * delta)
		hv = _accelerate(hv, wish, accel, delta)
	else:
		hv = _accelerate(hv, wish, air_accel, delta)

	if input_enabled and Input.is_physical_key_pressed(KEY_SHIFT) and _dash_timer <= 0.0:
		var dir := wish if wish != Vector3.ZERO else -transform.basis.z
		hv = dir * dash_speed
		_dash_timer = dash_cooldown
		dashed.emit()

	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		if input_enabled and Input.is_physical_key_pressed(KEY_SPACE):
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
	var add := clampf(max_speed - along, 0.0, a * delta)
	return hv + wish * add
