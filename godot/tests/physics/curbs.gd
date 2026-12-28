extends SceneTree

const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
var car: Controller
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func box(size: Vector3, pos: Vector3, surface: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.position = pos
	body.set_meta("surface", surface)
	body.add_child(shape)
	root.add_child(body)
	return body

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	box(Vector3(200, 1, 200), Vector3.DOWN * 0.5, "dry")
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	for height in [0.05, 0.10, 0.15]:
		var curb := box(Vector3(100, height, 8), Vector3.UP * height * 0.5, "wet")
		for yaw in [0, 35]:
			for direction in [1, -1]:
				await cross_step(height, yaw, direction, 0.45 if direction > 0 else 0.55)
		if height == 0.15:
			for direction in [1, -1]:
				for yaw in [0, 35]:
					await cross_step(height, yaw, direction, 0.095 if direction > 0 else 0.11)
		curb.queue_free()
	# Wheels point into a vertical wall when the car is on its side.
	box(Vector3(1, 10, 12), Vector3(-0.5, 5, 0), "ice")
	car.reset_vehicle(Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(0.02, 5, 0)))
	for i in 8:
		await physics_frame
	for wheel in car.wheels:
		check(not wheel.grounded and wheel.load_n == 0 and wheel.contact_point == Vector3.ZERO, "wall support")
	print("Curb failures ", failures)
	quit(1 if failures else 0)

func cross_step(height: float, yaw: int, direction: int, pedal: float) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw))
	car.reset_vehicle(Transform3D(basis, Vector3(0, 0.15, direction * 11)))
	for i in 90:
		await physics_frame
	car.set_command(0, pedal if direction > 0 else 0.0, pedal if direction < 0 else 0.0, 0)
	var peak := 0.0
	var load_peak := 0.0
	var early := false
	var late := false
	var top := false
	var valid := true
	var speed := 0.0
	for i in 720:
		await physics_frame
		peak = maxf(peak, absf(car.linear_velocity.y))
		var wet := 0
		for wheel in car.wheels:
			load_peak = maxf(load_peak, wheel.load_n)
			if not wheel.grounded:
				continue
			if wheel.surface == "wet":
				wet += 1
				var z := direction * wheel.node.global_position.z
				early = early or z > 4.01
				late = late or z < -4.01
				valid = valid and absf(wheel.contact_point.y - height) < 0.001 and absf(wheel.contact_point.z) <= 4.001
			else:
				valid = valid and wheel.surface == "dry" and absf(wheel.contact_point.y) < 0.001
		if wet == 4:
			top = true
		if speed == 0 and direction * car.position.z < 6:
			speed = car.linear_velocity.length() * 3.6
		if direction * car.position.z < -15:
			break
	print("%.2f yaw %d dir %d km/h %.1f peak vy %.3f load %.0f early %s late %s" % [height, yaw, direction, speed, peak, load_peak, early, late])
	check(top and direction * car.position.z < -14, "crossing")
	check(valid, "contact or surface")
	check(early and late, "tread contact")
	check(peak < 0.75 and load_peak < 16000 and car.global_basis.y.y > 0.99, "impact")
