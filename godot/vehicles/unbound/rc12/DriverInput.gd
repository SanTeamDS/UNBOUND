extends "../core/DriverInput.gd"

func _digital_steer(target: float, dt: float, blend := 0.0) -> float:
	# Consume only the time needed to cross neutral at the faster return rate.
	var center_rate := return_rate * 1.35
	if is_zero_approx(target):
		return move_toward(steer, 0.0, dt * center_rate)
	var current := steer
	if current * target < 0.0:
		var reversal := maxf(center_rate, steer_rate * 2.0)
		var crossing := absf(current) / reversal
		if dt <= crossing:
			return move_toward(current, 0.0, dt * reversal)
		dt -= crossing
		current = 0.0
	# Soften taps near centre, then restore the normal rate on a sustained press.
	var gain := 1.0 - 0.5 * blend * (1.0 - smoothstep(0.0, 0.45, absf(current)))
	var rate := 1.25
	if is_instance_valid(vehicle) and &"drive_mode" in vehicle and vehicle.drive_mode in [0,3] and vehicle.speed_enabled:
		# Digital steering takes a finite time to wind on. Sharpen parking
		# and urban turn-in without speeding tiny high-speed taps.
		var v: Vector3 = vehicle.linear_velocity
		var speed := Vector2(v.x,v.z).length()
		rate = lerpf(1.65 if vehicle.drive_mode == 0 else 1.75, 1.25, smoothstep(8.0, 20.0, speed))
		if vehicle.spec.offroad and vehicle.drive_mode == 3:
			rate = lerpf(rate,1.25,smoothstep(5.5,8.5,speed))
	return move_toward(current, target, dt * steer_rate * rate * gain)
