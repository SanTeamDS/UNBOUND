extends "res://game/CityPreview.gd"
## One input owner. The polygon also exposes its parked vehicles.
const MAPS := ["Город", "Пустая карта", "Полигон", "Томск"]
const TomskFlat = preload("res://game/world/TomskFlat.gd")
var tomsk: TomskFlat
var map_index := 0
var _map_camera_far := -1.0
const Gallery = preload("res://game/world/PolygonGallery.gd")
var gallery: Gallery
var _car_lights := {}
var _car_tuning := {}
var _bay_spawns := {}
var _near_model := ""
var _gallery_action := ""
var player := preload("res://game/player/player_controller.gd").new()
var controls := preload("res://game/ui/mobile_controls.gd").new()
var control_profile: Node
var session := preload("res://game/interaction/VehicleSession.gd").new()
var presentation := preload("res://game/services/WorldPresentation.gd").new()
var parking := preload("res://game/interaction/RiversideParking.gd").new()
var resetting := false
var modal := false
var _exit_hold_active := false
var _exit_hold_pending := false
var _exit_hold_attempted := false
var _exit_hold_released := false
var _exit_stop_ticks := 0

var remote := false
var notice := Label.new()
var notice_left := 0.0
var _action_state := ""
var _action_pad := -2
var _action_remote := false
var _action_near := false
var pause_panel := preload("res://game/ui/shell/PauseMenu.gd").new()
var preview_settings := false
var _previous_back := true
var _action_device: StringName
var _seat_focus := Vector3.ZERO
var _seat_turn := 0.0
var _seat_pitch := 0.0
var _seat_start := Transform3D.IDENTITY
var _seat_fov := 0.0

func _ready() -> void:
	control_profile = get_node_or_null("/root/ControlProfile")
	var benchmark_start := Time.get_ticks_usec() if OS.get_cmdline_user_args().has("--startup-benchmark") else 0
	presentation.bind_atmosphere($World, $Sun)
	super()
	if benchmark_start: print("BENCH_PHASE city_preview_ready_ms=", snappedf(float(Time.get_ticks_usec() - benchmark_start) / 1000.0, 0.01))
	city.name = "Riverside"
	add_child(presentation)
	add_child(parking)
	parking.setup(rc12_physics)
	if benchmark_start: print("BENCH_PHASE parking_ready_ms=", snappedf(float(Time.get_ticks_usec() - benchmark_start) / 1000.0, 0.01))
	for vehicle in [car,parking.cars.Hatch.body,parking.cars.Offroad.body]:
		preload("res://game/interaction/ChassisOcclusion.gd").new().attach(vehicle)
	player.name = "Player"
	player.position = _foot_spawn()
	player.camera = camera
	player.camera_base_fov = base_fov
	add_child(player)
	player.setup(preload("res://game/player/native_humanoid.gd").new())
	if benchmark_start: print("BENCH_PHASE player_ready_ms=", snappedf(float(Time.get_ticks_usec() - benchmark_start) / 1000.0, 0.01))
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
	if benchmark_start: print("BENCH_PHASE session_ready_ms=", snappedf(float(Time.get_ticks_usec() - benchmark_start) / 1000.0, 0.01))
	session.driving_input_external = true
	session.camera_external = true
	session.state_changed.connect(_ownership)
	session.vehicle_changed.connect(_vehicle_selected)
	_car_lights[car] = road_lights
	_car_tuning[car] = tuning
	driver.command_sink = _drive
	driver.pad_changed.connect(_pad_changed)
	controls.pad_id = driver.pad
	_previous_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false
	hud.get_parent().add_child(pause_panel)
	pause_panel.resume_requested.connect(_resume)
	pause_panel.settings_requested.connect(_pause_settings)
	pause_panel.maps_requested.connect(_pause_maps)
	pause_panel.home_requested.connect(_return_home)
	notice.add_theme_font_override("font", preload("res://game/ui/shell/BreakoutStyle.gd").font())
	rig.sweep.collision_mask = 1 | 8 | 16
	rig.sweep.exclude = [car.get_rid(),player.get_rid()]
	_ownership("foot")
	_sync_surface()
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		$Rain.prepare_effects()
		mirrors.prepare_target()
		if DisplayServer.get_name() != "headless" or OS.get_cmdline_user_args().has("--benchmark-sync-warmup"):
			# Warm shader/material variants after the first frame so the scene becomes interactive sooner.
			# The warmup still runs unchanged, preserving final rendering quality.
			if OS.get_cmdline_user_args().has("--benchmark-sync-warmup"):
				preload("res://game/services/CityPipelineWarmup.gd").new().prepare(self)
			else:
				call_deferred("_warm_render_pipeline")
	var first := int(get_tree().get_meta("resume_map",0))
	get_tree().remove_meta("resume_map")
	if first != 0: select_map(first)
	if preview_settings:
		menu.return_to_shell = true
		menu.closed.connect(_preview_closed, CONNECT_ONE_SHOT)
		menu.open()
		menu._section(0)
	elif get_tree().has_meta("unbound_resume_pause"):
		get_tree().remove_meta("unbound_resume_pause")
		_reopen_pause()
	if OS.get_cmdline_user_args().has("--merge-smoke"):
		_smoke.call_deferred()
	if benchmark_start:
		print("BENCH_PHASE world_ready_ms=", snappedf(float(Time.get_ticks_usec() - benchmark_start) / 1000.0, 0.01))

func _warm_render_pipeline() -> void:
	await get_tree().process_frame
	if is_inside_tree():
		preload("res://game/services/CityPipelineWarmup.gd").new().prepare(self)

func _smoke() -> void:
	for i in 30: await get_tree().physics_frame
	get_tree().quit(0 if player.grounded and session.can_board() else 1)

func _vehicle_spawn() -> Transform3D:
	if tomsk and tomsk.has_method("gameplay_spawn"):
		return tomsk.call("gameplay_spawn")
	if tomsk:
		var spawn := SPAWN
		spawn.origin.y += tomsk.height_at(spawn.origin)
		return spawn
	if _bay_spawns.has(car): return _bay_spawns[car]
	return super()

func _foot_spawn() -> Vector3:
	var point := _vehicle_spawn() * Vector3(-2.2,0,1.10)
	if tomsk: point.y = tomsk.height_at(point) + 0.15
	return point

func apply_quality(ceiling: float, fps: int) -> void:
	player.camera_base_fov = base_fov
	presentation.detach_road_rt()
	super(ceiling, fps)
	var meter = display_effects.exposure if menu.state.auto_exposure and in_city else null
	presentation.tune_lighting(menu.state.ao, menu.state.lod >= 3, get_node_or_null("LocalReflection"),meter)
	presentation.sync_city_rt(self)

func _sync_surface() -> void:
	if not presentation.is_inside_tree() or not is_instance_valid(city.district):return
	city.district.water_map.gradual = true
	presentation.sync_driving_stage(self)
	if tomsk: tomsk.set_water_weather(presentation.rain_rate,night_active)
	for adapter in parking.cars.values():
		adapter.body.water_map = city.district.water_map
	presentation.sync_city_rt(self)
	$Rain.set_city_cover(city.district.cover.texture if in_city else null)
	parking.set_wetness(road_water)
	if gallery:
		gallery.parking.set_wetness(road_water)
		for section in [gallery.street,gallery.architecture]:
			section.apply_weather_state(night_active,road_water,presentation.rain_rate,false)
			if section.detail != menu.state.city_detail:
				section.set_detail_level(menu.state.city_detail)
			if section.density != menu.state.city_density:
				section.set_density(menu.state.city_density)
		gallery.district.apply_weather_state(night_active,road_water,presentation.rain_rate,false)
		if gallery.district.district.detail != menu.state.city_detail:
			gallery.district.set_detail_level(menu.state.city_detail)
		if gallery.district.district.density != menu.state.city_density:
			gallery.district.set_density(menu.state.city_density)

func pool_level() -> float:
	return city.district.water_map.level

func restore_pool_level(value: float) -> void:
	var pools = city.district.water_map
	pools.level = value

var _weather_clock := -1.0
var _weather_elapsed := 0.0
var _cycle_rain := 0.0
const WEATHER_START := [0.0,180.0,75.0,125.0]

func weather_snapshot() -> Array:
	return [_weather_clock,_weather_elapsed,_cycle_rain]

func restore_weather_snapshot(values: Array) -> void:
	_weather_clock = values[0]
	_weather_elapsed = values[1]
	_cycle_rain = values[2]

func current_rain() -> float:
	if in_city and menu.state.weather_cycle and _weather_clock >= 0.0:
		return _cycle_rain
	return RAIN_RATE[menu.state.weather]

func apply_weather() -> void:
	# Manual selection restores the preset even if it matches the cycle start.
	var cycling: bool = in_city and menu.state.weather_cycle
	if not cycling and _weather_clock >= 0.0:
		last_weather = -1
		_weather_clock = -1.0
	super()
	if cycling:
		if _weather_clock < 0.0:
			_weather_clock = WEATHER_START[menu.state.weather]
			_weather_elapsed = 0.0
			_cycle_rain = RAIN_RATE[menu.state.weather]
		else:
			_apply_cycle_weather()

func _apply_cycle_weather() -> void:
	_apply_water()
	for module in weather_modules:
		module.apply_weather(night_active,_cycle_rain,road_water,menu.state.weather_fx)
	_sync_surface()

func _advance_weather_cycle(dt: float) -> void:
	# Update the existing weather modules at 4 Hz, independently of time of day.
	_weather_elapsed += dt
	if _weather_elapsed < 0.25: return
	_weather_clock = fposmod(_weather_clock + _weather_elapsed,300.0)
	_weather_elapsed = 0.0
	var t := _weather_clock
	var rain := 0.48*smoothstep(45.0,75.0,t) + 0.52*smoothstep(95.0,125.0,t) - smoothstep(145.0,180.0,t)
	var water := 0.65*smoothstep(45.0,75.0,t) + 0.35*smoothstep(95.0,125.0,t)
	water -= 0.15*smoothstep(155.0,180.0,t) + 0.85*smoothstep(180.0,300.0,t)
	if is_equal_approx(rain,_cycle_rain) and is_equal_approx(water,road_water): return
	_cycle_rain = clampf(rain,0.0,1.0)
	road_water = clampf(water,0.0,1.0)
	_apply_cycle_weather()

func _dry_road(dt: float) -> void:
	if in_city and menu.state.weather_cycle:
		if not modal: _advance_weather_cycle(dt)
	else:
		super(dt)
	if in_city and road_water > 0.0:
		city.district.water_map.advance(dt,road_water,presentation.rain_rate,car,
				menu.state.weather_fx > 0 and city.district.enable_effects)

func _driving() -> bool:
	return remote or session.state=="drive"

func _follow_camera(pose: Transform3D, dt: float) -> void:
	if session.state == "enter" and session.uses_static_transfer(): return
	if _driving() or session.moving_exit or (session.state == "exit" and session.uses_static_transfer()):
		super(pose, dt)
		if camera_mode == rig.CABIN and view and view.cockpit:
			view.cockpit.update_driver_view(camera)
	elif session.state in ["enter","exit"] and dt > 0.0:
		_follow_seat(pose,dt)

func _follow_seat(pose: Transform3D, dt: float) -> void:
	# Use the validated door animation as the clock. A blocked door also
	# stops the camera. Orbit the focus instead of cutting through the car.
	var entering := session.state == "enter"
	var phase := lerpf(session.previous_phase,session.phase,Engine.get_physics_interpolation_fraction())
	var w := smoothstep(0.0,1.0,phase)
	var heading := atan2(pose.basis.z.x,pose.basis.z.z)
	var yaw := session.eye_yaw + _seat_turn*w
	orbit = Vector2(angle_difference(heading,yaw),clampf(session.eye_pitch-_seat_pitch,-0.18,1.05))
	camera.transform = Transform3D.IDENTITY
	rig.update(camera,arm,pose,car.linear_velocity,car.angular_velocity.y,rig.CLOSE,
			drive_mode == 2,orbit,base_fov,camera_motion,dt,true)
	# Both endpoints face the same azimuth, so the lens follows an arc.
	var pivot := _seat_focus + Vector3.UP*player.CAMERA_HEIGHT
	var foot := player.walk_camera_pose(pivot,yaw,session.eye_pitch)
	var goal := foot.interpolate_with(arm.global_transform,w)
	var progress := w if entering else 1.0-w
	var ease := smoothstep(0.0,0.15,progress)
	goal = _seat_start.interpolate_with(goal,ease)
	camera.fov = lerpf(_seat_fov,base_fov,ease)
	var sweep := rig.sweep
	sweep.transform.origin = pivot.lerp(sweep.transform.origin,w)
	sweep.motion = goal.origin-sweep.transform.origin
	var safe := get_world_3d().direct_space_state.cast_motion(sweep)[0]
	goal.origin = sweep.transform.origin + sweep.motion*safe
	arm.global_transform = goal

func _drive(steer:float,gas:float,brake:float,hand:float) -> void:
	if _exit_hold_active:
		# Automatic reverse swaps pedal meanings. Request physical service
		# braking in either direction, explicitly disallow gear direction changes.
		var reversing: bool = not car.manual and car.gear < 0
		session.submit_drive_command(steer,1.0 if reversing else 0.0,0.0 if reversing else 1.0,0.0,false)
	elif remote:
		session.car.submit_drive_command(self,steer,gas,brake,hand)
	else:
		session.submit_drive_command(steer,gas,brake,hand)

func begin_exit_hold() -> bool:
	if remote or modal or resetting or not _driving() or _exit_hold_active: return false
	_action_state = ""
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
	_action_state = ""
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

func _setup_polygon_fleet() -> void:
	session.vehicles.assign([session.primary])
	_bay_spawns[car] = _vehicle_spawn()
	for adapter in gallery.parking.cars.values():
		session.vehicles.append(adapter)
		_bay_spawns[adapter.body] = adapter.body.global_transform
	for adapter in session.vehicles:
		if adapter.has_seat(): continue
		if adapter.body.spec.hatch or adapter.body.spec.offroad:
			adapter.install_profile(preload("res://game/interaction/StaticCabinProfile.gd").new())
		else:
			var profile := preload("res://game/interaction/SportSeatProfile.gd").new()
			profile.allow_unvalidated = true
			adapter.install_profile(profile)
	if not session.primary.has_seat() and vehicle_id != 0:
		# A map change can begin while the remotely driven body is still moving.
		# Install only after reset, when the wheels have settled.
		_retry_polygon_profile(gallery)
	elif session.primary.has_seat() and session.pose == null:
		session.select_vehicle(session.primary,-1)

func _retry_polygon_profile(source: Gallery) -> void:
	for i in 120:
		await get_tree().physics_frame
		if not is_instance_valid(source) or source != gallery: return
		if not session.primary.can_transition(): continue
		var profile := preload("res://game/interaction/StaticCabinProfile.gd").new()
		if session.primary.install_profile(profile) and session.car == session.primary:
			session.select_vehicle(session.primary,-1)
		return

func _leave_polygon() -> void:
	# Keep ownership of the persistent Sport when changing maps; only release
	# a temporary gallery body or removable static-cabin profile.
	if session.state == "drive" and (session.car != session.primary or session.primary.uses_static_transfer()):
		session.car.release_driver(session)
		session.reset_session()
	session.select_vehicle(session.primary,-1)
	if session.primary.uses_static_transfer():
		session.primary.remove_static_profile()
		session.pose = null
	for adapter in gallery.parking.cars.values():
		var body: RigidBody3D = adapter.body
		if _car_lights.has(body): _car_lights[body].queue_free()
		if _car_tuning.has(body): _car_tuning[body].queue_free()
		_car_lights.erase(body)
		_car_tuning.erase(body)
		$Night._vehicle_visuals.erase(body)
	session.vehicles.clear()
	session.nearby_model = ""
	_bay_spawns.clear()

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
	car=selected.body;view=selected.view
	hatch=car.spec.hatch;offroad=car.spec.offroad
	compact_dashboard=car.has_method("write_dashboard")
	driver.bind_vehicle(car)
	driver.command_sink=_drive
	vehicle_audio.bind_vehicle(car)
	if tire_effects:
		tire_effects.bind_vehicle(car)
		if tire_effects._plumes: tire_effects._prepare_volume()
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
	clear_drive_gestures()
	end_exit_hold(true)
	var driving := _driving()
	driver.set_enabled(driving and not modal)
	_sync_foot_input()
	controls._clear_gameplay()
	hud.walking = not driving
	hud.view_button.disabled = not driving
	hud.map_button.text = MAPS[map_index]
	city.set_stream_focus(car if driving else player)
	player.camera_control_enabled = not remote
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON if session.foot_mode() and not driving else Node.PHYSICS_INTERPOLATION_MODE_OFF
	if state in ["enter","exit"]:
		_seat_start = camera.global_transform
		_seat_fov = camera.fov
		# Pick the shortest arc once, even if the chassis wobbles around +/- PI.
		_seat_turn = angle_difference(session.eye_yaw,car.global_rotation.y) if state=="enter" else 0.0
		_seat_pitch = session.eye_pitch
		_seat_focus = player.global_position if state=="enter" else session.anchor("exit_left")
	if driving:
		var current := camera.global_transform
		camera.transform = Transform3D.IDENTITY
		arm.global_transform = current
		finger = -1
		idle = 0.0
		snap = true
	elif not session.moving_exit and not (state == "exit" and session.uses_static_transfer()):
		player.rig.show()
		if camera_mode != rig.CLOSE:
			set_view(rig.CLOSE)
	camera.reset_physics_interpolation()
	_read()
	_update_action()
	hud.queue_redraw()

func _nearby_exhibit() -> String:
	if gallery and not remote and session.state == "foot":
		return gallery.action_at(player.global_position)
	return ""

func _update_action() -> void:
	var exhibit := _nearby_exhibit()
	if exhibit != _gallery_action:
		_gallery_action = exhibit
		_action_state = ""
	if _near_model != session.nearby_model:
		_near_model = session.nearby_model
		_action_state = ""
	if _action_state == session.state and _action_pad == pad and _action_remote == remote and _action_near == controls.vehicle_near and _action_device == hud.last_device:
		return
	_action_device = hud.last_device
	_action_state = session.state
	_action_pad = pad
	_action_remote = remote
	_action_near = controls.vehicle_near
	var action := hud.interaction
	var key := ""
	if _action_device != &"touch" and control_profile:
		key = " · " + (control_profile.pad_name("interact") if _action_device == &"gamepad" else control_profile.key_name("interact"))
	var disabled := session.state != "drive" and session.state != "foot"
	if exhibit:
		action.text = exhibit + key
		action.tooltip_text = ""
	elif vehicle_id!=0 and not gallery:
		action.text = ("К герою" if remote else "Тест") + key
	else:
		action.text = (("Тормоз…" if _exit_hold_active else "Выйти") if _driving() else ("В " + _near_model if gallery and _near_model else "Сесть")) + key
		action.tooltip_text = "Коротко — выйти на ходу. Удерживать — остановиться и выйти" if _driving() else "Сесть в " + (_near_model if gallery else "Sport")
		disabled = disabled or (not _driving() and not controls.vehicle_near)
	if action.disabled != disabled:
		action.disabled = disabled

func _notice(message:String) -> void:
	notice.text = message
	notice.reset_size()
	notice.position.x = (hud.size.x-notice.size.x)*0.5
	notice.show()
	notice_left = 2.4

func interact() -> void:
	if modal or resetting or _exit_hold_active:return
	var exhibit := _nearby_exhibit()
	if exhibit:
		gallery.interact(exhibit,menu)
		return
	if remote and not session.car.can_transition():
		_notice("Остановите автомобиль")
		return
	if vehicle_id!=0 and not gallery:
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
		session.try_exit(true)
	elif session.state=="foot":
		if gallery: session.start_nearest()
		elif session.near_door():controls.vehicle_edge=true
		else:_notice("Подойдите к водительской двери Sport")

func set_view(index:int) -> void:
	if index!=0 and not _driving():return
	super(index)
	if index != rig.CABIN and view and view.cockpit:
		view.cockpit.update_driver_view(null)
	player.rig.visible = index!=rig.CABIN and not (session.uses_static_transfer() and session.state=="drive")

func _sync_foot_input() -> void:
	var active := session.foot_mode() and not remote and not modal
	controls.set_process_input(active)
	controls.visible = active and (OS.has_feature("mobile") or driver.force_touch) and not (driver.hide_touch_with_pad and pad >= 0)

func _pad_changed(device:int) -> void:
	hud.clear_touch_buttons()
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

func open_pause() -> void:
	if modal or resetting or not is_node_ready(): return
	pause_game(true)
	pause_panel.open(hud.last_device)

func _resume() -> void:
	pause_panel.close()
	pause_game(false)

func _pause_settings() -> void:
	pause_panel.close()
	menu.closed.connect(_settings_closed, CONNECT_ONE_SHOT)
	menu.open()

func _settings_closed(reload_required: bool) -> void:
	if reload_required:
		get_tree().set_meta("unbound_resume_pause", true)
	else:
		_reopen_pause()

func _reopen_pause(from_maps := false) -> void:
	pause_game(true)
	pause_panel.open(hud.last_device, not from_maps, from_maps)

func _pause_maps() -> void:
	pause_panel.close()
	radial.open()
	radial.from_pause = true
	radial._page(6)

func _preview_closed(_reload_required: bool) -> void:
	if menu.csv.button_pressed:
		get_tree().set_meta("resume_csv", true)
	_return_home()

func _return_home() -> void:
	var shell := load("res://game/ui/shell/MainMenu.tscn").instantiate() as Control
	shell.set("return_focus", 1 if preview_settings else 0)
	pause_panel.close()
	var tree := get_tree()
	if tree.change_scene_to_node(shell) == OK:
		tree.paused = false
	else:
		shell.free()
		if preview_settings: menu.open()
		else: _reopen_pause()

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST or not is_node_ready(): return
	if pause_panel.visible: return # Its MenuInput owns this notification.
	if tuning.visible: tuning.close()
	elif menu.visible: menu._request_exit()
	elif radial.visible: radial.back()
	elif not modal: open_pause.call_deferred()

func open_maps() -> void:
	if modal:return
	open_radial()
	radial._page(6)

func toggle_course() -> void:
	open_maps()

func select_map(index:int, flat_tomsk := false, dry_tomsk := false) -> void:
	if index == MAPS.size() and not resetting:
		get_tree().change_scene_to_file("res://game/stress/CityStress.tscn")
		return
	if index==map_index or index<0 or index>=MAPS.size() or resetting:return
	if remote and index == 2:
		session.car.release_driver(self)
		remote=false
	if session.state not in ["drive","foot"]:
		_notice("Дождитесь окончания посадки или выхода")
		return
	var course := get_node_or_null("TestCourse")
	if course:
		if gallery: _leave_polygon()
		gallery = null
		remove_child(course)
		course.queue_free()
	if in_city:
		remove_child(parking)
		remove_child(city)
	if tomsk:
		remove_child(tomsk)
		tomsk.queue_free()
		tomsk = null
		if _map_camera_far > 0.0: camera.far = _map_camera_far
		_map_camera_far = -1.0
	map_index=index
	in_city=index==0
	$Floor.visible = index in [1, 2]
	$Floor.collision_layer = 33 if $Floor.visible else 0
	if index == 3:
		_map_camera_far = camera.far
		camera.far = 7000.0 if OS.has_feature("mobile") else 24000.0
		if flat_tomsk or dry_tomsk:
			tomsk = TomskFlat.new(flat_tomsk)
		elif OS.get_cmdline_user_args().has("--tomsk-t3-baseline"):
			tomsk = load("res://game/world/TomskIsland.gd").new()
		else:
			if OS.get_cmdline_user_args().has("--tomsk-t4-baseline"):
				tomsk = load("res://game/world/TomskBuilt.gd").new()
			else:
				tomsk = load("res://game/world/TomskRoaded.gd").new()
		add_child(tomsk)
	if in_city:
		add_child(city)
		add_child(parking)
		parking.reset_cars()
	elif index==2:
		var track := preload("res://lab/course/TestCourse.tscn").instantiate()
		add_child(track)
		gallery = Gallery.new()
		gallery.name = "Gallery"
		gallery.practice.jumps(track)
		for body in track.find_children("*","StaticBody3D",true,false):
			body.collision_layer |= Adapter.SUPPORT_LAYER
		# Frames and doors must never acquire wheel support.
		track.add_child(preload("res://game/world/doors/DoorPractice.gd").new())
		track.add_child(gallery)
		gallery.setup(self)
		_setup_polygon_fleet()
	presentation.set_geographic_horizon(index==3)
	hud.map_button.text=MAPS[index]
	session.spawn=_vehicle_spawn()
	apply_weather()
	reset()

func reset() -> void:
	if resetting:return
	resetting=true
	if tomsk: tomsk.prepare_focus(_foot_spawn(), _vehicle_spawn().origin)
	if gallery:
		gallery.reset_street()
		_sync_surface()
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
	var action := _profile_action(event)
	if event is InputEventJoypadButton and event.pressed:
		if event.device in Input.get_connected_joypads():
			driver.select_pad(event.device)
		elif pad>=0 and pad!=event.device:return
	if not remote and session.state == "drive" and (event is InputEventKey or event is InputEventJoypadButton):
		if hud.exit_binding(event, action == "interact"):
			get_viewport().set_input_as_handled()
			return
	match action:
		"interact": interact()
		"map": open_maps()
		"radial": open_radial()
		"pause":
			hud.observe_input(event)
			open_pause()
		"reset": reset()
		"lights":
			if _driving(): lights()
		"view","camera":
			if _driving(): change_view()
		_:
			if _driving():
				super(event)
				return
			else:return
	get_viewport().set_input_as_handled()

func _profile_action(event:InputEvent) -> String:
	if not is_instance_valid(control_profile):
		return ""
	for action in ["interact","map","radial","pause","reset","view","lights","camera"]:
		if control_profile.event_matches(event,action): return action
	return ""
func _unhandled_input(event:InputEvent) -> void:
	if _driving() and not modal:super(event)

func _physics_process(dt: float) -> void:
	_tick_exit_hold()
	if not tomsk:
		super(dt)
		return
	# DrivingLab's 988 m limit belongs to the small test floor.
	tomsk.prepare_focus(player.position, car.position)
	if tomsk.unsafe_position(car.position) or car.position.y < tomsk.fall_reference(car.position) - 4.0:
		reset()
	elif session.state == "foot" and (tomsk.unsafe_position(player.position) or player.position.y < tomsk.fall_reference(player.position) - 4.0):
		reset()

func _tick_exit_hold() -> void:
	if not _exit_hold_active: return
	if modal or resetting or not _driving():
		end_exit_hold(true);return
	if _exit_hold_attempted: return
	_exit_stop_ticks=(_exit_stop_ticks+1) if _fully_stopped_for_exit() else 0
	if _exit_stop_ticks>=4:
		_exit_hold_pending=true
		_exit_hold_attempted=true
		_finish_exit_hold.call_deferred()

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
	get_tree().quit_on_go_back = _previous_back
	if not parking.get_parent():parking.free()
	super()
