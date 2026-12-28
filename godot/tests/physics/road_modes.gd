extends SceneTree

const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
var failures := 0
var hz := Engine.physics_ticks_per_second

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var road := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(300, 1, 300)
	road.position.y = -0.5
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	for model in ["Sport", "Hatch", "Offroad"]:
		var car: Controller = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		if model != "Sport":
			car.spec = load("res://vehicles/unbound/core/%s.tres" % model)
		root.add_child(car)
		var comfort := await measure(car, 0)
		var normal := await measure(car, 3)
		print(model, " Comfort ", comfort, " Normal ", normal)
		check(absf(normal.roll - comfort.roll) < 0.001, model + " roll response")
		check(normal.rack > comfort.rack * 1.05, model + " steering response")
		check(normal.angle > comfort.angle * 1.1, model + " steering at speed")
		check(normal.demand > comfort.demand * 1.1, model + " throttle response")
		check(comfort.assist > 0.04 and normal.assist > 0.01 and normal.assist < comfort.assist, model + " countersteer")
		if car.spec.offroad:
			for speed in [15.0, 25.0, 35.0]:
				await reverse_steering(car, speed)
		car.set_drive_mode(0)
		check(car.abs_enabled and car.tcs_enabled and car.stability_enabled, model + " assist restore")
		car.queue_free()
		await physics_frame
	print("Road mode failures ", failures)
	quit(1 if failures else 0)

func measure(car: Controller, mode: int) -> Dictionary:
	car.set_drive_mode(mode)
	car.reset_vehicle(Transform3D.IDENTITY)
	for i in hz:
		await physics_frame
	check(car.drive_mode == mode, "mode lost on reset")
	check(car.abs_enabled and car.tcs_enabled and car.stability_enabled, "road assists")
	# Excite roll independently of steering, speed and tire slip.
	car.angular_velocity = Vector3.BACK * 0.4
	var roll := 0.0
	for i in 2 * hz:
		await physics_frame
		roll = maxf(roll, absf(rad_to_deg(asin(car.global_basis.x.y))))
	check(roll > 0.1 and absf(car.global_basis.x.y) < 0.001, "roll recovery")
	car.set_command(1, 1, 0, 0)
	for i in roundi(0.1 * hz):
		await physics_frame
	var rack := rad_to_deg(car.steering)
	var demand := car.engine_demand
	# After the rack has settled, compare available steering at 72 km/h.
	await coast(car, Vector3(0, 0, -20))
	car.set_command(0.5, 0, 0, 0)
	for i in roundi(0.2 * hz):
		await physics_frame
	var angle := rad_to_deg(car.steering)
	# Repeat a lateral disturbance with the driver off the controls.
	await coast(car, Vector3(4, 0, -15))
	var assist := 0.0
	for i in roundi(0.25 * hz):
		await physics_frame
		assist = maxf(assist, absf(car.correction))
	return {"roll": roll, "rack": rack, "angle": angle, "demand": demand, "assist": assist}

func coast(car: Controller, velocity: Vector3) -> void:
	car.reset_vehicle(Transform3D.IDENTITY)
	for i in hz:
		await physics_frame
	car.linear_velocity = velocity
	for wheel in car.wheels:
		wheel.omega = -velocity.z / wheel.rest.y

func reverse_steering(car: Controller, speed: float) -> void:
	await coast(car, Vector3.FORWARD * speed)
	var peak := 0.0
	for steer in [1.0, -1.0, 0.0]:
		car.set_command(steer, 0, 0, 0)
		for i in hz:
			await physics_frame
			peak = maxf(peak, rad_to_deg(car.global_basis.y.angle_to(Vector3.UP)))
	print("Offroad reversal at %.0f km/h, peak tilt %.2f deg" % [speed * 3.6, peak])
	check(peak < 20.0 and car.global_basis.y.y > 0.99, "Offroad rollover or slow recovery")
