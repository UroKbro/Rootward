extends CharacterBody3D
## M0 player: momentum movement, jump, dash and mouse look.
## M1 replaces this with the full controller (slide, double jump, wall-kick, coyote time).

@export var max_speed := 9.0
@export var accel := 70.0
@export var air_accel := 25.0
@export var friction := 10.0
@export var jump_velocity := 6.5
@export var gravity := 20.0
@export var dash_speed := 22.0
@export var dash_cooldown := 0.6
@export var mouse_sensitivity := 0.0025

var camera: Camera3D
var _pitch := 0.0
var _dash_timer := 0.0
var _bob_t := 0.0
var input_enabled := true


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	add_child(shape)

	camera = Camera3D.new()
	camera.position.y = 1.6
	camera.fov = 90.0
	camera.near = 0.05
	camera.far = 200.0
	add_child(camera)
	camera.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, -1.4, 1.4)
		camera.rotation.x = _pitch


func look_at_point(target: Vector3) -> void:
	var flat := Vector3(target.x, global_position.y, target.z)
	look_at(flat, Vector3.UP)
	var eye := camera.global_position
	_pitch = atan2(target.y - eye.y, Vector2(target.x - eye.x, target.z - eye.z).length())
	camera.rotation.x = _pitch


func _physics_process(delta: float) -> void:
	_dash_timer = maxf(_dash_timer - delta, 0.0)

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
	camera.position.y = 1.6 + sin(_bob_t) * 0.04 * clampf(speed / max_speed, 0.0, 1.0)
	var target_fov := 90.0 + clampf((speed - max_speed) * 1.2, 0.0, 14.0)
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-10.0 * delta))


func _accelerate(hv: Vector3, wish: Vector3, a: float, delta: float) -> Vector3:
	if wish == Vector3.ZERO:
		return hv
	# Only cap speed along the wish direction, so dashes keep their momentum.
	var along := hv.dot(wish)
	var add := clampf(max_speed - along, 0.0, a * delta)
	return hv + wish * add
