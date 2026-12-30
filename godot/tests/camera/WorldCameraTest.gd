extends SceneTree
## Run at --fixed-fps 60. Exercise the real Sport door, not a forced state switch.

var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	for i in 90: await process_frame
	var camera := root.get_camera_3d()
	check(w.player.camera == camera and w.camera == camera, "Single gameplay camera")
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		w.menu.state.auto_exposure = 1
		w.menu.state.motion_blur = 1
	w.menu._change(3,"fov")
	for i in 12: await process_frame
	var lens := Vector3(camera.fov,camera.near,camera.far)
	check(is_equal_approx(lens.x,50.0), "Walking respects the selected vertical FOV")
	var scale := root.scaling_3d_scale
	var attributes := camera.attributes
	var compositor := camera.compositor
	var last := camera.global_transform
	var max_step := 0.0
	var max_angle := 0.0
	var driving := 0
	var returned := 0
	var stable := true
	w.interact()
	for i in 640:
		await process_frame
		var pose := camera.global_transform
		var a := pose.basis.get_rotation_quaternion().angle_to(last.basis.get_rotation_quaternion())
		max_angle = maxf(max_angle,rad_to_deg(a))
		max_step = maxf(max_step,pose.origin.distance_to(last.origin))
		last = pose
		stable = stable and camera.current and camera == root.get_camera_3d() and camera.attributes == attributes \
				and camera.compositor == compositor and is_equal_approx(root.scaling_3d_scale,scale) \
				and absf(lens.x-camera.fov) < 0.1 and lens.y == camera.near and lens.z == camera.far
		if w.session.state == "drive":
			driving += 1
			if driving == 30: w.interact()
		if driving > 0 and w.session.state == "foot":
			returned += 1
			if returned >= 40: break
	print("World camera max step ",max_step," m / ",max_angle," deg")
	check(returned == 40 and not w.driver.enabled, "Sport entry and exit")
	check(stable, "Persistent camera, lens, render scale, exposure and effects")
	check(max_step < 0.25 and max_angle < 3.0, "Smooth camera path at 60 Hz")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	for i in 8: await process_frame
	print("World camera failures ",int(failed))
	quit(int(failed))
