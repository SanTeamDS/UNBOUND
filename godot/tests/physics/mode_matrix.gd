extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	for model in ["VehicleSpec", "Hatch", "Offroad"]:
		car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
		root.add_child(car)
		var angles := []
		for mode in 4:
			await start(16.0, mode)
			check(car.drive_mode == mode and car.abs_enabled, model + " mode / ABS")
			var peak := 0.0
			var turn := 0.0
			for i in 150:
				car.set_command(0.55 if i < 60 else 0.0, 0.22, 0, 0)
				await physics_frame
				if i == 30:
					turn = rad_to_deg(car.steering)
				peak = maxf(peak, absf(rad_to_deg(car.rotation.z)))
			print(model, " ", mode, " steering %.3f roll %.2f" % [turn, peak])
			check(car.linear_velocity.is_finite() and peak < 15 and turn > 1, model + " stability")
			for angle in angles:
				check(absf(turn - angle) > 0.01, model + " steering response")
			angles.append(turn)
			await start(16.0, mode, 1.0)
			car.set_command(0.55, 0.6, 0, 0)
			for tick in 45:
				await physics_frame
				if mode >= 2:
					check(not car.traction_control and car.stability == 0 and car.correction == 0, model + " wet assists")
			car.set_command(0, 0, 1, 0)
			await ticks(90)
			check(car.linear_velocity.length() < 15 and car.global_basis.y.y > 0.9, model + " wet braking")
			car.brake_system.update(0.016, 0, 1, 16, 0.4, mode)
			check((car.brake_system.parking == 1) == (mode >= 2), model + " handbrake assist")
		car.set_drive_mode(0)
		car.correction = 0.3
		car.set_drive_mode(3)
		check(car.correction == 0.0, model + " assist release on mode switch")
		if model != "VehicleSpec":
			await powered_drift(1)
			await powered_drift(-1)
		car.free()
	print("Matrix failures ", failures)
	quit(1 if failures else 0)
