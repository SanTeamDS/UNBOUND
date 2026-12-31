extends "res://tests/physics/maneuvers.gd"

# Same circular lane, same entry speed and same finish line for all runs.
# The virtual driver observes position and velocity only. No force overrides.
var output: FileAccess

func run() -> void:
	var args := OS.get_cmdline_user_args()
	output = FileAccess.open(args[0] if args.size() else "user://corner_exit.csv", FileAccess.WRITE)
	if not output or Engine.physics_ticks_per_second != HZ:
		quit(2)
		return
	output.store_line("model,mode,wet,side,gas,radius,entry_kmh,exit_kmh,time,max_error_m,end_error_m,peak_beta,peak_spin,tcs_brake,esc_brake,esc_cut,tcs_cut,drive_nm")
	var pad := CollisionShape3D.new()
	pad.shape = BoxShape3D.new()
	pad.shape.size = Vector3(1000, 2, 1000)
	pad.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(pad)
	root.add_child(road)
	for model in ["VehicleSpec", "Hatch", "Offroad"]:
		for mode in ([0, 1, 3] if model == "VehicleSpec" else [3]):
			for wet in [0.0, 1.0]:
				for gas in [1.0, 0.6, 0.3]:
					await trial(model, mode, wet, gas, 1, 90.0)
				await trial(model, mode, wet, 1.0, -1, 90.0)
	for mode in [1, 3]:
		for side in [-1, 1]:
			await trial("VehicleSpec", mode, 0.0, 1.0, side, 45.0, 45.0)
	output.flush()
	check(output.get_error() == OK, "Write corner samples")
	output.close()
	print("Corner exit failures ", failures)
	quit(int(failures > 0))

func trial(model: String, mode: int, wet: float, gas: float, side: int, radius: float, speed_kmh := 60.0) -> void:
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
	root.add_child(car)
	await start(speed_kmh / 3.6, mode, wet)
	var entry := car.linear_velocity.length() * 3.6
	var origin := car.position
	var peak_error := 0.0
	var peak_beta := 0.0
	var spin := 0.0
	var brake := Vector2.ZERO
	var cuts := Vector2.ZERO
	var motor := 0.0
	var command := 0.0
	var distance := 0.0
	var radial := 0.0
	var elapsed := 0.0
	var exit_speed := entry
	var valid := true
	var count := 0
	var length := 25.0 if radius >= 90.0 else 18.0
	for i in 180:
		var v := car.linear_velocity
		var point := car.position - origin
		var theta := atan2(-point.z, radius - side * point.x)
		var heading := atan2(side * v.x, -v.z)
		var error := theta - heading
		var request := (0.14 + 0.00060 * v.length_squared()) * 90.0 / radius + 5.0 * error + 0.27 * radial
		command = move_toward(command, clampf(request, 0, 1), 0.18)
		car.set_command(side * command, gas, 0, 0)
		await physics_frame
		count += 1
		point = car.position - origin
		var offset := Vector2(radius - side * point.x, -point.z)
		radial = offset.length() - radius
		peak_error = maxf(peak_error, absf(radial))
		peak_beta = maxf(peak_beta, absf(beta()))
		for wheel in car.wheels:
			valid = valid and wheel.grounded and wheel.force.length() <= wheel.limit_n * 1.001
			brake += Vector2(wheel.tcs_brake_nm, wheel.esc_brake_nm)
			motor += wheel.axle_torque_nm
			spin = maxf(spin, wheel.slip)
		var trace := car.torque_trace
		cuts += Vector2(trace.y - trace.z, trace.z - trace.w)
		var next := radius * atan2(offset.y, offset.x)
		if next >= length:
			var frac := (length - distance) / (next - distance)
			elapsed = (i + frac) / HZ
			exit_speed = lerpf(v.length(), car.linear_velocity.length(), frac) * 3.6
			break
		distance = next
	var label := "%s %d wet %.1f pedal %.1f side %d" % [model,mode,wet,gas,side]
	check(valid and elapsed > 0 and absf(entry - speed_kmh) < 1.0, label + " invalid contact or entry")
	check(peak_error < 1.0 and peak_beta < 9.0, label + " path or yaw")
	if model == "VehicleSpec" and gas == 1.0 and radius == 90.0:
		check(spin < 0.18, label + " excessive traction slip")
		if wet == 0.0:
			check(brake.x / count < 300.0, label + " excessive TCS braking")
			check(exit_speed > (82.5 if mode == 0 else 81.0), label + " weak exit")
	output.store_csv_line(PackedStringArray([model,mode,wet,side,gas,radius,entry,exit_speed,elapsed,peak_error,radial,peak_beta,spin,
			brake.x/count,brake.y/count,cuts.x/count,cuts.y/count,motor/count]))
	output.flush()
	car.free()
