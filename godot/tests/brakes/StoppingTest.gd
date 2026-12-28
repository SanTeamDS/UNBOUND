extends "res://tests/physics/maneuvers.gd"

# --headless --fixed-fps 60 --script res://tests/brakes/StoppingTest.gd
func run() -> void:
	check(Engine.physics_ticks_per_second == HZ, "Expected 60 Hz")
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(100, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	for kmh in [5, 20, 50, 100, 160, 220, 270]:
		await start(kmh / 3.6)
		var speed := -car.linear_velocity.z
		var z := car.position.z
		car.set_command(0, 0, 1, 0)
		var count := 0
		while -car.linear_velocity.z > 0.15 and count < 9 * HZ:
			await physics_frame
			count += 1
		var distance := z - car.position.z
		var decel := speed * speed / (2.0 * maxf(0.001, distance))
		print("%.1f km/h, %.3f m, %.2f m/s², %d ticks" % [speed * 3.6, distance, decel, count])
		check(speed * 3.6 > kmh - 1.0, "Rolling start")
		check(decel > 6.0 and decel < 15.0, "Unexpected deceleration at %d" % kmh)
		await ticks(HZ)
		check(car.gear > 0 and car.linear_velocity.length() < 0.15, "Hold at rest")
		car.set_command(0, 0, 0, 0)
		await ticks(2)
		for wheel in car.wheels:
			check(wheel.brake_request_nm == 0, "Residual brake torque")
	for kmh in [20, 100, 220]:
		await start(kmh / 3.6)
		var speed := -car.linear_velocity.z
		car.set_command(0, 0, 0, 1)
		await ticks(HZ)
		var drop := speed + car.linear_velocity.z
		print("Handbrake %d km/h, speed drop %.2f m/s in 1 s" % [kmh, drop])
		check(drop > 2.5, "Insufficient parking brake deceleration")
		for i in 4:
			var request := car.wheels[i].brake_request_nm
			check(request == 0 if i < 2 else request > 0, "Rear axle only")
		car.set_command(0, 0, 0, 0)
		await ticks(2)
		for wheel in car.wheels:
			check(wheel.brake_request_nm == 0, "Handbrake release")
	print("Stopping failures ", failures)
	quit(1 if failures else 0)
