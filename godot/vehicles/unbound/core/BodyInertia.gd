extends RefCounted

# RMS distances along local X/Y/Z as fractions of track, CG height and
# wheelbase. Calibrated to the stock bodies, including free yaw response
# (the original Jolt tensors couple yaw and roll on the taller cars).
const SPORT := Vector3(0.29, 0.70, 0.379)
const HATCH := Vector3(0.30, 0.78, 0.415)
const OFFROAD := Vector3(0.30, 0.75, 0.4155)

static func calculate(spec, payload_kg: float, payload_offset: Vector3) -> Vector3:
	var mass: float = spec.mass_kg
	var track: float = lerpf(spec.rear_track, spec.front_track, spec.front_share)
	var scale := OFFROAD if spec.offroad else (HATCH if spec.hatch else SPORT)
	var rms := Vector3(track, spec.com_height, spec.wheelbase) * scale
	# Point payload. Shifting both masses to the combined CG gives the
	# reduced mass times the squared separation along each coordinate.
	var cargo := maxf(0.0, payload_kg)
	var reduced := mass * cargo / (mass + cargo)
	var q := rms * rms * mass + payload_offset * payload_offset * reduced
	# Diagonal moments in kg m^2: pitch, yaw, roll.
	return Vector3(q.y + q.z, q.x + q.z, q.x + q.y)
