extends RefCounted

const T := preload("res://tests/t.gd")
const Pace := preload("res://scripts/world/pace.gd")

const DT := 1.0 / 60.0


func test_tunables() -> void:
	T.near(Pace.PLAYER_SPEED, 9.0 * 1.15, 0.001, "move speed +15%")
	T.ok(Pace.AIR_ACCEL > 25.0, "air control up")
	T.near(Pace.BHOP_WINDOW, 0.1, 0.0001, "hop window 0.1 s")
	T.ok(Pace.ENEMY_FIRST_ACTION.y < 1.6 and Pace.ENEMY_FIRST_ACTION.x < 0.6, "enemies act sooner")
	T.ok(Pace.ENEMY_LOS_EVERY < 0.2, "enemies notice sooner")


## Landing at 16 m/s while holding forward: inside the window no speed is lost.
func test_bhop_keeps_speed_inside_window() -> void:
	var hv := Vector3(0, 0, -16)
	var wish := Vector3(0, 0, -1)
	var since := 0.0
	while since < Pace.BHOP_WINDOW - DT * 0.5:
		hv = Pace.ground_velocity(hv, wish, 1.0, Pace.PLAYER_SPEED, since, DT)
		since += DT
	T.near(hv.length(), 16.0, 0.0001, "speed kept for the whole window")
	# Even with no input (no friction yet).
	var still := Pace.ground_velocity(Vector3(12, 0, 0), Vector3.ZERO, 0.0, Pace.PLAYER_SPEED, 0.05, DT)
	T.near(still.length(), 12.0, 0.0001, "no friction inside the window")


## After the window the overspeed bleeds off toward max speed (and never below it while pushing).
func test_speed_bleeds_after_window() -> void:
	var hv := Vector3(0, 0, -16)
	var wish := Vector3(0, 0, -1)
	var v1 := Pace.ground_velocity(hv, wish, 1.0, Pace.PLAYER_SPEED, 0.15, DT)
	T.near(v1.length(), 16.0 - Pace.OVERSPEED_DRAG * DT, 0.0001, "drag after the window")
	for i in 120:
		hv = Pace.ground_velocity(hv, wish, 1.0, Pace.PLAYER_SPEED, 0.2 + i * DT, DT)
	T.near(hv.length(), Pace.PLAYER_SPEED, 0.0001, "settles at top speed")
	var stop := Pace.ground_velocity(Vector3(5, 0, 0), Vector3.ZERO, 0.0, Pace.PLAYER_SPEED, 1.0, DT)
	T.ok(stop.length() < 5.0, "friction when letting go")


func test_hop_chain_vs_late_jump() -> void:
	# A hop chain: each landing jumps on the first ground frame (since 0) -> speed kept.
	var hv := Vector3(14, 0, 0)
	for hop in 5:
		hv = Pace.air_velocity(hv, Vector3(1, 0, 0), 1.0, Pace.PLAYER_SPEED, DT)
		hv = Pace.ground_velocity(hv, Vector3(1, 0, 0), 1.0, Pace.PLAYER_SPEED, 0.0, DT)
	T.near(hv.length(), 14.0, 0.0001, "hop chain keeps speed")
	# A late jump (0.2 s on the ground) has lost speed.
	var late := Vector3(14, 0, 0)
	var since := 0.0
	while since < 0.2:
		late = Pace.ground_velocity(late, Vector3(1, 0, 0), 1.0, Pace.PLAYER_SPEED, since, DT)
		since += DT
	T.ok(late.length() < 14.0 - 0.5, "late jump lost speed (drag 8 m/s^2 over the 0.1 s past the window)")


func test_accel_and_air_control() -> void:
	var v := Vector3.ZERO
	for i in 60:
		v = Pace.ground_velocity(v, Vector3(1, 0, 0), 1.0, Pace.PLAYER_SPEED, 1.0, DT)
	T.near(v.length(), Pace.PLAYER_SPEED, 0.0001, "reaches top speed in a second")
	var air := Pace.air_velocity(Vector3.ZERO, Vector3(0, 0, 1), 1.0, Pace.PLAYER_SPEED, DT)
	T.near(air.length(), Pace.AIR_ACCEL * DT, 0.0001, "air accel per frame")


func test_landed_tick() -> void:
	T.eq(Pace.landed_tick(5.0, false, true, DT), 0.0, "airborne resets")
	T.eq(Pace.landed_tick(0.0, true, false, DT), 0.0, "landing frame is 0")
	T.near(Pace.landed_tick(0.05, true, true, DT), 0.05 + DT, 0.00001, "counts on the ground")



## A ground dash keeps its full speed for DASH_CARRY, then eases back at OVERSPEED_DRAG.
func test_dash_carry_then_gentle_drag() -> void:
	var wish := Vector3(0, 0, -1)
	var hv := wish * 24.0
	var carry := Pace.DASH_CARRY
	var t := 0.0
	while t < 0.3 - DT * 0.5:
		hv = Pace.ground_velocity(hv, wish, 1.0, Pace.PLAYER_SPEED, 1.0, DT, Pace.GROUND_ACCEL, carry)
		carry = maxf(carry - DT, 0.0)
		t += DT
	T.near(hv.length(), 24.0, 0.0001, "dash still 24 m/s after 0.3 s")
	while carry > 0.0:
		hv = Pace.ground_velocity(hv, wish, 1.0, Pace.PLAYER_SPEED, 1.0, DT, Pace.GROUND_ACCEL, carry)
		carry = maxf(carry - DT, 0.0)
	T.near(hv.length(), 24.0, 0.0001, "no loss through the whole carry window")
	for i in 30:
		hv = Pace.ground_velocity(hv, wish, 1.0, Pace.PLAYER_SPEED, 1.0, DT, Pace.GROUND_ACCEL, 0.0)
	T.near(hv.length(), 24.0 - Pace.OVERSPEED_DRAG * DT * 30.0, 0.0001, "then eases back at the configured drag")
	T.ok(Pace.OVERSPEED_DRAG < 20.0 and Pace.OVERSPEED_DRAG > 0.0, "gentler than the old 20 m/s^2")
