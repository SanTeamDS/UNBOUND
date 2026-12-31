extends "res://tests/physics/maneuvers.gd"

var output: FileAccess

func run() -> void:
	var args := OS.get_cmdline_user_args()
	output = FileAccess.open(args[0] if args.size() else "user://drift_hold.csv", FileAccess.WRITE)
	if not output or Engine.physics_ticks_per_second != HZ:
		quit(2)
		return
	output.store_line("model,wet,speed,gas,side,peak,reverse,held,longest,exit_kmh,tail,yaw")
	var pad := CollisionShape3D.new()
	pad.shape = BoxShape3D.new()
	pad.shape.size = Vector3(1000, 2, 1000)
	pad.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(pad)
	root.add_child(road)
	for model in ["VehicleSpec", "Hatch", "Offroad"]:
		for wet in [1.0, 0.0]:
			for speed in [7, 10, 14]:
				for gas in [0.1, 0.25, 0.5, 0.75, 1.0]:
					for side in ([1] if args.has("quick") else [1, -1]):
						await trial(model, wet, speed, gas, side)
	output.flush()
	check(output.get_error() == OK, "Write report")
	output.close()
	print("Hold failures ", failures)
	quit(int(failures > 0))

func trial(model: String, wet: float, speed: int, gas: float, side: int) -> void:
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
	root.add_child(car)
	await start(speed, 2, wet)
	var peak := 0.0
	var opposite := 0.0
	var held := 0
	var streak := 0
	var longest := 0
	var exit_speed := 0.0
	var tail := 0.0
	var yaw := 0.0
	var valid := car.drift_enabled
	for i in 360:
		var pull := i >= 15 and i < 30
		car.set_command(side if i < 240 else 0, gas if i < 210 else 0.0, 0, float(pull))
		await physics_frame
		var v := car.global_basis.inverse() * car.linear_velocity
		var angle := -side * rad_to_deg(atan2(v.x, -v.z))
		valid = valid and v.is_finite() and is_finite(angle) and car.wheels.all(func(w): return w.grounded)
		peak = maxf(peak, angle)
		opposite = maxf(opposite, -angle)
		if i >= 30 and i < 210 and angle >= 10 and angle <= 38:
			held += 1
			streak += 1
			longest = maxi(longest, streak)
		else:
			streak = 0
		if i == 209:
			exit_speed = v.length() * 3.6
		if i >= 340:
			tail = maxf(tail, absf(angle))
			yaw = maxf(yaw, absf(rad_to_deg(car.angular_velocity.y)))
	var label := "%s wet %s speed %s gas %s side %s" % [model, wet, speed, gas, side]
	check(valid and peak < 40 and opposite < 15 and tail < 3 and yaw < 5, label + " unstable")
	if model == "VehicleSpec" and wet == 1 and gas >= 0.25:
		check(held >= 30, label + " no slide")
	output.store_csv_line(PackedStringArray([model,wet,speed,gas,side,peak,opposite,held,longest,exit_speed,tail,yaw]))
	output.flush()
	car.free()
