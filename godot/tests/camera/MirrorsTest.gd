extends SceneTree

var failures := 0
var checks := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	run.call_deferred()

func check_frequency(module: Node, hz: int) -> void:
	var rear: SubViewport = module.get_node("RearView")
	var count := 0
	for i in 120:
		# Simulate the renderer consuming each one-shot request.
		rear.render_target_update_mode = SubViewport.UPDATE_DISABLED
		module._process(1.0 / 120.0)
		if rear.render_target_update_mode == SubViewport.UPDATE_ONCE:
			count += 1
	check(absi(count - hz) <= 1, "Rear view scheduled %d times, expected %d" % [count, hz])

func run() -> void:
	var lab: Node = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	for i in 24:
		await physics_frame

	check(lab.mirrors != null, "Mirrors module is bound")
	lab.mirrors.set_quality(0)
	check(lab.mirrors._quality == 0 and not lab.mirrors._active, "Quality zero is disabled")
	var shell: MeshInstance3D = lab.car.get_node("VisualBody/Shell")
	var layers := shell.layers
	for i in 3:
		lab.change_view()
	check(lab.camera_mode == lab.rig.CABIN, "Cabin mode selected")
	lab.mirrors.set_quality(2)
	for i in 4:
		await process_frame
	check(lab.mirrors._active, "Mirrors activate in cabin")
	check(lab.mirrors._mirrors.size() == 3, "Center and side mirrors are built")

	var names := {}
	for mirror in lab.mirrors._mirrors:
		names[mirror.viewport.name] = true
		check(mirror.face.layers == 1 << 18, "Mirror face uses cabin-only layer")
		check(mirror.camera.cull_mask == 1, "Mirror camera sees world only")
		check(mirror.viewport.size.x <= 512 and mirror.viewport.size.y <= 160,
			"Mirror render target is bounded")
	check(names.has("RearView") and names.has("LeftView") and names.has("RightView"),
		"All mirror views have stable names")

	var world_geometry := 0
	for part: GeometryInstance3D in lab.car.find_children("*", "GeometryInstance3D", true, false):
		if part.layers & 1:
			world_geometry += 1
	check(world_geometry == 0, "Car geometry is excluded from mirror cameras")
	check_frequency(lab.mirrors, 24)

	lab.change_view()
	for i in 3:
		await process_frame
	check(not lab.mirrors._active, "Mirrors stop outside cabin")
	check(shell.layers == layers, "Original shell layers restored")
	for mirror in lab.mirrors._mirrors:
		check(not mirror.face.visible and mirror.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"Mirror render target is disabled outside cabin")

	for i in 3:
		lab.change_view()
	for i in 3:
		await process_frame
	lab.mirrors.set_quality(1)
	check(lab.mirrors._quality == 1, "Economy quality is selectable")
	check(lab.mirrors._mirrors[0].viewport.size.x <= 256, "Economy resolution is reduced")
	for i in 3:
		await process_frame
	check(lab.mirrors._active, "Economy quality remains active in cabin")
	check_frequency(lab.mirrors, 12)
	lab.mirrors.set_quality(0)
	check(not lab.mirrors._active and not lab.mirrors.is_processing(), "Quality zero stops processing")

	print("Mirror checks: ", checks, ", failures: ", failures)
	lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	# Allow the audio thread to release streams even under --fixed-fps.
	var until := Time.get_ticks_msec() + 350
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame
	quit(int(failures > 0))
