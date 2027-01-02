extends SceneTree

# Run with --headless --fixed-fps 60 --script res://tests/integration/DrivingLabTest.gd
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	run.call_deferred()

func ticks(count: int) -> void:
	for i in count:
		await physics_frame

func run() -> void:
	var scene := load("res://lab/DrivingLab.tscn") as PackedScene
	if scene == null:
		quit(1)
		return
	var lab := scene.instantiate()
	root.add_child(lab)
	current_scene = lab
	await ticks(150)
	var car := lab.find_child("Sport", true, false) as RigidBody3D
	var driver := lab.find_child("DriverInput", true, false)
	if car == null or driver == null or not driver.has_method("set_enabled") or not car.has_method("get_telemetry"):
		push_error("Missing Sport or DriverInput in the main scene")
		quit(1)
		return
	check(root.get_camera_3d() != null, "No active camera")
	var start := car.global_transform
	var data: Dictionary = car.get_telemetry()
	check(data.speed_kmh < 0.5 and absf(start.origin.y) < 0.05, "Car did not settle on the floor")
	check(data.wheels.size() == 4, "Expected four wheels")
	for wheel in data.wheels:
		check(wheel.surface == "dry", "Incorrect floor contact")
	for part in ["VisualBody", "WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		check(not car.get_node(part).find_children("*", "MeshInstance3D", true, false).is_empty(), "Missing mesh on " + part)
	driver.force_touch = true
	driver.set_enabled(true)
	var touch := InputEventScreenTouch.new()
	touch.index = 3
	touch.position = driver.regions[2].get_center()
	touch.pressed = true
	root.push_input(touch, true)
	await ticks(6)
	check(car.throttle > 0.9, "Touch throttle did not reach the car")
	var initial: Dictionary = lab.menu.state.duplicate()
	lab.menu._change(1, "stats")
	check(lab.menu.stats.is_visible_in_tree() and lab.menu.stats.is_processing(), "FPS counter did not start")
	lab.menu._change(0, "stats")
	check(not lab.menu.stats.is_processing(), "Hidden counter is still processing")
	lab.menu._change(initial.stats, "stats")
	lab.menu.open()
	check(paused and not driver.enabled and car.throttle == 0, "Pause did not release throttle")
	for index in 7:
		lab.menu.preset.item_selected.emit(index)
		check(lab.menu.state.preset == index, "Preset did not apply")
		if index in [1, 2, 4, 5, 6]:
			check(is_equal_approx(root.scaling_3d_scale, 1.0), "Unexpected resolution reduction in preset %d" % index)
			check(not root.use_taa and root.msaa_3d >= Viewport.MSAA_2X, "Unexpected AA in preset %d" % index)
	lab.menu.controls.touch.item_selected.emit(1)
	check(lab.menu.state.preset == 6, "Touch setting changed the graphics preset")
	for key_name in ["motion", "engine_volume", "road_volume", "effects_volume"]:
		lab.menu.controls[key_name].item_selected.emit(0)
		check(lab.menu.state[key_name] == 0 and lab.menu.state.preset == 6, "Invalid setting " + key_name)
	lab.menu.controls.drive.item_selected.emit(2)
	lab.menu.controls.steering.item_selected.emit(1)
	check(car.drive_mode == 2 and driver.steering_mode == 1, "Driver settings did not apply")
	check(lab.camera_motion == 0.0, "Camera motion setting ignored")
	for player in lab.vehicle_audio.get_children():
		check(not player.playing, "Audio channel did not mute")
	await process_frame
	await process_frame
	for scroll in lab.menu.find_children("*", "ScrollContainer", true, false):
		check(not scroll.get_h_scroll_bar().visible, "Unexpected horizontal scroll in settings")
	if lab.menu.mobile:
		check(lab.menu.controls.scale.is_item_disabled(4) and lab.menu.controls.scale.is_item_disabled(5), "Mobile must disable 125% and 150%")
	else:
		lab.menu.controls.scale.item_selected.emit(4)
		check(is_equal_approx(root.scaling_3d_scale, 1.25), "Supersampling did not apply")
	lab.menu.controls.scale.item_selected.emit(2)
	check(is_equal_approx(root.scaling_3d_scale, 0.85), "Downscaling did not apply")
	lab.menu._cancel()
	check(lab.menu.state == initial and not paused, "Menu cancel failed")
	check(car.drive_mode == initial.drive and driver.steering_mode == initial.steering, "Driving mode rollback failed")
	check(is_equal_approx(lab.camera_motion, initial.motion * 0.1), "Camera motion rollback failed")
	await ticks(3)
	check(driver.enabled and car.throttle == 0, "Touch throttle stuck after resume")
	driver.set_enabled(false)
	car.set_command(0, 1, 0, 0)
	await ticks(120)
	data = car.get_telemetry()
	print("Speed after 2 seconds: ", data.speed_kmh, " km/h")
	check(data.speed_kmh > 15 and start.basis.z.dot(car.global_position - start.origin) < -3, "Forward motion failed")
	car.set_command(0, 0, 1, 0)
	check(car.get_telemetry().braking, "Brake telemetry failed")
	await ticks(180)
	check(car.get_telemetry().speed_kmh < 1 and car.get_telemetry().gear > 0, "Held brake failed to stop car")
	car.set_command(0, 0, 0, 0)
	await ticks(5)
	car.set_command(0, 0, 1, 0)
	await ticks(60)
	check(car.get_telemetry().gear == -1 and car.linear_velocity.dot(start.basis.z) > 0.5, "Reverse failed")
	lab.reset()
	driver.set_enabled(true)
	await ticks(120)
	check(car.global_position.distance_to(start.origin) < 0.1 and car.get_telemetry().gear == 1, "Reset failed")
	check(not lab.has_node("TestCourse"), "Course must start hidden")
	lab.hud.mode_button.pressed.emit()
	check(lab.radial.visible and paused, "Radial pause")
	var center: Vector2 = lab.radial.size / 2
	var scale: float = lab.radial._scale_factor()
	for point in [center, center + Vector2(335, 0)*scale]:
		var finger_event := InputEventScreenTouch.new()
		finger_event.position = point
		finger_event.pressed = point == center
		root.push_input(finger_event, true)
	check(not paused and not lab.has_node("TestCourse"), "Drag out to cancel")
	lab.open_radial()
	for down in [true,false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		mouse.position = center + Vector2(-180,-105)*scale
		root.push_input(mouse, true)
	check(lab.radial.page == 5, "Mouse chooses vehicle")
	for down in [true,false]:
		var finger_event := InputEventScreenTouch.new()
		finger_event.position = center + Vector2(0,210)*scale
		finger_event.pressed = down
		root.push_input(finger_event, true)
	check(paused and lab.radial.page==13 and not lab.has_node("TestCourse"), "Changing track requires confirmation")
	lab.radial.choose(1)
	check(not paused and not lab.radial.visible, "Radial resume")
	await ticks(3)
	check(lab.has_node("TestCourse"), "Course missing")
	driver.set_enabled(false)
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(0, 0.15, -60)))
	await ticks(100)
	data = car.get_telemetry()
	check(data.wheels[0].surface == "dry" and data.wheels[1].surface == "ice", "Split surface mismatch")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_T
	key.pressed = true
	root.push_input(key, true)
	await ticks(120)
	check(not lab.has_node("TestCourse") and car.position.distance_to(start.origin) < 0.1, "Course teardown failed")
	for button in lab.hud.find_children("*", "Button", true, false):
		check(lab.hud.get_global_rect().encloses(button.get_global_rect()), "Offscreen HUD button " + button.text)
	lab.contact.visible = true
	var mat: ShaderMaterial = lab.contact.mesh.material
	var hub: Node3D = lab.view.hubs[0]
	hub.position.y += 0.3
	hub.reset_physics_interpolation()
	lab._update_contact(car.global_transform)
	var weights: Vector4 = mat.get_shader_parameter("tire_weight")
	check(weights.x == 0 and weights.y > 0.9 and weights.z > 0.9 and weights.w > 0.9, "Only the lifted wheel loses its contact shadow")
	car.position.y += 1.0
	car.reset_physics_interpolation()
	lab._update_contact(car.global_transform)
	check(mat.get_shader_parameter("tire_weight") == Vector4.ZERO and mat.get_shader_parameter("body_weight") == 0.0, "Airborne decals disappear")
	print("DrivingLab integration failures: ", failures)
	lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(1 if failures else 0)
