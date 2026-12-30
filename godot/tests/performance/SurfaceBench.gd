extends SceneTree
## Fixed cameras for Riverside. Run with --fixed-fps 60 and SURFACE_OUT set.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out := OS.get_environment("SURFACE_OUT")
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	world.hud.get_parent().hide()
	var menu = world.menu
	var pc := RenderingServer.get_current_rendering_method() == "forward_plus"
	menu._profile(5 if pc else 2)
	menu.state.merge({"scale":3,"weather":0,"night":0,"adaptive":0,"vsync":0,"fps":5,
		"finish":2,"surface_detail":2,"dirt":0,"coat":1,"filter":0,"ssr":int(pc),
		"auto_exposure":0,"motion_blur":0,"probe":int(pc)},true)
	menu._apply()
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.fov = 49
	camera.make_current()
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	for i in 60: await RenderingServer.frame_post_draw
	print("VIEW ",root.size," scale ",root.scaling_3d_scale)
	var chassis = world.view.chassis
	paused = true
	var csv := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	csv.store_line("scene,round,frame,gpu_ms")
	for trial in 3:
		for slot in 6:
			var scene: String = ["dry","rain","drying","night","paint","beads"][(slot + trial * 2) % 6]
			menu.state.weather = 3 if scene == "rain" else (0 if scene in ["paint","dry"] else 1)
			menu.state.night = int(scene == "night")
			world.last_weather = -1
			menu._apply()
			if scene == "drying":
				for i in 75: world._dry_road(1.0)
			world.restore_pool_level(world.road_water)
			camera.look_at_from_position(Vector3(-16.1,1.04,10.6),Vector3(-11,0.34,14.4))
			if scene in ["paint","beads"]:
				camera.look_at_from_position(chassis.to_global(Vector3(2.15,1.13,3.54)),chassis.to_global(Vector3(0,0.78,1.25)))
			for i in 48: await RenderingServer.frame_post_draw
			if trial == 0:
				print(scene," water ",world.road_water," pool ",world.pool_level()," paint ",world.view.paint.get_shader_parameter("wetness"))
				root.get_texture().get_image().save_png(out.path_join(scene+".png"))
			for i in 155:
				await RenderingServer.frame_post_draw
				if i >= 5:
					csv.store_line("%s,%d,%d,%.5f" % [scene,trial,i-5,RenderingServer.viewport_get_measured_render_time_gpu(vp)])
		print("ROUND ",trial," VRAM ",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	csv.close()
	paused = false
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	await process_frame
	quit()
