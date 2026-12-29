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
		for mode in 4:
			await start(50.0, mode)
			car.gear = 4
			var peak := 0.0
			for i in 150:
				var turn := 0.65 if i < 21 else (-0.65 if i < 42 else 0.0)
				car.set_command(turn, 0.18, 0, 0)
				await physics_frame
				peak = maxf(peak, absf(beta()))
			print(model, " ", mode, " 180 km/h peak %.2f residual %.2f x %.2f" % [peak,beta(),car.position.x])
			check(peak < 9 and absf(beta()) < 1 and absf(car.angular_velocity.y) < 0.05, model + " lane recovery")
			check(car.position.x > 0.25 and absf(car.steering) < 0.001, model + " response and release")
		await check_turn(model)
		await check_setup(model)
		await check_release(model)
		if model == "VehicleSpec":
			await check_contact_loss()
		car.free()
	print("Steering failures ", failures)
	quit(1 if failures else 0)

func check_contact_loss() -> void:
	await start(29.0, 3)
	car.set_assists({})
	car.steer = 1.0
	# Isolate the last-tick contact gate with identical front grip.
	var rear := car.wheels[2]
	for condition in ["air", "gravel"]:
		rear.grounded = condition != "air"
		rear.surface = "dry" if condition == "air" else "gravel"
		var limits := []
		for wetness in [0.0, 0.01]:
			car.set_road_wetness(wetness)
			car.steering_grip.reset()
			car._steer(1.0 / HZ, 29.0, 0.0, 0.0, 0.0)
			limits.append(rad_to_deg(car.steering_limit))
		print(condition, " limit vs standard ", limits)
		check(is_equal_approx(limits[0], limits[1]), condition + " dry steering boost")

func check_turn(model: String) -> void:
	# Measure actual heading and displacement after one second in Comfort.
	for speed in [40.0, 60.0, 100.0]:
		for input in [0.5, 1.0]:
			await start(speed / 3.6)
			var origin := car.position
			var initial_yaw := car.rotation.y
			car.set_command(input, 0.15, 0, 0)
			await ticks(HZ)
			var heading := rad_to_deg(initial_yaw - car.rotation.y)
			var offset := car.position.x - origin.x
			var label := "%s %.0f km/h steer %.1f" % [model, speed, input]
			print(label, " heading %.2f deg x %.2f m exit %.2f km/h beta %.2f" % [
				heading, offset, car.linear_velocity.length() * 3.6, beta()])
			if speed == 40.0:
				var half: bool = input == 0.5
				check(heading > (22.0 if half else 35.2), label + " turn-in")
				check(offset > (1.95 if half else 2.55), label + " lateral response")
				check(car.linear_velocity.length() * 3.6 > 35.0, label + " retain speed")
			elif speed == 60.0:
				check(heading > 25.0 * input, label + " mid-speed turn")
			else:
				check(heading > 12.0 * input and heading < 16.0 * input, label + " high-speed turn")
			check(absf(beta()) < 5.0, label + " controlled slip")

func check_setup(model: String) -> void:
	await start(0.0, 1)
	car.set_command(1,0,0,0)
	await ticks(42)
	var lock := deg_to_rad(car.spec.steering_deg)
	check(absf(car.steering - lock) < 0.001, model + " parking")
	check(car.wheels[1].angle > car.steering and car.wheels[0].angle < car.steering, model + " inner wheel")
	car.ackermann = 0
	await ticks(2)
	check(is_equal_approx(car.wheels[0].angle, car.wheels[1].angle), model + " parallel")
	car.ackermann = 1
	var limits := []
	for wet in [0.0, 1.0]:
		await start(25.0, 1, wet)
		car.set_command(0.12,0,0,0)
		await ticks(36)
		var base := lock / (1 + float(car.mode_profile.falloff) * pow(car.linear_velocity.length(), 2))
		limits.append(car.steering_limit / base)
	print(model, " relative dry / wet ", limits)
	check(limits[1] < limits[0] - 0.05, model + " wet front grip")
	car.set_assists({"aid_speed":1, "aid_counter":1, "aid_drift":1})
	await ticks(2)
	check(is_equal_approx(car.steering_limit,lock), model + " direct steering")
	car.set_assists({})
	await ticks(3)
	check(car.steering_limit < lock * 0.4, model + " restore adaptive")

func check_release(model: String) -> void:
	for direction in [-1,1]:
		await start(30.0, 1)
		car.gear = 3
		car.set_command(0.65 * direction, 0.1, 0, 0)
		await ticks(24)
		car.set_command(0,0.1,0,0)
		var gain := 1.0
		for i in 30:
			await physics_frame
			gain = maxf(gain, car.steering_rack.return_gain)
			check(direction * car.steering >= -0.0001, model + " no snap through neutral")
		print(model, " ", direction, " release gain %.4f" % gain)
		check(gain > 1.01 and gain <= 1.25, model + " actual restoring moment")
		check(absf(car.steering) < 0.001, model + " centered")
