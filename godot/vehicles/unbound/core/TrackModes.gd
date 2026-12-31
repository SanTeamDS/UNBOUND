extends RefCounted

const SPORT := {
	"falloff": 0.011, "countersteer": 0.58, "rack_rate": 1.12,
	"throttle_rate": 8.5, "esc_threshold": 0.29, "tcs_onset": 0.16,
	"up_margin": 180.0, "down_rpm": 2950.0,
}

const DRIFT := {
	"falloff": 0.0112, "countersteer": 0.35, "rack_rate": 1.30,
	"throttle_rate": 2.65, "esc_threshold": 0.36, "tcs_onset": 0.16,
	"up_margin": 240.0, "down_rpm": 2700.0,
}

static func profile(mode: int) -> Dictionary:
	return DRIFT if mode == 2 else SPORT
