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

func check_offroad_lift() -> void:
	# A positive command loads the left wheel. Larger falloff means less lock.
	left.grounded = true
	right.grounded = true
	left.load_n = 11000
	right.load_n = 1500
	left.axle_torque_nm = -245
	right.axle_torque_nm = -35
	grip.reset()
	var base := grip.road_boost(1, 16, 1, -0.10, left, right)
	for kind in [1, 2]:
		left.tire_kind = kind
		right.tire_kind = kind
		check(is_equal_approx(grip.road_boost(1.0/60, 16, 1, -0.10, left, right), base), "Preserve initial response")
		if kind == 1:
			check(is_equal_approx(grip.road_boost(1, 16, 1, -0.10, left, right), base), "Hatch unchanged")
	var limited := grip.road_boost(0.3, 16, 1, -0.10, left, right)
	check(limited > base and limited < base + 0.4, "Progressive Offroad lift trim")
	check(is_equal_approx(grip.road_boost(0, 16, -1, -0.10, left, right), base), "Immediate reversal")
	check(is_equal_approx(grip.road_boost(0, 16, 1, 0.10, left, right), base), "Countersteer authority")
	check(is_equal_approx(grip.road_boost(0, 4, 1, -0.10, left, right), 0.55), "No parking trim")
	grip.reset()
	check(is_equal_approx(grip.road_boost(0, 16, 1, -0.10, left, right), base), "Clear transfer history")
	check(is_equal_approx(grip.road_boost(1, 16, -1, 0.10, right, left), limited), "Mirror lift")
	right.axle_torque_nm = 245
	check(is_equal_approx(grip.road_boost(1, 16, -1, 0.10, right, left), base), "Ignore differential preload")
	right.axle_torque_nm = 400
	check(is_equal_approx(grip.road_boost(1, 16, -1, 0.10, right, left), base), "No trim under power")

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
	check_offroad_lift()
	left.node.free()
	right.node.free()
	print("Steering grip failures ", failures)
	quit(1 if failures else 0)
