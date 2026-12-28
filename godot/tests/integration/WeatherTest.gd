extends SceneTree

var failures := 0
var lab: Node

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	run.call_deferred()

func ticks(n: int) -> void:
	for i in n:
		await physics_frame

func stop_distance(weather: int) -> float:
	lab.reset()
	lab.menu._change(weather, "weather")
	var car: RigidBody3D = lab.car
	await ticks(90)
	car.set_command(0, 1, 0, 0)
	for i in 720:
		await physics_frame
		if car.linear_velocity.length() >= 100.0/3.6:
			break
	check(car.linear_velocity.length() >= 100.0/3.6, "Failed to reach test speed")
	var start := car.position.z
	car.set_command(0, 0, 1, 0)
	for i in 420:
		await physics_frame
		if car.linear_velocity.length() < 0.15:
			break
	check(car.linear_velocity.length() < 0.15, "Braking failed")
	car.set_command(0, 0, 0, 0)
	return start - car.position.z

func run() -> void:
	lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	current_scene = lab
	lab.menu._defaults()
	await ticks(40)
	var original: Dictionary = lab.menu.state.duplicate()
	lab.menu.open()
	lab.menu._change(1,"night")
	lab.menu._change(3,"weather")
	check(lab.headlights and lab.night_active, "Automatic lights")
	check(lab.menu.state.preset == original.preset, "Changed preset")
	lab.menu._cancel()
	check(lab.menu.state == original and not lab.headlights, "Cancel weather")
	for key in [KEY_N,KEY_P]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.pressed = true
		root.push_input(event,true)
	await ticks(4)
	check(lab.headlights and lab.menu.state.weather == 1, "Keyboard shortcuts")
	check(not lab.get_node("Rain").get("_rain") and lab.car.wheels[0].surface == "wet", "Post rain")
	lab._dry_road(75.0)
	var water: float = lab.road_water
	check(water > 0.41 and water < 0.43, "Drying rate")
	lab.reset()
	lab.menu.open()
	await process_frame
	check(lab.road_water == water, "Paused drying")
	lab.menu._change(3, "weather")
	lab.menu._cancel()
	lab.menu._apply()
	check(lab.road_water == water and lab.car.wheels[0].road_wetness == water, "Water reset on cancel")
	lab._dry_road(80.0)
	# Wait until the wheels have settled after the reset above.
	await ticks(60)
	check(lab.menu.state.weather == 0 and lab.car.wheels[0].surface == "dry", "Drying incomplete")
	lab.lights()
	lab.toggle_course()
	for i in 7:
		lab.menu._profile(i)
		lab.menu._apply()
		check(not lab.headlights, "Lost manual lights")
	lab.menu._change(3,"weather")
	lab.driver.set_enabled(false)
	lab.car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(0,0.15,-60)))
	await ticks(80)
	check(lab.car.wheels[0].surface=="wet" and lab.car.wheels[1].surface=="ice", "Ice overridden")
	for i in 4:
		lab.change_view()
		await ticks(4)
		check(lab.camera.global_transform.is_finite(), "Invalid camera")
	lab.toggle_course()
	lab.menu._defaults()
	var dry := await stop_distance(0)
	var rain := await stop_distance(2)
	var storm := await stop_distance(3)
	print("100-0 m dry, rain, storm ", [dry, rain, storm])
	check(dry > 34 and dry < 41 and rain > dry and storm > rain, "Grip ordering")
	lab.menu._defaults()
	await ticks(4)
	check(not lab.get_node("Rain").is_processing() and not lab.get_node("WetRoad").is_processing(), "Dry overhead")
	lab.queue_free()
	for i in 24:
		OS.delay_msec(15)
		await process_frame
	print("Weather failures ", failures)
	quit(1 if failures else 0)

