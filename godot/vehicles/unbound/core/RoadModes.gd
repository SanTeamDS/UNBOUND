extends RefCounted

# Preserve the original Comfort calibration. Spring frequency, damping
# ratio and anti-roll stiffness scale each model's own suspension.
const COMFORT := {
	"falloff": 0.014, "rear_stiffness": 9.6, "countersteer": 0.8,
	"throttle_rate": 6.0, "esc_threshold": 0.18, "tcs_onset": 0.12,
	"spring": 1.0, "damping": 1.0, "bar": 1.0,
	"rack_rate": 1.0, "lock": 1.0,
	"tcs": true, "esc": true, "abs": true,
}

# Realism leaves traction and yaw to the driver. Keep the mechanical
# lock at parking speeds, with a slower rack and more authority at speed.
const REALISM := {
	"falloff": 0.0095, "rear_stiffness": 8.4, "countersteer": 0.0,
	"throttle_rate": 8.5, "esc_threshold": 0.36, "tcs_onset": 0.16,
	"spring": 0.90, "damping": 0.82, "bar": 0.75,
	"rack_rate": 0.76, "lock": 1.0,
	"tcs": false, "esc": false, "abs": true,
}

static func profile(mode: int) -> Dictionary:
	return REALISM if mode == 3 else COMFORT
