extends Node3D

const CORE := "res://vehicles/unbound/core/"
var mouse_look_active := false
var rc12_physics := false
var hatch := false
var offroad := false
var vehicle_id: int:
	get: return 2 if offroad else (1 if hatch else 0)
const SPAWN := Transform3D(Basis.IDENTITY, Vector3(0,0.15,0))
var car: RigidBody3D
var driver: Node
var tire_effects: Node3D
var vehicle_audio := preload("res://vehicles/unbound/audio/VehicleAudio.gd").new()
var drive_mode := -1
var view := preload("res://vehicles/unbound/view/VehicleView.gd").new()
var radial := preload("res://lab/Radial.gd").new()
var telemetry := preload("res://lab/telemetry/Telemetry.gd").new()
var hud := preload("res://lab/Hud.gd").new()
var lighting_quality := preload("res://lab/LightingQuality.gd").new()
var display_effects := preload("res://lab/DisplayEffects.gd").new()
var tuning := preload("res://lab/VehicleTuning.gd").new()
var menu := preload("res://lab/Settings.gd").new()
var headlights := false
var night_active := false
var cycle_night := false
var last_weather := -1
var road_water := 0.0
var road_lights: Node
var mirrors: Node
var adaptive: Node
const DRY_SECONDS := 150.0
var weather_modules: Array[Node] = []
const RAIN_RATE := [0.0, 0.0, 0.48, 1.0]
const ROAD_WATER := [0.0, 0.85, 0.65, 1.0]
var rig := preload("res://lab/camera/DriveCamera.gd").new()
var camera_motion := 1.0
var orbit := Vector2.ZERO
var idle := 0.0
var finger := -1
var camera_mode := 0
var base_fov := 47.0
var sensitivity := 1.0
var touch_sensitivity := 1.0
var pad_sensitivity := 1.0
var refresh := 0.0
var hold := 0.0
var snap := true
var pad: int:
	get: return driver.pad if driver else -1
var reset_armed := true
var dashboard := {}
var compact_dashboard := false
var lamp_state := -1
@onready var contact: Node3D = $Contact
@onready var arm: Node3D = $Arm
@onready var camera: Camera3D = $Arm/Camera

var _previous_mouse_emulation := false

func _enter_tree() -> void:
	_previous_mouse_emulation = Input.emulate_mouse_from_touch
	Input.emulate_mouse_from_touch = true

func _exit_tree() -> void:
	Input.emulate_mouse_from_touch = _previous_mouse_emulation

func _vehicle_spawn() -> Transform3D:
	return SPAWN

func _use_saved_vehicle() -> bool:
	return true

func _ready() -> void:
	if ResourceLoader.exists(CORE+"Sport.tscn"):
		car = load(CORE+"Sport.tscn").instantiate()
		var saved := ConfigFile.new()
		var use_profile: bool = _use_saved_vehicle() and saved.load(menu.PATH) == OK and saved.get_value("lab","version",0) in [1,menu.VERSION]
		if use_profile:
			var variant = saved.get_value("lab","physics_model",0)
			rc12_physics = variant is int and variant == 1
		if use_profile and not hatch and not offroad:
			var choice = saved.get_value("lab","vehicle",0)
			hatch = choice is int and choice == 1
			offroad = choice is int and choice == 2
		if offroad:
			car.name = "Offroad"
			car.spec = load(CORE+"Offroad.tres")
			rig.model_scale = car.spec.model_scale
			rig.eye = Vector3(-0.393,2.13,0.059) * rig.model_scale
			rig.tall = true
		elif hatch:
			hatch = true
			car.name = "Hatch"
			car.spec = load(CORE+"Hatch.tres")
			rig.eye = Vector3(-0.38,1.416,0.28)
		if rc12_physics:
			preload("res://vehicles/unbound/rc12/Comparison.gd").use_rc12(car)
	else:
		car = _preview()
	car.transform = _vehicle_spawn() if not car.freeze else Transform3D.IDENTITY
	add_child(car)
	compact_dashboard = car.has_method("write_dashboard")
	add_child(view)
	view.attach(car)
	contact.scale = Vector3(1.19,1,1.12) * car.spec.model_scale if offroad else (Vector3(0.94,1,0.87) if hatch else Vector3.ONE)
	if car.has_method("write_dashboard"):
		var mat: ShaderMaterial = contact.mesh.material
		mat.set_shader_parameter("track",Vector2(car.spec.front_track,car.spec.rear_track)*0.5/contact.scale.x)
		mat.set_shader_parameter("axle",car.spec.wheelbase*0.5/contact.scale.z)
	vehicle_audio.name = "VehicleAudio"
	add_child(vehicle_audio)
	if car.has_method("set_command"):
		vehicle_audio.bind_vehicle(car)
	rig.bind_glass(car.get_node_or_null("VisualBody/Shell"))
	if car.has_method("set_command") and ResourceLoader.exists("res://vehicles/unbound/view/effects/TireEffects.gd"):
		tire_effects = load("res://vehicles/unbound/view/effects/TireEffects.gd").new()
		tire_effects.name = "TireEffects"
		add_child(tire_effects)
		tire_effects.call("bind_vehicle", car)
	if ResourceLoader.exists(CORE+"DriverInput.tscn") and car.has_method("set_command"):
		driver = load(CORE+"DriverInput.tscn").instantiate()
		if rc12_physics:
			driver.set_script(preload("res://vehicles/unbound/rc12/DriverInput.gd"))
		add_child(driver)
		driver.call("bind_vehicle",car)
	var ui := CanvasLayer.new()
	ui.layer = 20
	add_child(ui)
	ui.add_child(telemetry)
	ui.add_child(hud)
	ui.add_child(menu)
	ui.add_child(radial)
	radial.lab = self
	for script in [preload("res://lab/weather/Night.gd"), preload("res://lab/weather/WetRoad.gd"), preload("res://lab/weather/Rain.gd")]:
		var module: Node = script.new()
		module.name = script.resource_path.get_file().get_basename()
		add_child(module)
		module.call("bind", self)
		weather_modules.append(module)
	road_lights = _bind_module(preload("res://lab/lights/RoadLights.gd"))
	road_lights.indicators_changed.connect(_sync_indicators)
	mirrors = _bind_module(preload("res://lab/camera/Mirrors.gd"))
	adaptive = _bind_module(preload("res://lab/AdaptiveQuality.gd"))
	telemetry.bind(self)
	menu.setup(self)
	if car.has_method("set_command"):
		ui.add_child(tuning)
		tuning.setup(self)
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_follow(0.0)
	_read()

func _bind_module(script: Script) -> Node:
	var module: Node = script.new()
	module.name = script.resource_path.get_file().get_basename()
	add_child(module)
	module.call("bind", self)
	return module

func apply_environment(state: Dictionary, forward: bool) -> void:
	preload("LightingQuality.gd").apply_environment(get_viewport(), $Sun, $World.environment, state, forward)

func apply_quality(ceiling: float, fps: int) -> void:
	lighting_quality.apply(self,menu.state)
	display_effects.apply(self,menu.state)
	if mirrors:
		mirrors.set_quality(menu.state.mirrors)
	if adaptive:
		adaptive.configure(menu.state.adaptive, ceiling, fps)

func _preview() -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "Sport"
	body.freeze = true
	var geo: Dictionary = view.GEOMETRY.data
	for id in ["VisualBody","WheelFL","WheelFR","WheelRL","WheelRR"]:
		var part := Node3D.new()
		part.name = id
		body.add_child(part)
		if id == "VisualBody": continue
		var front: bool = id.begins_with("WheelF")
		var axle := "front" if front else "rear"
		part.position = Vector3(geo[axle+"_track"]*(-0.5 if id.ends_with("L") else 0.5),
			geo[axle+"_radius"],geo.wheelbase*(-0.5 if front else 0.5))
	return body

func _physics_process(_dt: float) -> void:
	if driver == null and car.has_method("set_command"):
		car.call("set_command",float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),
			float(Input.is_key_pressed(KEY_W)),float(Input.is_key_pressed(KEY_S)),float(Input.is_key_pressed(KEY_SPACE)))
	if maxf(absf(car.position.x),absf(car.position.z)) > 988 or car.position.y < -3:
		reset()

func toggle_course() -> void:
	var course := get_node_or_null("TestCourse")
	if course:
		remove_child(course)
		course.queue_free()
	else:
		add_child(preload("res://lab/course/TestCourse.tscn").instantiate())
	apply_weather()
	reset()

func set_cycle_night(active: bool) -> void:
	if menu.state.night == 4 and active != cycle_night:
		cycle_night = active
		apply_weather()

func current_rain() -> float:
	return RAIN_RATE[menu.state.weather]

func _initial_water(index: int) -> float:
	return ROAD_WATER[index]

func apply_weather() -> void:
	var mode: int = menu.state.night
	if mode != 4:
		cycle_night = false
	var night := cycle_night if mode == 4 else mode != 0
	var weather: int = menu.state.weather
	if night_active != night:
		night_active = night
		headlights = night
		_read()
	if last_weather != weather:
		last_weather = weather
		road_water = _initial_water(weather)
	_apply_water()
	view.paint.set_shader_parameter("beads", menu.state.weather_fx > 0)
	$Night.set_time_mode(mode)
	$Rain.set_wiper_mode(menu.state.wipers)
	var rain := current_rain()
	for module in weather_modules:
		module.call("apply_weather", night, rain, road_water, menu.state.weather_fx)

func _apply_water() -> void:
	view.paint.set_shader_parameter("wetness", road_water)
	if car.has_method("set_road_wetness"):
		car.call("set_road_wetness", road_water)

func _dry_road(dt: float) -> void:
	if last_weather != 1 or road_water <= 0.0:
		return
	road_water = maxf(0.0, road_water - dt * ROAD_WATER[1] / DRY_SECONDS)
	_apply_water()
	$WetRoad.set_wetness(road_water)
	$Rain.set_wetness(road_water)
	if road_water == 0.0:
		menu._change(0, "weather")

func set_camera_model(index: int) -> void:
	if rig.rc12 == (index == 1): return
	rig.rc12 = index == 1
	orbit = Vector2.ZERO
	idle = 0.0
	snap = true

func clear_drive_gestures() -> void:
	finger = -1
	mouse_look_active = false
	if is_instance_valid(hud): hud.clear_touch_buttons()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		clear_drive_gestures()

func reset() -> void:
	clear_drive_gestures()
	if tire_effects:
		tire_effects.call("clear_tracks")
	if car.has_method("reset_vehicle"):
		car.call("reset_vehicle",_vehicle_spawn())
	vehicle_audio.reset_audio()
	hold = 0
	_reset_camera()

func _reset_camera() -> void:
	orbit = Vector2.ZERO
	finger = -1
	idle = 0.0
	snap = true
	_follow(0.0)

func open_tuning() -> void:
	if tuning.is_inside_tree():
		tuning.open()

func open_radial(source:InputEvent=null) -> void:
	if not menu.visible and not radial.visible:
		clear_drive_gestures()
		radial.open(-1,false,source)

func pause_game(active: bool) -> void:
	clear_drive_gestures()
	hold = 0
	reset_armed = false
	hud.reset_button.release_focus()
	if driver and driver.has_method("set_enabled"):
		driver.call("set_enabled",not active)
	if car.has_method("set_command"):
		car.call("set_command",0.0,0.0,0.0,0.0)
	get_tree().paused = active
	hud.visible = not active

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.index == finger and (not event.pressed or event.canceled):
		finger = -1
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenDrag and event.index == finger and finger >= 0:
		_rotate(event.relative * touch_sensitivity)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		mouse_look_active = false
	if event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and mouse_look_active:
		_rotate(event.relative * sensitivity)
		get_viewport().set_input_as_handled()
		return
	# B also maps to ui_cancel on some platforms. Reserve it for hold-to-reset.
	if event is InputEventJoypadButton:
		if not event.pressed or menu.visible or not driver or not driver.focused:
			return
		if event.button_index == JOY_BUTTON_START:
			driver.select_pad(event.device)
			menu.open()
		elif pad >= 0 and event.device != pad:
			return
		else:
			match event.button_index:
				JOY_BUTTON_A, JOY_BUTTON_B: pass
				JOY_BUTTON_X: cycle_mode()
				JOY_BUTTON_Y: change_view()
				JOY_BUTTON_BACK: open_radial(event)
				JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
					var direction := -1 if event.button_index == JOY_BUTTON_DPAD_LEFT else 1
					if car.manual and driver.bumper_pedals: shift(direction)
					else: toggle_signal(direction)
				JOY_BUTTON_DPAD_UP: lights()
				JOY_BUTTON_DPAD_DOWN: toggle_signal(2)
				JOY_BUTTON_LEFT_STICK: cycle_wipers()
				JOY_BUTTON_RIGHT_STICK: toggle_high()
				JOY_BUTTON_LEFT_SHOULDER:
					if not driver.bumper_pedals:
						if car.manual: shift(-1)
						else: cycle_wipers()
				JOY_BUTTON_RIGHT_SHOULDER:
					if not driver.bumper_pedals:
						if car.manual: shift(1)
						else: toggle_high()
				_: return
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		menu.open()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_TAB: open_radial(event)
			KEY_R: reset()
			KEY_I: ignition()
			KEY_K: gearbox()
			KEY_Z: shift(-1)
			KEY_X: shift(1)
			KEY_C: change_view()
			KEY_L: lights()
			KEY_T: toggle_course()
			KEY_M: cycle_mode()
			KEY_F3: menu._change((menu.state.telemetry + 1) % 3, "telemetry")
			KEY_F4: telemetry.toggle_recording()
			KEY_N: menu._change((menu.state.night + 1) % 5, "night")
			KEY_F: toggle_high()
			KEY_Q: toggle_signal(-1)
			KEY_E: toggle_signal(1)
			KEY_H: toggle_signal(2)
			KEY_V: cycle_wipers()
			KEY_P: menu._change((menu.state.weather + 1) % RAIN_RATE.size(), "weather")


func ignition() -> void:
	if car.has_method("toggle_engine"):
		car.toggle_engine()
		_read()

func gearbox() -> void:
	if car.has_method("set_manual"):
		menu._change(1-menu.state.manual,"manual")

func shift(step: int) -> void:
	if car.has_method("shift_manual") and car.shift_manual(step):
		_read()

func cycle_mode() -> void:
	menu._change((drive_mode + 1) % menu.MODES.size(),"drive")

func apply_mode(index: int) -> void:
	if drive_mode == index:
		return
	drive_mode = index
	if car.has_method("set_drive_mode"):
		car.call("set_drive_mode", index)
	hud.mode_button.add_theme_color_override("font_color", [Color.WHITE, hud.ORANGE, Color("71d5ff"), Color("72efac")][index])

func change_view() -> void:
	set_view((camera_mode + 1) % 4)

func set_view(index: int) -> void:
	var blend := rig.rc12 and rig.can_blend_to(index)
	camera_mode = index
	rig.set_cabin(camera_mode == rig.CABIN)
	vehicle_audio.set_cabin(camera_mode == rig.CABIN)
	if not blend: _reset_camera()

func toggle_high() -> void:
	if road_lights:
		road_lights.toggle_high()
		_read()

func toggle_signal(value: int) -> void:
	if road_lights:
		road_lights.toggle_signal(value)

func _sync_indicators(mode: int, lit: bool) -> void:
	dashboard.signal_mode = mode
	dashboard.blink = lit
	hud._signal_mode = mode
	hud._blink = lit
	hud.queue_redraw()

func cycle_wipers() -> void:
	menu._change((menu.state.wipers + 1) % 4, "wipers")

func lights() -> void:
	headlights = not headlights
	_read()

func over_toolbar(point: Vector2) -> bool:
	return is_instance_valid(hud) and hud.button_at(point) != null

func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused: return
	if event is InputEventScreenTouch and event.pressed and not event.canceled and finger < 0:
		if not over_toolbar(event.position) and not (driver and driver.has_method("hit_region") and driver.hit_region(event.position)):
			finger = event.index
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and finger < 0:
		if not over_toolbar(event.position) and not (driver and driver.has_method("hit_region") and driver.hit_region(event.position)):
			mouse_look_active = true
			get_viewport().set_input_as_handled()

func _rotate(motion: Vector2) -> void:
	orbit.x = wrapf(orbit.x-motion.x*0.006,-PI,PI)
	orbit.y = clampf(orbit.y+motion.y*0.004,-0.18,1.05)
	if camera_mode >= rig.HOOD:
		orbit.x = clampf(orbit.x,-0.95,0.95)
		orbit.y = clampf(orbit.y,-0.16,0.16)
	idle = 2.4 if not rig.rc12 or camera_mode >= rig.HOOD else lerpf(1.85, 0.85, smoothstep(0.5,11.0,car.linear_velocity.length()))

func _pad_reset_down() -> bool:
	return pad >= 0 and Input.is_joy_button_pressed(pad, JOY_BUTTON_B)

func _process(dt: float) -> void:
	_dry_road(dt)
	var reset_down := not radial.visible and _pad_reset_down()
	if not reset_down:
		reset_armed = true
	elif not driver.focused:
		reset_armed = false
	var pressed := hud.reset_button.button_pressed or hud.reset_touch_held() or (reset_armed and reset_down)
	hold = hold+dt if pressed else 0.0
	if hold >= 0.65:
		reset()
		hold = -999
	if hold>0 or hud.progress.value>0:
		hud.progress.value = maxf(hold,0.0)/0.65
	_refresh_dashboard(dt)
	_follow(dt)

func _refresh_dashboard(dt: float) -> void:
	refresh -= dt
	# Don't wait for the 15 Hz dashboard timer on brake or reverse edges.
	if refresh <= 0.0 or (compact_dashboard and (car.braking != dashboard.get("braking", false) or car.gear != dashboard.get("gear", 1))):
		_read()

func _read() -> void:
	refresh = 0.066
	if compact_dashboard:
		car.call(&"write_dashboard",dashboard)
	elif car.has_method("get_telemetry"):
		dashboard = car.call(&"get_telemetry")
	dashboard.headlights = headlights
	if offroad: dashboard.redline = car.spec.redline
	dashboard.wipers = menu.state.wipers
	if road_lights:
		dashboard.high = road_lights.high
		dashboard.blink = road_lights.blink
		dashboard.signal_mode = road_lights.signal_mode
	if compact_dashboard:
		dashboard.tcs = car.traction_control
		dashboard.esc = absf(car.stability) > 0.01 or car.esc_torque_cut > 0.01
		dashboard.abs = false
		for wheel in car.wheels:
			if wheel.abs_active:
				dashboard.abs = true
				break
	hud.display(dashboard,maxf(absf(car.position.x),absf(car.position.z))>900)
	var lamps := int(headlights) | (int(dashboard.get("braking",false)) << 1) | (int(dashboard.get("gear",1)<0) << 2)
	if lamps!=lamp_state:
		lamp_state = lamps
		view.update_lamps(dashboard,headlights)

func _follow(dt: float) -> void:
	var pose := car.get_global_transform_interpolated()
	_follow_camera(pose, dt)
	contact.position = Vector3(pose.origin.x,0.009,pose.origin.z)
	contact.rotation.y = atan2(pose.basis.z.x,pose.basis.z.z)
	if contact.visible:
		_update_contact(pose)

func _follow_camera(pose: Transform3D, dt: float) -> void:
	var velocity := car.linear_velocity
	var speed := velocity.length()
	if pad >= 0 and driver.enabled and driver.focused:
		var stick := Vector2(Input.get_joy_axis(pad,JOY_AXIS_RIGHT_X),Input.get_joy_axis(pad,JOY_AXIS_RIGHT_Y))
		var zone: float = driver.control_profile.right_deadzone if driver.control_profile else driver.deadzone
		if stick.length() > zone:
			var amount := (minf(stick.length(), 1.0) - zone) / (1.0 - zone)
			_rotate(stick.normalized()*amount*dt*450*pad_sensitivity)
	idle -= dt
	if rig.rc12:
		# Only an owned look (not pedal touch emulated as mouse) suspends auto-centre.
		var user_looking:=finger>=0 or mouse_look_active
		# Return at bounded speed/acceleration, not an angle-dependent yank.
		var returning:=idle<0.0 and not user_looking and (camera_mode<rig.HOOD or speed>1)
		if camera_mode<rig.HOOD:
			orbit=rig.recenter_orbit(orbit,dt,returning)
		elif returning:
			orbit=orbit.lerp(Vector2.ZERO,1.0-exp(-4.0*dt))
		rig.reverse_gear = compact_dashboard and car.gear < 0
		# Finish an intentional look and its return before starting a reverse
		# orbit. The two view rotations must not add together.
		rig.manual_look = user_looking or idle>0.0 or (camera_mode<rig.HOOD and orbit.length()>.035)
	elif idle < 0 and finger < 0 and speed > 1 and not mouse_look_active:
		orbit = orbit.lerp(Vector2.ZERO,1.0-exp(-4.0*dt))
	rig.update(camera, arm, pose, velocity, car.angular_velocity.y, camera_mode, drive_mode == 2,
		orbit, base_fov, clampf(camera_motion, 0.0, 1.0), dt, snap)
	snap = false

func _update_contact(pose: Transform3D) -> void:
	# The decal lives on the test floor. Sample the same interpolated wheel
	# transforms as the renderer, not the previous physics tick's contacts.
	var mat: ShaderMaterial = contact.mesh.material
	var shade := Vector4.ZERO
	for i in view.hubs.size():
		var hub := view.hubs[i].get_global_transform_interpolated().origin
		var radius: float = car.wheels[i].rest.y if compact_dashboard else view.hubs[i].position.y
		shade[i] = 1.0 - smoothstep(0.005,0.115,hub.y - radius)
	mat.set_shader_parameter("tire_weight",shade)
	mat.set_shader_parameter("body_weight", (1.0 - smoothstep(0.025,0.54,pose.origin.y)) * smoothstep(0.2,0.9,pose.basis.y.y))
