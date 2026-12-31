extends SceneTree
## Repeatedly swaps owned map content and checks that deferred frees settle.
## tools/perf/memory_cycle.py matches the engine PID and checks shutdown diagnostics.

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failures += int(not ok)

func settle(frames: int = 8) -> void:
	for i in frames:
		await process_frame
	await physics_frame

func count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += count_nodes(child)
	return total

func count_type(node: Node, type_name: String) -> int:
	var total := int(node.is_class(type_name))
	for child in node.get_children():
		total += count_type(child, type_name)
	return total

func memory_static() -> int:
	return int(Performance.get_monitor(Performance.MEMORY_STATIC))

func sample(label: String) -> void:
	print("MEM ", label, " pid=", OS.get_process_id(), " ms=", Time.get_ticks_msec(),
			" objects=", Performance.get_monitor(Performance.OBJECT_COUNT),
			" resources=", Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
			" nodes=", Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			" orphans=", Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
			" static=", memory_static(), " video=", Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))

func test_presentation() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var service := preload("res://game/services/WorldPresentation.gd").new()
	var environment := WorldEnvironment.new()
	var sun := DirectionalLight3D.new()
	var camera := Camera3D.new()
	for child in [environment, sun, camera, service]:
		scene.add_child(child)
	for i in 6:
		service.setup(scene, environment, sun, camera)
		service.set_weather_mode(3)
		await settle(2)
		sample("setup%d" % i)
	var rain = service.rain_module
	check(service.find_children("*", "AudioStreamPlayer", true, false).size() == 1, "single rain emitter")
	rain._sound.stream = AudioStreamWAV.new()
	service.road_volume = 0
	await settle(2)
	check(rain._sound.stream == null, "muted rain releases stream")
	service.set_camera(null)
	rain._sound.stream = AudioStreamWAV.new()
	await settle(2)
	check(rain._sound.stream == null and not rain._fall.visible, "camera loss stops rain")
	service.set_camera(camera)
	await settle(2)
	check(rain._fall.visible, "rain resumes after camera recovery")
	service.set_weather_mode(0)
	scene.queue_free()
	await settle()

func run() -> void:
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	await test_presentation()
	sample("start")
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	await settle(20)
	var baseline := count_nodes(world)
	var baseline_meshes := count_type(world, "MeshInstance3D") + count_type(world, "MultiMeshInstance3D")
	var baseline_memory := memory_static()
	print("MEMORY_BASE nodes=",baseline," meshes=",baseline_meshes," static=",baseline_memory)
	var cycles := 12
	if OS.get_cmdline_user_args().has("--long-memory"):
		cycles = 200
	for cycle in cycles:
		if cycle % 10 == 0: sample("map%d" % cycle)
		world.select_map(1)
		await settle()
		check(world.map_index == 1, "empty selected")
		var empty_nodes := count_nodes(world)
		world.select_map(2)
		await settle()
		check(world.map_index == 2, "course selected")
		var course_nodes := count_nodes(world)
		world.select_map(0)
		await settle(12)
		check(world.map_index == 0, "city selected")
		var returned := count_nodes(world)
		var returned_meshes := count_type(world, "MeshInstance3D") + count_type(world, "MultiMeshInstance3D")
		var current_memory := memory_static()
		print("MEMORY_CYCLE ",cycle," empty=",empty_nodes," course=",course_nodes,
				" returned=",returned," meshes=",returned_meshes," static=",current_memory)
		check(abs(returned-baseline) <= 2, "cycle %d node count returns" % cycle)
		check(abs(returned_meshes-baseline_meshes) <= 2, "cycle %d mesh count returns" % cycle)
		check(current_memory <= baseline_memory + 12 * 1024 * 1024,
				"cycle %d static memory bounded" % cycle)
	sample("map%d" % cycles)
	world.queue_free()
	await settle(16)
	sample("unloaded")
	var unloaded_objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var unloaded_resources := int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	for index in 3:
		world = load("res://game/World.tscn").instantiate()
		root.add_child(world)
		await settle()
		world.select_map(1 + index % 2)
		await settle()
		check(world.map_index == 1 + index % 2, "exit on detached map")
		var city_ref: WeakRef = weakref(world.city)
		var parking_ref: WeakRef = weakref(world.parking)
		world.queue_free()
		await settle(16)
		check(city_ref.get_ref() == null and parking_ref.get_ref() == null, "detached content freed")
		sample("exit%d" % index)
		check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans, "no detached nodes")
		check(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT) <= unloaded_resources, "resources released")
		# Allow transient timer and audio objects while the mixer drains.
		check(Performance.get_monitor(Performance.OBJECT_COUNT) <= unloaded_objects + 8, "objects settle")
	if OS.get_cmdline_user_args().has("--drive-memory"):
		var stress = load("res://game/stress/CityStress.tscn").instantiate()
		root.add_child(stress)
		stress._neutral()
		for frame in 6000:
			if stress.finished: break
			if frame % 300 == 0: sample("drive%d" % frame)
			await process_frame
		check(stress.finished and stress.rows.size() == 3 and stress.pilot.distance > 420, "three laps")
		stress.queue_free()
		await settle(30)
		sample("finish")
	# AudioServer releases stopped WAV playbacks on the mixer clock. Fixed
	# simulation frames can all finish before even one dummy audio callback.
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(4)
		await process_frame
	sample("drained")
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "no orphan nodes")
	print("MEMORY_END failures=",failures)
	quit(0 if failures == 0 else 1)
