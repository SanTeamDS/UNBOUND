extends RefCounted

## Electronic driving aids are post-processors. The base tire and rack
## calculations must remain valid when every strength is zero.

const Wheel := preload("Wheel.gd")
const Budget := preload("NormalCornerBudget.gd")

# Remaining longitudinal fraction of the contact circle. Last tick's
# lateral force is compared with this tick's load, including water lift.
static func longitudinal_room(wheel: Wheel) -> float:
	if not wheel.grounded or wheel.limit_n <= 0.0:
		return 0.0
	var side := absf(wheel.force.y) / wheel.limit_n
	return sqrt(maxf(0.0, wheel.contact.available * wheel.contact.available - side * side))

# Electronic torque targets only. These never enter the contact force solver.
static func wheel_budget(wheel: Wheel, gear: int, comfort: bool, onset: float, gain: float, road := true) -> float:
	var demand := absf(wheel.side_response)
	var reserve := 0.96 if comfort else lerpf(0.72, 0.98, smoothstep(0.72, 1.4, demand))
	var rolling := smoothstep(5.0, 11.0, absf(wheel.longitudinal))
	var target := 0.76 if comfort else 0.66
	if comfort and wheel.tire_kind == 0 and wheel.surface == "dry":
		target = lerpf(0.70, target, smoothstep(0.0, 0.1, wheel.road_wetness))
	reserve = lerpf(reserve, minf(reserve, target), rolling * (1.0 - smoothstep(1.05, 1.55, demand)))
	if gain > 0.0:
		reserve = Budget.lateral_reserve(reserve, demand, gain)
	var fraction := sqrt(1.0 - reserve * minf(1.0, demand * demand))
	# Flex is a request, not the force at the patch. Blend in measured
	# headroom on rolling turns, backing out as sideslip or spin grows.
	if road and gear > 0 and wheel.grounded and wheel.paved and wheel.hydro <= 0.0:
		var rolling_turn := smoothstep(10.0, 16.0, wheel.longitudinal) * smoothstep(0.18, 0.70, demand)
		var margin := 1.0 - smoothstep(0.10, 0.16, absf(wheel.slip_angle))
		margin *= 1.0 - smoothstep(0.10, onset + 0.02, wheel.slip)
		var room := longitudinal_room(wheel)
		var blend := 0.40 * rolling_turn * margin * (1.0 - 0.75 * wheel.road_wetness)
		fraction = lerpf(fraction, maxf(fraction, room), blend)
	var capacity := wheel.limit_n * wheel.rest.y * fraction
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


# Permit productive slip while rolling through a bend. Ramp to the
# original braking demand before the axle spin limiter is fully active.
static func corner_brake(wheel: Wheel, slip: float, onset: float) -> float:
	if not wheel.paved or not wheel.grounded or wheel.hydro > 0.0:
		return 1.0
	var turn := smoothstep(0.06, 0.32, absf(wheel.side_response)) * smoothstep(8.0, 15.0, wheel.longitudinal)
	var room := longitudinal_room(wheel)
	var release := turn * smoothstep(0.18, 0.72, room)
	# The front contact also has to steer. Preserve more of its margin.
	release *= 0.12 if wheel.rest.z < 0.0 else 0.78 - 0.48 * wheel.road_wetness
	var target := minf(0.110, onset * 0.80) * lerpf(0.60, 1.0, room)
	return 1.0 - release * (1.0 - smoothstep(target, target + 0.04, slip))

# In a stable arc body sideslip alone need not demand full power reduction.
# Retain the full intervention when rear lateral grip or yaw is critical.
static func corner_cut(cut: float, beta: float, rear_angle: float, yaw_error: float,
		left: Wheel, right: Wheel) -> float:
	if cut <= 0.0 or not left.paved or not right.paved or maxf(left.hydro, right.hydro) > 0.0:
		return cut
	var room := minf(longitudinal_room(left), longitudinal_room(right))
	var stable := smoothstep(0.20, 0.60, room) * (1.0 - smoothstep(0.08, 0.14, absf(beta)))
	stable *= 1.0 - smoothstep(0.12, 0.20, maxf(left.slip, right.slip))
	stable *= (1.0 - smoothstep(0.11, 0.17, rear_angle)) * (1.0 - smoothstep(0.07, 0.22, absf(yaw_error)))
	return cut * (1.0 - 0.55 * stable)
