extends RefCounted

# Normalized commands before per-wheel ABS. Speed in m/s, sideslip in radians.
var pressure := 0.0
var parking := 0.0
var _reverse := 0.0
var _entry := 0.0
var _pulled := false

func reset() -> void:
	pressure = 0.0
	parking = 0.0
	_reverse = 0.0
	_entry = 0.0
	_pulled = false

# Applied after update, before ABS. A front-drive car cannot keep its
# rear wheels sliding with engine torque. Fade a short tap while the
# driver keeps turning under power, never extend a sustained pull.
func drift_entry(dt: float, speed: float, beta: float, steer: float, drive: float,
		front_drive: float, strength: float) -> void:
	var pressed := parking > 0.5
	var fade_speed := smoothstep(9.0, 13.0, speed) if front_drive == 1.0 else smoothstep(8.0, 10.0, speed)
	var window := smoothstep(3.0, 5.0, speed) * (1.0 - fade_speed)
	if strength <= 0.0 or window <= 0.0 or pressure > 0.0:
		_entry = 0.0
	elif front_drive == 1.0:
		if pressed and not _pulled and absf(steer) > 0.5:
			# Faster entries need less time to develop yaw.
			_entry = signf(steer) * lerpf(0.51, 0.30, smoothstep(7.5, 10.0, speed))
		if _entry * steer <= 0.0 or absf(beta) >= 0.15 or (not pressed and drive <= 0.15):
			_entry = 0.0
		if not pressed:
			_entry = clampf(_entry, -0.36, 0.36)
		_entry = move_toward(_entry, 0.0, dt)
		if not pressed:
			var fade := smoothstep(0.0, 0.07, absf(_entry)) * smoothstep(0.1, 0.5, absf(steer))
			fade *= smoothstep(0.15, 0.5, drive)
			parking = maxf(parking, 0.5 * fade * window * lerpf(0.8, 1.0, strength))
	elif front_drive == 0.0 and steer * beta > 0.0:
		# Restore rear lateral force until the old slide unwinds.
		var reversal := smoothstep(0.45, 0.85, absf(steer)) * smoothstep(0.16, 0.24, absf(beta))
		parking *= 1.0 - 0.95 * window * reversal
	_pulled = pressed

func update(dt: float, service: float, handbrake: float, speed: float, beta: float, drive_mode: int, assist := -1) -> void:
	# Reach full pressure in three ticks at 60 Hz. Release immediately so a
	# direction change or throttle command never works against residual brakes.
	var target := clampf(service, 0.0, 1.0)
	pressure = minf(target, pressure + 24.0 * maxf(dt, 0.0))
	_reverse = smoothstep(0.5, 4.0, -speed)

	# A short pull must reach the rear wheels on the very first tick.
	parking = clampf(handbrake, 0.0, 1.0)
	var soften := drive_mode != 2 if assist == -1 else assist == 1
	if soften and speed > 3.0:
		var onset := 0.09 if drive_mode == 0 else 0.115
		var slide := smoothstep(onset, onset + 0.15, absf(beta)) * smoothstep(3.0, 7.0, speed)
		parking *= 1.0 - 0.7 * slide

func bias(front_bias: float) -> float:
	# Braking in reverse transfers load to the rear axle.
	var front := clampf(front_bias, 0.0, 1.0)
	return lerpf(front, 1.0 - front, _reverse * pressure)
