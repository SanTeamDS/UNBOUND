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
	for side in [-1, 1]:
		await sustained_wet_turn(side)
		for model in ["VehicleSpec", "Hatch", "Offroad"]:
			await leave_straight(model, side)
	print("Steering response failures ", failures)
	quit(int(failures > 0))

func leave_straight(model: String, side: int) -> void:
	car = Sport.instantiate()
	car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
	root.add_child(car)
	await start(50.0, 0, 1.0)
	car.gear = 4
	var origin := car.position
	var driver := preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
	car.add_child(driver)
	driver.bind_vehicle(car)
	driver.held_mask = 4 | (2 if side == 1 else 1)
	await ticks(HZ)
	# Measure the path, since body yaw alone can be a skid.
	var offset := side * (car.position.x - origin.x)
	check(offset > 0.85 and side * car.linear_velocity.x > 2.5, model + " wet Comfort turn-in")
	check(absf(beta()) < 8, model + " wet Comfort sideslip")
	car.free()

func sustained_wet_turn(side: int) -> void:
	car = Sport.instantiate()
	root.add_child(car)
	await start(32.0, 1, 1.0)
	car.gear = 3
	var driver := preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
	car.add_child(driver)
	driver.bind_vehicle(car)
	driver.held_mask = 4 | (2 if side == 1 else 1)
	var heading := 0.0
	var peak := 0.0
	for tick in 300:
		await physics_frame
		if tick >= 180:
			heading -= side * rad_to_deg(car.angular_velocity.dot(car.global_basis.y)) / HZ
		peak = maxf(peak, absf(beta()))
	check(side * car.steer > 0.99 and car.linear_velocity.length() > 35, "Held motorway turn")
	check(heading > 15 and peak < 8, "Sustained wet response without a spin")
	driver.held_mask = 0
	await ticks(90)
	check(absf(car.steering) < 0.01 and absf(car.angular_velocity.y) < 0.05, "Clear lock on release")
	car.free()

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
	for w in wheels:
		w.paved = true
		w.slip_angle = 0.0
		w.force = Vector2.ZERO
		w.hydro = 0.0
	var dt := 1.0 / HZ
	for tick in 60:
		check(grip.sustained_angle(dt, 30, 0.4, 0, 0, base, wheels, false) == base, "Small steering input")
	for tick in 5:
		grip.sustained_angle(dt, 30, 1, 0, 0, base, wheels, false)
	var tap := absf(grip._corner_angle)
	check(tap < deg_to_rad(0.1), "Brief tap retains speed damping")
	for tick in 36:
		grip.sustained_angle(dt, 30, 1, 0, 0, base, wheels, false)
	var held := absf(grip._corner_angle)
	check(held > deg_to_rad(1.0), "Deliberate full lock uses spare grip")
	# A crest can unload the inside wheel and briefly reverse body yaw
	# without a change of steering input or direction of the turn.
	var old_limit := wheels[1].limit_n
	wheels[1].limit_n = 0.0
	var retained := grip.sustained_angle(dt, 55, 1, -0.07, 0.06, base, wheels, false)
	check(retained > base + held * 0.9, "Inside wheel unload preserves steering")
	wheels[1].limit_n = old_limit
	held = retained - base
	wheels[0].hydro = 0.8
	var flooded := grip.sustained_angle(dt, 30, 1, 0, 0, base, wheels, false) - base
	check(flooded < held and flooded > held * 0.9, "Puddle does not snap steering back")
	check(grip.sustained_angle(dt, 30, -1, 0, 0, base, wheels, false) == base, "No carry through reversal")
	var driver := Driver.new()
	driver.bind_vehicle(car)
	driver.steer = 1.0
	for i in 6:
		driver.steer = driver._digital_steer(-1.0, 1.0/HZ, 1.0)
	print("Reversal command after 100 ms ", driver.steer)
	check(driver.steer <= 0.001, "Clear old lock within 100 ms at speed")
	driver.free()
	car.free()
