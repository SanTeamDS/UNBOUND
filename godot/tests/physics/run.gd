extends SceneTree

const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
var car: Controller
var road := StaticBody3D.new()
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func frames(count: int) -> void:
	for i in count:
		await physics_frame

func start(surface := "dry") -> void:
	road.set_meta("surface", surface)
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3.UP * 0.15))
	await frames(90)

func run() -> void:
	if "--120hz" in OS.get_cmdline_user_args():
		Engine.physics_ticks_per_second = 120
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(100, 2, 16000)
	shape.position.y = -1
	road.add_child(shape)
	root.add_child(road)
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	root.add_child(car)
	await start()
	print("Wheelbase ", car.spec.wheelbase, " rear radius ", car.spec.rear_radius)
	var path := "res://vehicles/unbound/view/geometry.json"
	if ResourceLoader.exists(path, "JSON"):
		var geometry := ResourceLoader.load(path, "JSON") as JSON
		for key in ["wheelbase", "front_track", "rear_track", "front_radius", "rear_radius"]:
			check(is_equal_approx(car.spec.get(key), geometry.data[key]), "resource geometry " + key)
	var hz := Engine.physics_ticks_per_second
	var origin := car.position
	await frames(60 * hz)
	check(origin.distance_to(car.position) < 0.05, "idle drift")
	check(absf(car.wheels[0].omega) < 0.01, "idle vibration")
	await handling(hz)
	await touch_input()
	await split_braking(hz)
	var csv: FileAccess
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--csv="):
			csv = FileAccess.open(arg.trim_prefix("--csv="), FileAccess.WRITE)
			check(csv != null, "CSV open")
	if csv:
		csv.store_csv_line(["godot", "platform", "physics_hz", "surface", "t100_s", "brake_m"])
	var previous := 0.0
	for surface in ["dry", "dry", "dry", "dry", "dry", "wet", "ice"]:
		await start(surface)
		car.set_command(0, 1, 0, 0)
		var ticks := 0
		while car.linear_velocity.length() < 100/3.6 and ticks < 55*hz:
			await physics_frame
			ticks += 1
		var elapsed := float(ticks)/hz
		check(car.linear_velocity.length() >= 100/3.6, "100 km/h not reached")
		var z := car.position.z
		car.set_command(0, 0, 1, 0)
		for i in 30*hz:
			await physics_frame
			if car.linear_velocity.length() < 0.15:
				break
		var distance := z - car.position.z
		print(surface, " 0-100 s ", elapsed, " stop m ", distance)
		if csv:
			csv.store_csv_line([Engine.get_version_info().string, OS.get_name(), str(hz), surface, str(elapsed), str(distance)])
		if surface == "dry":
			check(elapsed >= 4.5 and elapsed <= 5.5, "acceleration")
			check(distance >= 34 and distance <= 40, "braking distance")
		else:
			check(distance > previous, "surface friction")
		previous = distance
		check(car.gear > 0 and car.linear_velocity.length() < 0.2, "stop")
		car.set_command(0, 0, 0, 0)
		car.set_command(0, 0, 1, 0)
		await frames(hz)
		check(car.gear == -1 and car.linear_velocity.z > 0.3, "reverse")
	await start()
	car.set_command(0, 1, 0, 0)
	await frames(70 * hz)
	var vmax := -car.linear_velocity.z * 3.6
	print("vmax ", vmax, " gear ", car.gear)
	check(car.gear == 6 and vmax >= 250 and vmax <= 280, "top speed")
	print("Failures ", failures)
	quit(failures)

func split_braking(hz: int) -> void:
	await start()
	car.set_command(0, 1, 0, 0)
	await frames(hz * 2)
	var strip := CollisionShape3D.new()
	strip.shape = BoxShape3D.new()
	strip.shape.size = Vector3(20, 1, 200)
	strip.position = Vector3(10, -0.499, 0)
	strip.set_meta("surface", "ice")
	road.add_child(strip)
	await frames(3)
	check(car.wheels[0].surface == "dry" and car.wheels[1].surface == "ice", "shape profile")
	car.set_command(0, 0, 1, 0)
	await frames(hz / 4)
	check(car.angular_velocity.y > 0.1, "split braking yaw")
	strip.queue_free()

func handling(hz: int) -> void:
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3.UP * 8))
	car.set_command(0, 1, 0, 0)
	await frames(hz / 2)
	check(not car.wheels[0].grounded and absf(car.linear_velocity.z) < 0.01, "airborne drive")
	await start()
	car.set_command(0, 1, 0, 0)
	await frames(hz * 2)
	car.set_command(0.35, 0, 0, 0)
	await frames(hz)
	check(car.position.x > 0.5 and car.wheels[1].angle > car.wheels[0].angle, "right turn")
	car.set_command(0.35, 0, 0, 1)
	await frames(hz / 3)
	check(absf(car.wheels[2].omega) < 1 and absf(car.wheels[0].omega) > 3, "rear lock")
	road.rotation.x = atan(0.15)
	car.reset_vehicle(Transform3D(road.basis, road.basis.y * 0.15))
	car.set_command(0, 0, 0, 1)
	await frames(2*hz)
	var parked := car.position
	await frames(10*hz)
	print("Slope drift m ", car.position.distance_to(parked))
	check(car.position.distance_to(parked) < 0.05, "parking brake")
	road.rotation.x = 0

func touch_input() -> void:
	await start()
	var driver := preload("res://vehicles/unbound/core/DriverInput.tscn").instantiate()
	driver.force_touch = true
	root.add_child(driver)
	driver.bind_vehicle(car)
	await frames(3)
	for id in [0, 2, 4]:
		var event := InputEventScreenTouch.new()
		event.index = id
		event.position = driver.regions[id].get_center()
		event.pressed = true
		root.push_input(event, true)
	await frames(4)
	check(car.steer < 0 and car.throttle == 1 and car.handbrake == 1, "multi touch")
	var gas: Vector2 = driver.regions[2].get_center()
	var outside := Vector2(32, 32)
	drag(2, outside)
	await frames(2)
	check(car.throttle == 0 and car.handbrake == 1, "drag outside")
	touch(7, outside)
	drag(7, gas)
	await frames(2)
	check(car.throttle == 0 and not driver.touches.has(7), "camera finger")
	drag(2, gas)
	await frames(2)
	check(car.throttle == 1, "drag back onto gas")
	touch(2, gas, true)
	drag(2, gas)
	await frames(2)
	check(car.throttle == 0 and not driver.touches.has(2), "cancel touch")
	touch(2, gas)
	await frames(2)
	check(car.throttle == 1, "new press after cancellation")
	var release := InputEventScreenTouch.new()
	release.index = 2
	root.push_input(release, true)
	await frames(3)
	check(car.throttle == 0 and car.handbrake == 1, "release order")
	driver.set_enabled(false)
	paused = true
	check(car.handbrake == 0 and car.steer == 0 and not driver.buttons.visible, "disable")
	paused = false
	driver.set_enabled(true)
	await frames(3)
	drag(4, gas)
	await frames(2)
	check(driver.touches.is_empty() and car.throttle == 0 and car.handbrake == 0, "pause clears capture")
	touch(4, gas)
	await frames(2)
	check(car.throttle == 1, "new press after pause")
	driver.queue_free()

func drag(id: int, pos: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = pos
	root.push_input(event, true)

func touch(id: int, pos: Vector2, cancel := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = pos
	event.pressed = not cancel
	event.canceled = cancel
	root.push_input(event, true)


