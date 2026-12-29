extends SceneTree

const OUT := "res://../build/p0-rpm/"
const LAB := preload("res://lab/DrivingLab.tscn")
var lab
var car
var summary: FileAccess
var trace: FileAccess
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if Engine.physics_ticks_per_second != 60:
		quit(1)
		return
	var folder := ProjectSettings.globalize_path(OUT).simplify_path()
	DirAccess.make_dir_recursive_absolute(folder)
	summary = FileAccess.open(folder + "/summary.csv", FileAccess.WRITE)
	summary.store_line("car,mode,wetness,input,pose,box,lift_tick,loss_tick,return_tick,redline,gear_loss,rpm_loss,rpm_lift,rpm_peak_after_lift,rpm_end,audio_end,shaft_loss,shaft_end,shaft_delta_last60,gear_end,rpm_return,valid")
	for model in ["Sport", "Hatch", "Offroad"]:
		lab = LAB.instantiate()
		lab.hatch = model == "Hatch"
		lab.offroad = model == "Offroad"
		root.add_child(lab)
		current_scene = lab
		car = lab.car
		car.can_sleep = false
		lab.set_process(false)
		lab.set_physics_process(false)
		lab.driver.set_enabled(true)
		trace = FileAccess.open(folder + "/" + model + ".csv", FileAccess.WRITE)
		var header := "car,mode,wetness,input,pose,box,lift_tick,tick,gas,throttle,drive,brake,engine_demand,gear,shift_s,coast_engagement,shaft_rad_s,front_share,rpm,audio_rpm,redline_pitch,redline_db,tcs_on,tcs_active,speed_ms,up_y,y"
		for corner in ["FL","FR","RL","RR"]:
			for field in ["ground","surface","load_n","limit_n","compression","slip","slip_angle","omega","axle_nm","brake_request_nm","net_resist_nm"]:
				header += "," + corner + "_" + field
		trace.store_line(header)
		for config in [[0,0.0,false],[0,0.85,true],[3,0.0,false]]:
			for pose in ["side","roof"]:
				for box in ["auto","M1","N"]:
					for lift in [-24,1,45]:
						await sample(config[0],config[1],config[2],pose,box,lift)
		trace.close()
		print(model, " done, failures ", failures)
		lab.vehicle_audio.bind_vehicle(null)
		lab.queue_free()
		# Allow the audio server to release playback resources at fixed FPS.
		for i in 40:
			OS.delay_msec(9)
			await process_frame
	summary.close()
	quit(1 if failures else 0)

func pedal(analog: bool, gas: float) -> void:
	if analog:
		var axis := InputEventJoypadMotion.new()
		axis.device = 7
		axis.axis = JOY_AXIS_TRIGGER_RIGHT
		axis.axis_value = gas
		Input.parse_input_event(axis)
	else:
		var key := InputEventKey.new()
		key.keycode = KEY_UP
		key.pressed = gas > 0
		Input.parse_input_event(key)
	Input.flush_buffered_events()

func sample(mode: int, wet: float, analog: bool, pose: String, box: String, lift: int) -> void:
	car.lock_rotation = false
	car.reset_vehicle(lab.SPAWN)
	car.set_manual(box != "auto")
	car.set_drive_mode(mode)
	car.set_assists({})
	car.set_road_wetness(wet)
	lab.driver.pad = 7 if analog else -1
	pedal(analog,0)
	for i in 70:
		await physics_frame
	var key := [car.name,mode,wet,"axis" if analog else "up",pose,box,lift]
	var valid := true
	var loss := -999
	var back := -1
	var at_loss := [0,0.0,0.0]
	var rpm_lift := 0.0
	var peak := 0.0
	var tail := 0.0
	var tail_wheels: Array[float] = []
	var issues := {}
	const EPS := 0.0001 # rad/s
	var finish := []
	var audio = lab.vehicle_audio
	var voice = audio._voices[audio.Voice.REDLINE]
	var old := [0.0,0.0,0.0,0.0]
	for t in range(-195 if box == "auto" else -80,270):
		var previous_gear: int = car.gear
		var previous_shaft := absf(car._shaft_speed())
		var gas := (0.72 if analog else 1.0) if t < lift else 0.0
		if t == (-195 if box == "auto" else -80) or t == lift:
			pedal(analog,gas)
		if t == 0:
			car.lock_rotation = true
			car.angular_velocity = Vector3.ZERO
			car.global_transform = Transform3D(Basis(Vector3.BACK,PI if pose == "roof" else PI/2),Vector3(0,3,car.position.z))
		if t == 60 and box == "N":
			valid = car.shift_manual(-1) and valid
		if t == 180:
			car.lock_rotation = false
			car.global_transform = Transform3D(Basis.IDENTITY, Vector3(0,0.25,car.position.z))
			car.angular_velocity = Vector3.ZERO
		for i in 4:
			old[i] = car.wheels[i].omega
		await physics_frame
		var shaft: float = car._shaft_speed()
		var row := key + [t,gas,car.throttle,car.drive,car.brake,car.engine_demand,car.gear,car.shift_time,car._coast_engagement,shaft,car._front_drive,car.rpm,audio._rpm,voice.pitch_scale,voice.volume_db,car.tcs_enabled,car.traction_control,car.linear_velocity.length(),car.global_basis.y.y,car.position.y]
		var contacts := 0
		for i in 4:
			var w = car.wheels[i]
			contacts += int(w.grounded)
			var resist: float = w.axle_torque_nm - (w.omega-old[i])*60*car.spec.wheel_inertia
			row.append_array([int(w.grounded),w.surface,w.load_n,w.limit_n,w.compression,w.slip,w.slip_angle,w.omega,w.axle_torque_nm,w.brake_request_nm,resist])
		trace.store_csv_line(PackedStringArray(row))
		if t == -1:
			valid = valid and contacts == 4 and car.rpm > 1000
		if t >= 0 and t < 180:
			if contacts == 0 and loss == -999:
				loss = t
				at_loss = [car.gear,car.rpm,shaft]
			valid = valid and (loss == -999 or contacts == 0)
			if contacts == 0:
				if t > lift and (car.rpm > rpm_lift + 1.0 or car.rpm >= car.spec.redline):
					issues.get_or_add("rpm rose after lift or reached limiter", t)
				if box == "auto" and car.gear < previous_gear:
					issues.get_or_add("automatic downshift", t)
				if t >= lift:
					if car.engine_demand > 0.00001:
						issues.get_or_add("residual demand", t)
					if absf(shaft) > previous_shaft + EPS:
						issues.get_or_add("shaft accelerated", t)
		if t == lift:
			rpm_lift = car.rpm
		if t >= maxi(lift,0) and t < 180:
			peak = maxf(peak,car.rpm)
		if t == 119:
			tail = shaft
			for wheel in car.wheels:
				tail_wheels.append(absf(wheel.omega))
		if t == 179:
			# A stopped wheel is also a valid end state.
			for i in 4:
				if absf(car.wheels[i].omega) > EPS and absf(car.wheels[i].omega) >= tail_wheels[i] - EPS:
					issues["no decay wheel %d" % i] = t
			if absf(shaft) > EPS and absf(shaft) >= absf(tail) - EPS:
				issues["no shaft decay"] = t
			if box == "N" and absf(car.rpm - 900.0) > 1.0:
				issues["neutral idle"] = t
			finish = [car.rpm,audio._rpm,at_loss[2],shaft,shaft-tail,car.gear]
			valid = valid and absf(car.global_basis.y.y - (-1.0 if pose == "roof" else 0.0)) < 0.01
		if t >= 180 and contacts == 4 and back < 0:
			back = t
		valid = valid and absf(car.throttle-gas) < 0.08
	valid = valid and loss >= 0 and loss < 2 and back >= 180 and (box != "N" or car.gear == 0)
	summary.store_csv_line(PackedStringArray(key + [loss,back,car.spec.redline,at_loss[0],at_loss[1],rpm_lift,peak] + finish + [car.rpm,valid]))
	summary.flush()
	if not valid or not issues.is_empty():
		failures += 1
		print("Failed ",key, " valid ",valid," loss ",loss," back ",back," first failing ticks ",issues)
