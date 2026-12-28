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
