extends SceneTree
func _initialize():
	run.call_deferred()

func run():
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().is_empty():
		print("Capture skipped. Run with a graphics driver and -- <output_folder>.")
		quit()
		return
	var lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	current_scene = lab
	lab.set_process_input(false)
	for i in 65: await physics_frame
	lab.driver.set_enabled(false)
	lab.car.freeze = true
	lab.car.transform = Transform3D.IDENTITY
	lab.car.reset_physics_interpolation()
	lab.base_fov = 47
	lab.camera_motion = 0
	lab.hud.visible = false
	lab.set_process(false)
	var path = ProjectSettings.globalize_path("res://../tools/interior/")+OS.get_cmdline_user_args()[0]+"/"
	DirAccess.make_dir_recursive_absolute(path)
	for i in 16:
		if i in [11,12]:
			lab.camera_mode = 3
			lab.rig.set_cabin(true)
			lab._reset_camera()
			lab.car.steering = 0.21
			lab.car.gear = 4
			lab.car.rpm = 5120
			lab.car.linear_velocity = Vector3(0,0,-32)
			lab.car.set_command(0.5,0.8,0,0)
			lab.hud.visible = i == 12
			lab._read()
			for j in 10: await physics_frame
		elif i == 15:
			lab.rig.set_cabin(true)
			lab.car.steering = 0.0
			lab.car.linear_velocity = Vector3.ZERO
			lab.car.rpm = 900
			lab.car.gear = 0
			lab.car.set_command(0,0,0,0)
			lab.arm.position = Vector3(-0.33,1.215,0.49)
			lab.arm.rotation = Vector3(-0.345,-0.08,0)
			lab.camera.fov = 49
			for j in 10: await physics_frame
		elif i >= 13:
			lab.hud.visible = false
			lab.rig.set_cabin(false)
			lab.car.get_node("WheelFL").basis = Basis(Vector3.UP,0.65 if i == 13 else -0.5)
			lab.arm.look_at_from_position(Vector3(-2.2,0.55,-1.34),Vector3(0,0.43,-1.34))
			lab.camera.fov = 47
		elif i < 4:
			lab.camera_mode = i
			lab.rig.set_cabin(i == 3)
			lab._reset_camera()
		elif i < 6:
			lab.orbit = Vector2(0.84 if i == 4 else -0.84,0.16)
			lab.snap = true
			lab._follow(0)
		else:
			lab.rig.set_cabin(false)
			var pos = [Vector3(-5,1,0),Vector3(-3.9,1.65,-4),Vector3(-2.2,0.55,-1.34),Vector3(0,-5,0.5),Vector3(3.9,1.4,4)][i-6]
			lab.get_node("Floor/Grid").visible = i != 9
			lab.contact.visible = i != 9
			lab.arm.look_at_from_position(pos,Vector3(0,0.43,-1.34) if i == 8 else Vector3(0,0.72,0))
			lab.camera.fov = 47
		for j in 4: await process_frame
		await RenderingServer.frame_post_draw
		if "cockpit" in lab.view:
			var panel = lab.view.cockpit
			assert(panel.instruments.visible == (i in [3,4,5,11,12,15]))
			if i in [11,12]:
				assert(panel.speed.text == "115" and panel.gear.text == "4")
				assert(panel.revs.text.ends_with("5120") and panel.strip.visible_instance_count == 16)
				assert(is_equal_approx(panel.wheel.rotation.z,-1.05))
		print(i," ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)," ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		root.get_texture().get_image().save_png(path+str(i)+".png")
	if "cockpit" in lab.view:
		lab.rig.set_cabin(true)
		lab.car.gear = -1
		lab.car.set_command(-0.2,0,0.7,0)
		lab.car.steering = -0.15
		for j in 12: await physics_frame
		assert(lab.view.cockpit.gear.text == "R")
		assert(lab.view.cockpit.wheel.rotation.z > 0)
		lab.change_view()
		for j in 3: await process_frame
		assert(not lab.view.cockpit.instruments.visible)
		print("PASS gear, rpm, steering, visibility")
	lab.queue_free()
	for j in 8: await process_frame
	quit()

