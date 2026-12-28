extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	road.set_meta("surface", "dry")
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	car.spec.front_drive = 0.45
	for side in [-1, 1]:
		var pad := CollisionShape3D.new()
		pad.shape = BoxShape3D.new()
		pad.shape.size = Vector3(20, 1, 10)
		pad.position = Vector3(0, -0.5, 5 * side)
		road.add_child(pad)
	for axle in [0, 1]:
		await split_axles(axle, false)
		await split_axles(axle, true)
	await protect_downshift()
	car.queue_free()
	await physics_frame
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.spec = preload("res://vehicles/unbound/core/Offroad.tres")
	root.add_child(car)
	for axle in [0,1]:
		await split_axles(axle,false)
		await split_axles(axle,true)
	print("Transmission failures ", failures)
	quit(1 if failures else 0)

func split_axles(weak: int, lifted: bool) -> void:
	var pad := road.get_child(weak) as CollisionShape3D
	await start(0)
	if lifted:
		pad.disabled = true
	else:
		pad.set_meta("surface", "ice")
	car.set_command(0, 1, 0, 0)
	# Sample before the unsupported end falls and the body pitches over.
	await ticks(6)
	var low := car.wheels[weak * 2]
	var high := car.wheels[2 - weak * 2]
	var strong_nm := high.axle_torque_nm + car.wheels[3 - weak * 2].axle_torque_nm
	var weak_nm := low.axle_torque_nm + car.wheels[weak * 2 + 1].axle_torque_nm
	print("Weak axle ", weak, " ", low.surface, " strong/weak Nm ", strong_nm, "/", weak_nm)
	check(high.surface == "dry" and low.surface == ("air" if lifted else "ice"), "Pad setup")
	check(strong_nm > 900 and strong_nm > 3 * weak_nm, "AWD torque transfer")
	if lifted:
		check(absf(weak_nm) < 0.01, "Unloaded axle disconnected")
	pad.disabled = false
	pad.set_meta("surface", "dry")
	await start(0)
	car.set_command(0, 1, 0, 0)
	await ticks(12)
	var front := car.wheels[0].axle_torque_nm + car.wheels[1].axle_torque_nm
	var rear := car.wheels[2].axle_torque_nm + car.wheels[3].axle_torque_nm
	check(front > 0 and is_equal_approx(front / (front + rear), car.spec.front_drive), "Nominal split restored")

func protect_downshift() -> void:
	await start(0)
	car.gear = 2
	for wheel in car.wheels:
		wheel.omega = 0.95 * car.spec.redline * TAU / (60 * car.spec.final_drive * car.spec.ratios[2])
	car._powertrain(1.0 / HZ, 4.0, 0.0)
	check(car.gear == 2, "Spinning wheels must prevent an unsafe automatic downshift")
	for wheel in car.wheels:
		wheel.omega = 4.0 / wheel.rest.y
	car._powertrain(1.0 / HZ, 4.0, 0.0)
	check(car.gear == 1, "Downshift after wheel speed recovers")
