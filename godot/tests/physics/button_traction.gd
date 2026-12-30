extends SceneTree

const Sport := preload("res://vehicles/unbound/core/Sport.tscn")
const Car := preload("res://vehicles/unbound/core/VehicleController.gd")
const Driver := preload("res://vehicles/unbound/core/DriverInput.gd")
const HZ := 60
const STEPS := 180
var output: FileAccess
var failed := false
var release := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 2 or (args.size() == 2 and args[1] != "release") or Engine.physics_ticks_per_second != HZ:
		push_error("Supply CSV path and optional release after -- and use 60 Hz physics.")
		quit(2)
		return
	release = args.size() == 2
	output = FileAccess.open(args[0] if not args.is_empty() else "user://button_traction.csv", FileAccess.WRITE)
	if output == null:
		push_error("Cannot open traction CSV.")
		quit(2)
		return
	output.store_line("surface,entry_kmh,target,tick,kmh,gear,command,rack_deg,beta_deg,yaw_deg_s,raw_nm,start_nm,esc_nm,tcs_nm,drive_nm,esc_brake_nm,tcs_brake_nm,service_brake_nm,rear_slip,rear_alpha_deg,front_alpha_deg,fx_n,contacts,corner_gain")
	var pad := StaticBody3D.new()
	pad.collision_layer = 33
	pad.set_meta("surface", "dry")
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(500, 2, 500)
	shape.position.y = -1.0
	pad.add_child(shape)
	root.add_child(pad)
	for surface in ["dry", "wet"]:
		for entry in [0, 25]:
			for target in [0.0, -0.5, 0.5, -1.0, 1.0]:
				await drive(surface, entry, target)
	output.flush()
	failed = failed or output.get_error() != OK
	output.close()
	quit(int(failed))

func speed(car: Car) -> float:
	return car.linear_velocity.slide(Vector3.UP).length() * 3.6

func drive(surface: String, entry: int, target: float) -> void:
	var car: Car = Sport.instantiate()
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.position.y = 0.15
	root.add_child(car)
	car.set_drive_mode(3)
	car.set_assists({})
	car.set_road_wetness(float(surface == "wet"))
	var driver := Driver.new()
	driver.vehicle = car
	for tick in 90:
		await physics_frame
	if entry > 0:
		for tick in 900:
			var error := entry - speed(car)
			if absf(error) < 0.18 and car.gear == 1 and car.shift_time <= 0.0:
				break
			car.set_command(0.0, clampf(0.055 + error * 0.045, 0.0, 0.65), 0.0, 0.0, false)
			await physics_frame
	if absf(speed(car) - entry) > 0.25 or car.gear != 1 or car.wheels.any(func(wheel): return not wheel.grounded):
		push_error("Invalid traction entry %s %d %.1f (%.2f km/h, gear %d)." % [surface, entry, target, speed(car), car.gear])
		failed = true
	for tick in range(STEPS + 1):
		var values := sample(car)
		output.store_csv_line(PackedStringArray([surface, entry, target, tick] + values))
		# Compare the launch before either test releases the button. A fast
		# straight launch must not pass in place of the requested turn.
		if entry == 0 and surface == "dry" and absf(target) == 1.0 and tick == 66:
			if speed(car) < 20.0 or -target * car.angular_velocity.y < 0.8:
				push_error("Slow launch or loss of steering under power.")
				failed = true
		if entry == 25 and surface == "dry" and absf(target) == 1.0 and tick <= 30:
			var front := maxf(absf(car.wheels[0].slip_angle), absf(car.wheels[1].slip_angle))
			if front > deg_to_rad(12.0) or (tick == 30 and (speed(car) < 29.75 or -target * car.angular_velocity.y < 0.9)):
				push_error("Excessive front slip or insufficient acceleration and turn-in at 25 km/h.")
				failed = true
				break
		if tick <= 90 and car.wheels.any(func(w): return absf(w.slip) > 0.20):
			push_error("Excessive slip during button acceleration.")
			failed = true
			break
		if not car.position.is_finite() or not car.linear_velocity.is_finite() or car.wheels.any(func(w): return not w.grounded):
			push_error("Invalid traction result or lost contact.")
			failed = true
			break
		if tick < STEPS:
			# Same digital rise and speed blend as keyboard/touch. Half input
			# intentionally caps the target at 0.5 for a controlled comparison.
			var command := 0.0 if release and tick >= STEPS / 2 else target
			driver.steer = driver._digital_steer(command, 1.0 / HZ, driver._speed_blend())
			car.set_command(driver.steer, 1.0, 0.0, 0.0, false)
			await physics_frame
	driver.free()
	car.free()

func sample(car: Car) -> Array:
	var trace := car.torque_trace
	var local_velocity := car.global_basis.inverse() * car.linear_velocity
	var yaw := car.angular_velocity.dot(car.global_basis.y)
	var drive_nm := 0.0
	var esc_brake_nm := 0.0
	var tcs_brake_nm := 0.0
	var service_brake_nm := 0.0
	var rear_slip := 0.0
	var rear_alpha := 0.0
	var front_alpha := 0.0
	var fx := 0.0
	var contacts := 0
	for index in 4:
		var wheel := car.wheels[index]
		drive_nm += wheel.axle_torque_nm
		esc_brake_nm += wheel.esc_brake_nm
		tcs_brake_nm += wheel.tcs_brake_nm
		service_brake_nm += wheel.driver_brake_nm
		fx += wheel.force.x
		contacts += int(wheel.grounded)
		if index >= 2:
			rear_slip = maxf(rear_slip, absf(wheel.slip))
			rear_alpha = maxf(rear_alpha, absf(wheel.slip_angle))
		else:
			front_alpha = maxf(front_alpha, absf(wheel.slip_angle))
	return [speed(car), car.gear, car.steer, rad_to_deg(car.steering),
		rad_to_deg(atan2(local_velocity.x, maxf(1.0, -local_velocity.z))), rad_to_deg(yaw),
		trace.x, trace.y, trace.z, trace.w, drive_nm, esc_brake_nm, tcs_brake_nm, service_brake_nm,
		rear_slip, rad_to_deg(rear_alpha), rad_to_deg(front_alpha), fx, contacts, car._normal_corner_gain]
