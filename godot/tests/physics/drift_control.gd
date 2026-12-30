extends SceneTree

const DriftControl := preload("res://vehicles/unbound/core/DriftControl.gd")
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func sample(control: DriftControl, dt: float, drive: float, steer := 0.0) -> float:
	return control.align(dt, 18.0, 7.0, 0.42, steer, 1.0, drive)

func verify(drive: float, hz: int) -> float:
	var control := DriftControl.new()
	var mirror := DriftControl.new()
	var dt := 1.0 / hz
	var label := "drive %.2f at %d Hz " % [drive, hz]
	var first := sample(control, dt, drive)
	control.reset()
	var held := 0.0
	for i in hz:
		var angle := sample(control, dt, drive)
		var other := mirror.align(dt, 18, -7, -0.42, 0, 1, drive)
		check(is_equal_approx(angle, -other), label + "symmetry")
		check(angle >= held and angle < atan2(7.0, 18.0), label + "bounded entry")
		held = angle
	check(first > 0 and first < held, label + "progressive entry")
	check(is_equal_approx(held, sample(control, dt, drive)), label + "steady hold")
	if drive == 0:
		var caster := lerpf(0.60, 0.95, smoothstep(0.28, 0.58, 0.42))
		check(is_equal_approx(held, atan2(7.0, 18.0) * caster), label + "RWD hold")
	# Front patch velocity can reverse before body sideslip changes sign.
	var crossed := control.align(dt, 18, -7, 0.08, 0, 0.1, drive)
	check(crossed < 0 and absf(crossed) < first, label + "reversal")
	var previous := -crossed
	for i in hz:
		previous = -control.align(dt, 18, -7, -0.42, 0, 1, drive)
	check(is_equal_approx(previous, held), label + "hold after reversal")
	for i in range(19, -1, -1):
		var t := i / 20.0
		var angle := control.align(dt, 18, -7 * t, -0.42 * t, 0, t, drive)
		check(angle <= 0 and -angle <= previous, label + "unwind")
		previous = -angle
	check(previous == 0 and sample(control, dt, drive) == first, label + "clean exit")
	check(sample(control, dt, drive, -0.4) == 0, label + "opposing input")
	check(sample(control, dt, drive, 0.5) < first, label + "partial command")
	check(sample(control, dt, drive, 1.0) == 0, label + "full override")
	for speed in [0.0, -18.0]:
		sample(control, dt, drive)
		check(control.align(dt, speed, 7, 0.42, 0, 1, drive) == 0, label + "no reverse")
		check(sample(control, dt, drive) == first, label + "restart")
	control.reset()
	check(sample(control, dt, drive) == first, label + "reset")
	return held

func _initialize() -> void:
	var aid := DriftControl.new()
	for side in [-1, 1]:
		var growing := aid.catch_amount(8, side * 0.18, side * 1.5, -side, 1)
		check(growing > aid.catch_amount(8, side * 0.18, 0, -side, 1), "Anticipate yaw")
		check(aid.catch_amount(8, side * 0.18, side * 1.5, side, 1) == 0, "Manual countersteer")
		check(aid.catch_amount(8, side * 0.18, side * 1.5, -side, 0) == 0, "Disabled catch")
		check(aid.catch_amount(-8, side * 0.18, side * 1.5, -side, 1) == 0, "Reverse")
	for wetness in [0.0, 0.3, 0.65, 1.0]:
		var cap := aid.pedal(1.0, 0.5, 0.4, 18, wetness, 1)
		check(cap > 0 and cap <= 1, "Pedal bounds")
		check(is_equal_approx(aid.pedal(1, 0.5, -0.4, 18, wetness, 0.5), (1 + cap) / 2), "Soft pedal")
		check(aid.pedal(1, 0.5, 0.4, 18, wetness, 0) == 1, "Disabled")
		check(aid.pedal(1, 0.05, 0.4, 18, wetness, 1) == 1, "Rolling")
		check(aid.pedal(0, 0.5, 0.4, 18, wetness, 1) == 0, "Lift")
		check(aid.pedal(1, 0.5, 0.4, 3, wetness, 1) == 1, "Walking speed")
		check(cap == 1 if wetness == 0 else cap < 1, "Wet spin only")
	var previous := INF
	for drive in [0.0, 0.45, 1.0]:
		var held := verify(drive, 60)
		check(held < previous, "More front drive leaves more lateral slip")
		previous = held
		check(is_equal_approx(held, verify(drive, 120)), "Steady response across tick rates")
		var a := DriftControl.new()
		var b := DriftControl.new()
		sample(b, 1.0 / 120, drive)
		check(is_equal_approx(sample(a, 1.0 / 60, drive), sample(b, 1.0 / 120, drive)), "Entry subdivision")
	print("DriftControl checks ", checks, ", failures ", failures)
	quit(1 if failures else 0)
