extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	for side in [-1, 1]:
		for wet in [0.0, 1.0]:
			await manual_entry(side, wet)
	for hz in [30, 60, 120]:
		ramp(hz)
	print("Handbrake control failures ", failures)
	quit(int(failures > 0))

func manual_entry(side: int, wet: float) -> void:
	car.set_assists({})
	await start(16.0, 2, wet)
	var manual := true
	var lock := deg_to_rad(car.spec.steering_deg)
	for i in 36:
		car.set_command(side, 0, 0, 1)
		await physics_frame
		manual = manual and is_zero_approx(car.counter_applied) and is_zero_approx(car.drift_control._angle)
		manual = manual and is_equal_approx(car.brake_system.parking, 1.0) and is_equal_approx(car.steering_limit, lock)
	print("Side ", side, " wet ", wet, " rack ", rad_to_deg(car.steering), " beta ", beta())
	check(manual and is_equal_approx(side * car.steering, lock), "Full manual travel throughout pull")

func ramp(hz: int) -> void:
	var dt := 1.0 / hz
	car.set_drive_mode(2)
	car.set_assists({"aid_parking":0, "aid_counter":2})
	for wheel in car.wheels:
		wheel.grounded = true
		wheel.load_n = 3500
		wheel.limit_n = 4000
	var lock := deg_to_rad(car.spec.steering_deg)
	# Freeze chassis motion to separate assistance from the rack slew rate.
	car.set_command(0, 0, 0, 0.4)
	car._steer(dt, 20, 6, 0.2, 0.3)
	check(is_zero_approx(car.counter_applied) and is_zero_approx(car.drift_control._angle), "Analog pull")
	car.set_command(0, 0, 0, 0)
	var first := 0.0
	var middle := 0.0
	var last := 0.0
	var monotonic := true
	for i in range(1, roundi(0.3 * hz) + 1):
		car._steer(dt, 20, 6, 0.2, 0.3)
		if i == 1: first = car.counter_applied
		if i == roundi(0.1 * hz): middle = car.counter_applied
		monotonic = monotonic and car.counter_applied >= last - 0.00001
		last = car.counter_applied
	print(hz, "Hz correction first / 100ms / 300ms ", first, " ", middle, " ", last)
	check(monotonic and first < 0.2 * last and middle > 0.2 * last and middle < last, "Progressive assist")
	car.set_command(-1, 0, 0, 1)
	car._steer(dt, 20, 6, 0.2, 0.3)
	check(is_equal_approx(car.steering_limit, lock) and car.counter_applied == 0, "Immediate re-pull")
	car.set_drive_mode(1)
	car._steer(dt, 20, 6, 0.2, 0.3)
	check(car.steering_limit < lock, "Sport remains speed limited")
	car.set_drive_mode(2)
	car.set_assists({"aid_parking":2})
	car._steer(dt, 20, 6, 0.2, 0.3)
	check(car.steering_limit < lock, "Explicit handbrake aid remains available")
