extends SceneTree

const Grip = preload("res://vehicles/unbound/core/SteeringGrip.gd")
const Wheel = preload("res://vehicles/unbound/core/Wheel.gd")
const BASE := 0.6 / (1.0 + 0.002 * 20.0 * 20.0)
var grip := Grip.new()
var left := Wheel.new(Node3D.new(), Vector3.ZERO, RID(), 1)
var right := Wheel.new(Node3D.new(), Vector3.ZERO, RID(), 1)
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func angle(dt: float, steer := 1.0, beta := 0.0) -> float:
	return grip.update(dt, 20.0, steer, beta, 0.6, 0.002, left, right)

func _init() -> void:
	for wheel in [left, right]:
		wheel.grounded = true
		wheel.load_n = 4000
		wheel.limit_n = 4600
		wheel.force = Vector2(0, 4600)
	check(is_equal_approx(angle(1), BASE), "Dry cornering without self-limiting")
	left.profile = Wheel.SURFACES.ice
	left.limit_n *= left.profile.x
	var first := angle(1.0 / 60)
	var split := angle(3)
	check(BASE > first and first > split, "Filtered split grip")
	grip.reset()
	angle(1.0 / 120)
	check(is_equal_approx(angle(1.0 / 120), first), "Step subdivision")
	left.load_n *= 2
	check(angle(3) < split, "Loaded ice side")
	right.profile = left.profile
	var ice := angle(3)
	check(ice > 0 and ice < split, "Ice retains steering")
	check(is_equal_approx(angle(0, -1, 0.3), ice), "Into slide restriction")
	check(is_equal_approx(angle(0, 1, 0.3), BASE) and is_equal_approx(angle(0, -1, -0.3), BASE), "Countersteer")
	check(is_equal_approx(grip.update(0, 0, 1, 0, 0.6, 0.002, left, right), 0.6), "Parking")
	for wheel in [left, right]:
		wheel.grounded = false
	check(is_equal_approx(angle(1), ice), "Airborne hold")
	grip.reset()
	check(is_equal_approx(angle(0), BASE), "Reset")
	right.grounded = true
	right.profile = Wheel.SURFACES.dry
	right.force = Vector2(-3680, 0)
	var braking := angle(3)
	check(braking < BASE and braking > ice, "Combined braking and cornering")
	right.force.x *= -1
	check(is_equal_approx(angle(3), braking), "Drive symmetry")
	right.force = Vector2.ZERO
	var recovery := angle(0.05)
	check(braking < recovery and recovery < BASE, "Smooth release")
	right.hydro = 1
	check(angle(3) < ice, "Hydroplaning")
	left.node.free()
	right.node.free()
	print("Steering grip failures ", failures)
	quit(1 if failures else 0)
