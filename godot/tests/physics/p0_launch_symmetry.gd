extends SceneTree

const Launch := preload("res://tests/physics/p0_launch.gd")
const Probe := Launch.Probe
const OUT := "res://../build/p0-symmetry/"
const Effects := preload("res://vehicles/unbound/view/effects/TireEffects.gd")
const HZ := 60
const STEPS := 180
var summary: FileAccess
var trace: FileAccess
var failed := false
var left_path: Array[Vector3] = []

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	summary = FileAccess.open(OUT+"summary.csv",FileAccess.WRITE)
	trace = FileAccess.open(OUT+"ticks.csv",FileAccess.WRITE)
	if not summary or not trace or Engine.physics_ticks_per_second != HZ:
		quit(1)
		return
	var prefix := "model,surface,tcs_enabled,steer,"
	summary.store_line(prefix+"first_motion_s,first_motion_kmh,t1_s,t20_s,path3_m,end_kmh,peak_beta_deg,tcs_s,cut_s,esc_s,zero_drive_s,no_thrust_s,longest_no_thrust_s,nonaccelerating_s,mean_drive_nm,mean_fx_n,min_fx_n,mirror_max_m")
	trace.store_line(prefix+"tick,command,rack_rad,kmh_before,kmh_after,x_m,z_m,beta_deg,tcs,cut,esc,drive_nm,brake_nm,fx_n,no_thrust,rl_alpha_deg,rr_alpha_deg,rl_slip,rr_slip,rl_load_n,rr_load_n,fl_brake,fr_brake,rl_brake,rr_brake,fl_smoke,fr_smoke,rl_smoke,rr_smoke,raw_nm,start_nm,esc_nm,tcs_nm")
	var stage := preload("res://lab/DrivingStage.tscn").instantiate()
	stage.get_node("Floor").collision_layer = 33
	stage.get_node("Floor").collision_mask = 16
	root.add_child(stage)
	for model in Launch.MODELS:
		for surface in ["dry","wet"]:
			for tcs in [true,false]:
				for lock in [0.5,1.0]:
					left_path.clear()
					await launch(model,surface,tcs,-lock)
					await launch(model,surface,tcs,lock)
			print(model," ",surface)
	summary.flush()
	trace.flush()
	failed = failed or summary.get_error()!=OK or trace.get_error()!=OK
	summary.close()
	trace.close()
	print("Symmetry capture failed: ",failed)
	quit(1 if failed else 0)

func launch(model: String, surface: String, tcs: bool, turn: float) -> void:
	var key := [model,surface,int(tcs),turn]
	var body := preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	body.set_script(Probe)
	var car := body as Probe
	car.spec = load("res://vehicles/unbound/core/%s.tres" % Launch.MODELS[model])
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.position.y = 0.15
	car.set_drive_mode(0)
	car.set_assists({} if tcs else {"aid_tcs":1})
	root.add_child(car)
	car.set_road_wetness(float(surface=="wet"))
	var driver := Launch.Driver.new()
	driver.vehicle = car
	var effects := Effects.new()
	root.add_child(effects)
	effects.set_quality(Effects.FULL)
	effects.bind_vehicle(car)
	for i in 90:
		await physics_frame
	if car.tcs_enabled!=tcs or car.linear_velocity.length()>0.01 or car.wheels.any(func(w): return not w.grounded):
		failed = true
		push_error("Initial state "+str(key))
	var origin := Vector3.ZERO
	var previous := Vector3.ZERO
	var path := 0.0
	var motion := -1.0
	var first_speed := -1.0
	var t1 := -1.0
	var t20 := -1.0
	var peak := 0.0
	var speed := 0.0
	var tcs_ticks := 0
	var cut := 0
	var esc := 0
	var zero := 0
	var loss := 0
	var streak := 0
	var longest := 0
	var decel := 0
	var total_drive := 0.0
	var total_fx := 0.0
	var minimum := INF
	var mirror := 0.0
	var pending := []
	for i in range(STEPS+1):
		var margin := 1.0-absf(turn)
		var command := turn*(1.0-0.35*driver._speed_blend()*margin*margin)
		car.set_command(command,1,0,0)
		await physics_frame
		if car.ticks!=i+1 or not car.position.is_finite():
			failed = true
			push_error("Tick mismatch "+str(key))
			break
		# Jolt returns the body state before the current force step.
		# Pair each stored force sample with its result one step later.
		var before := speed
		speed = car.linear_velocity.slide(Vector3.UP).length()*3.6
		if i==0:
			origin = car.position
		else:
			var pos := (car.position-origin).slide(Vector3.UP)
			path += previous.distance_to(pos)
			previous = pos
			if turn<0:
				left_path.append(pos)
			elif left_path.size()>=i:
				mirror = maxf(mirror,pos.distance_to(left_path[i-1]*Vector3(-1,1,1)))
			var beta := rad_to_deg(float(car.get_telemetry().slip_angle))
			if speed>=3.6:
				peak = maxf(peak,absf(beta))
			if speed>=0.1 and motion<0:
				motion = i/60.0
				first_speed = speed
			if speed>=1 and t1<0:
				t1 = i/60.0
			if speed>=20 and t20<0:
				t20 = i/60.0
			decel += int(speed<=before)
			trace.store_csv_line(PackedStringArray(key+[i,pending[0],pending[1],before,speed,pos.x,pos.z,beta]+pending.slice(2)))
		if i==STEPS:
			break
		var drive := 0.0
		var brake := 0.0
		var fx := 0.0
		for wheel in car.wheels:
			drive += wheel.axle_torque_nm
			brake += wheel.brake_request_nm
			fx += wheel.force.x
		tcs_ticks += int(car.traction_control)
		cut += int(car.limited)
		esc += int(car.stability!=0)
		zero += int(drive<1.0)
		loss += int(fx<=0.0)
		streak = streak+1 if fx<=0.0 else 0
		longest = maxi(longest,streak)
		minimum = minf(minimum,fx)
		total_drive += drive
		total_fx += fx
		pending = [command,car.steering,int(car.traction_control),int(car.limited),car.stability,drive,brake,fx,int(fx<=0.0)]
		var left := car.wheels[2]
		var right := car.wheels[3]
		pending.append_array([rad_to_deg(left.slip_angle),rad_to_deg(right.slip_angle),
			left.slip,right.slip,left.load_n,right.load_n])
		for wheel in car.wheels:
			pending.append(wheel.brake_request_nm)
		for contact in effects._contacts:
			pending.append(contact.smoke_emitted)
		if model == "Sport" and tcs:
			if i < 50 and maxf(absf(left.slip), absf(right.slip)) > 0.18:
				push_error("Excess launch slip "+str(key))
				failed = true
			if effects._contacts.any(func(c): return c.smoke_emitted > 0.0):
				push_error("Smoke on controlled launch "+str(key))
				failed = true
		var torque := car.torque_trace
		pending.append_array([torque.x,torque.y,torque.z,torque.w])
	if not tcs and (cut or tcs_ticks):
		failed = true
	summary.store_csv_line(PackedStringArray(key+[motion,first_speed,t1,t20,path,speed,peak,tcs_ticks/60.0,
		cut/60.0,esc/60.0,zero/60.0,loss/60.0,longest/60.0,decel/60.0,total_drive/STEPS,
		total_fx/STEPS,minimum,mirror if turn>0 else -1.0]))
	effects.free()
	driver.free()
	car.free()
