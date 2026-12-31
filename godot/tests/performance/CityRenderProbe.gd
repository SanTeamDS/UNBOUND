extends SceneTree
## Run the real three-lap scene at a fixed simulation step for paired GPU comparisons.
## Do not interpret these samples as real-time gameplay FPS.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if FileAccess.file_exists("res://.godot/stop-city-bench"):
		quit(2)
		return
	var out := OS.get_environment("CITY_IMAGES")
	var vp := root.get_viewport_rid()
	var world = load("res://game/stress/CityStress.tscn").instantiate()
	var start := Time.get_ticks_usec()
	root.add_child(world)
	current_scene = world
	# A background test window may never receive focus_entered. The autonomous
	# driver owns the car and must supply a neutral command after a focus reset.
	root.focus_exited.connect(world._neutral, CONNECT_DEFERRED)
	world._neutral()
	# AdaptiveQuality configures viewport measurement during stage setup.
	RenderingServer.viewport_set_measure_render_time(vp,true)
	print("LOAD_US ",Time.get_ticks_usec()-start)
	var lap := 0
	var gpu: Array[float] = []
	var calls := 0
	var triangles := 0
	var shadow_calls := 0
	var shadow_triangles := 0
	var shot := 0
	var seen := 0
	var total := 0
	while not world.finished:
		await RenderingServer.frame_post_draw
		if world.warmup > 0: continue
		if world.stage != lap:
			gpu.sort()
			var n := gpu.size()
			print("RENDER ",lap," ",n," ",gpu[n/2]," ",gpu[ceili(0.95*n)-1]," ",float(calls)/n," ",float(triangles)/n)
			print("CITY_SHADOW lap=", lap+1, " calls=", float(shadow_calls)/n,
					" primitives=", float(shadow_triangles)/n)
			lap = world.stage
			gpu.clear()
			calls = 0
			triangles = 0
			shadow_calls = 0
			shadow_triangles = 0
			shot = 0
			seen = 0
		if world.finished: break
		seen += 1
		total += 1
		if seen == 150:
			print("CITY_MEMORY lap=",lap+1," pid=",OS.get_process_id(),
					" static=",OS.get_static_memory_usage(),
					" video=",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
					" objects=",Performance.get_monitor(Performance.OBJECT_COUNT))
		if total > 12000:
			quit(2)
			return
		if seen > 20:
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			calls += root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			triangles += root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
			shadow_calls += root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			shadow_triangles += root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		if out != "" and seen in [95,270,480,740]:
			root.get_texture().get_image().save_png(out.path_join("%d-%d.png" % [lap,shot]))
			shot += 1
	var valid: bool = lap == 3 and absf(world.pilot.distance - 449.48) < 0.1
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	await process_frame
	await process_frame
	quit(0 if valid else 1)
