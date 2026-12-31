extends "res://game/CityPreview.gd"
## One driver, a physical fleet, one active HUD/camera. Maps own scenery.
const MAPS := ["Город", "Пустая карта", "Полигон"]
var map_index := 0
var player := preload("res://game/player/player_controller.gd").new()
var controls := preload("res://game/ui/mobile_controls.gd").new()
var session := preload("res://game/interaction/VehicleSession.gd").new()
var presentation := preload("res://game/services/WorldPresentation.gd").new()
var parking := preload("res://game/interaction/RiversideParking.gd").new()
var resetting := false
var modal := false
# Deliberate exit hold is an ordinary service-brake override through the
# owned vehicle command channel, not a velocity clamp or reverse command.
var _exit_hold_active := false
var _exit_hold_pending := false
var _exit_hold_attempted := false
var _exit_hold_released := false
var _exit_stop_ticks := 0

var remote := false
var notice := Label.new()
var notice_left := 0.0
var _car_lights:Dictionary={}
var _car_tuning:Dictionary={}
var _city_return_pose:=Transform3D.IDENTITY
var _restore_city_pose:=false
var _has_city_pose:=false
var _home_poses:Dictionary={}

func _ready() -> void:
	presentation.bind_atmosphere($World, $Sun)
	super()
	city.name = "Riverside"
	add_child(presentation)
	add_child(parking)
	parking.setup(["Sport","Hatch","Offroad"][vehicle_id])
	_car_lights[car]=road_lights
	_car_tuning[car]=tuning
	player.name = "Player"
	player.position = _foot_spawn()
	add_child(player)
	player.setup(preload("res://game/player/native_humanoid.gd").new())
	var denim := preload("res://game/player/denim_display.gd").new()
	denim.attach(player.rig,session)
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
	var profile = parking.profile_for(car)
	session.setup(self,player,controls,city,profile,null,session.SPORT,false)
	for adapter in parking.cars.values():session.register_vehicle(adapter)
	for adapter in session.vehicles:_home_poses[adapter.body]=adapter.body.global_transform
	session.vehicle_changed.connect(_vehicle_selected)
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

func _vehicle_spawn()->Transform3D:
	if _restore_city_pose:return _city_return_pose
	if not in_city or not is_instance_valid(car) or not car.is_inside_tree() or not _home_poses.has(car):
		return super()
	# Reset only the selected vehicle to a measured free fleet bay. In the
	# city the original spawn may now contain the previously driven car.
	var options:Array[Transform3D]=[_home_poses[car]]
	for value in _home_poses.values():
		if value!=options[0]:options.append(value)
	var collider:=car.get_node_or_null("Chassis") as CollisionShape3D
	if collider!=null:
		for where:Transform3D in options:
			var q:=PhysicsShapeQueryParameters3D.new()
			q.shape=collider.shape;q.transform=where*collider.transform
			q.collision_mask=16;q.exclude=[car.get_rid()]
			if get_world_3d().direct_space_state.intersect_shape(q,1).is_empty():return where
	return car.global_transform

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
	return session.state=="drive"

func _drive(steer:float,gas:float,brake:float,hand:float) -> void:
	if _exit_hold_active:
		# Automatic reverse swaps pedal meanings. Request physical service
		# braking in either direction, explicitly disallow gear direction changes.
		var reversing: bool = not car.manual and car.gear < 0
		session.submit_drive_command(steer,1.0 if reversing else 0.0,0.0 if reversing else 1.0,0.0,false)
	else:
		session.submit_drive_command(steer,gas,brake,hand)

func begin_exit_hold() -> bool:
	if modal or resetting or not _driving() or _exit_hold_active: return false
	_exit_hold_active=true
	_exit_hold_pending=false
	_exit_hold_attempted=false
	_exit_hold_released=false
	_exit_stop_ticks=0
	return true

func end_exit_hold(canceled:bool=false) -> void:
	if not _exit_hold_active: return
	# A fully-stopped, already-queued exit still completes after a normal
	# release. Cancellation, pause and reset always revoke the request.
	if _exit_hold_pending and not canceled:
		_exit_hold_released=true
		return
	_exit_hold_active=false
	_exit_hold_pending=false
	_exit_hold_attempted=false
	_exit_hold_released=false
	_exit_stop_ticks=0

func _fully_stopped_for_exit() -> bool:
	return is_instance_valid(car) and car.linear_velocity.length()<=.15 and car.angular_velocity.length()<=.18 and session.car.can_transition()

func _finish_exit_hold() -> void:
	if not _exit_hold_pending: return
	_exit_hold_pending=false
	if not _exit_hold_active or modal or resetting or not _driving():
		end_exit_hold(true);return
	if _fully_stopped_for_exit():
		session.try_exit()
	else:
		_exit_hold_attempted=false
		_exit_stop_ticks=0
	if _exit_hold_released or not _driving(): end_exit_hold(true)

func _physics_process(dt:float) -> void:
	super(dt)
	if not _exit_hold_active: return
	if modal or resetting or not _driving():
		end_exit_hold(true);return
	if _exit_hold_attempted: return
	_exit_stop_ticks=(_exit_stop_ticks+1) if _fully_stopped_for_exit() else 0
	if _exit_stop_ticks>=4:
		_exit_hold_pending=true
		_exit_hold_attempted=true
		_finish_exit_hold.call_deferred()


# All presentation consumers follow the selected physical body. The previous
# car stays where it was parked, with its own view/spec/gear and no driver.
func _vehicle_selected(selected:Node3D)->void:
	if car==selected.body:return
	# Cancel cabin layers and tint before rebinding their owner.
	rig.set_cabin(false)
	vehicle_audio.set_cabin(false)
	if mirrors:
		mirrors._stop()
		mirrors.free()
	if road_lights:
		road_lights.toggle_signal(0)
		road_lights._high_beams.hide()
		road_lights.set_process(false);road_lights.set_physics_process(false)
	view.update_lamps({},false)
	for adapter in session.vehicles:
		parking.update_presentation(adapter,adapter==selected)
	car=selected.body;view=selected.view
	hatch=car.spec.hatch;offroad=car.spec.offroad
	compact_dashboard=car.has_method("write_dashboard")
	driver.bind_vehicle(car)
	driver.command_sink=_drive
	vehicle_audio.bind_vehicle(car)
	if tire_effects:tire_effects.bind_vehicle(car)
	rig.model_scale=car.spec.model_scale
	rig.tall=offroad
	rig.eye=Vector3(-.393,2.13,.059)*rig.model_scale if offroad else (Vector3(-.38,1.416,.28) if hatch else rig.DRIVER_EYE)
	rig.glass=null
	rig.bind_glass(car.get_node("VisualBody/Shell"))
	rig.sweep.exclude=[car.get_rid(),player.get_rid()]
	contact.scale=Vector3(1.19,1,1.12)*car.spec.model_scale if offroad else (Vector3(.94,1,.87) if hatch else Vector3.ONE)
	var material:ShaderMaterial=contact.mesh.material
	material.set_shader_parameter("track",Vector2(car.spec.front_track,car.spec.rear_track)*.5/contact.scale.x)
	material.set_shader_parameter("axle",car.spec.wheelbase*.5/contact.scale.z)
	$WetRoad._car=car
	$Rain._car=car
	$Night.rebind_vehicle(self)
	if not _car_lights.has(car):
		road_lights=_bind_module(preload("res://lab/lights/RoadLights.gd"))
		road_lights.indicators_changed.connect(_sync_indicators)
		_car_lights[car]=road_lights
	else:road_lights=_car_lights[car]
	road_lights.set_process(true);road_lights.set_physics_process(true)
	mirrors=_bind_module(preload("res://lab/camera/Mirrors.gd"))
	mirrors.set_quality(menu.state.mirrors)
	if not _car_tuning.has(car):
		var panel=preload("res://lab/VehicleTuning.gd").new()
		hud.get_parent().add_child(panel)
		panel.setup(self)
		_car_tuning[car]=panel
	tuning=_car_tuning[car]
	# The model selector describes the live car; do not reload on ordinary
	# settings saves just because the player boarded a different model.
	menu.state.vehicle=vehicle_id
	if menu.controls.has("vehicle"):
		menu.controls.vehicle.select(vehicle_id)
		menu._load_options()
	session.spawn=_vehicle_spawn()
	drive_mode=-1
	apply_mode(menu.state.drive)
	car.set_assists(menu.state)
	car.ackermann=menu._value("ackermann")*.01
	car.set_manual(menu.state.manual==1)
	lamp_state=-1
	dashboard.clear()
	apply_weather()
	_reset_camera()
	_read()

func _ownership(state:String) -> void:
	var driving := _driving()
	if not driving:end_exit_hold(true)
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
		if not (session.uses_static_transfer() and state=="exit"):player.rig.show()
		set_view(0)
	_read()
	_update_action()
	hud.queue_redraw()

func _update_action() -> void:
	var action := hud.interaction
	var key := "" if OS.has_feature("mobile") else (" · Y" if pad>=0 else " · C")
	action.disabled = session.state not in ["drive","foot"]
	var model:=session.nearby_model()
	action.text = (("Тормоз…" if _exit_hold_active else "Выйти") if _driving() else ("В "+model if not model.is_empty() and session.state=="foot" else "Сесть")) + key
	action.tooltip_text=("Коротко: выйти · удерживать: остановить и выйти") if _driving() else ("Сесть в "+model if not model.is_empty() else "Сесть")
	action.disabled = action.disabled or (not _driving() and not controls.vehicle_near)

func _notice(message:String) -> void:
	notice.text = message
	notice.reset_size()
	notice.position.x = (hud.size.x-notice.size.x)*0.5
	notice.show()
	notice_left = 2.4

func interact() -> void:
	if modal or resetting or _exit_hold_active:return
	if _driving():
		session.try_exit(true)
	elif session.state=="foot":
		if session.near_door():controls.vehicle_edge=true
		else:_notice("Подойдите к двери автомобиля")

func set_view(index:int) -> void:
	if index!=0 and not _driving():return
	super(index)
	player.rig.visible = index!=rig.CABIN and not (session.uses_static_transfer() and session.state in ["drive","exit"])

func _sync_foot_input() -> void:
	var active := session.foot_mode() and not modal
	controls.set_process_input(active)
	controls.visible = active and OS.has_feature("mobile") and not (driver.hide_touch_with_pad and pad >= 0)

func _pad_changed(device:int) -> void:
	controls.pad_id = device
	controls._clear_gameplay()
	_sync_foot_input()
	_update_action()

func pause_game(active:bool) -> void:
	if active:end_exit_hold(true)
	modal=active
	super(active)
	session.set_modal(active)
	driver.set_enabled(not active and _driving())
	_sync_foot_input()
	controls._clear_gameplay()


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
		_city_return_pose=car.global_transform;_has_city_pose=true
		# Keep the selected body, regardless of which bay it came from.
		if car.get_parent()!=self:car.reparent(self,true)
		for adapter in session.vehicles:
			if adapter.body!=car and adapter.body.get_parent()!=parking:
				adapter.body.reparent(parking,true)
			if adapter.body!=car:
				var model=["Sport","Hatch","Offroad"][2 if adapter.body.spec.offroad else (1 if adapter.body.spec.hatch else 0)]
				parking.cars[model]=adapter
		remove_child(parking)
		remove_child(city)
	map_index=index
	in_city=index==0
	$Floor.visible=not in_city
	$Floor.collision_layer=0 if in_city else 33
	if in_city:
		add_child(city)
		add_child(parking)
		# Node transforms were kept when removing the inactive city cars.
		# Re-enable physical support, do not reset them to a fictional bay.
		for adapter in session.vehicles:
			if adapter!=session.car and adapter.is_inside_tree():adapter._wake()
		_restore_city_pose=_has_city_pose
	elif index==2:
		var track := preload("res://lab/course/TestCourse.tscn").instantiate()
		add_child(track)
		for body in track.find_children("*","StaticBody3D",true,false):
			body.collision_layer |= Adapter.SUPPORT_LAYER
		# Polygon-only doorway practice, after the road-support pass. Its walls
		# and frames obstruct actors but are not wheel-support geometry.
		track.add_child(preload("res://game/world/doors/DoorPractice.gd").new())
	hud.map_button.text=MAPS[index]
	session.spawn=_vehicle_spawn()
	apply_weather()
	reset()

func reset() -> void:
	if resetting:return
	end_exit_hold(true)
	resetting=true
	session.spawn=_vehicle_spawn()
	var on_foot := session.state!="drive"
	if on_foot:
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
	_restore_city_pose=false
	session.spawn=_vehicle_spawn()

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
