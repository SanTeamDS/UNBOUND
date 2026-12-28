extends SceneTree
# Diagnostic only. One exact source/project variant, isolated user://. External
# synthetic InputEvents, actual DriverInput and VehicleAdapter, then stock Jolt.
# No write to runtime, no drift-target assist, no body readjustment after start.
const CORE := "res://vehicles/unbound/core/"
const HZ := 60
const DT := 1.0 / HZ
const PAD := 12
var car
var driver
var adapter
var accepted := false
var command := Vector4.ZERO
var failures := 0
var trace: FileAccess
var touch_slots := {}
var down_keys := {}
var labels := PackedStringArray()

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)

func ticks(n: int) -> void:
	for _i in n:
		await physics_frame

func emit_key(code: Key, value: bool) -> void:
	if down_keys.get(code, false) == value:
		return
	down_keys[code] = value
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = value
	Input.parse_input_event(ev)

func axis(axis_id: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = axis_id
	ev.axis_value = value
	Input.parse_input_event(ev)

func joy_hand(value: bool) -> void:
	if Input.is_joy_button_pressed(PAD, JOY_BUTTON_A) == value:
		return
	var ev := InputEventJoypadButton.new()
	ev.device = PAD
	ev.button_index = JOY_BUTTON_A
	ev.pressed = value
	Input.parse_input_event(ev)

func finger(idx: int, pos: Vector2, value: bool) -> void:
	if not value and not touch_slots.has(idx):
		return
	if value and touch_slots.has(idx):
		if touch_slots[idx] == pos:
			return
		touch_slots[idx] = pos
		var drag := InputEventScreenDrag.new()
		drag.index = idx
		drag.position = pos
		root.push_input(drag,true)
		return
	if value:
		touch_slots[idx] = pos
	else:
		pos = touch_slots[idx]
		touch_slots.erase(idx)
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.position = pos
	ev.pressed = value
	root.push_input(ev,true)

func submit(s: float,g: float,b: float,h: float) -> void:
	command = Vector4(s,g,b,h)
	accepted = adapter.submit_drive_command(driver,s,g,b,h)

func send_input(source: String, raw: Vector4) -> void:
	accepted = false
	if source == "legacy":
		# Reference from maneuvers.gd: legacy helper uses blend=0.
		# Intentionally not identified as a physical-keyboard replay.
		driver.steer = driver._digital_steer(raw.x,DT)
		submit(driver.steer,raw.y,raw.z,raw.w)
	elif source == "manual_ref":
		# Reference from p0_drift.gd: driver-observed feedback; bypass UI mapping.
		submit(raw.x,raw.y,raw.z,raw.w)
	else:
		match source:
			"keyboard":
				emit_key(KEY_A,raw.x < 0.0)
				emit_key(KEY_D,raw.x > 0.0)
				emit_key(KEY_W,raw.y > 0.5)
				emit_key(KEY_S,raw.z > 0.5)
				emit_key(KEY_SPACE,raw.w > 0.5)
			"gamepad":
				axis(JOY_AXIS_LEFT_X,raw.x)
				axis(JOY_AXIS_TRIGGER_RIGHT,raw.y)
				axis(JOY_AXIS_TRIGGER_LEFT,raw.z)
				joy_hand(raw.w > 0.5)
			"touch","slider":
				if source == "touch":
					finger(0,driver.regions[0 if raw.x < 0.0 else 1].get_center(),raw.x != 0.0)
				else:
					var slider: Rect2 = driver.slider
					var p: Vector2 = slider.get_center()+Vector2.RIGHT*slider.size.x*driver.SLIDER_SPAN*raw.x
					# Keep the finger engaged at exact neutral; release tested separately.
					finger(0,p,true)
				finger(1,driver.regions[2].get_center(),raw.y > 0.5)
				finger(2,driver.regions[3].get_center(),raw.z > 0.5)
				finger(3,driver.regions[4].get_center(),raw.w > 0.5)
		Input.flush_buffered_events()
		driver._physics_process(DT)
	check(accepted,"DriverAdapter failed to accept input")
	# Catch an input-injection fixture error instead of mistaking it for handling.
	if source in ["keyboard","touch","slider"]:
		check(absf(command.y-float(raw.y>0.5))<0.00001 and absf(command.z-float(raw.z>0.5))<0.00001 and absf(command.w-float(raw.w>0.5))<0.00001,"digital pedals/hand route")
	elif source=="gamepad":
		check(absf(command.y-clampf((raw.y-driver.trigger_zone)/(1.0-driver.trigger_zone),0,1))<0.00001 and absf(command.w-float(raw.w>0.5))<0.00001,"synthetic controller trigger/hand route")

func clear_input() -> void:
	for k in down_keys.keys():
		emit_key(k,false)
	if driver.pad == PAD:
		axis(JOY_AXIS_LEFT_X,0.0)
		axis(JOY_AXIS_TRIGGER_RIGHT,0.0)
		axis(JOY_AXIS_TRIGGER_LEFT,0.0)
		joy_hand(false)
	for idx in touch_slots.keys():
		finger(idx,Vector2.ZERO,false)
	Input.flush_buffered_events()

func add_road() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000,2,1000)
	shape.shape = box
	body.position.y=-1
	body.collision_layer=33
	body.collision_mask=16
	body.set_meta("surface","dry")
	body.add_child(shape)
	root.add_child(body)

func write_trace(fields: Array) -> void:
	if not trace:
		return
	var row := PackedStringArray()
	for x in fields:
		row.append(str(x))
	trace.store_csv_line(row)

func begin() -> bool:
	var args := OS.get_cmdline_user_args()
	var profile := OS.get_environment("UNBOUND_P0_PROFILE").replace("\\","/").simplify_path().trim_suffix("/")
	var actual := ProjectSettings.globalize_path("user://").replace("\\","/").simplify_path().trim_suffix("/")
	if profile.is_empty() or not actual.to_lower().begins_with(profile.to_lower()+"/") or Engine.physics_ticks_per_second != HZ:
		push_error("Expected isolated user:// and 60 Hz")
		return false
	var raw := "Sport,legacy,dry,aided,1"
	for arg in args:
		if arg.begins_with("--drift-case="):
			raw=arg.substr(13)
	labels=raw.split(",")
	if labels.size()!=5 or labels[0] not in ["Sport","Hatch","Offroad"] or labels[1] not in ["legacy","manual_ref","keyboard","touch","gamepad","slider"] or labels[2] not in ["dry","wet"] or labels[3] not in ["auto","aided","all_off"] or labels[4] not in ["-1","1"]:
		push_error("Invalid drift case")
		return false
	if PAD in Input.get_connected_joypads():
		push_error("Real pad occupies synthetic test device ID")
		return false
	var dest := OS.get_environment("UNBOUND_DRIFT_TRACE").replace("\\","/")
	if not dest.is_empty():
		dest=dest.simplify_path()
		if not dest.to_lower().begins_with(profile.to_lower()+"/") or not dest.ends_with(".csv") or FileAccess.file_exists(dest):
			push_error("Trace path must be a NEW CSV INSIDE isolated test profile")
			return false
		trace=FileAccess.open(dest,FileAccess.WRITE)
		if not trace:
			push_error("trace open failed")
			return false
		var h := ["tick","target_steer","target_gas","target_brake","target_handbrake","sent_steer","sent_gas","sent_brake","sent_handbrake","x_m","z_m","v_forward_mps","v_side_mps","beta_deg","yaw_rad_s","roll_rad_s","pitch_rad_s","heading_deg","rack_rad","rack_limit_rad","counter_rad","caster_rad","gear","rpm","drive_demand","shift_time_s","front_drive","slide_split","esc","tcs"]
		for w in ["FL","FR","RL","RR"]:
			for f in ["ground","surface","slip","alpha_rad","Fx_N","Fy_N","Fz_N","limit_N","omega_rad_s","road_long_mps","road_lat_mps","angle_rad","axle_Nm","brake_Nm","reserve","abs_active"]:
				h.append(w+"_"+f)
		write_trace(h)
	print("DRIFT_CONTEXT ",JSON.stringify({"case":labels,"engine":Engine.get_version_info().string,"hz":Engine.physics_ticks_per_second,"physics":ProjectSettings.get_setting("physics/3d/physics_engine"),"controller_sha256":FileAccess.get_sha256(CORE+"VehicleController.gd"),"wheel_sha256":FileAccess.get_sha256(CORE+"Wheel.gd"),"input_sha256":FileAccess.get_sha256(CORE+"DriverInput.gd"),"args":args}))
	return true

func run() -> void:
	if not begin():
		quit(3)
		return
	var model := labels[0]
	var source := labels[1]
	var aided := labels[3] == "aided"
	var wet := labels[2] == "wet"
	var side := labels[4].to_int()
	var feedback := source in ["manual_ref","gamepad","slider"]
	add_road()
	car=load(CORE+"Sport.tscn").instantiate()
	var spec_name := "VehicleSpec" if model == "Sport" else model
	car.spec=load(CORE+spec_name+".tres")
	var adapter_script=load("res://game/interaction/VehicleAdapter.gd")
	adapter_script.configure_body(car)
	car.position=Vector3.UP*0.15
	root.add_child(car)
	car.set_drive_mode(2)
	var aids: Dictionary = {}
	if aided:
		aids={"aid_drift":2,"aid_split":2,"aid_start":2}
	elif labels[3] == "all_off":
		for a in ["abs","tcs","esc","counter","speed","drift","parking","shift","start","split"]:
			aids["aid_"+a]=1
	car.set_assists(aids)
	car.set_road_wetness(float(wet))
	var uses_p1 := OS.get_cmdline_user_args().has("--unbound-p1-tires-r2b")
	if uses_p1:
		check("_p1_curve" in car.wheels[0] and car.wheels[0]._p1_curve != null,"P1 flag requested but tire inactive")
	if not car.counter_enabled:
		check(is_zero_approx(car.correction),"counter disabled")
	adapter=adapter_script.new()
	car.add_child(adapter)
	driver=load(CORE+"DriverInput.tscn").instantiate()
	driver.force_touch=source in ["touch","slider"]
	root.add_child(driver)
	driver.bind_vehicle(car)
	driver.set_physics_process(false)
	driver.pad=PAD if source=="gamepad" else -1
	driver.set_steering_mode(1 if source=="slider" else 0)
	driver.released=true
	await process_frame
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3.UP*0.15))
	await ticks(90)
	if uses_p1:
		check("_p1_curve" in car.wheels[0] and car.wheels[0]._p1_curve != null,"P1 still active after normal reset")
	check(car.wheels.all(func(w): return w.grounded) and car.linear_velocity.length()<0.1,"rolling-start settled")
	adapter.bind(car)
	check(adapter.claim_driver(driver),"claim real vehicle owner")
	check(adapter.submit_drive_command(driver,0,0,0,0),"release parking through neutral")
	driver.command_sink=submit
	if source in ["touch","slider"]:
		check(driver.buttons.visible and driver.regions[2].size.x>1.0,"valid touch UI")
	# Reset wheel motion once, identical reference entry used by existing test.
	car.linear_velocity=Vector3.FORWARD*18.0
	car.gear=2
	for w in car.wheels:
		w.omega=18.0/w.rest.y
	await ticks(6)
	# Driver closes feedback using the previous body sample for analog runs,
	# never using a hidden target yaw controller or new assist in the car.
	var held := 0
	var longest := 0
	var consecutive := 0
	var peak := 0.0
	var rebound := 0.0
	var heading := 0.0
	var settled := 0
	var shifted := 0
	var violation := 0
	var grounds_lost := 0
	var wheel_fx_max := 0.0
	var rack_slew_max := 0.0
	var rear_body_slip_integral := 0.0
	var normalized_force_step_max := 0.0
	var previous_rack: float=car.steering
	var previous_f: Array[Vector2] = []
	var last_beta := 0.0
	var last_yaw := 0.0
	var init := -29
	var exit_tick := 240 if feedback else 210
	var end_tick := 390 if feedback else 330
	for i in range(init,end_tick):
		var local_v: Vector3=car.global_basis.inverse()*car.linear_velocity
		var angle := -rad_to_deg(atan2(local_v.x,absf(local_v.z)))*side
		var yaw: float=-car.angular_velocity.y*side
		var turn := 0.0
		var gas := 0.0
		var hand := float(i>=0 and i<12)
		if feedback:
			turn=0.75
			if i>=exit_tick:
				turn=clampf(-deg_to_rad(angle)*2.7-yaw*0.4,-1,1)
			elif i>=5:
				var err := angle-20.0
				turn=clampf(-0.49-0.041*err-0.47*(yaw-0.55),-1,1)
				if i>=12:
					gas=clampf(0.9-0.02*err,0,1)
		else:
			turn=1.0 if i<7 else (-1.0 if i<28 or (i>=210 and i<216) else 0.0)
			gas=float(i>=12 and i<exit_tick)
		send_input(source,Vector4(turn*side,gas,0,hand))
		await physics_frame
		local_v=car.global_basis.inverse()*car.linear_velocity
		last_beta=rad_to_deg(atan2(local_v.x,absf(local_v.z)))
		angle=-last_beta*side
		last_yaw=car.angular_velocity.y
		var power := command.y>0.0
		peak=maxf(peak,angle)
		rebound=maxf(rebound,-angle)
		if power:
			heading-=side*last_yaw*DT
			shifted+=int(car.shift_time>0.0)
		if power and angle>=12 and angle<=32:
			held+=1
			consecutive+=1
		else:
			consecutive=0
		longest=maxi(longest,consecutive)
		settled=settled+1 if i>=exit_tick and absf(angle)<1 and absf(last_yaw)<0.05 else 0
		var bad_assist: bool=car.traction_control or not is_zero_approx(car.stability) or not is_zero_approx(car.correction)
		if not aided:
			bad_assist=bad_assist or not is_zero_approx(car.drift_control._angle) or not is_zero_approx(car._slide_split)
		violation+=int(bad_assist)
		rack_slew_max=maxf(rack_slew_max,absf(car.steering-previous_rack)*HZ)
		previous_rack=car.steering
		var spin_local: Vector3=car.global_basis.inverse()*car.angular_velocity
		var valid: bool=car.position.is_finite() and local_v.is_finite() and spin_local.is_finite() and is_finite(car.steering)
		var row := [i,turn*side,gas,0,hand,command.x,command.y,command.z,command.w,car.position.x,car.position.z,-local_v.z,local_v.x,last_beta,last_yaw,spin_local.z,spin_local.x,rad_to_deg(heading),car.steering,car.steering_limit,car.correction,car.drift_control._angle,car.gear,car.rpm,car.engine_demand,car.shift_time,car._front_drive,car._slide_split,car.stability,int(car.traction_control)]
		var losing_wheel := false
		for k in 4:
			var w=car.wheels[k]
			valid=valid and w.force.is_finite() and is_finite(w.load_n) and is_finite(w.omega)
			losing_wheel=losing_wheel or not w.grounded
			if w.limit_n>1.0:
				wheel_fx_max=maxf(wheel_fx_max,w.force.length()/w.limit_n)
			if k>=2:
				rear_body_slip_integral+=absf(w.slip)*DT*0.5
			var normalized: Vector2=w.force/maxf(1.0,w.limit_n)
			if previous_f.size()<4:
				previous_f.append(normalized)
			else:
				normalized_force_step_max=maxf(normalized_force_step_max,(normalized-previous_f[k]).length())
				previous_f[k]=normalized
			row.append_array([int(w.grounded),w.surface,w.slip,w.slip_angle,w.force.x,w.force.y,w.load_n,w.limit_n,w.omega,w.longitudinal,w.lateral,w.angle,w.axle_torque_nm,w.brake_request_nm,w._available_grip,int(w.abs_active)])
		grounds_lost+=int(losing_wheel)
		check(valid,"non-finite sample "+str(i))
		write_trace(row)
	var speed: float=car.linear_velocity.length()
	var metrics := {"case":labels,"samples":end_tick-init,"feedback_driver":feedback,"total_in_band_ticks":held,"longest_in_band_ticks":longest,"peak_beta_deg":peak,"opposite_beta_deg":rebound,"heading_deg":rad_to_deg(heading),"stable_tail_ticks":settled,"exit_speed_mps":speed,"end_beta_deg":last_beta,"end_yaw_rad_s":last_yaw,"shifted_power_ticks":shifted,"unexpected_assist_ticks":violation,"lost_contact_ticks":grounds_lost,"max_tire_force_over_limit":wheel_fx_max,"max_normalized_force_step":normalized_force_step_max,"max_rack_slew_rad_s":rack_slew_max,"rear_abs_slip_integral_s":rear_body_slip_integral}
	# Formal, unchanged legacy dry guard. Actual external-input variants are
	# diagnostic until each has its own pinned A baseline. No release inferred.
	if labels[2]=="dry" and source=="legacy" and aided:
		check(held>(2.4 if model=="Sport" else (0.55 if model=="Offroad" else 0.3))*HZ and peak<40,"legacy sustained/controlled slide")
		if model=="Sport": check(heading>0.65 and shifted==0,"legacy heading / gear")
		check(rebound<6 and absf(last_beta)<1 and absf(last_yaw)<0.05 and speed>15 and violation==0,"legacy exit/no hidden assistance")
	if labels[2]=="dry" and model=="Sport" and source=="manual_ref" and labels[3]=="auto":
		check(longest>2.4*HZ and peak<40 and heading>0.65,"manual sustained")
		check(settled>=HZ and rebound<6 and speed>15 and violation==0,"manual exit/no hidden assistance")
	metrics.failures=failures
	print("DRIFT_RESULT ",JSON.stringify(metrics))
	clear_input()
	driver.command_sink=Callable()
	driver.bind_vehicle(null)
	driver.free()
	car.free()
	if trace: trace.close()
	quit(1 if failures>0 else 0)
