extends SceneTree
# Set RT_OUT and run with --disable-vsync.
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
	if not menu.controls.has("rtao"):
		push_error("Requires Forward+ Vulkan ray queries")
		quit(1)
		return
	# Also measure the incremental cost when the RT scene is already resident.
	var stack := "--stack" in OS.get_cmdline_user_args()
	var modes := ["ssao","balance"] if stack else ["off","ssao","fast","balance","quality"]
	var csv := FileAccess.open(out.path_join("gpu.csv"),FileAccess.WRITE)
	csv.store_line("round,mode,frame,gpu_ms,scene,wall_ms,vram_bytes")
	for i in 60: await RenderingServer.frame_post_draw
	paused = true
	var pose: Transform3D = w.car.global_transform
	var foot: Transform3D = w.player.global_transform
	for trial in 3:
		if trial>0: modes.reverse()
		for name in modes:
			var quality := ["fast","balance","quality"].find(name)
			menu._profile(menu.RT_BALANCE if stack else 5)
			menu.state.merge({"ao":0 if name=="off" else 2, "rt_master":int(stack or quality>=0),
				"rtao":int(quality>=0),"rtao_quality":maxi(quality,0),"ssr":0},true)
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
				var effect = w.presentation.road_rt
				var active: bool = effect != null and not effect.failed and effect.rtao
				print(trial," ",name," ",scene," ",root.size," scale ",root.scaling_3d_scale," SSAO ",env.ssao_enabled," RTAO ",effect.ao_quality if active else -1)
				var valid_stack: bool = effect != null and not effect.failed and effect.shadows and effect.reflections and not effect.gi
				if env.ssao_enabled != (name=="ssao") or active != (quality>=0) or (active and effect.ao_quality!=quality) or valid_stack!=stack:
					push_error("Unexpected AO mode")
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
						cam.look_at_from_position(Vector3(11,3.8,7.4),Vector3(6,0.9,-2.6))
						for i in 20: await RenderingServer.frame_post_draw
						root.get_texture().get_image().save_png(out.path_join(name+"-yard.png"))
	csv.close()
	print("PASS ambient occlusion")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	quit()
