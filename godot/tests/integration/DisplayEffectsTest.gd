extends SceneTree

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	await process_frame
	var desktop := RenderingServer.get_current_rendering_method() == "forward_plus"
	var env: Environment = lab.get_node("World").environment
	var grid: ShaderMaterial = lab.get_node("Floor/Grid").mesh.material
	for active in [true,false,true,false]:
		var quality := int(active)
		lab.display_effects.apply(lab,{"motion_blur":quality,"color_grade":quality,
			"auto_exposure":quality,"af":quality*4,"surface_detail":quality*2})
		await process_frame
		var enabled: bool = desktop and active
		check((lab.camera.compositor != null) == enabled,"Motion blur")
		check((lab.camera.attributes != null) == enabled,"Camera exposure")
		check(env.adjustment_enabled == enabled and (env.adjustment_color_correction != null) == enabled,"Grade")
		check(root.anisotropic_filtering_level == quality*4,"Anisotropy")
		check(grid.get_shader_parameter("surface_detail") == quality*2,"Ground detail")
	lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	var until := Time.get_ticks_msec()+350
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8)
		await process_frame
	print("Display failures ",failures)
	quit(int(failures > 0))
