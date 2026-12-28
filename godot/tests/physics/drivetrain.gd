extends "res://tests/physics/maneuvers.gd"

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
	await launch()
	for surface in ["dry", "ice"]:
		road.set_meta("surface", surface)
		await lift()
	await split_launch(1)
	await split_launch(-1)
	print("Drivetrain failures ", failures)
	quit(1 if failures else 0)

func launch() -> void:
	await start(0)
	car.set_command(0, 1, 0, 0)
	var previous := 0.0
	var step := 0.0
	var last := 0
	var shifts := 0
	var gear := 1
	for i in 360:
		await physics_frame
		if car.gear != gear:
			last = i
			gear = car.gear
			shifts += 1
		var accel := -car.acceleration.z
		if shifts > 0 and i - last < 18:
			step = maxf(step, absf(accel - previous))
		previous = accel
		if -car.linear_velocity.z >= 100.0 / 3.6:
			break
	print("Drive: shifts %d peak shift acceleration step %.3f m/s2" % [shifts, step])
	check(shifts == 2 and -car.linear_velocity.z >= 100.0 / 3.6, "Launch shifts")
	check(step < 3.8, "Torque discontinuity during shift")
	car.set_command(0, 0, 1, 0)
	check(car.braking and car.brake == 1 and car.brake_system.pressure == 0, "Immediate brake lights")
	await ticks(5)
	check(car.brake_system.pressure > 0.99, "Brake pressure not applied")
	car.reset_vehicle(Transform3D.IDENTITY)
	check(not car.braking and car.brake_system.pressure == 0 and car.brake_system.parking == 0, "Brake reset")

func lift() -> void:
	await start(14.0)
	var speed := car.linear_velocity.length()
	var peak := 0.0
	for i in HZ:
		await physics_frame
		peak = maxf(peak, -car.wheels[2].slip)
	print("Drive: %s lift dv %.3f slip %.3f" % [road.get_meta("surface"), speed - car.linear_velocity.length(), peak])
	check(peak < 0.085 and speed - car.linear_velocity.length() > 0.4, "Overrun grip")
	check(not car.braking and car.wheels[2].axle_torque_nm < 0.0, "Closed-throttle torque")

func split_launch(side: int) -> void:
	road.set_meta("surface", "dry")
	var strip := CollisionShape3D.new()
	strip.shape = BoxShape3D.new()
	strip.shape.size = Vector3(20, 1, 200)
	strip.position = Vector3(10 * side, -0.499, 0)
	strip.set_meta("surface", "ice")
	road.add_child(strip)
	await start(0)
	car.set_command(0, 1, 0, 0)
	var peak := 0.0
	var bias := 0.0
	for i in HZ:
		await physics_frame
		var dry := car.wheels[2 if side > 0 else 3]
		var ice := car.wheels[3 if side > 0 else 2]
		check(dry.surface == "dry" and ice.surface == "ice", "Split setup")
		peak = maxf(peak, ice.omega * ice.rest.y - ice.longitudinal)
		bias += (dry.axle_torque_nm - ice.axle_torque_nm) / HZ
	print("Drive: split launch v %.3f tread overspeed %.3f m/s bias %.1f Nm" % [-car.linear_velocity.z, peak, bias])
	check(bias > 400 and peak < 0.8, "Split launch torque transfer")
	check(-car.linear_velocity.z > 2.1 and absf(car.position.x) < 0.35, "Split launch tracking")
	strip.queue_free()
