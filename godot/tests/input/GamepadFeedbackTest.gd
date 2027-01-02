extends SceneTree

const Feedback = preload("res://game/services/GamepadFeedback.gd")
const STEP := 1.0 / 60.0

class PadProbe extends Feedback:
	var output := Vector2.ZERO
	var stops: Array[int] = []
	var writes: Array[int] = []
	var longest_command := 0.0
	var trigger_output := Vector2.ZERO

	func _supports_pad(candidate: int) -> bool:
		return candidate in [0, 1]

	func _vibrate(target: int, motors: Vector2, duration: float) -> void:
		output = motors
		writes.append(target)
		longest_command = maxf(longest_command, duration)

	func _send_native(body: Vector2, triggers: Vector2) -> bool:
		output = body
		trigger_output = triggers
		return true

	func _stop_pad(target: int) -> void:
		output = Vector2.ZERO
		stops.append(target)

class WheelSample extends RefCounted:
	var surface := "dry"
	var grounded := true
	var load_n := 3900.0
	var reference_n := 3900.0
	var compression := .08
	var depth_mm := 0.0
	var hydro := 0.0
	var slip_angle := 0.0
	var slip := 0.0
	var lateral := 0.0
	var longitudinal := 16.0
	var abs_active := false

class CarSample extends RigidBody3D:
	var gear := 3
	var service := 0.0
	var wheels: Array = [WheelSample.new(), WheelSample.new(), WheelSample.new(), WheelSample.new()]

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func road_average(probe: PadProbe, car: CarSample, surface: String, depth := 0.0, braking := false) -> Vector2:
	probe.clear()
	for wheel in car.wheels:
		wheel.surface = surface
		wheel.depth_mm = depth
		wheel.abs_active = braking
	var total := Vector2.ZERO
	for i in 120:
		probe.sample_car(car, STEP)
		probe.advance(STEP, true)
		total += probe.output
	return total / 120.0

func run() -> void:
	root.get_node("ControlProfile").storage_path = "user://qa-pad-feedback.cfg"
	var probe := PadProbe.new()
	probe.select_device(0)
	probe.attack(1)
	probe.advance(STEP, false)
	var light_shot := probe.output
	probe.clear()
	probe.attack(2)
	probe.advance(STEP, false)
	check(light_shot.x > probe.output.x and probe.output.y > light_shot.y * 2, "Two ranged modes have different motor balance")
	probe.select_device(1)
	check(probe.stops.back() == 0 and probe.output.is_zero_approx(), "Changing pad cancels output on the old device")
	probe.land(4.0, .7, "normal")
	probe.advance(STEP, false)
	var normal := probe.output
	probe.clear()
	probe.land(10.0, 4.0, "roll")
	probe.advance(STEP, false)
	check(probe.output.y > normal.y * 2, "Hard roll is stronger than an ordinary landing")
	probe.select_device(2)
	probe.attack(1)
	probe.advance(STEP, false)
	check(probe.output.is_zero_approx() and probe.writes.back() == 1, "Unsupported device receives no rumble")

	probe.select_device(0)
	probe._native_ready = true
	probe.attack(1)
	probe.advance(STEP, false)
	check(probe.trigger_output.x == 0.0 and probe.trigger_output.y > .6 and probe.output.length() < .18,
		"Ranged recoil uses RT and leaves body motors secondary")
	probe.clear()
	probe.land(10.0, 4.0, "brace")
	probe.advance(STEP, false)
	check(probe.trigger_output == Vector2.ZERO and probe.output.y > .6, "Ground contact stays in the handles")
	probe.clear()
	probe._native_ready = false
	var car := CarSample.new()
	car.linear_velocity = Vector3(0, 0, 16)
	var dry := road_average(probe, car, "dry")
	var wet := road_average(probe, car, "wet")
	var gravel := road_average(probe, car, "gravel")
	var grass := road_average(probe, car, "grass")
	var ice := road_average(probe, car, "ice")
	var puddle := road_average(probe, car, "wet", 5)
	var abs_road := road_average(probe, car, "dry", 0, true)
	check(dry == Vector2.ZERO and wet == Vector2.ZERO and ice == Vector2.ZERO,
		"Smooth surfaces are quiet at constant speed without water or slip")
	check(gravel.x > .08 and grass.y > gravel.y and grass.x < gravel.x,
		"Loose surfaces have distinct texture and motor balance")
	check(puddle.x > .08 and abs_road.x > .08, "Puddle and ABS have measurable additional texture")
	probe._native_ready = true
	road_average(probe, car, "dry", 0, true)
	var left_peak := 0.0
	for i in 12:
		probe.sample_car(car, STEP)
		probe.advance(STEP, true)
		left_peak = maxf(left_peak, probe.trigger_output.x)
	check(left_peak > .35 and probe.trigger_output.y == 0.0 and probe.output == Vector2.ZERO,
		"ABS on smooth road uses LT without shared body rumble")
	probe.clear()
	probe._native_ready = false
	for wheel in car.wheels:
		wheel.abs_active = false
	probe.clear()
	probe.sample_car(car, STEP)
	car.gear += 1
	probe.sample_car(car, STEP)
	probe.advance(STEP, true)
	check(probe.output.y > .05, "Driven gear change produces a separate pulse")
	probe.clear()
	probe.sample_car(car, STEP)
	car.linear_velocity.z += 8.0
	probe.sample_car(car, STEP)
	probe.advance(STEP, true)
	check(probe.output.y < .20, "A forward velocity increase does not masquerade as a crash")
	car.linear_velocity.z -= 8.0
	probe.sample_car(car, STEP)
	probe.advance(STEP, true)
	check(probe.output.y > .55, "Sharp velocity loss takes precedence over road texture")
	probe.clear()
	car.linear_velocity = Vector3.ZERO
	for i in 30:
		probe.sample_car(car, STEP)
		probe.advance(STEP, true)
	check(probe.output.is_zero_approx(), "Stationary car is quiet")
	probe.clear()
	car.linear_velocity = Vector3(0, -4, 12)
	for wheel in car.wheels: wheel.grounded = false
	for i in 12:
		probe.sample_car(car, STEP)
		probe.advance(STEP, true)
	check(probe.output.is_zero_approx(), "Unloaded wheels cannot generate road texture")
	for wheel in car.wheels: wheel.grounded = true
	car.linear_velocity.y = 0.0
	probe.sample_car(car, STEP)
	probe.advance(STEP, true)
	check(probe.output.y > .25, "Returning to the road after airtime produces a landing")
	check(probe.longest_command <= .12, "All hardware commands have a short timeout")
	car.free()

	root.get_node("ControlProfile").reset_defaults(false)
	var world = preload("res://game/World.tscn").instantiate()
	probe = PadProbe.new()
	world.feedback = probe
	root.add_child(world)
	current_scene = world
	world.driver.select_pad(0)
	world.hud._set_device(&"gamepad")
	for i in 30: await physics_frame
	check(probe.device == 0, "Gameplay device is routed to rumble")
	world.player.attack_started.emit(1)
	await physics_frame
	await physics_frame
	check(probe.output.x > .4, "Accepted attack reaches gamepad output")
	world.pause_game(true)
	check(probe.device == -1 and probe.output.is_zero_approx(), "Pause stops vibration synchronously")
	world.pause_game(false)
	await physics_frame
	await physics_frame
	check(probe.output.is_zero_approx(), "Resume discards old cue")
	world.player.landed.emit(9.0, 3.0, "brace")
	await physics_frame
	await physics_frame
	check(probe.output.y > .4, "Physical landing is routed to the strong motor")
	world.hud._set_device(&"keyboard_mouse")
	check(probe.device == -1 and probe.output.is_zero_approx(), "Switching to mouse stops pad rumble")
	world.hud._set_device(&"gamepad")
	world.control_profile.vibration = 0.0
	check(world.control_profile.save_profile(), "Save vibration intensity using isolated user data")
	world.control_profile.reset_defaults(false)
	world.control_profile.load_profile()
	check(world.control_profile.vibration == 0.0, "Disabled intensity survives profile reload")
	await physics_frame
	await physics_frame
	check(probe.device == -1, "Zero intensity disables rumble")
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	for i in 8: await process_frame
	print("Gamepad feedback failures ", failures)
	quit(1 if failures else 0)
