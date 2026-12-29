extends "res://game/CityPreview.gd"
## One driver, one vehicle, one settings profile. Maps own only scenery.
const MAPS := ["Город", "Пустая карта", "Полигон"]
var map_index := 0
var player := preload("res://game/player/player_controller.gd").new()
var controls := preload("res://game/ui/mobile_controls.gd").new()
var session := preload("res://game/interaction/VehicleSession.gd").new()
var presentation := preload("res://game/services/WorldPresentation.gd").new()
var parking := preload("res://game/interaction/RiversideParking.gd").new()
var resetting := false
var modal := false
var remote := false
var notice := Label.new()
var notice_left := 0.0

func _ready() -> void:
	presentation.bind_atmosphere($World, $Sun)
	super()
	city.name = "Riverside"
	add_child(presentation)
	add_child(parking)
	parking.setup()
	player.name = "Player"
	player.position = _foot_spawn()
	add_child(player)
	player.setup(preload("res://game/player/native_humanoid.gd").new())
	var denim := preload("res://game/player/denim_display.gd").new()
	denim.attach(player.rig)
	player.set_camera_angles(PI if in_city else -PI/2,0.20)
	controls.driving_host = self
	hud.get_parent().add_child(controls)
	controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	controls.reset_requested.connect(reset_player)
	hud.add_child(notice)
	notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	notice.position.y = 100
	notice.add_theme_constant_override("outline_size",5)
	notice.hide()
	add_child(session)
	var profile = null
	if vehicle_id == 0:
		profile = preload("res://game/interaction/SportSeatProfile.gd").new()
		profile.allow_unvalidated = true
	session.setup(self,player,controls,city,profile,null,session.SPORT,false)
	session.driving_input_external = true
	session.camera_external = true
	session.state_changed.connect(_ownership)
	driver.command_sink = _drive
	driver.pad_changed.connect(_pad_changed)
	controls.pad_id = driver.pad
	rig.sweep.collision_mask = 1 | 8 | 16
	rig.sweep.exclude = [car.get_rid(),player.get_rid()]
	_ownership("foot")
	_sync_surface()
	var first := int(get_tree().get_meta("resume_map",0))
	get_tree().remove_meta("resume_map")
	if first != 0: select_map(first)
	if OS.get_cmdline_user_args().has("--merge-smoke"):
		_smoke.call_deferred()

func _smoke() -> void:
	for i in 30: await get_tree().physics_frame
	get_tree().quit(0 if player.grounded and session.can_board() else 1)

func _foot_spawn() -> Vector3:
	return _vehicle_spawn() * Vector3(-2.2,0,1.10)

func apply_quality(ceiling: float, fps: int) -> void:
	super(ceiling, fps)
	presentation.tune_lighting(menu.state.ao, menu.state.lod >= 3, get_node_or_null("LocalReflection"))

func _sync_surface() -> void:
	if not presentation.is_inside_tree() or not is_instance_valid(city.district):return
	presentation.sync_driving_stage(self)
	parking.set_wetness(road_water)

func _driving() -> bool:
	return remote or session.state=="drive"

func _drive(steer:float,gas:float,brake:float,hand:float) -> void:
	if remote:
		session.car.submit_drive_command(self,steer,gas,brake,hand)
	else:
		session.submit_drive_command(steer,gas,brake,hand)

func _ownership(state:String) -> void:
	var driving := _driving()
	driver.set_enabled(driving and not modal)
	_sync_foot_input()
	controls._clear_gameplay()
	hud.walking = not driving
	hud.view_button.disabled = not driving
	hud.map_button.text = MAPS[map_index]
	city.set_stream_focus(car if driving else player)
	if driving:
		camera.make_current()
		_reset_camera()
	else:
		if state=="exit":
			player.camera.global_transform = camera.global_transform
		player.camera.make_current()
		player.rig.show()
		set_view(0)
	_read()
	_update_action()
	hud.queue_redraw()

func _update_action() -> void:
	var action := hud.interaction
	var key := "" if OS.has_feature("mobile") else (" · Y" if pad>=0 else " · C")
	action.disabled = session.state not in ["drive","foot"]
	if vehicle_id!=0:
		action.text = ("К герою" if remote else "Тест") + key
	else:
		action.text = ("Выйти" if _driving() else "Сесть") + key
		action.disabled = action.disabled or (not _driving() and not controls.vehicle_near)

func _notice(message:String) -> void:
	notice.text = message
	notice.reset_size()
	notice.position.x = (hud.size.x-notice.size.x)*0.5
	notice.show()
	notice_left = 2.4

func interact() -> void:
	if modal or resetting:return
	if _driving() and not session.car.can_transition():
		_notice("Остановите автомобиль")
		return
	if vehicle_id!=0:
		# No human seat markers exist for these shells. Leave the actor on foot.
		if remote:
			session.car.release_driver(self)
			remote=false
		elif session.car.claim_driver(self):
			remote=true
			player.clear_controls()
			_notice("Тест без посадки")
		_ownership("foot")
	elif session.state=="drive":
		if not session.door_clear() or not session.exit_floor().is_finite():
			_notice("Освободите место у водительской двери")
			return
		session.try_exit()
	elif session.state=="foot":
		if session.near_door():controls.vehicle_edge=true
		else:_notice("Подойдите к водительской двери Sport")

func set_view(index:int) -> void:
	if index!=0 and not _driving():return
	super(index)
	player.rig.visible = index!=rig.CABIN

func _sync_foot_input() -> void:
	var active := session.foot_mode() and not remote and not modal
	controls.set_process_input(active)
	controls.visible = active and OS.has_feature("mobile") and not (driver.hide_touch_with_pad and pad >= 0)

func _pad_changed(device:int) -> void:
	controls.pad_id = device
	controls._clear_gameplay()
	_sync_foot_input()
	_update_action()

func pause_game(active:bool) -> void:
	modal=active
	super(active)
	session.set_modal(active)
	driver.set_enabled(not active and _driving())
	_sync_foot_input()
	controls._clear_gameplay()

func over_toolbar(point:Vector2) -> bool:
	for button in hud._toolbar:
		if button.visible and button.get_global_rect().has_point(point):return true
	return false

func open_maps() -> void:
	if modal:return
	open_radial()
	radial._page(6)

func toggle_course() -> void:
	open_maps()

func select_map(index:int) -> void:
	if index==map_index or index<0 or index>=MAPS.size() or resetting:return
	if session.state not in ["drive","foot"]:
		_notice("Дождитесь окончания посадки или выхода")
		return
	var course := get_node_or_null("TestCourse")
	if course:
		remove_child(course)
		course.queue_free()
	if in_city:
		remove_child(parking)
		remove_child(city)
	map_index=index
	in_city=index==0
	$Floor.visible=not in_city
	$Floor.collision_layer=0 if in_city else 33
	if in_city:
		add_child(city)
		add_child(parking)
		parking.reset_cars()
	elif index==2:
		var track := preload("res://lab/course/TestCourse.tscn").instantiate()
		add_child(track)
		for body in track.find_children("*","StaticBody3D",true,false):
			body.collision_layer |= Adapter.SUPPORT_LAYER
	hud.map_button.text=MAPS[index]
	session.spawn=_vehicle_spawn()
	apply_weather()
	reset()

func reset() -> void:
	if resetting:return
	resetting=true
	var on_foot := session.state!="drive"
	if on_foot:
		if remote:session.car.release_driver(self)
		remote=false
		session.reset_session()
		player.set_physics_process(false)
		player.set_process(false)
	super()
	car.reset_physics_interpolation()
	session.clear_drive()
	controls._clear_gameplay()
	if on_foot:
		await get_tree().physics_frame
		await get_tree().physics_frame
		if not is_inside_tree():return
		player.reset_to(_foot_spawn())
		player.set_camera_angles(PI if in_city else -PI/2,0.20)
		player.reset_physics_interpolation()
		player.set_physics_process(not modal)
		player.set_process(not modal)
		_ownership("foot")
	resetting=false

func reset_player() -> void:
	reset()

func _input(event:InputEvent) -> void:
	if modal or resetting or not is_node_ready():return
	var key := 0
	var button := -1
	if event is InputEventKey and event.pressed and not event.echo:
		key=event.physical_keycode if event.physical_keycode else event.keycode
	if event is InputEventJoypadButton and event.pressed:
		button=event.button_index
		if button==JOY_BUTTON_START and event.device in Input.get_connected_joypads():
			driver.select_pad(event.device)
		elif pad>=0 and pad!=event.device:return
	if key==KEY_C or button==JOY_BUTTON_Y:interact()
	elif key==KEY_T:open_maps()
	elif key==KEY_TAB or button==JOY_BUTTON_BACK:open_radial()
	elif key==KEY_ESCAPE or button==JOY_BUTTON_START:menu.open()
	elif key==KEY_BACKSPACE:reset()
	elif _driving() and (key==KEY_V or button==JOY_BUTTON_RIGHT_STICK):change_view()
	elif _driving():
		super(event)
		return
	else:return
	get_viewport().set_input_as_handled()

func _unhandled_input(event:InputEvent) -> void:
	if _driving() and not modal:super(event)

func _process(dt:float) -> void:
	if resetting:return
	if not _driving():
		session.submit(controls.sample_controls())
		controls.set_jump_context(player.get_jump_context())
		if player.global_position.y < -15:reset()
	_update_action()
	if notice_left>0:
		notice_left-=dt
		if notice_left<=0:notice.hide()
	super(dt)

func _exit_tree() -> void:
	if not parking.get_parent():parking.free()
	super()
