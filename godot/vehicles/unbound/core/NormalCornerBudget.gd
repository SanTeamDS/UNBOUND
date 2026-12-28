extends RefCounted
## QA-only Normal/RWD low-speed corner budget; no friction increase.
static func gain(speed: float, driver: float, steer_rack: float, beta: float,
		yaw_error: float, rear_alpha: float) -> float:
	var beta_start := lerpf(0.16, 0.08, smoothstep(4.0, 9.0, speed))
	return smoothstep(0.4, 0.9, driver) \
		* smoothstep(0.04, 0.2, steer_rack) \
		* smoothstep(0.5, 2.0, speed) \
		* (1.0 - smoothstep(11.0, 14.0, speed)) \
		* (1.0 - smoothstep(beta_start, beta_start + 0.09, absf(beta))) \
		* (1.0 - smoothstep(0.12, 0.42, absf(yaw_error))) \
		* (1.0 - smoothstep(0.16, 0.29, absf(rear_alpha)))

static func advance(current: float, target: float, dt: float) -> float:
	# Return the stock safety reserve immediately on loss of the guard.
	# Adding authority takes at least 1/3 s (no sudden torque step on turn-in).
	return minf(clampf(target, 0.0, 1.0), clampf(current, 0.0, 1.0) + maxf(dt, 0.0) * 3.0)

static func lateral_reserve(stock: float, demand: float, relief: float) -> float:
	# Trade at most 10% of protected lateral force amplitude, not mu or Fx.
	var trade := 0.10 * clampf(relief, 0.0, 1.0) * smoothstep(0.80, 1.20, absf(demand))
	var keep := 1.0 - trade
	return stock * keep * keep
