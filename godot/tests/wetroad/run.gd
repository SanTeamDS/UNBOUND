extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var lab := preload("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	var road := lab.get_node("WetRoad")
	var grid: ShaderMaterial = lab.get_node("Floor/Grid").material_override
	var capture := "--capture" in OS.get_cmdline_user_args()
	if capture:
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(800, 450)
		lab.hud.hide()
		lab.menu.hide()
		lab.headlights = true
		lab.camera_mode = 0
		lab.orbit.x = 0.6
	for i in 5:
		var night := i == 3
		var wet := [0.0, 0.6, 1.0, 1.0, 0.0][i] as float
		var rain := float(i >= 2)
		if lab.has_node("Night"):
			lab.get_node("Night").call("apply_weather", night, rain, wet, i % 3)
		road.call("apply_weather", night, rain, wet, i % 3)
		check(is_equal_approx(grid.get_shader_parameter("wet"), wet), "wet")
		check(is_equal_approx(grid.get_shader_parameter("rain"), rain), "rain")
		check(grid.get_shader_parameter("quality") == i % 3, "quality")
		check(road.is_processing() == (wet > 0), "idle")
		for frame in 7:
			await process_frame
		if capture:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.godot/phase0/wet/%d.png" % i)
		if i == 3:
			lab.headlights = false
			lab.car.braking = false
			lab._read()
			for frame in 4:
				await process_frame
			check(grid.get_shader_parameter("lights") == Vector3.ZERO, "lights disabled")
			if capture:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://.godot/phase0/wet/off.png")
		if i == 2:
			lab.toggle_course()
			var track := lab.get_node("TestCourse")
			var count := 0
			for batch in track.get_children():
				if batch is MultiMeshInstance3D and batch.name != "NightMarkers":
					count += 1
					check(batch.material_override is ShaderMaterial and batch.material_override.get_shader_parameter("course") == true, "course")
			check(count > 0, "batches")
			if capture:
				var saved: Transform3D = lab.camera.global_transform
				lab.set_process(false)
				lab.camera.global_position = Vector3(0, 5, -31)
				lab.camera.look_at(Vector3(0, 0, -49))
				road.call("apply_weather", false, 0.8, 1.0, 1)
				for frame in 5:
					await process_frame
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://.godot/phase0/wet/course.png")
				lab.camera.global_transform = saved
				lab.set_process(true)
			lab.toggle_course()
	lab.queue_free()
	for i in 24:
		OS.delay_msec(15)
		await process_frame
	print("WetRoad failures ", failures)
	quit(1 if failures else 0)
