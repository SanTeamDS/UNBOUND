extends RefCounted

# Sport keeps the body settled on turn-in and still catches a loose rear.
# Spring is a frequency multiplier. Bar and damping scale the chassis spec.
const SPORT := {
	"falloff": 0.011, "rear_stiffness": 8.8, "countersteer": 0.58,
	"throttle_rate": 7.5, "esc_threshold": 0.36, "tcs_onset": 0.16,
	"spring": 1.08, "damping": 1.05, "bar": 1.15,
	"rack_rate": 1.12, "lock": 1.0,
	"tcs": true, "esc": true, "abs": true,
}

# Drift rolls torque back in gently after the handbrake. The front
# wheels self-align through caster, leaving yaw control to the driver.
const DRIFT := {
	"falloff": 0.0128, "rear_stiffness": 8.0, "countersteer": 0.0,
	"throttle_rate": 2.65, "esc_threshold": 0.36, "tcs_onset": 0.16,
	"spring": 1.0, "damping": 1.0, "bar": 1.1,
	"rack_rate": 1.30, "lock": 1.18,
	"tcs": false, "esc": false, "abs": true,
}

static func profile(mode: int) -> Dictionary:
	return DRIFT if mode == 2 else SPORT
