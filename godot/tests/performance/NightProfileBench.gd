extends SceneTree
## Vulkan, --fixed-fps 60 --disable-vsync. Use a fresh profile and set NIGHT_OUT.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out := OS.get_environment("NIGHT_OUT")
	if out.is_empty() or not DirAccess.dir_exists_absolute(out):
		quit(2)
		return
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.hud.get_parent().hide()
	var menu = w.menu
	var pc: bool = menu.forward
	var rt: bool = w.presentation.supports_city_rt()
	var vp := root.get_viewport_rid()
	menu._profile(6 if pc else 2)
	menu.state.merge({"night":1,"weather":0,"vsync":0,"fps":5,"adaptive":0},true)
	menu._apply()
	for i in 80: await RenderingServer.frame_post_draw
	paused = true
	var cam := root.get_camera_3d()
	var car: Transform3D = w.car.global_transform
	print("VIEW ",root.size," car ",car," rt ",rt)
	var csv := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	csv.store_line("mode,frame,gpu_ms,vram_bytes,draws")
	var modes := ["low","ultra","plus","meter","sdf","ssil","no_ssr","fog"] if pc else ["phone"]
	if rt: modes.append_array(["rtgi","shadows","both","max","wet"])
	for mode in modes:
		menu._profile(2 if not pc else (3 if mode=="low" else (8 if mode in ["plus","meter","max","wet"] else 6)))
		var state: Dictionary = menu.state
		state.weather = int(mode=="wet")
		if mode in ["meter","max","wet"]: state.auto_exposure = 1
		if mode in ["sdf","ssil","fog"]: state["gi" if mode=="sdf" else mode] = 1
		if mode=="no_ssr": state.ssr = 0
		if mode in ["rtgi","both","max","wet"]:
			state.gi = 0
			state.rtgi = 1
			state.rtgi_quality = 2
		if mode in ["shadows","both","max","wet"]:
			state.rt_shadows = 1
			state.rt_shadow_quality = 2
			state.rt_wet_road = 1
			state.rt_reflection_quality = 2
		state.rt_master = int(bool(state.rtgi or state.rt_shadows or state.rt_wet_road))
		w.last_weather = -1
		menu._apply()
		w.presentation._update_atmosphere(0.0)
		RenderingServer.viewport_set_measure_render_time(vp,true)
		var eye := Vector3(-5.1,2.4,5.5)
		var target := Vector3(0,0.83,-0.65)
		cam.look_at_from_position(car*eye,car*target)
		cam.reset_physics_interpolation()
		for i in 105: await RenderingServer.frame_post_draw
		if (state.rtgi or state.rt_shadows) and (not cam.compositor or not w.presentation.road_rt or w.presentation.road_rt.failed):
			quit(3)
			return
		print(mode," scale ",root.scaling_3d_scale," meter ",cam.attributes != null," fog ",w.presentation.env.volumetric_fog_enabled," rt ",cam.compositor != null," water ",w.road_water)
		if root.get_texture().get_image().save_png(out.path_join(mode+".png")) != OK:
			quit(4)
			return
		for i in 80:
			cam.look_at_from_position(car*(eye+Vector3.RIGHT*i*0.015),car*target)
			cam.reset_physics_interpolation()
			await RenderingServer.frame_post_draw
			if i >= 8:
				csv.store_csv_line(PackedStringArray([mode,i,RenderingServer.viewport_get_measured_render_time_gpu(vp),
					int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))]))
		csv.flush()
	csv.close()
	paused = false
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	for i in 5: await process_frame
	quit()
