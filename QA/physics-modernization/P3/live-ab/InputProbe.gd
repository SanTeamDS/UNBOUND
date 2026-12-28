extends SceneTree
func _initialize() -> void:
	run.call_deferred()
func ticks(n:int) -> void:
	for i in n:await physics_frame
func key(code:Key,pressed:bool) -> void:
	var e:=InputEventKey.new()
	e.physical_keycode=code
	e.keycode=code
	e.pressed=pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func run() -> void:
	var profile:=OS.get_environment("UNBOUND_P0_PROFILE").replace("\\","/").trim_suffix("/").to_lower()
	var actual:=ProjectSettings.globalize_path("user://").replace("\\","/").trim_suffix("/").to_lower()
	if profile.is_empty() or not actual.begins_with(profile+"/"):
		quit(3)
		return
	change_scene_to_file("res://lab/DrivingLab.tscn")
	for i in 90:
		await process_frame
		if is_instance_valid(current_scene):break
	await ticks(60)
	var lab:=current_scene
	var qa:=root.get_node("QAPhysicsAB")
	lab.menu._change(3,"drive")
	key(KEY_W,true)
	key(KEY_D,true)
	await ticks(180)
	key(KEY_W,false)
	key(KEY_D,false)
	qa.live_logger.mark()
	await ticks(15)
	var ok:bool=lab.car.drive_mode==3 and qa.live_logger.samples>200 and qa.live_logger.dropped==0 and not qa.live_logger.failed
	print("QA_LIVE_INPUT_PROBE ",ok," samples=",qa.live_logger.samples," speed=",lab.car.linear_velocity.length()," pos=",lab.car.position)
	if lab.vehicle_audio:lab.vehicle_audio.bind_vehicle(null)
	lab.queue_free()
	for i in 8:
		OS.delay_msec(15)
		await process_frame
	quit(0 if ok else 1)
