extends RefCounted
## Pure ratio selection. The chassis checks support, shift timing and over-rev protection.
const Spec := preload("VehicleSpec.gd")

static func requested_gear(spec: Spec, mode_profile: Dictionary, drive_mode: int, gear: int,
		drive: float, speed: float, output: float) -> int:
	var ratio := spec.ratios[gear]
	var road_rpm := absf(speed) / spec.rear_radius * spec.final_drive * 60 / TAU
	# Include normal driven-wheel slip so the limiter does not cycle
	# before a shift. A spinning tire alone must not trigger an upshift.
	var shift_rpm := clampf(output, road_rpm, road_rpm * 1.12) * ratio
	var up_rpm := spec.redline - float(mode_profile.up_margin)
	var down_rpm := float(mode_profile.down_rpm)
	if drive_mode == 3 and spec.front_drive == 0.0:
		# Select the 1-2 shift by pedal load, with hysteresis in second.
		var load := smoothstep(0.45, 0.65, drive)
		if gear == 1 and drive > 0.05:
			up_rpm = lerpf(3800.0, up_rpm, load)
		elif gear == 2:
			down_rpm = lerpf(1750.0, down_rpm, load)
	if shift_rpm > up_rpm and gear + 1 < spec.ratios.size():
		return gear + 1
	elif gear > 1 and road_rpm * ratio < down_rpm:
		return gear - 1
	return gear
