extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok:bool,what:String) -> void:
	print("PASS " if ok else "FAIL ",what)
	if not ok: failures+=1

func ticks(n:int) -> void:
	for i in n:await physics_frame

func key(code:int) -> void:
	var event:=InputEventKey.new()
	event.physical_keycode=code
	event.keycode=code
	event.pressed=true
	root.push_input(event)
	event.pressed=false
	root.push_input(event)

func check_desktop(host:Node) -> void:
	if OS.has_feature("mobile"):return
	var ui:Control=host.controls
	check(not ui.visible and ui.is_processing_input() and not host.driver.buttons.visible,"desktop foot input without overlays")
	var click:=InputEventMouseButton.new()
	click.button_index=MOUSE_BUTTON_LEFT
	click.position=ui.buttons.jump
	click.pressed=true
	root.push_input(click,true)
	check(ui.roles.is_empty() and not ui.jump_edge,"no hidden jump target")
	click.pressed=false
	root.push_input(click,true)
	# World owns captured mouse look. RMB releases the cursor.
	var motion:=InputEventMouseMotion.new()
	motion.relative=Vector2(12,4)
	motion.screen_relative=motion.relative
	root.push_input(motion,true)
	key(KEY_SPACE)
	var sample:Dictionary=ui.sample_controls()
	check(sample.jump_pressed,"keyboard jump after handoff")
	if DisplayServer.get_name()=="headless":
		check(sample.look_delta==Vector2.ZERO,"uncaptured cursor does not turn the player")
	else:
		var expected:Vector2=motion.screen_relative*host.sensitivity*host.control_profile.mouse_sensitivity*host.control_profile.look_sensitivity
		check(Input.mouse_mode==Input.MOUSE_MODE_CAPTURED and sample.look_delta.is_equal_approx(expected),"captured mouse look after handoff")

func run() -> void:
	var host:=preload("res://game/World.tscn").instantiate()
	root.add_child(host)
	current_scene=host
	var body:RigidBody3D=host.car
	var player:Node=host.player
	var menu:Node=host.menu
	await ticks(80)
	check_desktop(host)
	host.menu._change(3,"weather")
	for index in [1,2,3,0]:
		key(host.control_profile.DEFAULT_KEYS.interact)
		await ticks(300)
		check(host.session.state=="drive" and host.driver.enabled,"entry before %d"%index)
		check(not host.controls.is_processing_input() and (OS.has_feature("mobile") or not host.driver.buttons.visible),"driving input ownership")
		key(KEY_T)
		check(paused and host.radial.visible and host.radial.page==6,"map picker")
		host.radial.choose(index)
		await ticks(70)
		check(host.map_index==index and host.city.is_inside_tree()==(index==0) and host.has_node("TestCourse")==(index==2),"map %d"%index)
		check(current_scene==host and host.player==player and host.menu==menu and host.car==body,"same actors and settings")
		check(host.session.state=="drive" and host.session.car.get_driver_owner()==host.session and host.driver.enabled,"driver retained")
		check(host.car.wheels.all(func(w):return w.grounded) and host.car.road_mask==32,"wheel support")
		check(host.menu.state.weather==3 and host.car.water_map==(host.city.district.water_map if index==0 else host.get_node("WetRoad").basins),"rain and water map")
		key(host.control_profile.DEFAULT_KEYS.interact)
		await ticks(205)
		check(host.session.state=="foot" and host.player.grounded and not host.driver.enabled,"exit on %d"%index)
		check_desktop(host)
		host.open_radial()
		check("car" not in host.radial.items and "locate" in host.radial.items and paused,"foot shortcuts after map change")
		host.radial.close()
		host.open_maps()
		check(host.radial.page==6 and paused,"direct map picker")
		host.radial.close()
	for index in [2,3,1,0]:
		host.select_map(index)
		await ticks(50)
		check(host.session.state=="foot" and host.player.grounded and host.session.near_door(),"foot spawn %d"%index)
	print("MAP SWITCH failures ",failures)
	host.vehicle_audio.bind_vehicle(null)
	host.queue_free()
	for i in 40:
		OS.delay_msec(9)
		await process_frame
	quit(failures)
