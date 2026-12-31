extends "res://tests/physics/maneuvers.gd"

const Sport := preload("res://vehicles/unbound/core/Sport.tscn")
const Driver := preload("res://vehicles/unbound/core/DriverInput.gd")

func run() -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1500, 1, 1500)
	road.add_child(shape)
	road.position.y = -0.5
	road.set_meta("surface", "dry")
	root.add_child(road)
	check(Engine.physics_ticks_per_second == HZ, "Expected 60 Hz")
	var normal := await bend(3, {})
	for key in ["aid_esc", "aid_tcs", "aid_counter", "aid_speed"]:
		var settings := {}
		settings[key] = 2
		var explicit := await bend(3, settings)
		check(normal.is_equal_approx(explicit), key + " full must match Normal default")
	for mode in [0, 1]:
		var right := await bend(mode, {})
		var left := await bend(mode, {}, -1)
		check(absf(right.x - left.x) < 0.3, "Symmetric yaw response")
		check(right.x > (9.0 if mode == 0 else 12.0), "Use spare front grip at 140 km/h")
		check(right.y < 0.95 and right.z < 7.0, "Allow margin and limit sideslip")
	var no_tcs := await bend(3, {"aid_tcs":1}, 1, 60.0)
	check(no_tcs.z < 12.0, "Allow selected countersteer to catch a powered slide")
	check_assists()
	print("Steering response failures ", failures)
	quit(int(failures > 0))

# Accelerate under engine power, then hold full steer and throttle for 2 s.
func bend(mode: int, settings: Dictionary, side := 1, entry := 140.0) -> Vector4:
	car = Sport.instantiate()
	root.add_child(car)
	car.set_drive_mode(mode)
	await ticks(60)
	car.set_command(0, 1, 0, 0)
	for i in 900:
		if car.linear_velocity.length() * 3.6 >= entry:
			break
		await physics_frame
	check(absf(car.linear_velocity.length() * 3.6 - entry) < 1.0, "Entry speed")
	car.set_assists(settings)
	car.set_command(side, 1, 0, 0)
	var result := Vector4.ZERO
	for i in 121:
		await physics_frame
		var a := car.wheels[0]
		var b := car.wheels[1]
		if i == 30:
			result.x = -side * rad_to_deg(car.angular_velocity.dot(car.global_basis.y))
		result.y = maxf(result.y, (a.force.length() + b.force.length()) / maxf(1, a.limit_n + b.limit_n))
		result.z = maxf(result.z, absf(beta()))
	result.w = car.linear_velocity.length() * 3.6
	print("kmh=", entry, " mode=", mode, " side=", side, " ", settings, " yaw/use/beta/exit ", result)
	car.free()
	return result

func check_assists() -> void:
	car = Sport.instantiate()
	root.add_child(car)
	car.set_drive_mode(2)
	for w in car.wheels:
		w.surface = "dry"
		w.grounded = true
		w.load_n = 3500
		w.limit_n = 4000
	var corrections := []
	for level in [0, 1, 3, 2]:
		car.set_assists({"aid_counter":level})
		car.set_command(0, 0, 0, 0)
		car._steer(0.2, 20, 6, 0.2, 0.3)
		corrections.append(car.counter_applied)
	print("Drift counter default/off/soft/full ", corrections)
	check(corrections[0] == 0 and corrections[1] == 0, "Driver controls Drift by default")
	check(corrections[3] > 0 and is_equal_approx(corrections[2]*2, corrections[3]), "Opt-in Drift countersteer")
	car.set_command(-1, 0, 0, 0)
	car._steer(0.2, 20, 6, 0.2, 0.3)
	check(car.counter_applied == 0 and car.steering < 0, "Full steering wins")
	car.set_command(0, 0, 0, 1)
	car._steer(0.2, 20, 6, 0.2, 0.3)
	check(car.counter_applied == 0, "No automatic lock while pulling handbrake")
	car.set_command(0, 0, 0, 0)
	car.wheels[0].grounded = false
	car._steer(0.2, 20, 6, 0.2, 0.3)
	check(car.counter_applied == 0, "No counter assist in air")
	car.wheels[0].grounded = true
	car.set_drive_mode(1)
	var grip := car.steering_grip
	var wheels := car.wheels
	var base := 0.03
	var boost := grip.road_angle(1, 40, 1, 0, 0, base, false, wheels, 0)
	check(boost > base, "Dry margin")
	check(grip.road_angle(1, 40, 1, 0, 0, base, false, wheels, 1) == base, "Rain")
	check(grip.road_angle(1, 40, -1, -0.1, 0, base, false, wheels, 0) == base, "Opposite lock")
	wheels[3].grounded = false
	check(grip.road_angle(1, 40, 1, 0, 0, base, false, wheels, 0) == base, "Lost contact")
	wheels[3].grounded = true
	wheels[0].force = Vector2(0, wheels[0].limit_n)
	check(grip.road_angle(1, 40, 1, 0, 0, base, false, wheels, 0) == base, "Saturated inside tire")
	wheels[0].force = Vector2.ZERO
	wheels[1].slip_angle = 0.16
	check(grip.road_angle(1, 40, 1, 0, 0, base, false, wheels, 0) == base, "Excess slip")
	var driver := Driver.new()
	driver.bind_vehicle(car)
	driver.steer = 1.0
	for i in 6:
		driver.steer = driver._digital_steer(-1.0, 1.0/HZ, 1.0)
	print("Reversal command after 100 ms ", driver.steer)
	check(driver.steer <= 0.001, "Clear old lock within 100 ms at speed")
	driver.free()
	car.free()
