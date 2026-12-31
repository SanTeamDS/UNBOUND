extends SceneTree
## Set RT_OUT to an existing output directory and use --fixed-fps 60 --disable-vsync.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.hud.get_parent().hide()
	var menu = w.menu
	if not menu.controls.has("rt_shadows"):
		print("RT shadows unavailable, option hidden")
		quit()
		return
	menu._profile(5)
	menu.state.merge({"night":0,"weather":0,"vsync":0,"fps":5,"aa":1,"filter":0,"adaptive":0,"ssr":0,"rt_shadow_quality":1,"auto_exposure":0},true)
	menu._apply()
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.fov = 52
	cam.make_current()
	var vp := root.get_viewport_rid()
	var out := OS.get_environment("RT_OUT")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var sun: DirectionalLight3D = w.get_node("Sun")
	print("VIEW ",root.size," scale ",root.scaling_3d_scale," sun ",sun.global_basis.z," ",sun.light_energy," shadow ",menu.state.shadow," distance ",sun.directional_shadow_max_distance)
	var origin := Vector3(-2,3.8,7.8)
	var target := Vector3(4,0.2,12.7)
	var samples := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	samples.store_line("round,mode,frame,gpu_ms,scene,wall_ms,vram_bytes")
	var car_pose: Transform3D = w.car.global_transform
	var foot_pose: Transform3D = w.player.global_transform
	print("CAR ",car_pose," PLAYER ",foot_pose)
	for trial in 3:
		for mode in (["rt","maps"] if trial==1 else ["maps","rt"]):
			menu._change(int(mode=="rt"),"rt_shadows")
			RenderingServer.viewport_set_measure_render_time(vp,true)
			for scene in ["day","night"]:
				var night: bool = scene=="night"
				menu._change(int(night),"night")
				w.car.global_transform = Transform3D(Basis(Vector3.UP,-PI/2),Vector3(-20,car_pose.origin.y,10.4)) if night else car_pose
				w.player.global_transform = Transform3D(foot_pose.basis,Vector3(-15.6,foot_pose.origin.y,10.4)) if night else foot_pose
				w.car.reset_physics_interpolation()
				w.player.reset_physics_interpolation()
				var start := Vector3(-19,2.1,15) if night else origin
				var aim := Vector3(-14.6,0.42,10.4) if night else target
				cam.look_at_from_position(start,aim)
				for i in 65: await RenderingServer.frame_post_draw
				if sun.shadow_enabled != (mode=="maps") or (mode=="rt" and (not cam.compositor or w.presentation.road_rt.failed)):
					push_error("Unexpected shadow mode")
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
				if trial == 0:
					for angle in (["night","lamp"] if night else ["street","feet","wheel","yard"]):
						cam.look_at_from_position(start,aim)
						if angle=="lamp":
							w.headlights = false
							w._read()
						if angle=="feet":
							var feet := foot_pose.origin
							cam.look_at_from_position(feet+Vector3(-1.35,0.65,-1.45),feet+Vector3.UP*0.23)
						if angle=="wheel":
							var rim: Vector3 = w.car.get_node("WheelRL/RimRL").global_position
							cam.look_at_from_position(rim + car_pose.basis*Vector3(-1.65,0.45,0.85),rim-Vector3.UP*0.16)
						if angle=="yard": cam.look_at_from_position(Vector3(11,3.8,7.4),Vector3(6,0.9,-2.6))
						for i in 12: await RenderingServer.frame_post_draw
						if mode=="rt" and night:
							var count: int = w.presentation.road_rt._local_lights.size()/12
							print(angle," RT sources ",count)
							assert(count==(6 if angle=="night" else 4))
							for beam in w.view.beams:
								assert(beam.shadow_enabled, "Direct lighting still needs spot maps")
						print(angle," beam ",w.view.beams[0].is_visible_in_tree()," map ",w.view.beams[0].shadow_enabled)
						root.get_texture().get_image().save_png(out.path_join(mode+"-"+angle+".png"))
	menu._change(0,"night")
	samples.close()
	menu._change(1,"rt_shadows")
	menu._change(1,"ssr")
	assert(w.presentation.env.ssr_enabled and not sun.shadow_enabled)
	menu._change(1,"weather")
	menu._change(1,"rt_wet_road")
	for i in 15: await RenderingServer.frame_post_draw
	assert(cam.compositor.compositor_effects.size()==2 and not w.presentation.env.ssr_enabled)
	menu._change(0,"rt_shadows")
	assert(sun.shadow_enabled and cam.compositor.compositor_effects.size()==1)
	menu._change(0,"weather")
	assert(not cam.compositor and w.presentation.env.ssr_enabled)
	print("PASS RT shadows, SSR, combined passes, dry restore")
	menu._change(3,"aa")
	cam.look_at_from_position(origin,target)
	for mode in ["off","rt"]:
		menu._change(0,"shadow")
		menu._change(int(mode=="rt"),"rt_shadows")
		for i in 12: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join(mode+"-msaa.png"))
	menu._change(0,"rt_shadows")
	assert(not sun.shadow_enabled and not cam.compositor)
	print("PASS disabled maps restored, MSAA ",root.msaa_3d)
	paused = false
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()
