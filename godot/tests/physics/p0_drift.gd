extends "res://tests/physics/maneuvers.gd"

func run() -> void:
	check(Engine.physics_ticks_per_second == HZ, "Expected 60 Hz")
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.collision_layer = 33
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.road_mask = 32
	root.add_child(car)
	for side in [1,-1]:
		await drift(side)
	for side in [1,-1]:
		await drift(side, true)
	print("Drift failures ", failures)
	quit(1 if failures else 0)

# Only the rolling start sets body and wheel speeds. From here on the driver
# sees the previous sample and controls the car solely through set_command.
func drift(side: int, direct := false) -> void:
	# This driver supplies its own closed-loop correction. Test the raw rack.
	car.set_assists({"aid_drift": 1})
	if direct:
		var off := {}
		for key in car.assist_defaults(3):
			off["aid_" + key] = 1
		car.set_assists(off)
		car.set_manual(true)
	await start(18.0, 3 if direct else 2)
	var held := 0
	var longest := 0
	var peak := 0.0
	var rebound := 0.0
	var heading := 0.0
	var settled := 0
	var interventions := 0
	var invalid_profile := 0
	var bad_surface := 0
	var shifts := 0
	var counter_ticks := 0
	const EXIT := 240
	const END := EXIT + 150
	for i in range(-29, END):
		var angle := -beta() * side
		var yaw := -car.angular_velocity.y * side
		var steer := 0.75
		var gas := 0.0
		var pull := i >= 0 and i < 12
		if i >= EXIT:
			steer = clampf(-deg_to_rad(angle) * 2.7 - yaw * 0.4, -1, 1)
		elif i >= 5:
			# Catch the rear, then modulate power around a 20 degree target.
			var error := angle - 20.0
			steer = clampf(-0.49 - 0.041 * error - 0.47 * (yaw - 0.55), -1, 1)
			if i >= 12:
				gas = clampf(0.9 - 0.02 * error, 0, 1)
		if direct:
			# Test driver controls a target road-wheel angle through the
			# progressive rack. No changes to the production steering state.
			var degrees := 6.0
			if i >= EXIT:
				degrees = -angle - 6.0 * yaw
			elif i >= 5:
				degrees = -angle + 9.0 - 10.0 * (yaw - 0.55) - 0.35 * (angle - 20.0)
			steer = signf(degrees) * pow(minf(1.0, absf(degrees) / car.spec.steering_deg), 0.38)
		car.set_command(steer * side, gas, 0, float(pull))
		await physics_frame
		angle = -beta() * side
		peak = maxf(peak, angle)
		rebound = maxf(rebound, -angle)
		var assisted := car.traction_control or not is_zero_approx(car.stability) \
				or not is_zero_approx(car.correction) or not is_zero_approx(car.drift_control._angle)
		var dry := true
		for wheel in car.wheels:
			dry = dry and wheel.grounded and wheel.surface == "dry"
			assisted = assisted or (not pull and wheel.brake_request_nm > 0.001)
		bad_surface += int(not dry)
		interventions += int(assisted)
		invalid_profile += int(car.drive_mode != (3 if direct else 2) or car.abs_enabled == direct or car.speed_enabled == direct or car.tcs_enabled \
				or car.stability_enabled or car.start_enabled or car.counter_enabled \
				or car.drift_enabled or car.parking_enabled or car.split_enabled)
		if gas > 0:
			heading -= side * car.angular_velocity.y / HZ
			shifts += int(car.shift_time > 0 or car.gear != 2)
			counter_ticks += int(steer < 0)
		held = held + 1 if gas > 0 and angle >= 12 and angle <= 32 else 0
		longest = maxi(longest, held)
		if i >= EXIT:
			var stable := absf(angle) < 1 and absf(car.angular_velocity.y) < 0.05
			settled = settled + 1 if stable else 0

	var label := "right" if side > 0 else "left"
	if direct: label += " Normal OFF"
	var speed := -car.linear_velocity.dot(car.global_basis.z)
	print("%s held %d (%.3f s) peak %.3f rebound %.3f heading %.2f counter %d" % [
		label, longest, float(longest) / HZ, peak, rebound, rad_to_deg(heading), counter_ticks])
	print("stable tail %d recovery %.3f s exit %.3f m/s beta %.6f yaw %.7f" % [
		settled, float(END - EXIT - settled) / HZ, speed, beta(), car.angular_velocity.y])
	print("profile violations %d interventions %d shifts %d off dry %d" % [
		invalid_profile, interventions, shifts, bad_surface])
	check(invalid_profile == 0 and interventions == 0, label + " unexpected aids")
	check(bad_surface == 0 and shifts == 0, label + " surface or gear")
	check(longest > 2.4 * HZ and peak < 40 and heading > 0.65, label + " sustained drift")
	check(settled >= HZ and rebound < 6 and speed > 15, label + " recovery")
