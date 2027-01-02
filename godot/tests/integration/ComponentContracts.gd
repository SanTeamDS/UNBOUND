extends SceneTree
const Flags := preload("res://shared/LaunchFlags.gd")
const Hold := preload("res://game/interaction/ExitHold.gd")
const Shift := preload("res://vehicles/unbound/core/AutomaticShift.gd")
const Spec := preload("res://vehicles/unbound/core/VehicleSpec.gd")
const TraversalCurve := preload("res://game/player/traversal_curve.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	var raw := PackedStringArray(["--tomsk-t22-zones"])
	check(Flags.resolve(raw).has(Flags.AUDIO) and raw.size() == 1, "Map flags keep default sound without mutating argv")
	for legacy in [Flags.LEGACY, "--unbound-legacy-audio"]:
		check(not Flags.resolve([legacy]).has(Flags.AUDIO), "Legacy audio remains available")
		check(Flags.resolve([legacy, Flags.AUDIO]).count(Flags.AUDIO) == 1, "Explicit audio wins")
	var hold := Hold.new()
	check(hold.begin() and not hold.begin(), "One active hold")
	for i in 3:
		check(not hold.tick(true), "No exit before four stopped ticks")
	check(not hold.tick(false), "Rolling clears the counter")
	for i in 3:
		check(not hold.tick(true), "Stop must be continuous")
	check(hold.tick(true), "Queue exit")
	hold.end(false)
	check(hold.consume(true) and not hold.active, "Normal release preserves queued exit")
	hold.begin()
	for i in 4:
		hold.tick(true)
	hold.end(true)
	check(not hold.consume(true) and not hold.active, "Cancellation invalidates deferred exit")
	var spec := Spec.new()
	var profile := {"up_margin": 300.0, "down_rpm": 1800.0}
	check(Shift.requested_gear(spec, profile, 0, 1, 1, 0, 10000) == 1, "Wheelspin alone cannot shift")
	check(Shift.requested_gear(spec, profile, 0, 1, 1, 30, 5000) == 2, "Upshift under load")
	check(Shift.requested_gear(spec, profile, 0, 2, 0, 1, 100) == 1, "Downshift at low speed")
	var last := spec.ratios.size() - 1
	check(Shift.requested_gear(spec, profile, 0, last, 1, 200, 15000) == last, "Top gear is bounded")
	var points: Array[Vector3] = [Vector3.ZERO, Vector3.UP, Vector3.UP, Vector3.ONE]
	var times: Array[float] = [0.0, 0.3, 0.7, 1.0]
	check(TraversalCurve.sample(points, times, 0.5, true).is_equal_approx(Vector3.UP), "Hang holds the repeated waypoint")
	print("Component contract failures ", failures)
	quit(int(failures != 0))
