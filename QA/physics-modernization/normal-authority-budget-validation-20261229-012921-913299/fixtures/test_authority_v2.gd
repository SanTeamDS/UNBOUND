extends SceneTree
# Independent QA: fixed-state controller probes + brief Jolt steering runs.
# This is a separate disposable fixture, never part of game resources.
# Use --headless --audio-driver Dummy --fixed-fps 60 and isolated user profiles.
const Controller := preload("res://vehicles/unbound/core/VehicleController.gd")
const Sport := preload("res://vehicles/unbound/core/Sport.tscn")
const DT := 1.0 / 60.0
const STRENGTH := [1.0, 0.0, 1.0, 0.5]
var car: Controller
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func has_prop(obj: Object, prop: StringName) -> bool:
	for p in obj.get_property_list():
		if p.name == prop:
			return true
	return false

func apply_variant(on: bool) -> void:
	if has_prop(car,"normal_driver_authority_enabled"):
		car.set("normal_driver_authority_enabled", on)
	# Isolate P3/steering only: do not let the Normal TCS budget confound it.
	if has_prop(car,"experimental_normal_corner_budget"):
		car.set("experimental_normal_corner_budget",false)

func applied() -> float:
	return float(car.get("counter_applied")) if has_prop(car,"counter_applied") else car.correction

func clear_controller(mode: int, choice: int, on: bool) -> void:
	apply_variant(on)
	car.set_drive_mode(mode)
	car.set_assists({"aid_counter":1})
	check(is_zero_approx(car.correction) and is_zero_approx(applied()),"Off immediately clears correction")
	car.set_assists({"aid_counter":choice})
	car.steering = 0.0
	car.steering_grip.reset()
	car.steering_rack.reset()
	car.drift_control.reset()
	car.set_command(0,0,0,0,false)

# Probe controller law at an identical input state; repeated samples here do
# not imply a trajectory, but expose slew, sign, saturation, and assist semantics.
func scalar(mode: int, choice: int, on: bool, cmd: float, side: float, reverse: bool = false) -> Dictionary:
	clear_controller(mode,choice,on)
	var trace: Array = []
	var minimum_ratio := INF
	var wrong := 0
	var settled := 0
	var opposing_max := 0.0
	for tick in 84:
		var steer_cmd := cmd
		if reverse:
			steer_cmd = -cmd if tick < 30 else cmd
		var b := 0.26 * side if tick < 55 else (-0.26 * side if tick < 70 else 0.0)
		var y := 0.55 * side if tick < 55 else (-0.55 * side if tick < 70 else 0.0)
		car.set_command(steer_cmd,0,0,0,false)
		car._steer(DT,20.0,tan(b)*20.0,y,b)
		var request := steer_cmd*car.steering_limit
		var a := applied()
		trace.append([car.correction,a,car.steering,car.steering_limit])
		check(is_finite(a) and is_finite(car.steering),"finite rack/counter")
		if request*a < 0:
			opposing_max = maxf(opposing_max,absf(a)/maxf(0.000001,absf(request)))
		if absf(steer_cmd) >= 0.8 and tick >= (48 if reverse else 18) and tick < 55:
			settled += 1
			minimum_ratio = minf(minimum_ratio, signf(steer_cmd)*car.steering/maxf(0.000001,absf(request)))
			wrong += int(car.steering*steer_cmd<0)
	var ratio := minimum_ratio if is_finite(minimum_ratio) else 0.0
	return {"trace":trace,"settled":settled,"wrong":wrong,"minimum_ratio":ratio,
		"opposing_ratio_max":opposing_max}

func peak_counter(trace: Array) -> float:
	var peak := 0.0
	for a in trace:
		peak = maxf(peak,absf(float(a[1])))
	return peak

func difference(a: Array,b: Array, col: int, factor: float = 1.0) -> float:
	var peak := 0.0
	for i in a.size():
		peak = maxf(peak,absf(float(a[i][col])-factor*float(b[i][col])))
	return peak

func control_suite(candidate: bool) -> void:
	for side in [-1.0,1.0]:
		# Normal Auto opposing command plus intentional driver reversal.
		for reverse in [false,true]:
			var a := scalar(3,0,false,-side,side,reverse)
			var b := scalar(3,0,true,-side,side,reverse)
			# Test the new P3 gate on identical signals, not against noisy motion.
			if candidate:
				check(int(a.wrong)>0,"test must reproduce legacy Auto sign inversion")
				check(int(b.wrong)==0 and float(b.minimum_ratio)>=0.60,"Auto strong command must retain direction/authority after rack slew")
				check(float(b.opposing_ratio_max)<=0.3501,"applied opposing contribution exceeds 35 percent")
			print("AUTHORITY_QA ",JSON.stringify({"side":side,"reverse":reverse,
				"legacy_wrong_ticks":a.wrong,"candidate_wrong_ticks":b.wrong,
				"legacy_min_ratio":a.minimum_ratio,"candidate_min_ratio":b.minimum_ratio,
				"candidate_peak_opposition_ratio":b.opposing_ratio_max}))
		# Neutral/weak input + explicit Full/Soft/Off not changed by Normal Auto
		# ownership gate. Soft/Full proportionality, including reversal/release.
		for cmd in [0.0,0.12,-1.0]:
			for choice in [0,1,2,3]:
				var a := scalar(3,choice,false,cmd*side,side)
				var b := scalar(3,choice,true,cmd*side,side)
				if choice != 0 or absf(cmd) <= 0.20:
					for col in [0,1,2,3]:
						check(difference(a.trace,b.trace,col)<=0.00001,"unintended Normal ownership change at cmd=%s choice=%s col=%s" % [cmd,choice,col])
				if choice==1:
					check(peak_counter(b.trace)<=0.000001,"Off must never intervene")
				if candidate and choice==3:
					var f := scalar(3,2,true,cmd*side,side)
					print("HISTORICAL_SOFT_DIFFERENCE_RAD ",difference(b.trace,f.trace,1,0.5))
				print("CONTROL_QA ",JSON.stringify({"side":side,"cmd":cmd,"choice":choice,
					"legacy_peak_counter_rad":peak_counter(a.trace),
					"candidate_peak_counter_rad":peak_counter(b.trace),
					"max_rack_diff_rad":difference(a.trace,b.trace,2)}))
		for mode in [1,2,0]:
			var a := scalar(mode,0,false,-side,side)
			var b := scalar(mode,0,true,-side,side)
			check(difference(a.trace,b.trace,1)<=0.00001 and difference(a.trace,b.trace,2)<=0.00001,"P3 Normal-only gate changed another mode")
			if mode==2:
				check(peak_counter(b.trace)<=0.000001,"Drift Auto counter must remain Off")
	# Explicit Full/Soft/Off are compared using identical synthetic slip above.
	# Restore normal command before the dynamic tests.
	car.set_command(0,0,0,0,false)

func await_ticks(count: int) -> void:
	for i in count:
		await physics_frame

func quantile(values: Array, fraction: float) -> float:
	if values.is_empty():
		return -1.0
	var a := values.duplicate()
	a.sort()
	var k := fraction*float(a.size()-1)
	return lerpf(float(a[int(floor(k))]),float(a[int(ceil(k))]),k-floor(k))

# A short rolling on-road probe (not state replay). It distinguishes little
# steering due to insufficient angle from actual grip saturation.
func road_probe(mode: int, choice: int, side: float, target_kmh: float, wet: float) -> void:
	apply_variant(true)
	car.set_drive_mode(mode)
	car.set_assists({"aid_counter":choice})
	car.set_manual(true)
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3.UP*0.15))
	car.set_road_wetness(wet)
	await await_ticks(90)
	check(car.wheels.all(func(w): return w.grounded) and car.linear_velocity.length()<0.1,"settle on flat road")
	var initial_speed := target_kmh / 3.6
	car.linear_velocity = Vector3.FORWARD*initial_speed
	car.gear = 2 if target_kmh <= 60.0 else 3
	for w in car.wheels:
		w.omega = initial_speed/w.rest.y
	await await_ticks(6)
	var origin := car.position
	var entry := car.linear_velocity.slide(Vector3.UP).length()*3.6
	check(absf(entry-target_kmh)<1.5,"matched rolling entry")
	var use_samples: Array = []
	var yaw_samples: Array = []
	var rack_samples: Array = []
	var speed_samples: Array = []
	var front_reserve_yaw_samples: Array = []
	var max_beta := 0.0
	var max_yaw := 0.0
	var max_excess := 0.0
	var wrong := 0
	var qualified := 0
	for tick in 120:
		var steer_cmd := side*minf(1.0,float(tick+1)/18.0) if tick<60 else 0.0
		car.set_command(steer_cmd,0.15,0,0,false)
		await physics_frame
		var v := car.global_basis.inverse()*car.linear_velocity
		var beta := absf(rad_to_deg(atan2(v.x,maxf(1.0,absf(v.z)))))
		var speed := car.linear_velocity.slide(Vector3.UP).length()*3.6
		var yaw := -side*rad_to_deg(car.angular_velocity.dot(car.global_basis.y))
		var grounded := car.wheels.all(func(w): return w.grounded)
		var fl := car.wheels[0]
		var fr := car.wheels[1]
		var front_use := (fl.force.length()+fr.force.length())/maxf(1.0,fl.limit_n+fr.limit_n)
		check(car.position.is_finite() and is_finite(speed) and is_finite(front_use),"finite road state")
		max_beta = maxf(max_beta,beta)
		max_yaw = maxf(max_yaw,absf(yaw))
		for w in car.wheels:
			max_excess = maxf(max_excess,w.force.length()-w.limit_n)
		if tick>=30 and tick<60 and grounded and absf(speed-target_kmh)<=target_kmh*0.08 and beta<5.0:
			qualified += 1
			use_samples.append(front_use)
			yaw_samples.append(yaw)
			rack_samples.append(side*rad_to_deg(car.steering))
			speed_samples.append(speed)
			if front_use<0.80:
				front_reserve_yaw_samples.append(yaw)
			wrong += int(car.steering*side<0.0)
	check(max_excess<=0.1,"combined-slip force beyond tire envelope")
	print("STEERING_ROAD_QA ",JSON.stringify({"mode":mode,"counter_choice":choice,"side":side,"wet":wet,
		"target_kmh":target_kmh,"entry_kmh":entry,"qualifying_ticks":qualified,"front_reserve_ticks":front_reserve_yaw_samples.size(),
		"front_use_p50":quantile(use_samples,0.5),"yaw_toward_turn_dps_p50":quantile(yaw_samples,0.5),
		"yaw_at_front_reserve_dps_p50":quantile(front_reserve_yaw_samples,0.5),
		"rack_toward_turn_deg_p50":quantile(rack_samples,0.5),"speed_p50":quantile(speed_samples,0.5),
		"wrong_qualified_ticks":wrong,"peak_abs_beta_deg":max_beta,"peak_yaw_dps":max_yaw,
		"displacement_x_m":side*(car.position.x-origin.x),"tail_beta_deg":absf(rad_to_deg(atan2((car.global_basis.inverse()*car.linear_velocity).x,maxf(1.0,absf((car.global_basis.inverse()*car.linear_velocity).z))))),
		"tail_yaw_dps":absf(rad_to_deg(car.angular_velocity.y)),"force_overshoot_N":max_excess}))

func run() -> void:
	var user_path := ProjectSettings.globalize_path("user://").replace("\\","/").trim_suffix("/").to_lower()
	var profile := OS.get_environment("UNBOUND_QA_PROFILE").replace("\\","/").trim_suffix("/").to_lower()
	if profile.is_empty() or not user_path.begins_with(profile+"/"):
		push_error("Expected isolated UNBOUND_QA_PROFILE user://")
		quit(3)
		return
	check(Engine.physics_ticks_per_second==60,"Expected 60 Hz")
	var road := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size=Vector3(1000,2,1000)
	shape.shape=box
	shape.position.y=-1
	road.collision_layer=33
	road.collision_mask=16
	road.set_meta("surface","dry")
	road.add_child(shape)
	root.add_child(road)
	car=Sport.instantiate()
	car.collision_layer=16
	car.collision_mask=1
	car.road_mask=32
	car.position=Vector3.UP*0.15
	root.add_child(car)
	await await_ticks(90)
	check(car.wheels.size()==4 and car.wheels.all(func(w): return w.grounded),"four grounded wheels")
	var candidate := has_prop(car,"normal_driver_authority_enabled")
	print("QA_CANDIDATE_PRESENT ",candidate)
	if OS.get_cmdline_user_args().has("--expect-p3"):
		check(candidate,"Expected patched controller")
	control_suite(candidate)
	# Fast diagnostic, same deterministic speed setup for stock vs candidate.
	for mode in [3,1]:
		for kmh in [60.0,80.0]:
			for side in [-1.0,1.0]:
				await road_probe(mode,0,side,kmh,0.0)
	# A wet guard, plus explicit controls in a representative high-speed turn.
	for choice in [1,2,3]:
		await road_probe(3,choice,1.0,60.0,0.0)
	await road_probe(3,0,1.0,80.0,0.85)
	print("AUTHORITY_AND_STEER_QA_DONE ",failures)
	quit(1 if failures>0 else 0)
