extends SceneTree
# Diagnostic sidecar; no autoload and no production edits. --fixed-fps 60 headless.
const CHASSIS := preload("res://vehicles/unbound/core/Sport.tscn")
const ADAPTER := preload("res://game/interaction/VehicleAdapter.gd")
const NAMES := ["Sport","Hatch","Offroad"]
const SPECS := [preload("res://vehicles/unbound/core/VehicleSpec.tres"),preload("res://vehicles/unbound/core/Hatch.tres"),preload("res://vehicles/unbound/core/Offroad.tres")]
const AIDS := ["abs","tcs","esc","counter","speed","drift","parking","shift","start","split"]
const SAMPLES := 600
var failed := []
var out := {"engine":Engine.get_version_info().string,"hz":Engine.physics_ticks_per_second,"models":[],"parking":[]}
var seq := 0

class Probe extends "res://vehicles/unbound/core/VehicleController.gd":
	var cost_us := 0
	var calls := 0
	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		var t := Time.get_ticks_usec()
		super._integrate_forces(state)
		cost_us = Time.get_ticks_usec()-t
		calls += 1

func _initialize() -> void:
	run.call_deferred()

func check(ok:bool, why:String) -> void:
	if not ok:
		failed.append(why)
		push_error(why)

func create_car(model:int, at:Vector3) -> Probe:
	var body := CHASSIS.instantiate()
	body.set_script(Probe)
	var car := body as Probe
	car.spec = SPECS[model]
	ADAPTER.configure_body(car)
	car.position = at
	root.add_child(car)
	return car

func ticks(n:int) -> void:
	for i in n: await physics_frame

func pct(a:Array, f:float) -> float:
	var b:=a.duplicate()
	b.sort()
	return b[clampi(ceili(b.size()*f)-1,0,b.size()-1)]

func cpu_mark(label:String) -> float:
	# Block without stepping simulation while a separate observer reads this exact process's
	# Windows user+kernel CPU time. Observer CPU is not charged to the measured process.
	var dir := OS.get_environment("UNBOUND_P0_IPC")
	if dir.is_empty(): return -1
	seq += 1
	var f := FileAccess.open(dir+"/request_"+str(seq), FileAccess.WRITE)
	if not f: return -1
	f.store_string(str(OS.get_process_id())+" "+label)
	f.close()
	var timeout := Time.get_ticks_msec()+3000
	var ack := dir+"/ack_"+str(seq)
	while not FileAccess.file_exists(ack) and Time.get_ticks_msec()<timeout: OS.delay_msec(1)
	if not FileAccess.file_exists(ack): return -1
	return FileAccess.get_file_as_string(ack).strip_edges().to_float()

func parking_run(n:int, rep:int) -> void:
	var cars: Array[Probe] = []
	for i in n:
		var car := create_car(i%3,Vector3((i%5)*8,0.15,(i/5)*10))
		car.set_command(0,0,1,1) # Same inputs as VehicleAdapter._apply_park on forward gear.
		cars.append(car)
	await ticks(120)
	for car in cars:
		check(car.wheels.all(func(w): return w.grounded) and car.linear_velocity.length()<0.1,"unsettled parked body")
	var calls := []
	for car in cars: calls.append(car.calls)
	var costs := []
	var walls := []
	var cpu0 := cpu_mark("start")
	var last := Time.get_ticks_usec()
	for i in SAMPLES:
		await physics_frame
		var now := Time.get_ticks_usec()
		walls.append(now-last)
		last = now
		var us := 0
		for car in cars: us += car.cost_us
		costs.append(us)
	var cpu1 := cpu_mark("end")
	var cpu_msec := (cpu1-cpu0)*1000.0/SAMPLES if cpu0>=0 and cpu1>=cpu0 else -1.0
	for i in cars.size():
		check(cars[i].calls-int(calls[i])==SAMPLES, "callback count")
		check(cars[i].wheels.all(func(w): return w.grounded) and not cars[i].sleeping, "changed parked contact")
	var row := {"n":n,"rep":rep,"ticks":SAMPLES,"process_cpu_ms_per_tick":cpu_msec,"callback_sum_us_p50":pct(costs,.50),"callback_sum_us_p95":pct(costs,.95),"callback_sum_us_p99":pct(costs,.99),"loop_us_p50":pct(walls,.50),"loop_us_p95":pct(walls,.95),"loop_us_p99":pct(walls,.99),"sum_callback_us":costs.reduce(func(a,b):return a+b,0),"sum_loop_us":walls.reduce(func(a,b):return a+b,0)}
	out.parking.append(row)
	print("P0_PARK ",JSON.stringify(row))
	for car in cars: car.free()
	await ticks(3)

func road_trial(m:int, wet:bool, assist_off:bool) -> void:
	var car:=create_car(m,Vector3(0,0.15,0))
	car.set_drive_mode(0)
	var choices:={}
	if assist_off:
		for key in AIDS: choices["aid_"+key]=1
	car.set_assists(choices)
	car.set_road_wetness(float(wet))
	await ticks(100)
	check(car.wheels.all(func(w): return w.grounded) and car.linear_velocity.length()<0.1,"unsettled drive "+NAMES[m])
	var start := car.position
	car.set_command(0,1,0,0,false)
	var t60:=-1
	var t100:=-1
	var v:float
	var kmh_at_2s:=0.0
	for i in range(1,1201):
		await physics_frame
		v=car.linear_velocity.slide(Vector3.UP).length()*3.6
		if i==120: kmh_at_2s=v
		if t60<0 and v>=60: t60=i
		if v>=100:
			t100=i
			break
	var brake0:=car.position
	var vbrake:=v
	car.set_command(0,0,1,0,false)
	var stop:=-1
	for i in range(1,1201):
		await physics_frame
		if car.linear_velocity.slide(Vector3.UP).length()<0.15:
			stop=i
			break
	check(t100>0 and stop>0 and car.position.is_finite(),"speed/stop endpoint "+NAMES[m])
	var row := {"model":NAMES[m],"surface":"wet" if wet else "dry","aids":"off" if assist_off else "default","kmh_2s":kmh_at_2s,"t60_s":t60/60.0,"t100_s":t100/60.0,"brake_start_kmh":vbrake,"stopping_s":stop/60.0,"stop_distance_m":(car.position-brake0).slide(Vector3.UP).length(),"braking_lateral_m":car.position.x-brake0.x,"launch_lateral_m":brake0.x-start.x}
	out.models.append(row)
	print("P0_DRIVE ", JSON.stringify(row))
	car.free()
	await ticks(3)

func run() -> void:
	var dir:=OS.get_environment("UNBOUND_P0_PROFILE").replace("\\","/").to_lower()
	var actual:=ProjectSettings.globalize_path("user://").replace("\\","/").to_lower()
	if dir.is_empty() or not actual.begins_with(dir+"/"):
		quit(3)
		return
	var ground:=StaticBody3D.new()
	var shape:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(400,2,2000)
	shape.shape=box
	ground.position.y=-1
	ground.collision_layer=33
	ground.collision_mask=16
	ground.set_meta("surface","dry")
	ground.add_child(shape)
	root.add_child(ground)
	for m in 3:
		for wet in [false,true]:
			for off in [false,true]:
				await road_trial(m,wet,off)
	for rep in 3:
		var order := [[0,1,3,8,25],[25,8,3,1,0],[3,0,25,1,8]]
		for n in order[rep]:
			await parking_run(n,rep+1)
	out.failures=failed
	var f:=FileAccess.open(OS.get_environment("UNBOUND_P0_METRICS"),FileAccess.WRITE)
	if not f:
		quit(2)
		return
	f.store_string(JSON.stringify(out,"  "))
	f.close()
	print("P0_DONE ",failed.size())
	quit(0 if failed.is_empty() else 1)
