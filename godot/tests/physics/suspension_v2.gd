extends SceneTree

const Suspension = preload("res://vehicles/unbound/core/SuspensionV2.gd")
const SPECS := [
	preload("res://vehicles/unbound/core/VehicleSpec.tres"),
	preload("res://vehicles/unbound/core/Hatch.tres"),
	preload("res://vehicles/unbound/core/Offroad.tres"),
]
var failures := 0
var kind := 0
var front := true

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("%s kind=%d front=%s" % [label, kind, front])

func force(x: float, rate: float) -> float:
	var spec = SPECS[kind]
	return Suspension.support(x * spec.travel, spec.travel, rate,
			spec.frequency[0 if front else 1], spec.damping, kind, front)

func _init() -> void:
	for i in SPECS.size():
		kind = i
		for axle in 2:
			front = axle == 0
			test_corner()
	print("Suspension V2 failures ", failures)
	quit(1 if failures else 0)

func test_corner() -> void:
	var spec = SPECS[kind]
	var w: float = TAU * spec.frequency[0 if front else 1]
	var k: float = w * w * spec.travel
	var c: float = 2.0 * spec.damping * w
	check(force(0, 0) == 9.81, "Static equilibrium")
	for x in [-0.5, -0.2, 0.0, 0.2, 0.5]:
		for rate in [-0.3, 0.0, 0.3]:
			var valve := 0.76 if rate > 0 else 0.94 + 0.18 * smoothstep(0.35, 1.0, x)
			var stock := maxf(0.0, 9.81 + k * x + c * rate * valve)
			check(absf(force(x, rate) - stock) < 0.00001, "Normal roll calibration")
	check(force(0.7, 0) - force(0.6, 0) > force(0.6, 0) - force(0.5, 0), "Progressive spring")
	check(force(1.2, 0) - force(1.1, 0) > force(1.1, 0) - force(1, 0), "Progressive stop")
	check(force(1.5, 0) == force(1.2, 0), "Stop travel cap")
	check(force(0, 2) > 9.81 + 2 * c * 0.76, "High speed compression")
	check(force(1, -1) > force(1, 0) - c * 1.12, "Rebound bleed")
	for x in [0.35, 0.5, 0.7, 1.0, 1.2]:
		for rate in [-0.5, 0.0, 0.9, 3.8]:
			check(absf(force(x + 1e-6, rate) - force(x - 1e-6, rate)) < 0.001, "Stroke continuity")
			check(absf(force(x, rate + 1e-6) - force(x, rate - 1e-6)) < 0.001, "Valve continuity")
	for x in [-1.0, 0.0, 0.65, 1.0, 1.4]:
		var previous := 0.0
		for step in range(-100, 201):
			var rate := step * 0.05
			var value := force(x, rate)
			check(value >= previous and value <= 65.0 + 55.0 * smoothstep(0.9, 3.8, rate), "Passive bounded damping")
			previous = value
		check(previous == 120.0 and force(x, -5) == 0, "Impact and lift limits")
	print("kind ", kind, " front ", front, " full stroke ", force(1, 0), " landing ", force(1, 3))
