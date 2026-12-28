extends SceneTree
var qa: Node
var failures := 0
var checks := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(why)

func ticks(n: int) -> void:
	for i in n: await physics_frame

func wait_next(old: Node) -> bool:
	var old_id := old.get_instance_id() if is_instance_valid(old) else 0
	for i in 360:
		await process_frame
		if is_instance_valid(current_scene) and current_scene.get_instance_id()!=old_id and qa.lab==current_scene and not qa.switching and not paused:
			await ticks(90)
			return true
	return false

func key(code: Key,on: bool) -> void:
	var event := InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=on
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func touch(driver: Node,index: int,region: int,on:bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index=index
	event.position=driver.regions[region].get_center()
	event.pressed=on
	root.push_input(event,true)

func drive_and_stop(touch_input: bool) -> void:
	var scene := current_scene
	var body = scene.car
	var driver = scene.driver
	driver.pad=-1
	driver.force_touch=true
	driver._refresh()
	await ticks(3) # release gate
	if touch_input: touch(driver,1,2,true)
	else: key(KEY_W,true)
	await ticks(55)
	check(body.throttle>0.9 and body.linear_velocity.length()>0.5,"actual input accelerates")
	var before_tires: bool=qa.experimental_tires
	var before_counter: bool=qa.experimental_counter
	qa.request_panel(scene)
	check(not qa.panel_open and not qa.switching and before_tires==qa.experimental_tires and before_counter==qa.experimental_counter,"moving car denied QA change")
	if touch_input: touch(driver,1,2,false)
	else: key(KEY_W,false)
	touch(driver,2,3,true)
	touch(driver,3,4,true)
	for i in 270:
		await physics_frame
		if qa._is_safe(scene): break
	touch(driver,2,3,false)
	touch(driver,3,4,false)
	await ticks(6)
	check(qa._is_safe(scene),"physical brake to safe stop")

func select_model(index: int,weather: int) -> bool:
	var old := current_scene
	old.menu.open()
	old.menu.controls.vehicle.item_selected.emit(index)
	old.menu.controls.weather.item_selected.emit(weather)
	old.menu._save()
	if old.vehicle_id==index:
		await ticks(10)
		return true
	return await wait_next(old)

func flags(expected_tires:bool,expected_counter:bool,model:int,weather:int) -> void:
	var scene := current_scene
	check(scene.vehicle_id==model and scene.menu.state.weather==weather,"same actual model/weather after scene restart")
	check(qa.experimental_tires==expected_tires and qa.experimental_counter==expected_counter,"latched expected gates")
	check(scene.car.wheels.all(func(w): return (w._p1_curve!=null)==expected_tires),"actual four wheel instances")
	check(scene.car.p3_counter_strength==expected_counter,"actual controller gate")
	check(not qa.logger_fault,"capture session opened")
	check(scene.car.linear_velocity.length()<0.45,"settled new scene, no forced motion")
	check(scene.driver.enabled and not paused,"driver restored")

func launch(f: int,b: int,model:int,weather:int) -> bool:
	var previous := current_scene
	qa.hud_button.pressed.emit()
	check(qa.panel_open and paused and not previous.driver.enabled,"actual QA HUD button opens paused panel")
	if qa.selector.selected!=f:
		qa.selector.select(f)
		qa.selector.item_selected.emit(f)
	if b==0: qa.label_a.pressed.emit()
	else: qa.label_b.pressed.emit()
	var ok := await wait_next(previous)
	check(ok,"safe scene replacement")
	if not ok:return false
	var candidate:bool=b==qa.candidate_label
	flags(candidate and f in [0,2],candidate and f in [1,2],model,weather)
	if f==1:
		check(is_equal_approx(current_scene.car.get_assist_strength("counter"),0.5),"same explicit Soft on both sides")
	return true

func run() -> void:
	var profile := OS.get_environment("UNBOUND_P0_PROFILE").replace("\\","/").trim_suffix("/").to_lower()
	var actual := ProjectSettings.globalize_path("user://").replace("\\","/").trim_suffix("/").to_lower()
	if profile.is_empty() or not actual.begins_with(profile+"/"):
		push_error("Expected isolated user://")
		quit(3)
		return
	print("QA_AB_PROFILE_ISOLATED=true")
	qa=root.get_node_or_null("QAPhysicsAB")
	var automatic := is_instance_valid(qa)
	if not automatic:
		# Custom --script SceneTree may bypass normal autoload setup; the
		# ordinary main-scene boot is verified separately.
		qa=load("res://qa_ab/PhysicsAB.gd").new()
		qa.name="QAPhysicsAB"
		root.add_child(qa)
	print("QA_AB_SMOKE_AUTOLOAD ",automatic)
	check(not qa.experimental_tires and not qa.experimental_counter,"stock on boot")
	check(Engine.physics_ticks_per_second==60 and ProjectSettings.get_setting("physics/3d/physics_engine")=="Jolt Physics","same engine")
	change_scene_to_file("res://lab/DrivingLab.tscn")
	for i in 120:
		await process_frame
		if is_instance_valid(current_scene) and qa.lab==current_scene:break
	await ticks(100)
	check(is_instance_valid(current_scene) and qa.lab==current_scene,"real DrivingLab")
	check(current_scene.car.wheels.all(func(w):return w._p1_curve==null) and not current_scene.car.p3_counter_strength,"stock actual instances")
	await drive_and_stop(true)
	for f in 3:
		var weather := 3 if f==1 else 0
		check(await select_model(f,weather),"real vehicle settings")
		if not await launch(f,0,f,weather):break
		await drive_and_stop(f==0)
		if not await launch(f,1,f,weather):break
		await drive_and_stop(f!=0)
		check(qa.attempts==[1,1],"blind labels counted")
		qa.hud_button.pressed.emit()
		check(qa.panel_open and not qa.reveal_button.disabled,"operator may reveal after both labels")
		qa.reveal_button.pressed.emit()
		check(qa.revealed and qa.current_feedback.contains("Расшифровка"),"explicit reveal")
		qa.close_button.pressed.emit()
		check(not paused and not qa.panel_open,"resume")
	print("QA_AB_SMOKE checks=",checks," failures=",failures)
	if is_instance_valid(current_scene):
		if current_scene.vehicle_audio: current_scene.vehicle_audio.bind_vehicle(null)
		current_scene.queue_free()
	# Dummy audio runs on its own real-time mixer. Give stop/free a few real frames
	# after the fast fixed-fps test before engine shutdown.
	for i in 12:
		OS.delay_msec(15)
		await process_frame
	quit(1 if failures else 0)
