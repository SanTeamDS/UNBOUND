extends SceneTree
## Set RT_OUT and run with --fixed-fps 60 --disable-vsync.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.hud.get_parent().hide()
	var menu = w.menu
	if not menu.controls.has("rtgi"):
		print("RTGI unavailable, option hidden")
		quit()
		return
	menu._profile(5)
	menu.state.merge({"night":0,"weather":0,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0,"ssr":0,"rtgi_quality":1,"auto_exposure":0,"rt_shadows":0,"rt_wet_road":0},true)
	menu._apply()
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.fov = 52
	cam.make_current()
	var vp := root.get_viewport_rid()
	var out := OS.get_environment("RT_OUT")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var env: Environment = w.presentation.env
	print("VIEW ",root.size," scale ",root.scaling_3d_scale," SDFGI ",env.sdfgi_cascades," ",env.sdfgi_min_cell_size," ",env.sdfgi_energy)
	var origin := Vector3(-2,2.1,7.8)
	var target := Vector3(4,0.65,12.7)
	var samples := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	samples.store_line("round,mode,frame,gpu_ms,scene,wall_ms,vram_bytes")
	var modes := ["rtgi","gi","off"]
	for trial in 3:
		for slot in 3:
			var mode: String = modes[(slot+trial)%3]
			if mode == "off":
				menu._change(0,"gi")
				menu._change(0,"rtgi")
			else:
				menu._change(1,mode)
			RenderingServer.viewport_set_measure_render_time(vp,true)
			for scene in ["street","shops"]:
				menu._change(int(scene=="shops"),"night")
				var start := origin if scene=="street" else Vector3(-16,1.55,17.4)
				var aim := target if scene=="street" else Vector3(-10,1,23.5)
				cam.look_at_from_position(start,aim)
				for i in 90: await RenderingServer.frame_post_draw
				if env.sdfgi_enabled != (mode=="gi") or bool(menu.state.rtgi)!=(mode=="rtgi") or (mode=="rtgi" and (not cam.compositor or w.presentation.road_rt.failed)):
					push_error("Unexpected GI mode")
					quit(1)
					return
				var times := PackedFloat32Array()
				var memory := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
				var last := Time.get_ticks_usec()
				for i in 150:
					cam.look_at_from_position(start + Vector3.RIGHT*i*0.032,aim)
					await RenderingServer.frame_post_draw
					var now := Time.get_ticks_usec()
					var ms := RenderingServer.viewport_get_measured_render_time_gpu(vp)
					times.append(ms)
					samples.store_line("%d,%s,%d,%.5f,%s,%.5f,%d" % [trial,mode,i,ms,scene,(now-last)*0.001,memory])
					last = now
				times.sort()
				print("GPU ",trial," ",mode," ",scene," p50 ",times[74]," p95 ",times[142])
			menu._change(0,"night")
			if trial == 0:
				for angle in ["street","yard","shops"]:
					cam.look_at_from_position(origin,target)
					if angle == "yard": cam.look_at_from_position(Vector3(11,3.8,7.4),Vector3(6,0.9,-2.6))
					if angle == "shops":
						menu._change(1,"night")
						cam.look_at_from_position(Vector3(-16,1.55,17.4),Vector3(-10,1,23.5))
					for i in 65: await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(out.path_join(mode+"-"+angle+".png"))
				menu._change(0,"night")
	samples.close()
	menu._change(1,"rtgi")
	menu._change(1,"rt_shadows")
	menu._change(1,"weather")
	menu._change(1,"rt_wet_road")
	for i in 18: await RenderingServer.frame_post_draw
	assert(cam.compositor.compositor_effects.size()==2 and not env.sdfgi_enabled and not w.presentation.road_rt.failed)
	menu._change(1,"gi")
	assert(env.sdfgi_enabled and not menu.state.rtgi and w.presentation.road_rt.shadows)
	menu._change(0,"rt_shadows")
	menu._change(0,"rt_wet_road")
	assert(not cam.compositor and env.sdfgi_enabled)
	print("PASS combined RT and SDFGI restore")
	paused = false
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()
