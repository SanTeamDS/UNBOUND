extends SceneTree

const Lab = preload("res://lab/DrivingLab.tscn")
const Controller = preload("res://vehicles/unbound/core/VehicleController.gd")
const Driver = preload("res://vehicles/unbound/core/DriverInput.gd")
const Effects = preload("res://vehicles/unbound/view/effects/TireEffects.gd")
const DT := 1.0 / 60
var lab
var car: Controller
var driver: Driver
var fx: Effects
var summary: FileAccess
var log_file: FileAccess
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if Engine.physics_ticks_per_second != 60:
		quit(1)
		return
	var smoke_only := "--smoke60" in OS.get_cmdline_user_args()
	var folder := ProjectSettings.globalize_path("res://../build/p0-turn/").simplify_path().path_join("smoke60" if smoke_only else "current")
	DirAccess.make_dir_recursive_absolute(folder)
	summary = FileAccess.open(folder + "/summary.csv", FileAccess.WRITE)
	summary.store_line("model,water,target_kmh,test,input,side,pedal,entry_kmh,end_kmh,entry_gear,end_gear,downshifts,min_net_Nm,peak_front_deg,peak_rear_deg,peak_beta_deg,peak_yaw_dps,peak_ay_mps2,late_kmh,late_yaw_dps,late_ay_mps2,radius_m,yaw_ms,center_ms,tail_yaw_dps,peak_camera_deg,esc_ticks,tcs_ticks,front_puffs,rear_puffs,slip_kJ,slide_ticks")
	print(Engine.get_version_info().string, " ", OS.get_name(), " ", OS.get_processor_name())
	for model in ["Sport", "Hatch", "Offroad"]:
		lab = Lab.instantiate()
		lab.hatch = model == "Hatch"
		lab.offroad = model == "Offroad"
		root.add_child(lab)
		car = lab.car
		driver = lab.driver
		# Keep Lab camera and Jolt active. Sample input and effects explicitly
		# once per tick, without dashboard, weather or audio updates.
		for node in lab.find_children("*", "", true, false):
			if node != car:
				node.set_process(false)
				node.set_physics_process(false)
		driver.pad = -1
		fx = lab.tire_effects
		fx.set_quality(2)
		fx.set_physics_process(false)
		print(model, " mass ",car.mass," mode ", car.drive_mode, " assists ", car.assist_choices)
		if car.drive_mode != 0 or lab.vehicle_id != ["Sport","Hatch","Offroad"].find(model):
			quit(1)
			return
		log_file = FileAccess.open(folder + "/" + model + ".csv", FileAccess.WRITE)
		var header := "run,tick,raw,filtered,gas,kmh,x,z,gear,rpm,shift_s,coast,front_share,limit_deg,rack_deg,counter_deg,beta_deg,yaw_dps,ay_mps2,ax_mps2,esc,tcs,camera_deg"
		for name in ["FL","FR","RL","RR"]:
			for field in "ground surface compression omega angle_deg load_N limit_N Fx_N Fy_N alpha_deg slip lateral_mps torque_Nm brake_Nm abs power_W puff density".split(" "):
				header += "," + name + "_" + field
		log_file.store_line(header)
		for water in [0.0, 0.85]:
			for speed in [20,40,60,90,120]:
				if smoke_only and speed != 60:
					continue
				if water > 0 and speed != 60:
					continue
				for side in [-1,1]:
					for test in ["step","ramp","arc","lane"]:
						var inputs := ["key","stick"] if test in ["step","lane"] else ["stick"]
						for source in inputs:
							await trial(model, water, speed, test, source, side, "lift")
							if speed == 60 and test in ["step","ramp"]:
								for pedal in ["gas","neutral"]:
									await trial(model, water, speed, test, source, side, pedal)
				print(model, " water ",water," speed ",speed," failures ",failures)
				summary.flush()
				log_file.flush()
		log_file.close()
		lab.free()
		await physics_frame
	summary.close()
	print("P0 turn failures ", failures)
	quit(int(failures > 0))

func kmh() -> float:
	return Vector2(car.linear_velocity.x,car.linear_velocity.z).length() * 3.6

func command(raw: float, key: bool, gas: bool) -> void:
	driver.held_mask = 4 if gas else 0
	driver.steering_finger = -1 if key else 0
	if key:
		driver.held_mask |= 1 if raw < 0 else (2 if raw > 0 else 0)
	else:
		driver.analog = driver._axis_value(raw, driver.deadzone)
	driver._physics_process(DT)

func trial(model: String, water: float, target: int, test: String, source: String, side: int, pedal: String) -> void:
	var labels := [model,water,target,test,source,side,pedal]
	var id := "_".join(labels.map(func(v): return str(v)))
	car.set_manual(false)
	car.reset_vehicle(lab.SPAWN)
	car.set_road_wetness(water)
	driver.steer = 0
	driver.released = true
	lab._reset_camera()
	for i in 90:
		await physics_frame
	command(0,true,true)
	for i in 1800:
		await physics_frame
		if kmh() >= target:
			break
	if absf(kmh()-target) > 1 or car.wheels.size() != 4:
		push_error("Entry failed " + id)
		failures += 1
		return
	var entry := kmh()
	var gear := car.gear
	if pedal == "neutral":
		car.set_manual(true)
		car._shift(0) # isolate driveline without passing through lower gears
	fx.clear_tracks()
	var prev := car.gear
	var shifts := 0
	var min_torque := INF
	var peak := [0.,0.,0.,0.,0.]
	var late := Vector3.ZERO
	var delay := -1
	var center := -1
	var tail := 0.0
	var camera := 0.0
	var esc := 0
	var tcs := 0
	var puffs := [0,0]
	var energy := 0.0
	var sliding := 0
	var end_speed := 0.0
	var end_gear := 0
	var previous_v := Vector2.ZERO
	var course_angle := 0.0
	var invalid := false
	for tick in 300:
		var raw := 0.0
		if tick < 180:
			match test:
				"step": raw = side
				"ramp": raw = side * minf(1, (tick+1)*DT)
				"arc": raw = side * 0.55
				"lane": raw = side if tick < 45 or tick >= 135 else -side
		command(raw,source == "key",pedal == "gas")
		await physics_frame
		fx._physics_process(DT)
		var v := car.global_basis.inverse() * car.linear_velocity
		var beta := rad_to_deg(atan2(v.x,maxf(0.1,absf(v.z))))
		var yaw := rad_to_deg(car.angular_velocity.y)
		var ay := car.acceleration.x
		var rack := rad_to_deg(car.steering)
		var cam := rad_to_deg(Vector3(car.basis.z.x,0,car.basis.z.z).signed_angle_to(
			Vector3(lab.camera.global_basis.z.x,0,lab.camera.global_basis.z.z),Vector3.UP))
		var row := [id,tick,raw,car.steer,car.throttle,kmh(),car.position.x,car.position.z,car.gear,car.rpm,
			car.shift_time,car._coast_engagement,car._front_drive,rad_to_deg(car.steering_limit),rack,
			rad_to_deg(car.correction),beta,yaw,ay,-car.acceleration.z,car.stability,int(car.traction_control),cam]
		var torque := 0.0
		var alpha := Vector2.ZERO
		var slide := false
		for i in 4:
			var w := car.wheels[i]
			var density: float = fx._contacts[i].smoke_emitted
			var puff := density > 0.0
			if w.grounded and w.surface != ("wet" if water > 0 else "dry"):
				invalid = true
			var power := maxf(0,w.force.x*(w.omega*w.rest.y-w.longitudinal)-w.force.y*w.lateral)
			row.append_array([int(w.grounded),w.surface,w.compression,w.omega,rad_to_deg(w.angle),w.load_n,w.limit_n,
				w.force.x,w.force.y,rad_to_deg(w.slip_angle),w.slip,w.lateral,w.axle_torque_nm,w.brake_request_nm,
				int(w.abs_active),power,int(puff),density])
			torque += w.axle_torque_nm
			alpha[i >> 1] += rad_to_deg(w.slip_angle)*0.5
			slide = slide or (w.grounded and absf(w.slip_angle)>0.105 and absf(w.lateral)>0.95)
			if tick < 180:
				energy += power * DT
				puffs[i >> 1] += int(puff)
		log_file.store_csv_line(PackedStringArray(row))
		if not v.is_finite() or not is_equal_approx(car.throttle, float(pedal == "gas")):
			invalid = true
		if tick < 180:
			if delay < 0 and absf(yaw) >= 1:
				delay = tick+1
			if tick >= 120:
				late += Vector3(kmh(),yaw,ay)/60
				course_angle += previous_v.angle_to(Vector2(car.linear_velocity.x,car.linear_velocity.z))
			previous_v = Vector2(car.linear_velocity.x,car.linear_velocity.z)
			var values := [alpha.x,alpha.y,beta,yaw,ay]
			for i in values.size():
				peak[i] = maxf(peak[i],absf(values[i]))
			esc += int(absf(car.stability)>0.01)
			tcs += int(car.traction_control)
			sliding += int(slide)
			shifts += int(car.gear < prev)
			prev = car.gear
			min_torque = minf(min_torque,torque)
			camera = maxf(camera,absf(cam))
			end_speed = kmh()
			end_gear = car.gear
		else:
			if center < 0 and absf(rack)<0.5:
				center = tick-179
			if tick >= 240:
				tail = maxf(tail,absf(yaw))
	if invalid or delay < 0 or ((water > 0 or target == 60) and (puffs[0]+puffs[1]) > 0):
		push_error("Invalid run " + id)
		failures += 1
	var radius := late.x/3.6/absf(course_angle) if absf(course_angle)>0.001 and test!="lane" else -1.
	var result := labels + [entry,end_speed,gear,end_gear,shifts,min_torque] + peak + [
		late.x,late.y,late.z,radius,delay*1000*DT if delay>0 else -1,center*1000*DT if center>0 else -1,
		tail,camera,esc,tcs,puffs[0],puffs[1],energy/1000,sliding]
	summary.store_csv_line(PackedStringArray(result.map(func(x): return "%.4f" % x if x is float else str(x))))
