extends SceneTree

var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var stage := preload("res://lab/DrivingStage.tscn").instantiate()
	stage.get_node("Floor").collision_layer = 33
	stage.get_node("Floor").collision_mask = 16
	root.add_child(stage)
	print("mode,wet,steer,tcs,kmh,beta_deg,drive_nm,cut_ticks,yaw_deg")
	for mode in [0, 3, 1]:
		for water in [0.0, 0.85]:
			for turn in [0.5, 1.0]:
				for aid in [2, 3, 1]:
					await trial(mode, water, turn, aid)
	quit(int(failed))

func trial(mode: int, water: float, turn: float, aid: int) -> void:
	var car := preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.position.y = 0.15
	car.set_drive_mode(mode)
	root.add_child(car)
	car.set_road_wetness(water)
	for i in 90:
		await physics_frame
	car.set_command(0, 1, 0, 0)
	for i in 600:
		await physics_frame
		if car.linear_velocity.length() * 3.6 >= 40:
			break
	# All three settings enter the turn at the same speed and wheel slip.
	car.set_assists({"aid_tcs": aid})
	var peak := 0.0
	var drive := 0.0
	var cuts := 0
	var yaw := 0.0
	if absf(car.linear_velocity.length() * 3.6 - 40) > 1:
		failed = true
	for tick in 180:
		car.set_command(turn * minf(1, (tick + 1) / 24.0), 1, 0, 0)
		await physics_frame
		var v: Vector3 = car.global_basis.inverse() * car.linear_velocity
		peak = maxf(peak, absf(rad_to_deg(atan2(v.x, -v.z))))
		yaw += rad_to_deg(car.angular_velocity.y) / 60.0
		cuts += int(car.traction_control)
		for wheel in car.wheels:
			drive += wheel.axle_torque_nm / 180.0
	var speed: float = car.linear_velocity.length() * 3.6
	print("%d,%.2f,%.1f,%d,%.2f,%.2f,%.1f,%d,%.2f" % [mode, water, turn, aid, speed, peak, drive, cuts, yaw])
	if not is_finite(speed) or (aid == 1 and cuts != 0):
		failed = true
	# ESC remains enabled in this matrix. A free Drift run has its own test.
	var max_angle := 9.0 if aid != 1 else [16.0, 30.0, 180.0, 22.0][mode] as float
	if peak > max_angle or absf(yaw) < 30:
		push_error("Lost cornering control")
		failed = true
	if mode == 0 and aid != 1 and turn == 1.0 and water == 0.0:
		if speed < 49.0 or drive < 1800.0 or (aid == 3 and drive < 1970.0):
			push_error("Comfort cut too much drive on dry asphalt")
			failed = true
	car.free()
