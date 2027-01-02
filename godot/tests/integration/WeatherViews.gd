extends SceneTree
## Run with a real renderer and UNBOUND_WEATHER_CAPTURE set to an output folder.
var output := OS.get_environment("UNBOUND_WEATHER_CAPTURE")
var world
var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	run.call_deferred()

func shot(label: String, frames := 12) -> void:
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	var path := output.path_join(label+".jpg")
	check(root.get_texture().get_image().save_jpg(path,.94) == OK,path)
	print("Captured ",label)

func weather(mode: int, hour: int, volume := false) -> void:
	world.menu.state.merge({"weather":mode,"weather_cycle":0,"weather_fx":2,
			"night":hour,"fog":int(forward and volume)},true)
	world.menu._apply()

func run() -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280,720)
	world.vehicle_audio.bind_vehicle(null)
	world.hud.get_parent().hide()
	world.controls.hide()
	for i in 24: await physics_frame
	var witness := Camera3D.new()
	world.add_child(witness)
	witness.fov = 66
	witness.look_at_from_position(Vector3(12,1.8,9),Vector3(-6,2.4,14))
	witness.make_current()
	for mode in [0,4,5,6,7,3,1,2,8]:
		weather(mode,0)
		await shot("day%d"%mode)
	weather(6,2,true)
	await shot("dawn")
	weather(6,1,true)
	await shot("night")
	weather(8,1,true)
	await shot("storm")
	var storm = world.presentation._storm
	storm._next = 0.0
	await process_frame
	await process_frame
	witness.look_at(witness.position+storm._direction-Vector3.UP*.15)
	await shot("lightning",4)
	witness.look_at_from_position(Vector3(6,.48,10),Vector3(3,.05,12))
	await shot("road",12)
	check(world.presentation._impacts.multimesh.visible_instance_count > 0,"No impacts on exposed road")
	storm._delay = .03
	for i in 6: await process_frame
	check(storm._thunder.playing,"No delayed thunder")
	world.camera.make_current()
	witness.queue_free()
	weather(7,3)
	await shot("foot")
	# Wait for the post-draw capture to relinquish the frame and submit a
	# regular interact edge on the next simulation step.
	await physics_frame
	world.interact()
	for i in 240:
		await process_frame
		if i == 12 and world.session.state == "foot": world.interact()
		if i in [20,48,80]: await shot("entry%d"%i,1)
		if world.session.state == "drive": break
	if world.session.state == "drive":
		world.set_view(world.rig.CABIN)
		await shot("cabin",32)
		weather(6,1,true)
		await shot("cabin_fog")
		weather(8,1,true)
		await shot("cabin_storm",40)
		storm._next = 0.0
		for i in 2: await process_frame
		storm._delay = .03
		for i in 6: await process_frame
		check(storm._thunder.playing and storm._thunder.volume_linear <= .36,"Cabin thunder level")
	else:
		check(false,"Cockpit unavailable")
	world.select_map(3)
	weather(0,0)
	await shot("tomsk",75)
	weather(6,0,true)
	await shot("tomsk_fog",20)
	weather(3,0)
	await shot("tomsk_rain",20)
	world.menu._change(1,"weather_cycle")
	world._advance_weather_cycle(12)
	check(world.current_rain() == 1.0 and world.presentation.climate.storm > .99,"Tomsk storm front failed to advance")
	world.menu._change(0,"weather")
	check(not world.presentation._impacts.visible and not world.presentation._impacts.is_physics_processing(),"Impacts active after dry reset")
	world.select_map(0)
	for i in 12: await process_frame
	world.hud.get_parent().show()
	world.open_radial()
	world.radial._page(4)
	await shot("radial",20)
	world.radial.close(true)
	world.queue_free()
	await process_frame
	var deadline := Time.get_ticks_msec()+200
	while Time.get_ticks_msec()<deadline:
		OS.delay_msec(4)
		await process_frame
	print("Weather render failures ",failures)
	quit(int(failures > 0))
