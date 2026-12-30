extends SceneTree

const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
const OUT := "res://../build/p0-profiles/"
const MODES := ["Comfort","Sport","Drift","Normal"]
const MODELS := {"Sport":"VehicleSpec","Hatch":"Hatch","Offroad":"Offroad"}
const AIDS := ["abs","tcs","esc","counter","speed","drift","parking","shift","start","split"]
const HZ := 60
var car: Controller
var summary: FileAccess
var log_file: FileAccess
var key := []
var failures := 0
var reference := []
var disabled := {}
var events := []
var tick := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			push_error(str(key) + " " + label)

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	summary = FileAccess.open(OUT+"summary.csv",FileAccess.WRITE)
	log_file = FileAccess.open(OUT+"ticks.csv",FileAccess.WRITE)
	if not summary or not log_file or Engine.physics_ticks_per_second != HZ:
		quit(1)
		return
	var prefix := "model,surface,mode,"
	summary.store_line(prefix + ",".join(AIDS) + ",demand_100ms,t90_s,drive_100ms_nm,drive_1s_mean_nm,up_threshold_rpm,up12_rpm,up12_s,auto_tcs_s,braking_abs_s,auto_kmh_12s,turn_tcs_s,turn_esc_s,turn_counter_s,turn_peak_beta_deg,manual_peak_rpm,manual_ok,coast_max_position_m,coast_max_velocity_ms,coast_max_rotation_rad,coast_max_omega_rad_s,coast_max_force_n,coast_max_torque_nm,checks_failed")
	log_file.store_line(prefix+"scenario,tick,throttle,brake,steer,rack_rad,demand,rpm,gear,kmh,beta_deg,tcs,esc,abs,correction,drive_nm,brake_nm,x,y,z,yaw_rad_s,shift_from_rpm")
	var stage := preload("res://lab/DrivingStage.tscn").instantiate()
	stage.get_node("Floor").collision_layer = 33
	stage.get_node("Floor").collision_mask = 16
	root.add_child(stage)
	for aid in AIDS:
		disabled["aid_"+aid] = 1
	for model in MODELS:
		for surface in ["dry","wet"]:
			reference.clear()
			for mode in 4:
				key = [model,surface,MODES[mode]]
				var prior := failures
				await spawn()
				var row := key + check_aids(mode)
				row.append_array(await automatic())
				car.free()
				await spawn()
				row.append_array(await turn())
				car.free()
				await spawn()
				row.append_array(await manual_box())
				car.free()
				await spawn(true)
				row.append_array(await coast(mode))
				car.free()
				row.append(failures-prior)
				summary.store_csv_line(PackedStringArray(row))
				print(key," failures ",failures-prior)
	summary.flush()
	log_file.flush()
	check(summary.get_error()==OK and log_file.get_error()==OK,"CSV write")
	summary.close()
	log_file.close()
	print("P0 profiles failures ",failures)
	quit(1 if failures else 0)

func spawn(no_aids := false) -> void:
	car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.spec = load("res://vehicles/unbound/core/%s.tres" % MODELS[key[0]])
	car.position.y = 0.15
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.set_drive_mode(MODES.find(key[2]))
	car.set_assists(disabled if no_aids else {})
	root.add_child(car)
	car.set_road_wetness(float(key[1]=="wet"))
	for i in 90:
		await physics_frame
	check(car.linear_velocity.length()<0.05 and car.wheels.all(func(w): return w.grounded),"settle")
	events.clear()
	car.gear_changed.connect(on_shift)

func on_shift(gear: int) -> void:
	# The signal fires before the rpm update for the new ratio.
	events.append([gear,car.rpm,tick])

func flags() -> Array:
	return [car.abs_enabled,car.tcs_enabled,car.stability_enabled,car.counter_enabled,
		car.speed_enabled,car.drift_enabled,car.parking_enabled,car.shift_enabled,
		car.start_enabled,car.split_enabled]

func check_aids(mode: int) -> Array:
	var defaults := Controller.assist_defaults(mode)
	var original := flags()
	var row := []
	check(defaults.size()==AIDS.size(),"aid count")
	for i in AIDS.size():
		var aid: String = AIDS[i]
		check(typeof(defaults.get(aid))==TYPE_BOOL and defaults[aid]==original[i],aid)
		row.append(int(original[i]))
		var expected := original.duplicate()
		expected[i] = not original[i]
		car.set_assists({"aid_"+aid:2 if expected[i] else 1})
		check(flags()==expected,"override "+aid)
	car.set_assists({})
	check(flags()==original,"restore")
	check(car.abs_enabled and (mode!=0 or not original.has(false)),"Comfort/ABS")
	if mode==2:
		check(not (car.tcs_enabled or car.stability_enabled or car.start_enabled or car.counter_enabled),"Drift")
		check(car.drift_enabled, "Drift alignment default")
	else:
		check(car.tcs_enabled and car.stability_enabled,"TCS/ESC")
	return row

func speed() -> float:
	return car.linear_velocity.slide(Vector3.UP).length()*3.6

func record(scenario: String) -> Array:
	var drive := 0.0
	var brake := 0.0
	var abs_used := false
	for w in car.wheels:
		drive += w.axle_torque_nm
		brake += w.brake_request_nm
		abs_used = abs_used or w.abs_active
	var v := car.global_basis.inverse()*car.linear_velocity
	var beta := rad_to_deg(atan2(v.x,maxf(0.1,absf(v.z))))
	var rpm_before: float = events.back()[1] if events and events.back()[2]==tick else 0.0
	log_file.store_csv_line(PackedStringArray(key+[scenario,tick,car.throttle,car.brake,car.steer,
		car.steering,car.engine_demand,car.rpm,car.gear,speed(),beta,int(car.traction_control),
		car.stability,int(abs_used),car.correction,drive,brake,car.position.x,car.position.y,
		car.position.z,car.angular_velocity.y,rpm_before]))
	return [drive,abs_used,beta]

func automatic() -> Array:
	var demand := 0.0
	var t90 := -1.0
	var torque := 0.0
	var total := 0.0
	var tcs := 0
	var abs_ticks := 0
	var terminal := 0.0
	for i in range(1,901):
		tick = i
		car.set_command(0,float(i<=720),float(i>720),0,false)
		await physics_frame
		var sample := record("auto")
		if i==6:
			demand = car.engine_demand
			torque = sample[0]
		if i<=60:
			total += sample[0]
		if t90<0 and car.engine_demand>=0.9:
			t90 = i/60.0
		if i<=720:
			tcs += int(car.traction_control)
		else:
			abs_ticks += int(sample[1])
		if i==721:
			terminal = speed()
	var up := -1.0
	var when := -1.0
	for event in events:
		if event[0]==2 and event[2]<=720:
			up = event[1]
			when = (event[2]-1)/60.0
			break
	check(t90>0 and demand>0 and total>0,"throttle")
	return [demand,t90,torque,total/60,car.spec.redline-float(car.mode_profile.up_margin),
		up,when,tcs/60.0,abs_ticks/60.0,terminal]

func rolling(velocity: float) -> void:
	car.linear_velocity = Vector3.FORWARD*velocity
	for w in car.wheels:
		w.omega = velocity/w.rest.y

func turn() -> Array:
	car.gear = 2
	rolling(18)
	var tcs := 0
	var esc := 0
	var counter := 0
	var beta := 0.0
	for i in range(1,181):
		tick = i
		car.set_command(0.65 if i<=90 else (-0.65 if i<=150 else 0.0),0.8,0,0)
		await physics_frame
		var sample := record("turn")
		tcs += int(car.traction_control)
		esc += int(car.stability!=0)
		counter += int(absf(car.correction)>0.00001)
		beta = maxf(beta,absf(sample[2]))
	check(car.tcs_enabled or tcs==0,"unexpected TCS")
	check(car.stability_enabled or esc==0,"unexpected ESC")
	check(car.counter_enabled or counter==0,"unexpected counter")
	return [tcs/60.0,esc/60.0,counter/60.0,beta]

func manual_box() -> Array:
	car.set_manual(true)
	rolling(20)
	var ok := true
	var peak := 0.0
	for i in range(1,361):
		tick = i
		if i==121:
			ok = car.shift_manual(1) and ok
		car.set_command(0,float(i<=120),float(i>120),0,false)
		await physics_frame
		record("manual")
		if i<=120:
			peak = maxf(peak,car.rpm)
		ok = ok and car.manual and car.gear==(1 if i<=120 else 2)
	ok = ok and events.size()==1 and speed()<5
	check(ok,"manual shift or braking")
	return [peak,int(ok)]

func coast(mode: int) -> Array:
	car.set_manual(true)
	car.gear = 3
	rolling(22)
	var maxima := [0.0,0.0,0.0,0.0,0.0,0.0]
	var clean := not flags().has(true)
	for i in range(1,181):
		tick = i
		car.set_command(0,0,0,0,false)
		if i==31:
			car.apply_impulse(Vector3.RIGHT*car.mass*2.0,Vector3(0,0.7,-1.0))
		await physics_frame
		record("coast")
		clean = clean and car.gear==3 and car.steering==0 and car.engine_demand==0
		var sample := [car.position,car.linear_velocity,car.global_basis,car.angular_velocity]
		for w in car.wheels:
			clean = clean and w.brake_request_nm==0
			sample.append_array([w.force,w.axle_torque_nm])
		if mode==0:
			reference.append(sample)
			continue
		var ref: Array = reference[i-1]
		for j in [0,1,3]:
			maxima[j] = maxf(maxima[j],sample[j].distance_to(ref[j]))
		var relative: Basis = ref[2].inverse()*sample[2]
		maxima[2] = maxf(maxima[2],relative.get_rotation_quaternion().get_angle())
		for j in range(4,12,2):
			maxima[4] = maxf(maxima[4],sample[j].distance_to(ref[j]))
			maxima[5] = maxf(maxima[5],absf(sample[j+1]-ref[j+1]))
	check(clean,"coast commands")
	check(maxima.max()<0.0001,"coast mismatch "+str(maxima))
	return maxima
