extends SceneTree
## Run with --disable-vsync and no --fixed-fps. The two draw signals mark
## host intervals, including driver waits. They do not measure GPU execution.
## All file I/O and formatting happen after the drive.
var _pre := 0
var _post := 0
var _frames := PackedInt64Array()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var city = load("res://game/stress/CityStress.tscn").instantiate()
	root.add_child(city)
	city._neutral()
	# The adapter requires a neutral command after a desktop focus reset.
	root.focus_exited.connect(city._neutral, CONNECT_DEFERRED)
	var viewport := root.get_viewport_rid()
	var counters := PackedInt32Array()
	var header := "process_us,stage,previous_pre_draw_us,previous_post_draw_us,physics_tick,gpu_us,render_cpu_us"
	for key in ClassDB.class_get_integer_constant_list("RenderingServer"):
		if key.begins_with("RENDERING_INFO_PIPELINE_COMPILATIONS"):
			counters.append(ClassDB.class_get_integer_constant("RenderingServer", key))
			header += "," + key
	var stride := 7 + counters.size()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	RenderingServer.frame_pre_draw.connect(func(): _pre = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func(): _post = Time.get_ticks_usec())
	while not city.finished:
		await process_frame
		if city.warmup > 0:
			city._neutral()
		_frames.append(Time.get_ticks_usec())
		_frames.append(city.stage)
		_frames.append(_pre)
		_frames.append(_post)
		_frames.append(Engine.get_physics_frames())
		# Last available viewport timings can lag the host by multiple frames.
		_frames.append(roundi(1000 * RenderingServer.viewport_get_measured_render_time_gpu(viewport)))
		_frames.append(roundi(1000 * RenderingServer.viewport_get_measured_render_time_cpu(viewport)))
		for counter in counters:
			_frames.append(RenderingServer.get_rendering_info(counter))
	RenderingServer.viewport_set_measure_render_time(viewport, false)
	var complete: bool = city.rows.size() == 3 and city.pilot.distance > 420.0
	city.vehicle_audio.bind_vehicle(null)
	city.queue_free()
	for i in 4:
		await process_frame
	var path := OS.get_environment("CITY_TIMINGS")
	if path.is_empty():
		path = "user://city-timings.csv"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		push_error("Cannot write frame timings to " + path)
		quit(2)
		return
	file.store_line(header)
	for i in range(0, _frames.size(), stride):
		var row := PackedStringArray()
		for j in stride:
			row.append(str(_frames[i + j]))
		file.store_csv_line(row)
	file.close()
	print("CITY_TIMINGS ", path)
	quit(0 if complete else 1)
