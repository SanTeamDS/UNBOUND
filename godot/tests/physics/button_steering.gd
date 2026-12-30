extends SceneTree

const Sport = preload("res://vehicles/unbound/core/Sport.tscn")
const DriverScene = preload("res://vehicles/unbound/core/DriverInput.tscn")
const Car = preload("res://vehicles/unbound/core/VehicleController.gd")
const Driver = preload("res://vehicles/unbound/core/DriverInput.gd")
const DT := 1.0 / 60.0
const SAMPLES := [3, 6, 12, 24, 60, 72, 90, 120]
var output: FileAccess
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if Engine.physics_ticks_per_second != 60 or args.size() > 1:
		quit(2)
		return
	var file := args[0] if args.size() == 1 else "user://button_steering.csv"
	output = FileAccess.open(file, FileAccess.WRITE)
	if not output:
		push_error("Cannot write steering samples to " + file)
		quit(2)
		return
	output.store_line("target_kmh,entry_kmh,source,side,tick,speed_kmh,command,rack_deg,fl_deg,fr_deg,heading_deg,offset_m,yaw_dps,beta_deg,front_slip_deg,full_command_ms")
	var pad := StaticBody3D.new()
	pad.collision_layer = 33
	pad.set_meta("surface", "dry")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1500, 2, 3000)
	shape.shape = box
	shape.position.y = -1
	pad.add_child(shape)
	root.add_child(pad)
	for target in range(30, 131, 10):
		for source in ["half", "full", "button"]:
			await trial(target, source, 1)
		if target in [30, 80, 130]:
			await trial(target, "button", -1)
	for water in [0.0, 0.8]:
		for target in [60, 100, 130]:
			await trial(target, "button_reverse_wet" if water > 0 else "button_reverse_dry", 1, water)
	output.close()
	print("Sport Normal Auto button steering failures ", failures)
	quit(int(failures > 0))

func touch(driver: Driver, side: int, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.pressed = pressed
	event.position = driver.regions[1 if side > 0 else 0].get_center()
	driver._input(event)

func trial(target: int, source: String, side: int, water := 0.0) -> void:
	var car: Car = Sport.instantiate()
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.position.y = 0.15
	root.add_child(car)
	car.set_drive_mode(3)
	car.set_manual(false)
	car.set_assists({})
	car.set_road_wetness(water)
	car.set_payload(1, 60.0)
	var driver: Driver = DriverScene.instantiate()
	driver.force_touch = true
	root.add_child(driver)
	driver.set_physics_process(false)
	driver.bind_vehicle(car)
	driver.select_pad(-1)
	# Identical quarter-pedal corner for references and button trajectories.
	driver.command_sink = func(turn, _gas, _brake, _hand): car.set_command(turn, 0.25, 0, 0)
	for i in 90:
		await physics_frame
	for i in 1800:
		car.set_command(0, 0.8, 0, 0)
		await physics_frame
		if car.linear_velocity.length() * 3.6 >= target:
			break
	var entry := car.linear_velocity.length() * 3.6
	var origin := car.global_position
	var initial := car.global_basis
	var full_ms := -1.0
	var valid := absf(entry - target) < 1.0
	if source.begins_with("button"):
		touch(driver, side, true)
	for tick in range(1, 121):
		if source.begins_with("button"):
			if tick == 61:
				touch(driver, side, false)
				if source.begins_with("button_reverse"):
					touch(driver, -side, true)
			if tick == 91 and source.begins_with("button_reverse"):
				touch(driver, -side, false)
			driver._physics_process(DT)
		else:
			var command := 0.5 if source == "half" else 1.0
			car.set_command(side * command if tick <= 60 else 0.0, 0.25, 0, 0)
		if full_ms < 0 and absf(car.steer) >= 0.999:
			full_ms = tick * DT * 1000
		await physics_frame
		if tick not in SAMPLES:
			continue
		var v := car.global_basis.inverse() * car.linear_velocity
		var heading := -initial.z.signed_angle_to(car.global_basis.z, Vector3.UP)
		var offset := initial.x.dot(car.global_position - origin)
		var beta := atan2(v.x, -v.z)
		var fl := car.wheels[0]
		var fr := car.wheels[1]
		var slip := (absf(fl.slip_angle) + absf(fr.slip_angle)) * 0.5
		output.store_csv_line(PackedStringArray([target, snappedf(entry, 0.001), source, side, tick,
				snappedf(v.length() * 3.6, 0.001), snappedf(car.steer, 0.0001), snappedf(rad_to_deg(car.steering), 0.001),
				snappedf(rad_to_deg(fl.angle), 0.001), snappedf(rad_to_deg(fr.angle), 0.001),
				snappedf(rad_to_deg(heading), 0.001), snappedf(offset, 0.0001), snappedf(rad_to_deg(car.angular_velocity.y), 0.001),
				snappedf(rad_to_deg(beta), 0.001), snappedf(rad_to_deg(slip), 0.001), snappedf(full_ms, 0.1)]))
		valid = valid and v.is_finite() and fl.grounded and fr.grounded
		if tick == 60:
			valid = valid and side * offset > 0.25 and side * heading > 0.04
			if source.begins_with("button"):
				valid = valid and full_ms > 0.0
				# A held button must catch up without sacrificing the first tap.
				if target >= 100:
					valid = valid and full_ms <= 233.4
		if tick == 3 and source.begins_with("button") and target >= 100:
			valid = valid and absf(car.steer) < 0.13
		if tick == 90 and source.begins_with("button_reverse"):
			valid = valid and car.steer * side < -0.999 and car.steering * side < 0
		if tick == 120:
			valid = valid and is_zero_approx(car.steer)
	if not valid:
		failures += 1
		push_error("Invalid steering trial %s %d side %d entry %.2f" % [source, target, side, entry])
	driver.free()
	car.free()
