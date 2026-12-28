extends RefCounted

# Driver commands and electronics only. Gear thresholds are in engine rpm.
const COMFORT := {
	"falloff": 0.014, "countersteer": 0.8, "rack_rate": 1.0,
	"throttle_rate": 6.0, "esc_threshold": 0.18, "tcs_onset": 0.12,
	"up_margin": 550.0, "down_rpm": 2350.0,
}

const NORMAL := {
	"falloff": 0.0123, "countersteer": 0.65, "rack_rate": 1.08,
	"throttle_rate": 7.0, "esc_threshold": 0.23, "tcs_onset": 0.14,
	"up_margin": 300.0, "down_rpm": 2650.0,
}

static func profile(mode: int) -> Dictionary:
	return NORMAL if mode == 3 else COMFORT

# Progressive pedal in Normal for high-torque RWD. Fixed, monotone map
# independent of steering, wheel speeds, electronics and tire condition.
static func pedal(travel: float) -> float:
	return travel - 2.4 * travel * travel * travel * (1.0 - travel) * smoothstep(0.05, 0.60, travel)
