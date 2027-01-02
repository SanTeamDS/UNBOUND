extends SceneTree

const Rack = preload("res://vehicles/unbound/core/SteeringRack.gd")
const Wheel = preload("res://vehicles/unbound/core/Wheel.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _init() -> void:
	var left := Wheel.new(Node3D.new(), Vector3.UP * 0.32, RID(), 1)
	var right := Wheel.new(Node3D.new(), Vector3.UP * 0.32, RID(), 1)
	var rack := Rack.new()
	var dt := 1.0 / 60.0
	for direction in [-1.0, 1.0]:
		var angle := deg_to_rad(3.0) * float(direction)
		rack.reset()
		for wheel in [left, right]:
			wheel.grounded = true
			wheel.load_n = 4000.0
			wheel.forward = Vector3.FORWARD.rotated(Vector3.UP, -angle)
			wheel.velocity = Vector3.FORWARD * 30.0
			# Test rolling self-alignment, not a fully locked hub.
			wheel.omega = wheel.velocity.dot(wheel.forward) / wheel.rest.y
			wheel.prepare_contact(1.0, 4000.0, 0.55)
		check(rack.update(dt, 30, angle, 0, 0, 0, left, right) == 0, "Unchanged target")
		var first := rack.return_gain
		check(first >= 1.0 and first < 1.01, "Soft landing")
		for i in 30:
			var previous := rack.return_gain
			rack.update(dt, 30, angle, 0, 0, 0, left, right)
			check(rack.return_gain >= previous and rack.return_gain <= 1.25, "Progressive gain")
		var gain := rack.return_gain
		check(gain >= 1.20, "Restoring torque at three degrees")
		var response := lerpf(0.020, 0.085, smoothstep(18.0, 40.0, 30.0))
		for tau in [response, 0.0]:
			var baseline := angle * exp(-dt / tau) if tau > 0 else 0.0
			var assisted := angle * exp(-dt * gain / tau) if tau > 0 else 0.0
			baseline = move_toward(angle, baseline, dt * 2.8)
			assisted = move_toward(angle, assisted, dt * 2.8 * gain)
			check(absf(assisted) < absf(baseline), "Faster return, filter time %s" % tau)
		for state in [[-angle, 0, 0, 0], [angle, -angle, -direction, 0], [angle, 0, 0.01, 0],
				[angle, -angle, 0, 0.6], [angle, 0, 0, 0.6], [angle, -angle, 0, 0], [0, 0, 0, 0]]:
			rack.update(dt, 30, angle, 0, 0, 0, left, right)
			var result := rack.update(dt, 30, state[0], state[1], state[2], state[3], left, right)
			check(result == state[1] and rack.return_gain == 1.0, "Bypass %s" % [state])
		for hz in [30, 60, 120]:
			var step := 1.0 / float(hz)
			var current := angle
			for i in hz:
				var target := rack.update(step, 30, current, 0, 0, 0, left, right)
				current = move_toward(current, target, step * 2.8 * rack.return_gain)
				check(current * angle >= 0, "No overshoot")
			check(current == 0, "Stable center")
		rack.update(dt, 30, angle, 0, 0, 0, left, right)
		left.grounded = false
		rack.update(dt, 30, angle, 0, 0, 0, left, right)
		check(rack.return_gain == 1.0, "Lift")
		left.grounded = true
		rack.update(dt, 30, angle, 0, 0, 0, left, right)
		check(is_equal_approx(rack.return_gain, first), "Landing")
		rack.reset()
		check(rack.return_gain == 1.0, "Reset")
	left.node.free()
	right.node.free()
	print("Steering rack failures ", failures)
	quit(1 if failures else 0)
