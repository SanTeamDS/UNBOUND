extends RefCounted
## Hypothesis for an automatic Sport launch clutch in Drift. This is a
## demand-proportional clutch torque capacity, not a tire-slip controller.
## No wheel speed, grip, yaw, steering, brake, or surface input is used.
## Calibration is conservative, not a measured real clutch map.
const COUPLING_NM := 200.0
const START_RELEASE_MPS := 4.0
const FULL_RELEASE_MPS := 10.0

static func axle_torque(raw_nm: float, demand: float, ratio: float, final_drive: float,
		efficiency: float, plane_speed: float) -> float:
	if raw_nm <= 0.0 or plane_speed >= FULL_RELEASE_MPS:
		return raw_nm
	# Driver can use the entire pedal range. A binary pedal still passes
	# through the existing demand ramp, rather than a hard dead band or cap.
	var capacity := COUPLING_NM * clampf(demand, 0.0, 1.0) * absf(ratio * final_drive) * efficiency
	var coupling := minf(raw_nm, capacity)
	return lerpf(coupling, raw_nm, smoothstep(START_RELEASE_MPS, FULL_RELEASE_MPS, plane_speed))
