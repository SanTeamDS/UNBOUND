extends RefCounted

## Electronic driving aids are post-processors. The base tire and rack
## calculations must remain valid when every strength is zero.

const Wheel := preload("Wheel.gd")
const Budget := preload("../core/NormalCornerBudget.gd")

# Electronic torque targets only. These never enter the contact force solver.
static func wheel_budget(wheel: Wheel, gear: int, comfort: bool, onset: float, gain: float) -> float:
	var demand := absf(wheel.side_response)
	var reserve := 0.96 if comfort else lerpf(0.72, 0.98, smoothstep(0.72, 1.4, demand))
	var rolling := smoothstep(5.0, 11.0, absf(wheel.longitudinal))
	var target := 0.76 if comfort else 0.66
	if comfort and wheel.tire_kind == 0 and wheel.surface == "dry":
		target = lerpf(0.70, target, smoothstep(0.0, 0.1, wheel.road_wetness))
	reserve = lerpf(reserve, minf(reserve, target), rolling * (1.0 - smoothstep(1.05, 1.55, demand)))
	if gain > 0.0:
		reserve = Budget.lateral_reserve(reserve, demand, gain)
	var capacity := wheel.limit_n * wheel.rest.y * sqrt(1.0 - reserve * minf(1.0, demand * demand))
	var spin := (wheel.omega * wheel.rest.y - wheel.longitudinal) * signi(gear) / maxf(9.0, absf(wheel.longitudinal))
	return capacity * (1.0 - 0.8 * smoothstep(onset, onset + 0.15, spin))

static func tcs_torque(requested: float, capacity: float, strength: float) -> float:
	if requested <= 0.0 or strength <= 0.0:
		return requested
	# Allow a finite excess for soft TCS, even on a very powerful engine.
	var excess := maxf(requested - capacity, 0.0)
	var allowance := minf(excess, 0.22 * maxf(capacity, 0.0))
	return requested - excess + allowance * (1.0 - strength)

static func spin_brake(motor: float, capacity: float, slip: float, strength: float) -> float:
	return strength * maxf(0.0, motor - capacity) * smoothstep(0.04, 0.12, slip)

static func yaw_brake(error: float, speed: float, threshold: float, strength: float) -> float:
	return strength * signf(error * speed) * clampf((absf(error) - threshold) * 1.1, 0, 1)

static func esc_cut(beta: float, rear_slip: float, speed: float,
		threshold: float, strength: float) -> float:
	var moving := maxf(smoothstep(7.0, 11.0, speed),
			smoothstep(0.13, 0.22, rear_slip))
	var onset := threshold * 0.24
	return 0.96 * smoothstep(onset, onset + 0.08, absf(beta)) * moving * clampf(strength, 0.0, 1.0)

static func countersteer(beta: float, yaw: float, slide: float,
		profile_strength: float, assist_strength: float, handbrake: float) -> float:
	var target := (beta + yaw * 0.16) * slide * profile_strength * (1.0 - handbrake * 0.45)
	return clampf(target, -0.38, 0.38) * clampf(assist_strength, 0.0, 1.0)
