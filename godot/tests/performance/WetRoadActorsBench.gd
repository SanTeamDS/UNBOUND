extends SceneTree
## Use the same scripted movement on the static-only and current builds.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.hud.get_parent().hide()
	var menu = w.menu
	menu._profile(5)
	menu.state.merge({"night":1,"weather":1,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0},true)
	menu._apply()
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.fov = 52
	cam.make_current()
	var vp := root.get_viewport_rid()
	var out := OS.get_environment("RT_OUT")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var base: Transform3D = w.car.global_transform
	var denim = w.player.rig.body.get_node("DenimDisplay")
	var skeleton: Skeleton3D = denim.skeleton
	var replay := []
	const WARMUP := 30
	const SAMPLES := 150
	for frame in WARMUP + SAMPLES:
		w.player.rig.update_pose(1.0/60,Vector3(0,0,-1.52),true,"idle",0,0.0)
		denim.retarget.apply()
		var pose: Array[Transform3D] = []
		for bone in skeleton.get_bone_count(): pose.append(skeleton.get_bone_pose(bone))
		replay.append(pose)
	var samples := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	samples.store_line("round,mode,frame,gpu_ms,wall_ms")
	print("VIEW ",root.size," scale ",root.scaling_3d_scale)
	for trial in 3:
		for mode in (["ssr","rt"] if trial == 1 else ["rt","ssr"]):
			menu._change(1,"ssr")
			menu._change(int(mode=="rt"),"rt_wet_road")
			w.road_water = 0.85
			w._sync_surface()
			RenderingServer.viewport_set_measure_render_time(vp,true)
			var times := PackedFloat32Array()
			for i in range(-WARMUP,SAMPLES):
				var start := Time.get_ticks_usec()
				var t := maxf(0,i / 60.0)
				cam.look_at_from_position(Vector3(-3+t,1.3,8.35),Vector3(4,0.12,12.6))
				w.car.global_transform = base.translated(Vector3(t*1.6,0,0))
				w.car.reset_physics_interpolation()
				w.player.global_position = Vector3(1.0,0.01,12.7-1.52*t)
				w.player.reset_physics_interpolation()
				for bone in skeleton.get_bone_count():
					skeleton.set_bone_pose(bone,replay[i+WARMUP][bone])
				await RenderingServer.frame_post_draw
				if i < 0: continue
				var wall := (Time.get_ticks_usec()-start)*0.001
				var ms := RenderingServer.viewport_get_measured_render_time_gpu(vp)
				times.append(ms)
				samples.store_line("%d,%s,%d,%.5f,%.5f" % [trial,mode,i,ms,wall])
			times.sort()
			print("GPU ",trial," ",mode," p50 ",times[SAMPLES/2-1]," p95 ",times[ceili(SAMPLES*0.95)-1])
			if mode=="rt" and (not cam.compositor or w.presentation.road_rt.failed):
				push_error("RT failed")
				quit(1)
				return
			if trial == 0:
				for angle in ["side","fleet","walk","step"]:
					if angle == "fleet": cam.look_at_from_position(Vector3(-1,1.1,14.4),Vector3(6,0.1,15.2))
					if angle in ["walk","step"]:
						w.player.global_position = Vector3(1,0.01,12.7)
						w.player.reset_physics_interpolation()
						cam.look_at_from_position(Vector3(-4.3,1.08,11.8),Vector3(1,-0.05,12.7))
						for bone in skeleton.get_bone_count():
							skeleton.set_bone_pose(bone,replay[65 if angle=="walk" else 80][bone])
					for i in 8: await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(out.path_join(mode+"-"+angle+".png"))
	samples.close()
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()
