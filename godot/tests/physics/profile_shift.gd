extends "res://tests/physics/p0_profiles.gd"

# Start each shift with the same pedal history. Switch profiles while
# the pressure plate is filling, then compare actual hub torque every tick.
func run() -> void:
	var stage := preload("res://lab/DrivingStage.tscn").instantiate()
	stage.get_node("Floor").collision_layer = 33
	stage.get_node("Floor").collision_mask = 16
	root.add_child(stage)
	for aid in AIDS:
		disabled["aid_" + aid] = 1
	for surface in ["dry", "wet"]:
		reference.clear()
		for mode in 4:
			key = ["Sport", surface, "Normal"]
			await spawn(true)
			car.set_manual(true)
			car.gear = 1
			rolling(10.0)
			car.set_command(0, 1, 0, 0)
			for i in 12:
				await physics_frame
			check(car.shift_manual(1), "manual upshift")
			var peak := 0.0
			for i in 36:
				if i == 3:
					key[2] = MODES[mode]
					car.set_drive_mode(mode)
					check(car.shift_time > 0 and not flags().has(true), "shift setup")
				await physics_frame
				var torque := car.wheels[2].axle_torque_nm + car.wheels[3].axle_torque_nm
				peak = maxf(peak, torque)
				check(car.gear == 2 and is_equal_approx(car.engine_demand, 1.0), "gear or demand")
				if mode == 0:
					reference.append(torque)
				else:
					check(absf(torque - reference[i]) < 0.01, "torque changed at tick " + str(i))
			check(peak > 1000 and car.shift_time == 0, "power did not return")
			car.free()
	print("Profile shift failures ", failures)
	quit(int(failures > 0))
