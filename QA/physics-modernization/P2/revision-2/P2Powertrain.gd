extends RefCounted
## QA-only candidate. Inputs SI, engine rotation is unsigned; the gearbox ratio is signed.
## One instance per vehicle. Values are deliberately not production calibration.
var omega := 0.0
var _free := 0.0
var _inertia := 0.3
var _leverage := 0.0
var last_clutch_nm := 0.0
var last_axle_nm := 0.0

func reset(engine_rpm: float) -> void:
	omega = maxf(engine_rpm, 0.0) * TAU / 60.0
	_free = omega
	_leverage = 0.0
	last_clutch_nm = 0.0
	last_axle_nm = 0.0

func rpm_value() -> float:
	return omega * 60.0 / TAU

## Compute the impulse which would synchronise a free engine and the four shafts.
## The two axle sums keep the game's dynamic centre split (squared weights
## follow from kinetic energy, not from vehicle mass or number of grounded tires).
## Returns torque at ALL wheels combined, expressed in wheel coordinates.
func predict(dt: float, shaft_rad_s: float, g: float, front_share: float,
		engine_j: float, wheel_j: float, engine_net_nm: float, clutch_cap_nm: float,
		efficiency: float) -> float:
	_inertia = maxf(engine_j, 0.001)
	_free = maxf(0.0, omega + engine_net_nm * maxf(dt, 0.0) / _inertia)
	_leverage = 0.0
	if dt <= 0.0 or is_zero_approx(g) or clutch_cap_nm <= 0.0:
		return 0.0
	var slip := _free - g * shaft_rad_s
	var eta := clampf(efficiency, 0.1, 1.0)
	var k := eta if slip >= 0.0 else 1.0 / eta
	_leverage = k * g
	var f := clampf(front_share, 0.0, 1.0)
	var inv_out := (f * f + (1.0-f) * (1.0-f)) / (2.0 * maxf(wheel_j, 0.001))
	var j := slip / (1.0 / _inertia + k * g * g * inv_out)
	var hi := minf(clutch_cap_nm * dt, _free * _inertia)
	j = clampf(j, -clutch_cap_nm * dt, hi)
	return _leverage * j / dt

## Caller must pass only requested torque or a reduction toward zero. Reaction is based on
## actual applied torque, never pre-TCS/pre-ESC demand. Wheel.tire alone integrates wheels.
func commit(dt: float, requested_nm: float, limited_nm: float) -> float:
	last_axle_nm = clampf(limited_nm, minf(requested_nm, 0.0), maxf(requested_nm, 0.0)) if dt > 0.0 and not is_zero_approx(_leverage) else 0.0
	last_clutch_nm = last_axle_nm / _leverage if not is_zero_approx(_leverage) else 0.0
	omega = maxf(0.0, _free - last_clutch_nm * maxf(dt, 0.0) / _inertia)
	return last_axle_nm

## Net crank torque with passive drag, fuel cut and a bounded idle governor.
static func net_torque(rpm: float, pedal: float, full_load: float,
		coast_at_limit: float, redline: float) -> float:
	var gas := clampf(pedal, 0.0, 1.0)
	var limiter := 1.0 - smoothstep(redline - 120.0, redline, rpm)
	var idle := (1.0 - smoothstep(770.0, 920.0, rpm)) * minf(full_load * 0.36, 140.0)
	var drag := maxf(coast_at_limit, 0.0) * clampf(rpm / maxf(redline, 1.0), 0.0, 2.0) * (1.0 - gas)
	return maxf(full_load * gas, idle) * limiter - drag

## Symmetrical, equal wheel inertia per current VehicleSpec. Return transfer Nm to ADD
## to left and SUBTRACT from right. Lock is a pre-contact velocity projection, not a
## permanent engine constraint. A locked pair is projected again after contacts to
## enforce equal hub speed at tick end; never apply that correction to chassis position.
static func transfer(mode: int, axle_nm: float, gear_sign: float, dt: float,
		left_rad_s: float, right_rad_s: float, wheel_j: float, preload_nm: float,
		power_lock: float, coast_lock: float) -> float:
	if mode == 0 or dt <= 0.0:
		return 0.0
	var sync_nm := (right_rad_s - left_rad_s) * maxf(wheel_j, 0.0) / (2.0 * dt)
	if mode == 2:
		return sync_nm
	var lock_fraction := power_lock if axle_nm * gear_sign > 0.0 else coast_lock
	var bound := maxf(0.0, preload_nm) + absf(axle_nm) * clampf(lock_fraction, 0.0, 1.0)
	return clampf(sync_nm, -bound, bound)

## Equal inertia is guaranteed by VehicleSpec.wheel_inertia for all four wheels.
## Inelastic locking conserves axle angular momentum, dissipating I*(wR-wL)^2/4.
## This does not claim substep-exact ground forces on a split-friction surface.
static func spool_speed(left_rad_s: float, right_rad_s: float) -> float:
	return 0.5 * (left_rad_s + right_rad_s)
