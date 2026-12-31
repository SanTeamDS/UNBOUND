extends SceneTree
## RT_OUT must exist. Forward+ Vulkan, --fixed-fps 60 --disable-vsync.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	root.set_disable_input(true)
	w.hud.get_parent().hide()
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.fov = 52
	cam.make_current()
	var vp := root.get_viewport_rid()
	var out := OS.get_environment("RT_OUT")
	var csv := FileAccess.open(out.path_join("storm.csv"),FileAccess.WRITE)
	csv.store_line("round,scene,frame,gpu_ms,vram")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var rain = w.get_node("Rain")
	w.menu._profile(w.menu.RT_BALANCE)
	w.car.global_transform = Transform3D(Basis(Vector3.UP,-PI/2),Vector3(-20,w.car.global_position.y,10.4))
	w.player.global_position = Vector3(-15.6,w.player.global_position.y,10.4)
	w.car.reset_physics_interpolation()
	w.player.reset_physics_interpolation()
	var scenes := ["day","rain","storm"]
	for trial in 3:
		if trial > 0: scenes.reverse()
		for scene in scenes:
			w.menu.state.merge({"night":int(scene!="day"),"weather":2 if scene=="rain" else 3,
				"weather_fx":2,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0,"auto_exposure":0},true)
			w.menu._apply()
			w.presentation._update_atmosphere(0.0)
			RenderingServer.viewport_set_measure_render_time(vp,true)
			var start := Vector3(-24,2.1,10.4)
			var aim := Vector3(-5,1.3,10.4)
			if scene=="rain":
				start = Vector3(-13.5,1.25,15.2)
				aim = Vector3(-17.5,0.9,10.4)
			for i in range(-65,150):
				cam.look_at_from_position(start+Vector3.BACK*maxi(0,i)*0.018,aim)
				rain._fall.global_position = cam.global_position
				rain._fall.material_override.set_shader_parameter("clock",4.0+i/60.0)
				await RenderingServer.frame_post_draw
				if i < 0: continue
				csv.store_line("%d,%s,%d,%.5f,%d" % [trial,scene,i,
					RenderingServer.viewport_get_measured_render_time_gpu(vp),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)])
			var rt = w.presentation.road_rt
			print(scene," ",root.size," scale ",root.scaling_3d_scale," fog ",w.presentation.env.volumetric_fog_density)
			if not rt or rt.failed or not rt.shadows or not rt.reflections or not w.presentation.env.volumetric_fog_enabled or not rain._fall.visible:
				push_error("Unexpected storm settings")
				quit(1)
				return
			if trial == 0:
				cam.look_at_from_position(start,aim)
				rain._fall.global_position = start
				for i in 24: await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(out.path_join(scene+".png"))
	csv.close()
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	print("PASS storm")
	quit()
