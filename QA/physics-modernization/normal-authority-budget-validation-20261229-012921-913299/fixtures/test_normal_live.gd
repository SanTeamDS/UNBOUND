extends "res://tests/physics/maneuvers.gd"
# Isolated fixture; use unchanged Sport.tscn and original maneuver base.
# UNBOUND_QA_NC=1 enables opt-in Normal budget if present. No patch on stock.
var gain_property := false
func run() -> void:
	check(Engine.physics_ticks_per_second == HZ, "Expected 60 Hz")
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	var supported := false
	for prop in car.get_property_list():
		if str(prop.name) == "experimental_normal_corner_budget":
			supported = true
	var enable := OS.get_environment("UNBOUND_QA_NC") == "1"
	check(not enable or supported, "Experimental candidate is not present")
	if supported:
		car.set("experimental_normal_corner_budget", enable)
		gain_property = true
	# Replicate same complete steering input, same bay, first gear. No mode or
	# weather switches inside a case. Reverse sign is a separate mirror trial.
	for repeat in 3:
		for turn in [0.0, -0.5, 0.5, -1.0, 1.0]:
			await trial("launch", repeat, turn, 0.0, 0.0, true)
		for turn in [-1.0, 1.0]:
			await trial("rolling", repeat, turn, 7.0, 0.0, true)
			await trial("oversteer", repeat, turn, 13.0, -turn * 3.0, false)
	# One automatic launch for compatibility with the actual player use.
	for turn in [0.0, -1.0, 1.0]:
		await trial("auto", 0, turn, 0.0, 0.0, false)
	print("NORMAL_QA_FINISH ", failures)
	quit(1 if failures else 0)

func gain_value() -> float:
	return float(car.get("_normal_corner_gain")) if gain_property else 0.0

func trial(label: String, repeat: int, turn: float, speed: float, lateral: float, hold_first: bool) -> void:
	car.set_assists({}) # exact Auto configuration
	car.set_manual(hold_first)
	await start(speed, 3, 0.0)
	check(car.drive_mode == 3 and car.tcs_enabled and car.stability_enabled and car.start_enabled, "Normal Auto mode")
	check(car.gear == 1, "Initial first gear")
	if lateral != 0.0:
		car.linear_velocity += car.global_basis.x * lateral
	var speed_series := {}
	var mean_drive := 0.0
	var mean_force := 0.0
	var mean_peak_slip := 0.0
	var peak_beta := 0.0
	var peak_slip := 0.0
	var max_excess_n := 0.0
	var peak_yaw := 0.0
	var peak_esc := 0.0
	var active_gain_frames := 0
	var escape_frames := 0
	var peak_gain_unsafe := 0.0
	var stop_at := 300
	for i in stop_at:
		# Independent 0.3s input ramp avoids comparing different rack transients.
		var steer_cmd := turn * minf(1.0,(i+1)/18.0)
		car.set_command(steer_cmd, 1.0, 0.0, 0.0)
		await physics_frame
		var v := car.global_basis.inverse() * car.linear_velocity
		var forward := -v.z
		var beta_err := absf(atan2(v.x,maxf(1.0,absf(forward))))
		var yaw := car.angular_velocity.dot(car.global_basis.y)
		peak_beta = maxf(peak_beta, rad_to_deg(beta_err))
		peak_yaw = maxf(peak_yaw, absf(yaw))
		peak_esc = maxf(peak_esc, car.esc_torque_cut)
		var rear_slip := 0.0
		var rear_nm := 0.0
		var rear_fx := 0.0
		for wheel in car.wheels:
			max_excess_n = maxf(max_excess_n, wheel.force.length() - wheel.limit_n)
		for wi in [2,3]:
			var wheel = car.wheels[wi]
			rear_slip = maxf(rear_slip, absf(wheel.slip))
			rear_nm += wheel.axle_torque_nm
			rear_fx += wheel.force.x
		peak_slip = maxf(peak_slip, rear_slip)
		if i >= 60:
			mean_peak_slip += rear_slip / (stop_at-60)
			mean_drive += rear_nm / (stop_at-60)
			mean_force += rear_fx / (stop_at-60)
		var g := gain_value()
		active_gain_frames += int(g > 0.0)
		# This is a conservative post-step check with some 1-tick latency:
		# the pure helper tests provide the exact pre-step signal invariant.
		if g > 0.0 and absf(car.esc_torque_cut) >= 0.90:
			peak_gain_unsafe = maxf(peak_gain_unsafe,g)
		if absf(car.esc_torque_cut) > 0.90:
			escape_frames += 1
		if i in [59,119,179,239,299]:
			speed_series[str(int((i+1)/60.0))] = forward
	check(max_excess_n < 0.1, "Combined tire force envelope")
	check(is_finite(peak_slip) and is_finite(mean_force) and is_finite(peak_beta), "Finite result")
	print("NORMAL_QA ", JSON.stringify({"case":label, "repeat":repeat, "turn":turn,"initial_mps":speed,"initial_lateral_mps":lateral, "manual_first":hold_first,
		"speed_forward_at_seconds":speed_series,"mean_rear_drive_nm_from_1s":mean_drive,"mean_rear_Fx_N_from_1s":mean_force,"mean_peak_rear_slip_from_1s":mean_peak_slip,
		"peak_beta_deg":peak_beta,"peak_rear_slip":peak_slip,"peak_yaw_rad_s":peak_yaw,"peak_ESC_cut":peak_esc,"ESC_gt90_ticks":escape_frames,
		"gain_active_ticks":active_gain_frames,"late_gain_at_severe_ESC_max":peak_gain_unsafe,"max_tire_force_overshoot_N":max_excess_n}))
