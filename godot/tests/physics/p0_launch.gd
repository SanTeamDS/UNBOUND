extends SceneTree

const HZ := 60
const OUT := "res://../build/p0-launch/"
const AIDS := ["abs","tcs","esc","counter","speed","drift","parking","shift","start","split"]
const MODELS := {"Sport":"VehicleSpec", "Hatch":"Hatch", "Offroad":"Offroad"}
const Driver := preload("res://vehicles/unbound/core/DriverInput.gd")

# Observe the original solver before Wheel.tire updates omega and slip.
class Probe extends "res://vehicles/unbound/core/VehicleController.gd":
	var request_nm := 0.0
	var capacity_nm := 0.0
	var limited := false
	var before := []
	var ticks := 0

	func _powertrain(dt: float, speed: float, beta: float) -> float:
		var result := super._powertrain(dt, speed, beta)
		if throttle > 0:
			ticks += 1
			limited = traction_control
			request_nm = spec.torque(rpm) * engine_demand * spec.ratios[gear] * spec.final_drive * spec.efficiency
			capacity_nm = _axle_capacity() # Uniform floor, zero split-surface penalty.
			before.clear()
			for w in wheels:
				var tread := w.omega * w.rest.y
				before.append_array([w.longitudinal, tread, w.slip,
					(tread - w.longitudinal) / maxf(9.0, absf(w.longitudinal)), _drive_capacity(w)])
		return result

var summary: FileAccess
var trace: FileAccess
var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	summary = FileAccess.open(OUT + "summary.csv", FileAccess.WRITE)
	trace = FileAccess.open(OUT + "ticks.csv", FileAccess.WRITE)
	if not summary or not trace or Engine.physics_ticks_per_second != HZ:
		quit(1)
		return
	var key := "model,surface,input,steer,aids,"
	summary.store_line(key + "t20_s,path3_m,end_kmh,peak_beta_deg,cut_s,cut_runs,longest_cut_s,tcs_s,esc_s,mean_request_nm,mean_capacity_nm,mean_drive_nm,peak_diff_f_nm,peak_diff_r_nm,peak_brake_fl_nm,peak_brake_fr_nm,peak_brake_rl_nm,peak_brake_rr_nm")
	var header := key + "tick,command,rack_rad,kmh,path_m,beta_deg,yaw_rad_s,gear,rpm,demand,request_nm,capacity_nm,drive_nm,cut,tcs,esc,front_share"
	for side in ["fl","fr","rl","rr"]:
		for field in ["road_ms","tread_ms","prior_slip","tcs_spin","capacity_nm","drive_nm","brake_nm","slip"]:
			header += "," + side + "_" + field
	trace.store_line(header + ",fl_fx_n,fr_fx_n,rl_fx_n,rr_fx_n")
	var stage := preload("res://lab/DrivingStage.tscn").instantiate()
	stage.get_node("Floor").collision_layer = 33
	stage.get_node("Floor").collision_mask = 16
	root.add_child(stage)
	var variants := ["default","all","none"]
	for aid in AIDS:
		variants.append("no_" + aid)
	for model in MODELS:
		for surface in ["dry","wet"]:
			for input in ["analog","keys"]:
				for turn in [0.0,0.5,1.0]:
					if input == "keys" and turn == 0.5:
						continue
					for variant in variants:
						await launch(model, surface, input, turn, variant)
			print(model, " ", surface)
	summary.flush()
	trace.flush()
	failed = failed or summary.get_error() != OK or trace.get_error() != OK
	summary.close()
	trace.close()
	print("P0 launch failures: ", failed)
	quit(1 if failed else 0)

func launch(model: String, surface: String, input: String, turn: float, variant: String) -> void:
	var body := preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	body.set_script(Probe)
	var car := body as Probe
	car.spec = load("res://vehicles/unbound/core/%s.tres" % MODELS[model])
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.position.y = 0.15
	car.set_drive_mode(0)
	var choices := {}
	if variant != "default":
		for aid in AIDS:
			choices["aid_" + aid] = 1 if variant in ["none","no_" + aid] else 2
	car.set_assists(choices)
	root.add_child(car)
	car.set_road_wetness(float(surface == "wet"))
	var driver := Driver.new()
	driver.vehicle = car
	for i in 90:
		await physics_frame
	var key := [model,surface,input,turn,variant]
	if car.linear_velocity.length() > 0.05 or car.wheels.any(func(w): return not w.grounded):
		push_error("Unsettled " + str(key))
		failed = true
	var pos := car.position
	var distance := 0.0
	var t20 := -1.0
	var speed := 0.0
	var peak := 0.0
	var cuts := 0
	var runs := 0
	var streak := 0
	var longest := 0
	var tcs := 0
	var esc := 0
	var totals := Vector3.ZERO
	var diff := Vector2.ZERO
	var brakes := [0.0,0.0,0.0,0.0]
	for tick in range(1,182):
		var blend := driver._speed_blend()
		driver.steer = driver._digital_steer(turn, 1.0/HZ, blend) if input == "keys" else turn * (1.0 - 0.35 * blend * (1.0-turn)*(1.0-turn))
		car.set_command(driver.steer,1,0,0)
		await physics_frame
		if car.ticks != tick or not car.position.is_finite():
			push_error("Invalid tick " + str([key,tick,car.ticks]))
			failed = true
			break
		var beta := rad_to_deg(float(car.get_telemetry().slip_angle))
		if tick == 1:
			pos = car.position
		speed = car.linear_velocity.slide(Vector3.UP).length()*3.6
		distance += (car.position-pos).slide(Vector3.UP).length()
		pos = car.position
		if speed >= 20 and t20 < 0:
			t20 = float(tick-1)/HZ
		if speed >= 3.6:
			peak = maxf(peak,absf(beta))
		# Read the result of step 180 without counting the next force request.
		if tick == 181:
			break
		var wheels := car.wheels
		var drive := 0.0
		var values := []
		for i in 4:
			var w := wheels[i]
			drive += w.axle_torque_nm
			brakes[i] = maxf(brakes[i], w.brake_request_nm)
			values.append_array(car.before.slice(i*5,i*5+5))
			values.append_array([w.axle_torque_nm,w.brake_request_nm,w.slip])
		diff.x = maxf(diff.x, absf(wheels[0].axle_torque_nm-wheels[1].axle_torque_nm)*0.5)
		diff.y = maxf(diff.y, absf(wheels[2].axle_torque_nm-wheels[3].axle_torque_nm)*0.5)
		totals += Vector3(car.request_nm, car.capacity_nm, drive)
		if car.limited:
			cuts += 1
			runs += int(streak == 0)
			streak += 1
			longest = maxi(longest,streak)
		else:
			streak = 0
		tcs += int(car.traction_control)
		esc += int(car.stability != 0)
		# Jolt exposes the velocity at the start of this force step.
		var sample := [tick,driver.steer,car.steering,speed,distance,beta,car.angular_velocity.y,
			car.gear,car.rpm,car.engine_demand,car.request_nm,car.capacity_nm,drive,
			int(car.limited),int(car.traction_control),car.stability,car._front_drive]
		for wheel in wheels:
			values.append(wheel.force.x)
		trace.store_csv_line(PackedStringArray(key + sample + values))
	totals /= 180.0
	summary.store_csv_line(PackedStringArray(key + [t20,distance,speed,peak,cuts/60.0,runs,longest/60.0,
		tcs/60.0,esc/60.0,totals.x,totals.y,totals.z,diff.x,diff.y] + brakes))
	driver.free()
	car.free()
