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
	var csv := FileAccess.open(out.path_join("sky.csv"),FileAccess.WRITE)
	csv.store_line("round,scene,frame,gpu_ms,vram")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	w.menu._profile(w.menu.RT_BALANCE)
	w.car.global_transform = Transform3D(Basis(Vector3.UP,-PI/2),Vector3(-20,w.car.global_position.y,10.4))
	w.player.global_position = Vector3(-15.6,w.player.global_position.y,10.4)
	w.car.reset_physics_interpolation()
	w.player.reset_physics_interpolation()
	var scenes := ["day","sunset","dawn"]
	for trial in 3:
		if trial > 0: scenes.reverse()
		for scene in scenes:
			w.menu.state.merge({"night":{"day":0,"sunset":3,"dawn":2}[scene],"weather":1,
				"weather_fx":2,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0,"auto_exposure":0},true)
			w.menu._apply()
			w.presentation._update_atmosphere(0.0)
			RenderingServer.viewport_set_measure_render_time(vp,true)
			var start := Vector3(-5,12,16)
			var direction: Vector3 = w.presentation.sun.global_basis.z
			var aim := start + (Vector3(0.35,0.28,-1.0) if scene=="day" else direction+Vector3(0,0.10,0))*30.0
			w.presentation._wind = 0.12
			for i in range(-65,150):
				cam.look_at_from_position(start+Vector3.BACK*maxi(0,i)*0.018,aim)
				w.presentation._update_atmosphere(1.0/60.0)
				await RenderingServer.frame_post_draw
				if i < 0: continue
				csv.store_line("%d,%s,%d,%.5f,%d" % [trial,scene,i,
					RenderingServer.viewport_get_measured_render_time_gpu(vp),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)])
			var rt = w.presentation.road_rt
			print(scene," ",root.size," scale ",root.scaling_3d_scale," fog ",w.presentation.env.volumetric_fog_density)
			if not rt or rt.failed or not rt.shadows or not rt.reflections or not w.presentation.env.volumetric_fog_enabled:
				push_error("Unexpected sky settings")
				quit(1)
				return
			if trial == 0:
				cam.look_at_from_position(start,aim)
				for i in 24: await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(out.path_join(scene+".png"))
	csv.close()
	if "--cycle" in OS.get_cmdline_user_args():
		w.menu._change(3,"night")
		w.menu._change(0,"weather")
		w.menu._change(1,"weather_cycle")
		var rain = w.get_node("Rain")
		for second in 181:
			if second > 0: w._advance_weather_cycle(1.0)
			w.presentation._update_atmosphere(1.0/60.0)
			if rain._fall: rain._fall.global_position = cam.global_position
			cam.look_at_from_position(Vector3(-5,12,16),Vector3(5,17,-14))
			await RenderingServer.frame_post_draw
			if second in [0,60,95,125,180]:
				for i in 12: await RenderingServer.frame_post_draw
				print("Weather ",second," ",w.current_rain()," wet ",w.road_water)
				root.get_texture().get_image().save_png(out.path_join("cycle-%d.png"%second))
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	print("PASS sky")
	quit()
