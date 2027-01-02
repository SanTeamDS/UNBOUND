extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	for side in [-1, 1]:
		for wet in [0.0, 1.0]:
			await powered(side, wet)
			await pull(side, wet)
	print("Drift angle failures ", failures)
	quit(int(failures > 0))

func powered(side: int, wet: float) -> void:
	car.set_assists({})
	await start(16.0, 2, wet)
	var held := 0
	var peak := 0.0
	for tick in 240:
		var active := tick < 120
		car.set_command(side if active else 0, float(active), 0, 0)
		await physics_frame
		var angle := -side * beta()
		peak = maxf(peak, absf(angle))
		held += int(active and angle > 22 and angle < 38)
	print("Power ", side, " wet ", wet, " peak ", peak, " held ", held)
	check(held >= 24 and peak < 40, "Sustained angle under power")
	check(absf(beta()) < 2 and absf(car.angular_velocity.y) < 0.1, "Power exit")

func pull(side: int, wet: float) -> void:
	car.set_assists({"aid_parking":1})
	await start(16.0, 2, wet)
	var lowest := 90.0
	var aligned := false
	for tick in 33:
		var hand := tick >= 18
		car.set_command(side, float(not hand), 0, float(hand))
		await physics_frame
		if hand:
			lowest = minf(lowest, side * rad_to_deg(car.steering))
			aligned = aligned or not is_zero_approx(car.drift_control._angle)
	print("Manual pull ", side, " wet ", wet, " minimum rack ", lowest)
	check(lowest > 5 and not aligned, "Manual pull preserves driver lock")
	car.set_command(0, 0, 0, 0)
	for tick in 24:
		await physics_frame
		check(is_zero_approx(car.drift_control._angle) and is_zero_approx(car.counter_applied),
				"Auto must not countersteer after release")
	check(is_zero_approx(car.steering), "Released rack returns to neutral")
