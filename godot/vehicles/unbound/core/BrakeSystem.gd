extends RefCounted

# Normalized commands before per-wheel ABS. Speed in m/s, sideslip in radians.
var pressure := 0.0
var parking := 0.0
var _reverse := 0.0

func reset() -> void:
	pressure = 0.0
	parking = 0.0
	_reverse = 0.0

func update(dt: float, service: float, handbrake: float, speed: float, beta: float, drive_mode: int, assist := -1) -> void:
	# Reach full pressure in three ticks at 60 Hz. Release immediately so a
	# direction change or throttle command never works against residual brakes.
	var target := clampf(service, 0.0, 1.0)
	pressure = minf(target, pressure + 24.0 * maxf(dt, 0.0))
	_reverse = smoothstep(0.5, 4.0, -speed)

	# A short pull must reach the rear wheels on the very first tick.
	parking = clampf(handbrake, 0.0, 1.0)
	var soften := drive_mode in [0, 1] if assist == -1 else assist == 1
	if soften and speed > 3.0:
		var onset := 0.09 if drive_mode == 0 else 0.115
		var slide := smoothstep(onset, onset + 0.15, absf(beta)) * smoothstep(3.0, 7.0, speed)
		parking *= 1.0 - 0.7 * slide

func bias(front_bias: float) -> float:
	# Braking in reverse transfers load to the rear axle.
	var front := clampf(front_bias, 0.0, 1.0)
	return lerpf(front, 1.0 - front, _reverse * pressure)
