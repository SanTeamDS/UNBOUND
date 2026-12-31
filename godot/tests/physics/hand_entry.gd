extends "res://tests/physics/maneuvers.gd"

var output: FileAccess

func run() -> void:
	var args := OS.get_cmdline_user_args()
	output = FileAccess.open(args[0] if args.size() else "user://hand_entry.csv", FileAccess.WRITE)
	if not output or Engine.physics_ticks_per_second != HZ:
		quit(2)
		return
	output.store_line("wet,speed,counter,align,duration,peak,reverse,entry_yaw,release_yaw,held,tail")
	var pad := CollisionShape3D.new()
	pad.shape = BoxShape3D.new()
	pad.shape.size = Vector3(1000, 2, 1000)
	pad.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(pad)
	root.add_child(road)
	for wet in [1.0, 0.0]:
		for speed in [10, 16]:
			for aids in [[0,0], [3,3], [2,2], [3,2], [2,3], [0,3]]:
				for duration in [15, 30]:
					await trial(wet, speed, aids, duration)
	output.flush()
	check(output.get_error() == OK, "Write report")
	output.close()
	print("Entry failures ", failures)
	quit(int(failures > 0))

func trial(wet: float, speed: int, aids: Array, duration: int) -> void:
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	car.set_assists({"aid_counter":aids[0], "aid_drift":aids[1]})
	await start(speed, 2, wet)
	var peak := 0.0
	var reverse := 0.0
	var entry := 0.0
	var after := 0.0
	var held := 0
	var tail := 0.0
	var release := 18 + duration
	for tick in 240:
		var pull := tick >= 18 and tick < release
		car.set_command(1 if tick < release + 12 else 0, 1 if tick < 120 and not pull else 0, 0, float(pull))
		await physics_frame
		var v := car.global_basis.inverse() * car.linear_velocity
		var angle := -rad_to_deg(atan2(v.x,-v.z))
		var yaw := -rad_to_deg(car.angular_velocity.y)
		peak = maxf(peak, angle)
		reverse = maxf(reverse, -angle)
		if pull:
			entry = maxf(entry, yaw)
		elif tick >= release and tick < release + 18:
			after = maxf(after, yaw)
		held += int(angle >= 10 and angle <= 38)
		if tick >= 220:
			tail = maxf(tail, absf(angle))
	var label := "wet %s speed %s aids %s ticks %s" % [wet, speed, aids, duration]
	check(peak < 42 and reverse < 8 and tail < 2, label + " spin or rebound")
	check(entry < 110 and after < 110 and held >= 15, label + " abrupt or suppressed entry")
	output.store_csv_line(PackedStringArray([wet,speed,aids[0],aids[1],duration,peak,reverse,entry,after,held,tail]))
	output.flush()
	car.free()
