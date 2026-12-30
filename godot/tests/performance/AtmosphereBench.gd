extends SceneTree
# Set RT_OUT and run with --disable-vsync. Use -- --motion for real-time playback.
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
	var motion := "--motion" in OS.get_cmdline_user_args()
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.fov = 52
	cam.make_current()
	var vp := root.get_viewport_rid()
	var mobile: bool = menu.mobile
	var modes := ["mobile"] if mobile else ["high","balance","quality"]
	var csv := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	csv.store_line("round,mode,frame,gpu_ms,scene,wall_ms,vram_bytes")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var pose: Transform3D = w.car.global_transform
	var foot: Transform3D = w.player.global_transform
	for trial in (1 if motion else 3):
		if trial>0: modes.reverse()
		for name in modes:
			if motion and name!="balance": continue
			var rt: bool = name in ["balance","quality"]
			var q := int(name=="quality")
			menu._profile(2 if mobile else (menu.RT_BALANCE+q if rt else 5))
			if rt:
				assert(menu.state.ao==2 and menu.state.probe and menu.state.fog)
			for scene in ["day","night"]:
				var night: bool = scene=="night"
				menu.state.merge({"night":int(night),"weather":2 if night else 1,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0,"auto_exposure":0},true)
				menu._apply()
				RenderingServer.viewport_set_measure_render_time(vp,true)
				w.car.global_transform = Transform3D(Basis(Vector3.UP,-PI/2),Vector3(-20,pose.origin.y,10.4)) if night else pose
				w.player.global_transform = Transform3D(foot.basis,Vector3(-15.6,foot.origin.y,10.4)) if night else foot
				w.car.reset_physics_interpolation()
				w.player.reset_physics_interpolation()
				var start := Vector3(-19,2.1,15) if night else Vector3(0,1.05,7.2)
				var aim := Vector3(-14.6,0.42,10.4) if night else Vector3(3.9,0.53,11.3)
				cam.look_at_from_position(start,aim)
				for i in 65: await RenderingServer.frame_post_draw
				var env: Environment = w.presentation.env
				print(name," ",scene," ",root.size," scale ",root.scaling_3d_scale," AO ",env.ssao_enabled," ",env.ssao_intensity," direct ",env.ssao_light_affect," fog ",env.volumetric_fog_enabled," probe ",w.has_node("LocalReflection"))
				if rt:
					var effect = w.presentation.road_rt
					if not effect or effect.failed or not effect.shadows or not effect.reflections or effect.gi!=bool(q):
						push_error("RT configuration failed")
						quit(1)
						return
				var mem := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
				var last := Time.get_ticks_usec()
				for i in 150:
					cam.look_at_from_position(start+Vector3.RIGHT*i*0.026,aim)
					await RenderingServer.frame_post_draw
					var now := Time.get_ticks_usec()
					csv.store_line("%d,%s,%d,%.5f,%s,%.5f,%d" % [trial,name,i,RenderingServer.viewport_get_measured_render_time_gpu(vp),scene,(now-last)*0.001,mem])
					last = now
				if trial==0:
					cam.look_at_from_position(start,aim)
					for i in 20: await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(out.path_join(name+"-"+scene+".png"))
					if not night:
						cam.look_at_from_position(foot.origin+Vector3(-1.35,0.65,-1.45),foot.origin+Vector3.UP*0.23)
						for i in 20: await RenderingServer.frame_post_draw
						root.get_texture().get_image().save_png(out.path_join(name+"-feet.png"))
	if motion:
		menu.state.auto_exposure = 1
		menu._apply()
		cam.attributes = w.display_effects.exposure
		w.presentation._update_atmosphere(0.0)
		var other := Camera3D.new()
		w.add_child(other)
		other.attributes = cam.attributes
		other.fov = cam.fov
		var folder := out.path_join("motion")
		DirAccess.make_dir_recursive_absolute(folder)
		var images: Array[Image] = []
		for i in 120:
			var t := smoothstep(0.0,1.0,float(i)/119.0)
			cam.look_at_from_position(Vector3(-19,2.1,15).lerp(Vector3(-17.4,1.4,11.8),t),Vector3(-15.6,0.68,10.4))
			other.global_transform = cam.global_transform
			if i==60:
				other.make_current()
				w.presentation.sync_city_rt(w)
			await RenderingServer.frame_post_draw
			if i%3==0 or i in [59,61]: images.append(root.get_texture().get_image())
		for i in images.size(): images[i].save_png(folder.path_join("%03d.png"%i))
	csv.close()
	print("PASS atmosphere")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()
