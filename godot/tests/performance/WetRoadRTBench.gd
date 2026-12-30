extends SceneTree
## Run with Vulkan Forward+, --fixed-fps 60 --disable-vsync and RT_OUT set.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.hud.get_parent().hide()
	var menu = w.menu
	if not menu.controls.has("rt_wet_road"):
		print("RT unavailable, option hidden")
		quit(2)
		return
	menu._profile(5)
	menu.state.merge({"night":1,"weather":1,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0},true)
	menu._apply()
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.fov = 53
	cam.make_current()
	var vp := root.get_viewport_rid()
	var out := OS.get_environment("RT_OUT")
	print("VIEW ",root.size," scale ",root.scaling_3d_scale)
	for i in 60: await RenderingServer.frame_post_draw
	# Freeze simulation and drying while the camera follows the same path.
	paused = true
	var origin := Vector3(-19,1.65,10)
	var target := Vector3(-10,-0.6,22)
	var env: Environment = w.presentation.env
	var samples := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	samples.store_line("round,mode,frame,gpu_ms,wall_ms,vram_bytes")
	var modes := ["ssr", "rt", "off"]
	for trial in 3:
		for slot in 3:
			var mode: String = modes[(slot + trial) % 3]
			menu._change(int(mode != "off"),"ssr")
			menu._change(int(mode=="rt"),"rt_wet_road")
			w.road_water = 0.85
			w._sync_surface()
			RenderingServer.viewport_set_measure_render_time(vp,true)
			cam.look_at_from_position(origin,target)
			for i in 60: await RenderingServer.frame_post_draw
			if env.ssr_enabled != (mode=="ssr") or (mode=="rt" and (not cam.compositor or w.presentation.road_rt.failed)):
				push_error("Unexpected render mode")
				quit(1)
				return
			var times := PackedFloat32Array()
			var last := Time.get_ticks_usec()
			var memory := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
			for i in 180:
				cam.position = origin + Vector3.RIGHT * i * 0.04
				await RenderingServer.frame_post_draw
				var ms := RenderingServer.viewport_get_measured_render_time_gpu(vp)
				times.append(ms)
				var now := Time.get_ticks_usec()
				samples.store_line("%d,%s,%d,%.5f,%.5f,%d" % [trial,mode,i,ms,(now-last)*0.001,memory])
				last = now
			times.sort()
			print("GPU ",trial," ",mode," p50 ",times[89]," p95 ",times[170]," wet ",w.road_water)
			if trial == 0:
				for angle in ["market","low"]:
					var aim := target if angle=="market" else Vector3(-10,-7.8,22)
					cam.look_at_from_position(origin,aim)
					for i in 12: await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(out.path_join(mode+"-"+angle+".png"))
				if mode == "rt" and OS.has_environment("RT_SEQUENCE"):
					# Separate readbacks from timing. Small repeatable camera vibration.
					cam.look_at_from_position(origin,target)
					for i in 20: await RenderingServer.frame_post_draw
					for i in 32:
						cam.position = origin + Vector3.RIGHT * (0.004 * sin(i * 1.7))
						await RenderingServer.frame_post_draw
						var frame := root.get_texture().get_image()
						frame.get_region(Rect2(160,600,1440,320)).save_png(out.path_join("road-%02d.png" % i))
	samples.close()
	menu._change(1,"ssr")
	menu._change(1,"rt_wet_road")
	menu._change(0,"weather")
	assert(env.ssr_enabled and not cam.compositor)
	menu._change(1,"weather")
	menu._change(1,"motion_blur")
	assert(cam.compositor.compositor_effects.size()==2)
	menu._change(0,"motion_blur")
	assert(cam.compositor.compositor_effects.size()==1)
	menu._change(0,"rt_wet_road")
	assert(env.ssr_enabled and not cam.compositor)
	print("PASS dry, wet, motion blur, SSR restore")
	menu._change(1,"rt_wet_road")
	w.player.camera.make_current()
	paused = false
	for i in 15: await RenderingServer.frame_post_draw
	assert(w.player.camera.compositor and not cam.compositor)
	menu._change(0,"weather")
	assert(not w.player.camera.compositor and env.ssr_enabled)
	print("PASS active gameplay camera and dry restore")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()
