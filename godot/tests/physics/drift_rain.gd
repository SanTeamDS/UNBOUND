extends "res://tests/physics/maneuvers.gd"

const Driver := preload("res://vehicles/unbound/core/DriverInput.gd")
var output: FileAccess

func run() -> void:
	var args := OS.get_cmdline_user_args()
	output = FileAccess.open(args[0] if args.size() else "user://drift_rain.csv", FileAccess.WRITE)
	if not output or Engine.physics_ticks_per_second != HZ:
		quit(2)
		return
	output.store_line("wet,side,case,tick,kmh,beta,yaw,rack,cmd,gas,hand,slip,left_alpha,right_alpha,drive_nm")
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.collision_layer = 33
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	for wet in [0.0, 0.65, 0.85, 1.0]:
		for side in [1, -1]:
			for scenario in ["power", "catch", "hand", "tap"]:
				await drive_case(wet, side, scenario)
			for delay in [-9, 0, 9]:
				for gas in [0.8, 0.9, 1.0]:
					if delay != 0 or gas != 1.0:
						await drive_case(wet, side, "catch", delay, gas)
	output.flush()
	check(output.get_error() == OK, "CSV write")
	output.close()
	print("Drift rain failures ", failures)
	quit(int(failures > 0))

func drive_case(wet: float, side: int, scenario: String, delay := 0, power := 1.0) -> void:
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.road_mask = 32
	root.add_child(car)
	car.set_assists({})
	await start(18.0, 2, wet)
	var driver := Driver.new()
	driver.vehicle = car
	var label := scenario if delay == 0 and power == 1.0 else "catch_%d_%.1f" % [delay, power]
	var peak := 0.0
	var tail := 0.0
	var held := 0
	check(car.drift_enabled and not car.tcs_enabled and not car.stability_enabled, "Sport Drift Auto")
	for tick in 240:
		var turn := 1.0 if tick < (12 if scenario == "tap" else 36 + delay) else 0.0
		if scenario == "catch" and tick >= 36 + delay and tick < 60 + delay:
			turn = -1.0
		var hand := scenario == "hand" and tick >= 18 and tick < 27
		var gas := power if tick < 90 else 0.0
		driver.steer = driver._digital_steer(turn * side, 1.0 / HZ, driver._speed_blend())
		car.set_command(driver.steer, gas, 0.0, float(hand), false)
		await physics_frame
		var v := car.global_basis.inverse() * car.linear_velocity
		var angle := -side * rad_to_deg(atan2(v.x, -v.z))
		var yaw := -side * rad_to_deg(car.angular_velocity.y)
		var slip := maxf(absf(car.wheels[2].slip), absf(car.wheels[3].slip))
		peak = maxf(peak, absf(angle))
		held += int(angle >= 12 and angle <= 35)
		if tick >= 210:
			tail = maxf(tail, absf(angle))
		output.store_csv_line(PackedStringArray([wet, side, label, tick, v.length()*3.6,
			angle, yaw, side * rad_to_deg(car.steering), side * driver.steer, gas, int(hand), slip,
			rad_to_deg(car.wheels[2].slip_angle), rad_to_deg(car.wheels[3].slip_angle), car.torque_trace.w]))
		check(v.is_finite() and car.wheels.all(func(w): return w.grounded and w.force.length() <= w.limit_n * 1.001), "Contact or tire force")
	var case_id := "%s %s %s" % [wet, side, label]
	check(peak < 50 and tail < 2, case_id + " spin or failed recovery")
	if scenario == "tap":
		check(peak < 10, case_id + " unintended slide")
	if scenario in ["power", "hand"]:
		check(held >= 30, case_id + " drift suppressed")
	car.set_assists({"aid_drift": 1})
	check(not car.drift_enabled and car.drift_control._angle == 0, "Manual override")
	driver.free()
	car.free()
