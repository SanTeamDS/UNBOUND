extends SceneTree

const Modes := preload("res://vehicles/unbound/core/RoadModes.gd")
const Rack := preload("res://vehicles/unbound/core/SteeringRack.gd")
const Stack := preload("res://vehicles/unbound/core/DrivingAssistStack.gd")
const Allocator := preload("res://vehicles/unbound/core/AxleAllocator.gd")
const Spec := preload("res://vehicles/unbound/core/VehicleSpec.gd")
const Wheel := preload("res://vehicles/unbound/core/Wheel.gd")

func _initialize() -> void:
	var rack := Rack.new()
	var previous := -1.0
	for i in 1001:
		var travel := i / 1000.0
		var demand := Modes.pedal(travel)
		assert(demand > previous and demand >= 0.0 and demand <= 1.0)
		assert(is_equal_approx(rack.direct(-travel, 0.6), -rack.direct(travel, 0.6)))
		previous = demand
	assert(Modes.pedal(0) == 0 and Modes.pedal(1) == 1)
	assert(is_equal_approx(rack.direct(1, 0.6), 0.6))
	for torque in [-500.0, 0.0, 500.0, 2000.0]:
		assert(Stack.tcs_torque(torque, 800, 0) == torque)
		assert(Stack.spin_brake(torque, 800, 1, 0) == 0.0)
		var soft := Stack.tcs_torque(torque, 800, 0.5)
		assert(soft <= torque and soft >= Stack.tcs_torque(torque, 800, 1))
	assert(Stack.countersteer(1, 1, 1, 1, 0.5, 0) == 0.19)
	assert(Stack.yaw_brake(2, 20, 0.2, 0) == 0)
	var spec := Spec.new()
	var hub := Node3D.new()
	var wheels: Array[Wheel] = []
	for speed in [10.0, 14.0]:
		var wheel := Wheel.new(hub, Vector3.UP * 0.32, RID(), 1)
		wheel.omega = speed
		wheels.append(wheel)
	spec.differential_type = 0
	assert(Allocator.transfer(spec, wheels, 1, 900, 1.0/60, 0) == 0.0)
	spec.differential_type = 1
	var transfer := Allocator.transfer(spec, wheels, 1, 900, 1.0/60, 0)
	wheels.reverse()
	assert(transfer > 0 and transfer == -Allocator.transfer(spec, wheels, 1, 900, 1.0/60, 0))
	# One substep starting at zero tread slip. The crank resists common
	# rotation only, including when one hub is braking.
	for inertia in [0.0, 3.0, 15.0]:
		for brake in [0.0, 120.0]:
			for wheel in wheels:
				wheel.omega = 40.0
				wheel.longitudinal = wheel.omega * wheel.rest.y
				wheel.limit_n = 4000
			wheels[0].axle_torque_nm = 700
			wheels[1].axle_torque_nm = 300
			wheels[0].brake_request_nm = brake
			var dt := 1.0 / 720
			Allocator.integrate_pair(wheels[0], wheels[1], dt, 1.5, inertia, false)
			var common := (wheels[0].omega + wheels[1].omega) * 0.5 - 40
			var difference := wheels[0].omega - wheels[1].omega
			assert(is_equal_approx(common, dt * (1000 - brake) / (3 + inertia)))
			assert(is_equal_approx(difference, dt * (400 - brake) / 1.5))
	# Substep clutch impulses dissipate relative motion, preserve the
	# mean speed and replace (rather than stack with) the brake estimate.
	for direction in [-1, 1]:
		for i in 2:
			var w := wheels[i]
			w.omega = 40.0 + direction * (2 * i - 1) * 2.0
			w.longitudinal = w.omega * w.rest.y
			w.brake_request_nm = 0.0
			w.diff_nm = (2 * i - 1) * 30.0
			w.axle_torque_nm = w.diff_nm
		Allocator.integrate_pair(wheels[0], wheels[1], 1.0/720, 1.5, 0, false, 50.0, true)
		assert(is_equal_approx(wheels[0].omega + wheels[1].omega, 80.0))
		var gap := (wheels[1].omega - wheels[0].omega) * float(direction)
		assert(gap > 0 and gap < 4.0)
		assert(is_equal_approx(wheels[0].diff_nm * direction, 50.0))
		assert(is_zero_approx(wheels[0].axle_torque_nm + wheels[1].axle_torque_nm))
	hub.free()
	print("Driver response PASS")
	quit()
