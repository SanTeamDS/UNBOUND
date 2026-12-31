extends SceneTree

var lab
var failures := 0
var checks := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func step(velocity: Vector3, snap := false, motion := 1.0, pose := Transform3D.IDENTITY, rate := 0.0) -> void:
	lab.rig.update(lab.camera, lab.arm, pose, velocity, rate, 0, true,
		Vector2.ZERO, 47.0, motion, 1.0/60.0, snap)

func cabin(velocity: Vector3, snap := false, motion := 1.0, dt := 1.0/60.0,
		pose := Transform3D.IDENTITY) -> Vector3:
	lab.rig.update(lab.camera, lab.arm, pose, velocity, 0.0, lab.rig.CABIN, false,
		Vector2.ZERO, 47.0, motion, dt, snap)
	return pose.affine_inverse() * lab.arm.global_position - lab.rig.DRIVER_EYE

func test_head() -> void:
	var lean := Vector3.ZERO
	for fps in [30, 60, 120]:
		cabin(Vector3.ZERO, true)
		var offset := Vector3.ZERO
		for i in fps / 2:
			offset = cabin(Vector3(6,0,-8) * (i+1) / fps, false, 1.0, 1.0/fps)
		if fps == 30:
			lean = offset
		check(lean.distance_to(offset) < 0.0001, "Head response at %d FPS" % fps)
	check(lean.x < -0.01 and lean.z > 0.02 and lab.arm.rotation.z > 0, "Inertial lean")
	check(cabin(Vector3(3,0,-4), false, 0.5).distance_to(lean * 0.5) < 0.001, "Half motion")
	var braking := Vector3.ZERO
	for i in 30:
		braking = cabin(Vector3(3,0,-4) * (29-i) / 30.0)
	check(braking.z < -0.02 and lab.arm.rotation.x < -0.1, "Head moves forward under braking")
	cabin(Vector3.ZERO, true)
	var bump := cabin(Vector3.UP * 1.2)
	check(bump.y < -0.001 and lab.arm.rotation.x < -0.1, "Suspension impulse")
	for i in 60:
		bump = cabin(Vector3.ZERO)
	check(bump.is_zero_approx(), "No idle vibration")
	var impact := Vector3.ZERO
	for i in 90:
		impact = cabin(Vector3.ONE * (i+1) * 2.0)
	check(impact.abs().x <= 0.0341 and impact.abs().y <= 0.0221 and impact.abs().z <= 0.0381,
		"Impact stays inside head limits")
	var bank := Transform3D(Basis(Vector3.BACK, 0.4), Vector3(5,2,7))
	var off := cabin(Vector3.ONE * -30.0, false, 0.0, 1.0/60.0, bank)
	check(off.is_zero_approx() and lab.arm.rotation.is_equal_approx(Vector3(-0.1,0,0))
		and lab.camera.fov == 59.0, "Disabling motion clears all head offsets and zoom")
	check(cabin(Vector3.ZERO, true).is_zero_approx(), "Teleport resets head")
	var rotated := Transform3D(Basis(Vector3.UP, PI/2), Vector3.ZERO)
	check(cabin(Vector3.LEFT * 2, false, 1.0, 0.05, rotated).z > 0, "Local acceleration axes")

func run() -> void:
	lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	for i in 45:
		await physics_frame
	lab.set_process(false)
	var cam: Camera3D = lab.camera
	var start := Vector3.UP * 0.62 + Vector3.BACK.rotated(Vector3.RIGHT, -0.3) * 6.55
	check(cam.global_position.distance_to(start) < 0.03, "Start framing")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_C
	key.pressed = true
	lab._input(key)
	check(lab.camera_mode == 1 and cam.global_position.z > 7.6, "C distant")
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_Y
	button.pressed = true
	lab._input(button)
	check(lab.camera_mode == 2 and cam.global_position.z < -1, "Y hood")
	var tint: Color = lab.rig.glass.albedo_color
	lab.change_view()
	check(lab.camera_mode == 3 and cam.global_position.x < -0.3 and lab.rig.glass.albedo_color.a < tint.a, "Cabin")
	var touch := InputEventScreenTouch.new()
	touch.index = 3
	touch.pressed = true
	lab._unhandled_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(90, 50)
	drag.index = 4
	lab._input(drag)
	check(lab.orbit == Vector2.ZERO, "Ignore other fingers")
	drag.index = 3
	lab._input(drag)
	check(lab.orbit.x < 0.0, "Drag")
	lab.reset()
	check(lab.camera_mode == 3 and lab.orbit == Vector2.ZERO and lab.finger == -1, "Reset keeps view")
	lab.change_view()
	check(lab.camera_mode == 0 and lab.rig.glass.albedo_color == tint, "Restore tint")
	step(Vector3.ZERO, true)
	step(Vector3(0,0,-0.15))
	check(lab.rig.surge > 0 and cam.fov > 47, "Acceleration")
	step(Vector3.ZERO)
	check(lab.rig.surge < 0, "Braking")
	step(Vector3(15,0,-20))
	check(lab.rig.yaw < 0 and lab.rig.yaw > -0.1, "Drift smoothing")
	step(Vector3.BACK * 15, true)
	check(is_zero_approx(lab.rig.yaw), "Reverse")
	step(Vector3(15,0,-20), true, 0.0, Transform3D.IDENTITY, 1.0)
	check(cam.global_position.is_equal_approx(start) and cam.fov == 47 and is_zero_approx(cam.global_rotation.y), "Motion off")
	step(Vector3.ZERO, false, 1.0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.14))
	check(lab.rig.height > 0 and lab.rig.height < 0.04, "Bump isolation")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6,7,0.2)
	shape.shape = box
	wall.add_child(shape)
	wall.position.z = 3.5
	root.add_child(wall)
	await physics_frame
	step(Vector3.ZERO, true)
	var hit := cam.global_position.z
	check(hit > 2.6 and hit < 3.3 and cam.global_position.y > 1.6, "Wall obstruction")
	wall.queue_free()
	await process_frame
	await physics_frame
	step(Vector3.ZERO)
	check(cam.global_position.z > hit and cam.global_position.z < hit + 0.5, "Soft recovery")
	for i in 90:
		step(Vector3.ZERO)
	check(cam.global_position.distance_to(start) < 0.01, "Full recovery")
	lab.car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(50,1,50)))
	lab._follow(0.1)
	lab.reset()
	check(cam.global_position.distance_to(start + lab.SPAWN.origin) < 0.02, "Immediate reset from teleport")
	test_head()
	lab.set_camera_model(1)
	step(Vector3.BACK*5, true)
	for i in 60: step(Vector3.BACK*5)
	check(not lab.rig._reverse, "Rollback without R keeps forward view")
	lab.rig.reverse_gear = true
	lab.rig.manual_look = true
	for i in 60: step(Vector3.BACK*5)
	check(not lab.rig._reverse, "Manual look overrides reverse")
	lab.rig.manual_look = false
	for i in 20: step(Vector3.BACK*5)
	check(not lab.rig._reverse, "Reverse delay")
	for i in 180: step(Vector3.BACK*5)
	check(lab.rig._reverse and cam.global_position.z < -5, "Automatic rear view")
	lab.rig.reverse_gear = false
	for i in 180: step(Vector3.FORWARD*5)
	check(not lab.rig._reverse and cam.global_position.z > 5, "Return to chase")
	lab.set_camera_model(0)
	print("Camera checks: ", checks, ", failures: ", failures)
	lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(int(failures > 0))

