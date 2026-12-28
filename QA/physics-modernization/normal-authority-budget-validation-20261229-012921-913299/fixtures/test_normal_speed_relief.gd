extends SceneTree
# Isolated closed-loop steering sensitivity check. No code change in main project.
const DT := 1.0 / 60.0
const S := preload("res://vehicles/unbound/core/Sport.tscn")
var car
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func ticks(n: int) -> void:
	for i in n:
		await physics_frame

func median(a: Array[float]) -> float:
	if a.is_empty():
		return -1.0
	var b := a.duplicate()
	b.sort()
	return (b[(b.size() - 1) / 2] + b[b.size()/2]) * 0.5

func trial(kmh: float, input: float, gas: float, wet: float, side: float, mode: int, choice: int, enabled: bool, counter_choice: int = 0) -> void:
	car.normal_speed_relief_enabled = enabled
	car.normal_driver_authority_enabled = true
	car.experimental_normal_corner_budget = true
	car.set_manual(true)
	car.set_drive_mode(mode)
	car.set_assists({"aid_speed":choice,"aid_counter":counter_choice})
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3.UP * 0.15))
	car.set_road_wetness(wet)
	await ticks(90)
	var speed := kmh / 3.6
	car.linear_velocity = Vector3.FORWARD * speed
	car.gear = 3 if kmh >= 70.0 else 2
	for w in car.wheels:
		w.omega = speed / w.rest.y
	await ticks(6)
	var origin: Vector3 = car.position
	var entry: float = car.linear_velocity.slide(Vector3.UP).length()*3.6
	check(absf(entry-kmh)<1.5,"matched entry")
	var yaw: Array[float] = []
	var rack: Array[float] = []
	var usage: Array[float] = []
	var beta_vals: Array[float] = []
	var speed_vals: Array[float] = []
	var peak_beta := 0.0
	var peak_yaw := 0.0
	var peak_gain := 0.0
	var active := 0
	var excess := 0.0
	var max_severe_esc := 0
	var release := 0.0
	var peak_release_gain := 0.0
	var turn_x := 0.0
	for tick in 120:
		var steer_cmd: float = input*side*minf(1.0,float(tick+1)/18.0) if tick<60 else 0.0
		car.set_command(steer_cmd,gas,0,0,false)
		await physics_frame
		var v: Vector3 = car.global_basis.inverse()*car.linear_velocity
		var beta: float = absf(rad_to_deg(atan2(v.x,maxf(1.0,absf(v.z)))))
		var world_kmh: float = car.linear_velocity.slide(Vector3.UP).length()*3.6
		var yaw_dps: float = -side*rad_to_deg(car.angular_velocity.dot(car.global_basis.y))
		var fl=car.wheels[0];var fr=car.wheels[1]
		var use: float = (fl.force.length()+fr.force.length())/maxf(1.0,fl.limit_n+fr.limit_n)
		peak_beta=maxf(peak_beta,beta);peak_yaw=maxf(peak_yaw,absf(yaw_dps))
		var gain: float = car._normal_speed_gain
		peak_gain=maxf(peak_gain,gain);active+=int(gain>0.0)
		max_severe_esc+=int(car.esc_torque_cut>=0.9)
		for w in car.wheels:
			excess=maxf(excess,w.force.length()-w.limit_n)
		if tick>=30 and tick<60 and beta<5.0 and absf(world_kmh-kmh)<=kmh*0.08 and car.wheels.all(func(w): return w.grounded):
			yaw.append(yaw_dps);rack.append(side*rad_to_deg(car.steering));usage.append(use);beta_vals.append(beta);speed_vals.append(world_kmh)
		if tick==59:
			turn_x=side*(car.position.x-origin.x)
		if tick>=62:
			peak_release_gain=maxf(peak_release_gain,gain)
		if tick==119:
			release=absf(rad_to_deg(car.steering))
	check(excess<0.1 and is_finite(peak_beta) and is_finite(peak_yaw),"force envelope and finite state")
	check(peak_release_gain==0.0,"released input removes speed gain")
	if not enabled or wet>0.001 or kmh<=60.0 or input==0 or mode!=3 or choice!=0 or gas>=0.70 or counter_choice!=0:
		check(peak_gain==0.0,"guard preserves non-target cases")
	print("SPEED_QA ",JSON.stringify({"kmh":kmh,"input":input,"gas":gas,"wet":wet,"side":side,"mode":mode,"aid_speed":choice,"aid_counter":counter_choice,"enabled":enabled,"qualifying":yaw.size(),"yaw_p50":median(yaw),"rack_p50":median(rack),"front_use_p50":median(usage),"speed_p50":median(speed_vals),"beta_p50":median(beta_vals),"peak_beta":peak_beta,"peak_yaw":peak_yaw,"peak_gain":peak_gain,"gain_ticks":active,"force_excess":excess,"esc_ticks":max_severe_esc,"return_rack_deg":release,"turn_x":turn_x}))

func run() -> void:
	var road := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size=Vector3(1000,2,1000);shape.shape=box;shape.position.y=-1
	road.collision_layer=33;road.collision_mask=16;road.set_meta("surface","dry")
	road.add_child(shape);root.add_child(road)
	car=S.instantiate();car.collision_layer=16;car.collision_mask=1;car.road_mask=32;root.add_child(car)
	await ticks(90)
	for enabled in [false,true]:
		for side in [-1.0,1.0]:
			for kmh in [60.0,70.0,80.0,90.0,100.0]:
				await trial(kmh,1.0,0.15,0.0,side,3,0,enabled)
			await trial(80.0,0.5,0.15,0.0,side,3,0,enabled)
			await trial(80.0,1.0,1.0,0.0,side,3,0,enabled)
			await trial(80.0,1.0,0.15,0.85,side,3,0,enabled)
			await trial(80.0,0.0,0.15,0.0,side,3,0,enabled)
			await trial(80.0,1.0,0.15,0.0,side,3,2,enabled)
			await trial(80.0,1.0,0.15,0.0,side,1,0,enabled)
			for counter_choice in [1,2,3]:
				await trial(80.0,1.0,0.15,0.0,side,3,0,enabled,counter_choice)
	print("SPEED_QA_DONE ",failures)
	quit(1 if failures>0 else 0)
