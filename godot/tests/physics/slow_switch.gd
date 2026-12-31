extends "res://tests/physics/maneuvers.gd"

var output: FileAccess
var buttons := false
var tap_ticks := 0

func run() -> void:
	var args := OS.get_cmdline_user_args()
	buttons = args.has("buttons")
	if args.has("tap"):
		buttons = true
		tap_ticks = 9 if args.has("brief") else 15
	output = FileAccess.open(args[0] if args.size() else "user://slow_switch.csv", FileAccess.WRITE)
	if not output or Engine.physics_ticks_per_second != HZ:
		quit(2)
		return
	output.store_line("model,wet,speed,aid,lock,gas,side,first,second,hold1,hold2,delay,peak,exit,tail,longest1,longest2")
	var pad := CollisionShape3D.new()
	pad.shape = BoxShape3D.new()
	pad.shape.size = Vector3(1000, 2, 1000)
	pad.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(pad)
	root.add_child(road)
	for model in ["VehicleSpec", "Hatch", "Offroad"]:
		if tap_ticks and model != "Hatch":
			continue
		for wet in ([1.0] if args.has("quick") else [1.0, 0.0]):
			for speed in [7, 10]:
				for aid in [3, 0, 2]:
					for lock in ([1.0] if buttons else [0.65, 1.0]):
						for gas in ([1.0] if buttons else [0.5, 1.0]):
							for side in ([1] if args.has("quick") else [1, -1]):
								await trial(model, wet, speed, aid, lock, gas, side)
	output.flush()
	check(output.get_error() == OK, "Write report")
	output.close()
	print("Switch failures ", failures)
	quit(int(failures > 0))

func trial(model: String, wet: float, speed: int, aid: int, lock: float, gas: float, side: int) -> void:
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
	root.add_child(car)
	car.set_assists({"aid_counter":aid, "aid_drift":aid})
	var driver = null
	if buttons:
		driver = preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
		car.add_child(driver)
		driver.bind_vehicle(car)
	await start(speed, 2, wet)
	var first := 0.0
	var second := 0.0
	var hold1 := 0
	var hold2 := 0
	var streak := 0
	var longest1 := 0
	var longest2 := 0
	var delay := -1
	var peak := 0.0
	var exit_speed := 0.0
	var tail := 0.0
	var valid := car.drift_enabled
	var duration := 30 if buttons else 21
	if tap_ticks:
		duration = tap_ticks
	var release1 := 18 + duration
	var release2 := 139 + duration
	for i in 330:
		var pull := (i >= 18 and i < release1) or (i >= 139 and i < release2)
		var turn := lock if i < 115 else (-lock if i < 235 else 0.0)
		if buttons:
			var direction := 2 if turn * side > 0 else 1
			driver.held_mask = (direction | 4 | (16 if pull else 0)) if i < 235 else 0
		else:
			car.set_command(side * turn, gas if i < 235 and not pull else 0.0, 0, float(pull))
		await physics_frame
		var v := car.global_basis.inverse() * car.linear_velocity
		var angle := -side * rad_to_deg(atan2(v.x, -v.z))
		valid = valid and v.is_finite() and is_finite(angle) and car.wheels.all(func(w): return w.grounded)
		peak = maxf(peak, absf(angle))
		if i == 115:
			streak = 0
		if i < 115:
			first = maxf(first, angle)
			if i >= release1 and angle >= 8 and angle <= 38:
				hold1 += 1
				streak += 1
				longest1 = maxi(longest1, streak)
			else:
				streak = 0
		elif i < 235:
			second = maxf(second, -angle)
			if angle <= -8 and delay < 0:
				delay = i - 115
			if i >= release2 and angle <= -8 and angle >= -38:
				hold2 += 1
				streak += 1
				longest2 = maxi(longest2, streak)
			else:
				streak = 0
			exit_speed = v.length() * 3.6
		if i >= 315:
			tail = maxf(tail, absf(angle))
	var label := "%s wet %s speed %s aid %s lock %s gas %s side %s" % [model,wet,speed,aid,lock,gas,side]
	check(valid and peak < 45 and tail < 5, label + " unstable")
	if tap_ticks:
		if wet == 1.0:
			check(first >= 8 and longest1 >= 10, label + " weak tap entry")
			check(delay >= 0 and longest2 >= 10, label + " weak repeat tap")
	elif wet == 1.0:
		check(delay >= 0 and longest2 >= 10, label + " missing second slide")
		if buttons and speed == 7 and model == "VehicleSpec":
			check(delay <= 75 and longest2 >= 40, label + " delayed reversal")
		if speed == 10 or model == "VehicleSpec":
			check(longest1 >= 20, label + " missing first slide")
	output.store_csv_line(PackedStringArray([model,wet,speed,aid,lock,gas,side,first,second,hold1,hold2,delay,peak,exit_speed,tail,longest1,longest2]))
	output.flush()
	car.free()
