extends SceneTree
## Forward+ Vulkan, --fixed-fps 60 --disable-vsync. Set RT_OUT to an existing directory.
## For the baseline, clear import_script/path for Hatch and Offroad in a clean test copy.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	root.set_disable_input(true)
	w.hud.get_parent().hide()
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.make_current()
	w.menu._profile(w.menu.RT_BALANCE)
	w.menu.state.merge({"night":1,"weather":2,"vsync":0,"fps":5,"aa":1,
		"filter":0,"adaptive":0,"auto_exposure":0},true)
	w.menu._apply()
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	for i in 90: await RenderingServer.frame_post_draw
	paused = true
	var out := OS.get_environment("RT_OUT")
	var csv := FileAccess.open(out.path_join("parking.csv"),FileAccess.WRITE)
	var grouped := 0
	for adapter in w.parking.cars.values():
		var shell: MeshInstance3D = adapter.body.get_node("VisualBody/Shell")
		if shell.get_node("ShellShadow").mesh != shell.mesh: grouped += 1
	print("Grouped ",grouped," size ",root.size," scale ",root.scaling_3d_scale)
	var rt = w.presentation.road_rt
	if not csv or not rt or rt.failed or not rt.shadows or not rt.reflections or grouped == 1:
		push_error("Invalid parking benchmark setup")
		quit(1)
		return
	for beam in w.view.beams:
		if not beam.is_visible_in_tree() or not beam.shadow_enabled:
			push_error("Missing direct headlight shadows")
			quit(1)
			return
	csv.store_line("grouped,trial,frame,gpu_ms,shadow_calls,vram_bytes")
	var height: float = w.car.global_position.y
	for trial in 3:
		for i in range(-65,180):
			var x := -10.0 + maxf(i,0)*0.065
			w.car.global_transform = Transform3D(Basis(Vector3.UP,-PI/2),Vector3(x,height,12.5))
			w.car.reset_physics_interpolation()
			cam.look_at_from_position(Vector3(x-4,2.4,11),Vector3(x+7,0.65,14.5))
			await RenderingServer.frame_post_draw
			if i < 0: continue
			var calls := RenderingServer.viewport_get_render_info(vp,
				RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW,
				RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			csv.store_line("%d,%d,%d,%.5f,%d,%d" % [grouped,trial,i,
				RenderingServer.viewport_get_measured_render_time_gpu(vp),calls,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)])
		if trial == 0:
			root.get_texture().get_image().save_png(out.path_join("parking.png"))
	csv.close()
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	await process_frame
	await process_frame
	print("PASS parking benchmark")
	quit()
