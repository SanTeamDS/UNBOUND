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
	w.presentation.set_camera(cam)
	var vp := root.get_viewport_rid()
	var csv := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	var counters := PackedInt32Array()
	var columns := ""
	for key in ClassDB.class_get_integer_constant_list("RenderingServer"):
		if key.begins_with("RENDERING_INFO_PIPELINE_COMPILATIONS"):
			counters.append(ClassDB.class_get_integer_constant("RenderingServer",key))
			columns += ","+key
	csv.store_line("round,mode,frame,gpu_ms,scene,wall_ms,vram_bytes"+columns)
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var y: float = w.car.global_position.y
	w.player.global_position = Vector3(-12,w.player.global_position.y,13.2)
	w.player.reset_physics_interpolation()
	var modes := ["balance","rtgi"]
	for trial in 3:
		if trial > 0: modes.reverse()
		for mode in modes:
			menu._profile(menu.RT_BALANCE)
			menu.state.merge({"night":1,"weather":2,"weather_cycle":0,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0,"auto_exposure":0,"gi":0,"rtgi":int(mode=="rtgi")},true)
			menu._apply()
			RenderingServer.viewport_set_measure_render_time(vp,true)
			place(w,cam,y,0)
			for i in 90: await RenderingServer.frame_post_draw
			var effect = w.presentation.road_rt
			if not effect or effect.failed or not effect.shadows or not effect.reflections or effect.gi!=(mode=="rtgi"):
				push_error("RT configuration failed")
				quit(1)
				return
			print(trial," ",mode," ",root.size," scale ",root.scaling_3d_scale)
			var mem := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
			var last := Time.get_ticks_usec()
			for i in 210:
				place(w,cam,y,i)
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				var stats := ""
				for key in counters:
					stats += ","+str(RenderingServer.get_rendering_info(key))
				csv.store_line("%d,%s,%d,%.5f,route,%.5f,%d" % [trial,mode,i,RenderingServer.viewport_get_measured_render_time_gpu(vp),(now-last)*0.001,mem]+stats)
				last = now
			if trial==0:
				# Separate readbacks from timing. Fixed camera, moving car and lights.
				place(w,cam,y,36)
				cam.look_at_from_position(Vector3(-20,2.1,16),Vector3(-14,0.65,10.4))
				for i in 48: await RenderingServer.frame_post_draw
				var prev := PackedFloat32Array()
				var delta := PackedFloat32Array()
				var residuals := PackedFloat32Array()
				for i in 32:
					place(w,null,y,36+i)
					await RenderingServer.frame_post_draw
					var img := root.get_texture().get_image()
					if i in [0,16,31]: img.save_png(out.path_join("%s-%02d.png"%[mode,i]))
					var k := 0
					for row in range(int(img.get_height()*0.55),int(img.get_height()*0.88),5):
						for col in range(int(img.get_width()*0.48),int(img.get_width()*0.90),5):
							var l := img.get_pixel(col,row).get_luminance()*255
							if i==0:
								prev.append(l)
								delta.append(0)
							else:
								var diff := l-prev[k]
								if i>1: residuals.append(absf(diff-delta[k]))
								delta[k] = diff
								prev[k] = l
							k+=1
				residuals.sort()
				print("Temporal ",mode," p95 ",residuals[int(residuals.size()*0.95)]," p99 ",residuals[int(residuals.size()*0.99)])
	csv.close()
	for i in 210:
		place(w,cam,y,i)
		await RenderingServer.frame_post_draw
		if i in [45,105,153]:
			root.get_texture().get_image().save_png(out.path_join("route-%03d.png"%i))
	print("PASS G31")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()

func place(w,cam: Camera3D,y: float,i: int) -> void:
	var p := Vector3(-24.0+0.1*i,y,10.4)
	w.car.global_transform = Transform3D(Basis(Vector3.UP,-PI/2),p)
	w.car.reset_physics_interpolation()
	if cam:
		cam.look_at_from_position(p+Vector3(-3.2,2.1,5.0),p+Vector3(3.2,0.62,0))
		w.presentation._update_probe(1.0/60.0)

