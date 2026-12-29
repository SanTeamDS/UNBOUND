extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	check_launch_slip()
	var ground := CollisionShape3D.new()
	ground.shape = BoxShape3D.new()
	ground.shape.size = Vector3(100, 2, 100)
	ground.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(ground)
	road.rotation.z = deg_to_rad(8)
	root.add_child(road)
	for fraction in [0.0, 1.0, 0.45]:
		car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		if fraction == 1.0:
			car.spec = preload("res://vehicles/unbound/core/Hatch.tres")
		elif fraction == 0.45:
			car.spec = preload("res://vehicles/unbound/core/Offroad.tres")
		root.add_child(car)
		car.spec.front_drive = fraction
		check_rack()
		car.reset_vehicle(Transform3D(road.basis, road.basis.y * 0.05))
		car.set_command(0, 0, 0, 1)
		await ticks(120)
		var start_x := car.position.x
		await ticks(180)
		var creep := absf(car.position.x - start_x)
		print("Front share %.2f creep on 8 deg bank in 3 s %.5f m" % [fraction, creep])
		check(creep < 0.002, "Parked cross-slope creep")
		for wheel in car.wheels:
			check(wheel.grounded and wheel.force.length() <= wheel.limit_n + 0.01, "Bank grip")
		car.queue_free()
		await physics_frame
	var driver := preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
	var small: float = driver._axis_value(0.226, 0.14)
	print("10 percent usable stick range %.4f" % small)
	check(small > 0.04 and small < 0.06, "Fine steering")
	driver.free()
	print("Tire failures ", failures)
	quit(1 if failures else 0)

func check_launch_slip() -> void:
	var hub := Node3D.new()
	var reference := 0.0
	for hz in [60, 30, 120]:
		var wheel := Controller.Wheel.new(hub, Vector3.UP * 0.4, RID(), 1)
		var dt := 1.0 / float(hz)
		wheel.velocity = Vector3.FORWARD * 0.8
		wheel.omega = 0.8 / wheel.rest.y
		for i in hz:
			wheel.prepare_contact(dt, 4000, 0.55)
			wheel.tire(dt, 800, 0, 1.55, false)
		print("Crawl at %d Hz slip %.5f" % [hz, wheel.slip])
		# 800 Nm / 0.4 m uses half of 4000 N, inside the linear branch.
		check(absf(wheel.slip - 0.05) < 0.001, "Crawl lost longitudinal stiffness")
		if hz == 60:
			reference = wheel.slip
		check(wheel.slip > 0.0 and absf(wheel.slip - reference) < 0.001, "Crawl slip depends on physics Hz")
		wheel.velocity = Vector3.RIGHT * 0.1
		wheel.prepare_contact(dt, 4000, 0.55)
		check(wheel.side_response < 0.0, "Lateral resistance")
		wheel.prepare_contact(dt, 0, 0.55)
		wheel.velocity = Vector3.ZERO
		wheel.prepare_contact(dt, 4000, 0.55)
		check(wheel.side_response == 0.0, "Residual tread deformation after liftoff")
	hub.free()

func check_rack() -> void:
	car.set_command(0.2, 0, 0, 0)
	car._steer(1.0 / HZ, 18.0, 0, 0, 0)
	var below := car.steering
	car.steering = 0
	car._steer(1.0 / HZ, 18.01, 0, 0, 0)
	var jump := absf(car.steering / below - 1.0)
	print("Steering step variation at 18 m/s %.5f" % jump)
	check(jump < 0.005, "Steering response discontinuity")
