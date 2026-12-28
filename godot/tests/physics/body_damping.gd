extends SceneTree

const Damping = preload("res://vehicles/unbound/core/BodyDamping.gd")
const Wheel = preload("res://vehicles/unbound/core/Wheel.gd")
const MASS := 1500.0
var wheels: Array[Wheel] = []
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func prepare(omega: Vector3) -> void:
	for wheel in wheels:
		wheel.grounded = true
		wheel.normal = Vector3.UP
		wheel.offset = wheel.rest - Vector3.UP * 0.32
		wheel.velocity = omega.cross(wheel.offset - Vector3(0, 0.5, -0.15))
		wheel.compression = 0.0
		wheel.load_n = wheel.reference_n

func measure(omega: Vector3, mode: int) -> float:
	prepare(omega)
	Damping.apply(wheels, omega, MASS, mode)
	var total := Vector3.ZERO
	var torque := Vector3.ZERO
	var power := 0.0
	for wheel in wheels:
		var force := wheel.normal * (wheel.load_n - wheel.reference_n)
		total += force
		torque += wheel.offset.cross(force)
		power += wheel.velocity.dot(force)
		check(wheel.load_n > 0.0, "Positive load")
	check(total.length() < 0.001, "Zero net force")
	check(torque.y == 0.0, "No yaw torque")
	for axis in [0, 2]:
		if omega[axis] == 0.0:
			check(absf(torque[axis]) < 0.001, "No cross coupling")
		else:
			check(torque[axis] * omega[axis] < 0.0, "Opposing torque")
	check(power < 0.0 and absf(power - torque.dot(omega)) < 0.001, "Dissipative work")
	return -power

func _init() -> void:
	for i in 4:
		var x := (0.82 if i < 2 else 0.78) * (-1 if i % 2 == 0 else 1)
		var wheel := Wheel.new(Node3D.new(), Vector3(x, 0.32, -1.35 if i < 2 else 1.35), RID(), 1)
		wheel.reference_n = MASS * 9.81 * (0.28 if i < 2 else 0.22)
		wheels.append(wheel)
	var mixed := Vector3(0.10, 0.4, -0.15)
	var watts := []
	for mode in 4:
		for sign_value in [-1, 1]:
			measure(Vector3.RIGHT * 0.15 * sign_value, mode)
			measure(Vector3.BACK * 0.20 * sign_value, mode)
		watts.append(measure(mixed, mode))
	check(watts[1] > watts[0] and watts[0] > watts[3] and watts[3] > watts[2], "Mode order")
	print("Dissipated W by mode ", watts)
	for scenario in ["yaw", "lift", "unloaded", "impact", "landing", "deep", "step", "slope", "overload", "moving"]:
		var omega := Vector3.UP if scenario == "yaw" else mixed
		prepare(omega)
		var w := wheels[1]
		match scenario:
			"lift": w.grounded = false
			"unloaded": w.load_n = 0
			"impact": w.velocity.y = -1.5
			"landing":
				for wheel in wheels:
					wheel.velocity.y -= 0.32
			"deep": w.compression = 0.08
			"step": w.offset.y += 0.025
			"slope": w.normal = Vector3(0, 1, 0.1).normalized()
			"overload": w.load_n *= 2.5
			"moving":
				for wheel in wheels:
					wheel.velocity *= -1.0
		var before := wheels.map(func(item): return item.load_n)
		Damping.apply(wheels, omega, MASS, 1)
		for i in 4:
			check(wheels[i].load_n == before[i], scenario)
	for wheel in wheels:
		wheel.node.free()
	print("Body damping failures ", failures)
	quit(1 if failures else 0)
