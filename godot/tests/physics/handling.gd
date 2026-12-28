extends SceneTree

const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
var car: Controller
var failures := 0
var hz := Engine.physics_ticks_per_second

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("Mode %d: %s" % [car.drive_mode, label])

func wait_seconds(seconds: float) -> void:
	for i in roundi(hz * seconds):
		await physics_frame

func start() -> void:
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3.UP * 0.15))
	await wait_seconds(1.5)

func run() -> void:
	var road := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1000, 2, 1000)
	shape.position.y = -1
	road.set_meta("surface", "dry")
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	check(car.drive_mode == 0, "default mode")
	var peaks := []
	for mode in 4:
		car.set_drive_mode(mode)
		await straight()
		var normal := await turn(0.0)
		var short_pull := await turn(0.25)
		var peak := await turn(1.0 / 3.0)
		print("mode ", mode, " peak slip degrees (normal, 250 ms, 333 ms) ", Vector3(normal, short_pull, peak))
		check(normal < 6 and short_pull > normal + 4 and peak > short_pull + 2, "progressive slide")
		peaks.append(peak)
		check(car.stability_enabled == (mode != 2), "ESC profile")
	check(peaks[1] > peaks[0] + 2, "Sport permits more slip than Comfort")
	print("Handling failures ", failures)
	quit(1 if failures else 0)

func straight() -> void:
	await start()
	car.set_command(0, 1, 0, 0)
	var ticks := 0
	while -car.linear_velocity.z < 100/3.6 and ticks < 9*hz:
		await physics_frame
		ticks += 1
	var elapsed := float(ticks)/hz
	check(elapsed >= 4.5 and elapsed <= 5.5, "0-100")
	check(absf(car.position.x) < 0.05 and absf(car.angular_velocity.y) < 0.01, "straight tracking")
	for w in car.wheels:
		check(w.grounded and absf(w.contact_point.y) < 0.001 and w.contact_point.z < -10, "world contact")
	var z := car.position.z
	car.set_command(0, 0, 1, 0)
	for i in 6*hz:
		await physics_frame
		if car.linear_velocity.length() < 0.15:
			break
	var distance := z - car.position.z
	check(distance >= 34 and distance <= 40 and car.gear > 0, "100-0")
	car.set_command(0, 0, 0, 0)
	car.set_command(0, 0, 1, 0)
	await wait_seconds(5)
	var reverse := car.linear_velocity.z * 3.6
	print("mode %d 0-100 %.3fs 100-0 %.2fm reverse %.2f km/h" % [car.drive_mode, elapsed, distance, reverse])
	check(car.gear == -1 and reverse > 30 and reverse <= car.spec.reverse_kmh + 1, "reverse limit")
	car.set_command(0, 1, 0, 0)
	await wait_seconds(2)
	check(car.gear == 1 and car.linear_velocity.z < 0, "brake through reverse into forward")
	car.set_command(0, 0, 0, 0)
	car.set_command(0, 1, 0, 0)
	await wait_seconds(1)
	check(car.gear == 1 and car.linear_velocity.z < -2, "forward re-engagement")

func turn(duration: float) -> float:
	await start()
	car.set_command(0, 1, 0, 0)
	await wait_seconds(2.5)
	car.set_command(0.55, 0, 0, 0)
	await wait_seconds(0.6)
	var peak := 0.0
	for i in 3*hz:
		var pull := i < roundi(duration*hz)
		var counter := 0.0
		if car.drive_mode == 2:
			# Simulate the driver catching the slide, with no stability aid.
			counter = clampf(car.get_telemetry().slip_angle * 2.7 + car.angular_velocity.y * 0.4, -1, 1)
		car.set_command(0.55 if pull else counter, 0, 0, float(pull))
		await physics_frame
		peak = maxf(peak, absf(rad_to_deg(car.get_telemetry().slip_angle)))
	check(absf(car.angular_velocity.y) < 0.05 and absf(car.get_telemetry().slip_angle) < 0.02, "recovery")
	check(car.linear_velocity.length() > 6 and peak < 55, "spin or stop")
	return peak
