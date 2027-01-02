extends SceneTree
## Isolated scaling test. Use --fixed-fps 60 --disable-vsync, with or without --headless.
## Keep the same bodies and camera for sleep/awake comparisons. No player input.
const PARKING = preload("res://game/interaction/RiversideParking.gd")
const OCCLUSION = preload("res://game/interaction/ChassisOcclusion.gd")
const FRAMES := 120
var lot: Node3D
var parks: Array[Node3D] = []
var cars: Array[RigidBody3D] = []
var rendered := false
var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if Engine.physics_ticks_per_second != 60:
		push_error("Use --fixed-fps 60 with 60 Hz physics")
		quit(1)
		return
	rendered = DisplayServer.get_name() != "headless"
	lot = Node3D.new()
	root.add_child(lot)
	var slab := StaticBody3D.new()
	slab.collision_layer = 1 | 32
	slab.position.y = -0.5
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(130, 1, 130)
	collider.shape = shape
	slab.add_child(collider)
	var ground := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	ground.mesh = mesh
	slab.add_child(ground)
	lot.add_child(slab)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.shadow_enabled = true
	lot.add_child(sun)
	var camera := Camera3D.new()
	lot.add_child(camera)
	camera.look_at_from_position(Vector3(7, 23, 33), Vector3.ZERO)
	camera.make_current()
	if rendered:
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	print("FLEET_CONFIG ", DisplayServer.get_name(), " ", RenderingServer.get_current_rendering_method(), " ", root.size)
	var counts := [2, 8, 16, 32]
	if "--large" in OS.get_cmdline_user_args():
		counts.append(64)
		camera.look_at_from_position(Vector3(7, 43, 52), Vector3(0, 0, 7))
	for count in counts:
		while cars.size() < count:
			var i := parks.size()
			var park := PARKING.new()
			park.position = Vector3((i % 4) * 8 - 19.5, 0, (i / 4) * 7 - 26.7)
			lot.add_child(park)
			park.setup()
			parks.append(park)
			for adapter in park.cars.values():
				cars.append(adapter.body)
				OCCLUSION.new().attach(adapter.body)
		for park in parks:
			park.set_physics_process(true)
			for adapter in park.cars.values():
				adapter.body.can_sleep = true
			park.reset_cars()
		for i in 200: await process_frame
		await measure("parked")
		if rendered and "--shadow-control" in OS.get_cmdline_user_args():
			sun.shadow_enabled = false
			for i in 45: await process_frame
			await measure("control_no_sun_shadows")
			sun.shadow_enabled = true
		for park in parks:
			park.set_physics_process(false)
		for body in cars:
			body.can_sleep = false
			body.sleeping = false
		for i in 40: await process_frame
		await measure("awake")
		for park in parks:
			for adapter in park.cars.values():
				if not adapter.claim_driver(park) or not adapter.begin_exit_coast(park) or not adapter.release_driver_coast(park):
					failed = true
				adapter.body.linear_velocity = Vector3(0, 0, -5)
		for i in 10: await process_frame
		await measure("coast")
	# Let the production sleep policy handle a quiet stop outside the original bay.
	for park in parks:
		park.set_physics_process(true)
		for adapter in park.cars.values():
			adapter.body.can_sleep = true
			var pose: Transform3D = adapter.body.global_transform
			pose.origin.z -= 1
			adapter.reset_at(pose)
	for i in 240: await process_frame
	await measure("displaced")
	lot.queue_free()
	await process_frame
	await process_frame
	quit(int(failed))

func measure(mode: String) -> void:
	var samples := PackedInt64Array()
	var gpu := 0.0
	var calls := 0
	var shadows := 0
	var viewport := root.get_viewport_rid()
	var ticks := Engine.get_physics_frames()
	var slow_60 := 0
	var slow_30 := 0
	var start := Time.get_ticks_usec()
	var prev := start
	for i in FRAMES:
		await process_frame
		var now := Time.get_ticks_usec()
		var interval := now - prev
		samples.append(interval)
		slow_60 += int(interval * 60 > 1000000)
		slow_30 += int(interval * 30 > 1000000)
		prev = now
		if rendered:
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
			calls += RenderingServer.viewport_get_render_info(viewport, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			shadows += RenderingServer.viewport_get_render_info(viewport, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	if rendered and (gpu <= 0 or calls == 0 or (shadows == 0 and mode == "parked")):
		failed = true
	var asleep := 0
	var moving := 0
	var supported := 0
	for body in cars:
		asleep += int(body.sleeping)
		moving += int(body.linear_velocity.length() > 0.5)
		for wheel in body.wheels:
			supported += int(wheel.grounded)
	if Engine.get_physics_frames() - ticks != FRAMES or supported != cars.size() * 4:
		failed = true
	if mode != "displaced" and asleep != (cars.size() if mode in ["parked", "control_no_sun_shadows"] else 0):
		failed = true
	if mode == "displaced" and "--require-displaced-sleep" in OS.get_cmdline_user_args() and asleep != cars.size():
		failed = true
	if moving != (cars.size() if mode == "coast" else 0):
		failed = true
	samples.sort()
	print("FLEET %d,%s,%d,%d,%d,%.3f,%.3f,%.3f,%.3f,%.1f,%.1f,%d,%d" % [
		cars.size(), mode, asleep, moving, supported, float(prev-start)/FRAMES/1000,
		samples[59]/1000.0, samples[113]/1000.0, gpu/FRAMES, float(calls)/FRAMES,
		float(shadows)/FRAMES, Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)])
	print("FLEET_TAIL %d,%s,%.3f,%.3f,%.2f,%.2f,%d" % [
		cars.size(), mode, samples[118]/1000.0, samples[119]/1000.0,
		100.0 * slow_60/FRAMES, 100.0 * slow_30/FRAMES, OS.get_static_memory_usage()])
