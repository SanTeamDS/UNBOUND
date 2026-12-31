extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := FileAccess.open(args[0] if args.size() else "user://road_response.csv", FileAccess.WRITE)
	if not out or Engine.physics_ticks_per_second != HZ:
		quit(2)
		return
	out.store_line("model,mode,wet,speed,side,cmd_ms,rack100,yaw200,heading,speed2,minspeed,slip,peak,tcs,esc")
	var pad := CollisionShape3D.new()
	pad.shape = BoxShape3D.new()
	pad.shape.size = Vector3(1000, 2, 1000)
	pad.position.y = -1
	road.collision_layer = 33
	road.set_meta("surface", "dry")
	road.add_child(pad)
	root.add_child(road)
	for model in ["VehicleSpec", "Hatch", "Offroad"]:
		for mode in [3, 1]:
			for wet in [1.0, 0.0]:
				for speed in [7, 14, 22, 30]:
					for side in ([1] if args.has("quick") else [1, -1]):
						await arc_test(out, model, mode, wet, speed, side)
	out.close()
	print("Road failures ", failures)
	quit(int(failures > 0))

func arc_test(out: FileAccess, model: String, mode: int, wet: float, speed: int, side: int) -> void:
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
	root.add_child(car)
	var driver := preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
	car.add_child(driver)
	driver.bind_vehicle(car)
	await start(speed, mode, wet)
	var cmd := 0
	var rack := 0.0
	var early := 0.0
	var heading := 0.0
	var minimum := INF
	var slip := 0.0
	var peak := 0.0
	var tcs := 0
	var esc := 0.0
	var valid := true
	driver.held_mask = 4 | (2 if side == 1 else 1)
	for i in 120:
		await physics_frame
		if cmd == 0 and car.steer * side >= 0.99:
			cmd = i + 1
		if i == 5:
			rack = side * rad_to_deg(car.steering)
		var yaw := -side * rad_to_deg(car.angular_velocity.y)
		if i == 11:
			early = yaw
		heading += yaw / HZ
		minimum = minf(minimum, car.linear_velocity.length() * 3.6)
		slip += absf(rad_to_deg(car.wheels[0].slip_angle + car.wheels[1].slip_angle)) * 0.5
		peak = maxf(peak, absf(beta()))
		tcs += int(car.traction_control)
		esc += car.esc_torque_cut
		valid = valid and car.linear_velocity.is_finite() and car.wheels.all(func(w): return w.grounded)
	var exit_speed := car.linear_velocity.length() * 3.6
	var label := "%s %s %s %s %s" % [model,mode,wet,speed,side]
	check(valid and cmd > 0 and cmd <= 12 and early > 0 and peak < 30, label + " response")
	check(exit_speed >= speed * 3.6 and heading > 0, label + " powered turn")
	if speed == 7:
		check(heading > 80 and rack > 10, label + " tight turn")
	if speed == 14:
		check(heading > 40 and early > 10, label + " urban turn")
	out.store_csv_line(PackedStringArray([model,mode,wet,speed,side,cmd*1000.0/HZ,rack,early,heading,exit_speed,minimum,slip/120,peak,tcs,esc/120]))
	out.flush()
	car.free()
