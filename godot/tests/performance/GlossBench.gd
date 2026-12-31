extends SceneTree
# Set RT_OUT and run with --fixed-fps 60 --disable-vsync.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	root.set_disable_input(true)
	w.controls.set_process_input(false)
	w.hud.get_parent().hide()
	var menu = w.menu
	var out := OS.get_environment("RT_OUT")

	var cam := Camera3D.new()
	w.add_child(cam)
	cam.fov = 52
	cam.make_current()
	var vp := root.get_viewport_rid()
	var csv := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	csv.store_line("round,mode,frame,gpu_ms,scene,wall_ms,vram_bytes")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var pose: Transform3D = w.car.global_transform
	var foot: Transform3D = w.player.global_transform
	w.car.global_transform = Transform3D(Basis(Vector3.UP,-PI/2),Vector3(-20,pose.origin.y,10.4))
	w.player.global_transform = Transform3D(foot.basis,Vector3(-15.6,foot.origin.y,10.4))
	w.car.reset_physics_interpolation()
	w.player.reset_physics_interpolation()
	var modes := ["balance"]
	for trial in 3:
		for name in modes:
			menu._profile(menu.RT_BALANCE)
			menu.state.merge({"weather":2,"weather_cycle":0,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0,"auto_exposure":0,"gi":0,"rtgi":0},true)
			menu._apply()
			RenderingServer.viewport_set_measure_render_time(vp,true)
			for scene in ["car","shops"]:
				var shops: bool = scene == "shops"
				menu._change(int(shops),"night")
				var start := Vector3(-16,1.55,17.4) if shops else Vector3(-16.8,1.65,13.4)
				var aim := Vector3(-10,1,23.5) if shops else Vector3(-20,0.8,10.4)
				w.car.global_position = Vector3(-11,pose.origin.y,17) if shops else Vector3(-20,pose.origin.y,10.4)
				w.player.global_position = Vector3(-12.4,foot.origin.y,19) if shops else foot.origin
				w.car.reset_physics_interpolation()
				w.player.reset_physics_interpolation()
				cam.look_at_from_position(start,aim)
				for i in 90: await RenderingServer.frame_post_draw
				var effect = w.presentation.road_rt
				print(name," ",scene," ",root.size," scale ",root.scaling_3d_scale," water ",w.road_water," RTAO ",effect.rtao)
				if effect.failed or not effect.shadows or not effect.reflections or effect.gi!=(name=="rtgi") or w.presentation.env.sdfgi_enabled!=(name=="sdfgi"):
					push_error("RT configuration failed")
					quit(1)
					return
				var mem := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
				var last := Time.get_ticks_usec()
				for i in 150:
					cam.look_at_from_position(start+Vector3.RIGHT*i*0.009,aim)
					await RenderingServer.frame_post_draw
					var now := Time.get_ticks_usec()
					csv.store_line("%d,%s,%d,%.5f,%s,%.5f,%d" % [trial,name,i,RenderingServer.viewport_get_measured_render_time_gpu(vp),scene,(now-last)*0.001,mem])
					last = now
				if trial==0:
					cam.look_at_from_position(start,aim)
					for i in 20: await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(out.path_join(name+"-"+scene+".png"))
	csv.close()
	menu._change(0,"night")
	menu._change(0,"weather")
	cam.look_at_from_position(Vector3(-15,1.65,20),Vector3(-11,0.8,17))
	for i in 60: await RenderingServer.frame_post_draw
	print("Dry water ",w.road_water," RT ",w.presentation.road_rt.reflections)
	if w.road_water > 0.0 or not w.presentation.road_rt.reflections or w.presentation.road_rt.failed:
		quit(1)
		return
	root.get_texture().get_image().save_png(out.path_join("dry.png"))
	menu._change(0,"rt_wet_road")
	for i in 30: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("dry-off.png"))
	print("PASS G33")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()

