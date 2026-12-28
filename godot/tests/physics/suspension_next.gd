extends SceneTree

const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func box(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	body.position = at
	body.set_meta("surface", "dry")
	root.add_child(body)

func run() -> void:
	box(Vector3.DOWN * 0.5, Vector3(30, 1, 200))
	for i in 12:
		var side := 1.0 if i % 2 else -1.0
		box(Vector3(side * 1.1, 0.045, -3.4 * i), Vector3(2, 0.09, 0.85))
	for model in ["Sport","Hatch","Offroad"]:
		var car: Controller = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		if model == "Hatch":
			car.spec = preload("res://vehicles/unbound/core/Hatch.tres")
		elif model == "Offroad":
			car.spec = preload("res://vehicles/unbound/core/Offroad.tres")
		root.add_child(car)
		await traverse(car)
		car.set_payload(3, 300)
		await traverse(car)
		car.queue_free()
		await physics_frame
	print("Suspension failures ", failures)
	quit(1 if failures else 0)

func traverse(car: Controller) -> void:
	var label := "Offroad" if car.spec.offroad else ("Hatch" if car.spec.hatch else "Sport")
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(0, 0, 6)))
	for i in 60:
		await physics_frame
	var ride := car.position.y if car.payload_kg > 0 else 0.0
	if car.payload_kg > 0: label += " loaded"
	car.linear_velocity = Vector3.FORWARD * 11.0
	for wheel in car.wheels:
		wheel.omega = 11.0 / wheel.rest.y
	var peak_roll := 0.0
	var peak_vy := 0.0
	var peak_load := 0.0
	var unloaded := 0
	var touched := 0
	# Allow for the heavier Offroad's stronger engine braking on the runout.
	for i in (660 if car.spec.offroad else 420):
		await physics_frame
		peak_roll = maxf(peak_roll, absf(rad_to_deg(asin(car.global_basis.x.y))))
		peak_vy = maxf(peak_vy, absf(car.linear_velocity.y))
		for wheel in car.wheels:
			peak_load = maxf(peak_load, wheel.load_n)
			if wheel.contact_point.y > 0.08:
				touched += 1
			if wheel.load_n <= 0.0:
				unloaded += 1
			check(wheel.load_n >= 0.0 and absf(wheel.compression) <= car.spec.travel + 0.0001, label + " invalid wheel state")
		if car.position.z < -52:
			break
	print("%s roll %.3f deg, vy %.3f m/s, load %.0f N, unloaded %d, raised %d" % [label, peak_roll, peak_vy, peak_load, unloaded, touched])
	print(label," final z ",car.position.z)
	check(car.position.z < -52 and touched > 90, label + " missed obstacles")
	check(absf(car.position.y - ride) < 0.003 and car.angular_velocity.length() < 0.02, label + " recovery")
