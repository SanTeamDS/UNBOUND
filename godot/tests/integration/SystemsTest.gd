extends SceneTree

var lab: Node
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, issue: String) -> void:
	if not ok:
		failures += 1
		push_error(issue)

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event,true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event,true)

func run() -> void:
	lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	current_scene = lab
	lab.menu._defaults()
	for id in ["RoadLights","Mirrors","AdaptiveQuality"]:
		check(lab.has_node(id), "Missing module "+id)
	if failures:
		quit(1)
		return
	for i in 45:
		await physics_frame
	key(KEY_F)
	check(lab.headlights and lab.road_lights.high,"High beam must enable headlights")
	key(KEY_L)
	await process_frame
	await process_frame
	check(not lab.headlights and not lab.road_lights.high,"High beam remained on")
	for command in [[KEY_Q,-1],[KEY_E,1],[KEY_H,2],[KEY_H,0]]:
		key(command[0])
		check(lab.dashboard.signal_mode == command[1],"Signal "+str(command))
	lab.toggle_course()
	for i in 5:
		key(KEY_N)
		check(lab.menu.state.night == (i+1)%5, "Time selector")
		if i == 3:
			var sky := lab.get_node("Night")
			sky._process(90.0)
			check(lab.night_active and lab.headlights, "Cycle failed at night")
			key(KEY_F)
			lab.menu.open()
			lab.menu._change(0, "night")
			lab.menu._cancel()
			check(is_equal_approx(sky.get_cycle_phase(),0.5) and lab.road_lights.high, "Cycle rollback")
			sky._process(65.0)
			check(not lab.night_active, "Cycle failed at dawn")
	lab.menu._change(3,"weather")
	for i in 3:
		key(KEY_C)
	check(lab.camera_mode == 3, "Cabin not selected")
	for i in 4:
		key(KEY_V)
		check(lab.menu.state.wipers == (i+1)%4, "Wiper selector")
		for j in 10:
			await process_frame
	var saved: Dictionary = lab.menu.state.duplicate()
	lab.menu.open()
	lab.menu._change(2,"mirrors")
	lab.menu._change(2,"adaptive")
	lab.menu._change(2,"night")
	lab.menu._change(0,"weather")
	lab.menu._cancel()
	check(lab.menu.state == saved, "Preview rollback")
	for i in 3:
		lab.menu._change(i,"mirrors")
		lab.menu._change(i,"adaptive")
		await process_frame
		check(lab.camera.global_transform.is_finite(), "Invalid camera")
	lab.menu._defaults()
	key(KEY_C)
	lab.toggle_course()
	lab.queue_free()
	for i in 25:
		OS.delay_msec(15)
		await process_frame
	print("Systems failures ", failures)
	quit(1 if failures else 0)
