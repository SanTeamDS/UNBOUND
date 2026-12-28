extends SceneTree

var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var stage := preload("res://lab/DrivingStage.tscn").instantiate()
	stage.get_node("Floor").collision_layer = 33
	stage.get_node("Floor").collision_mask = 16
	root.add_child(stage)
	print("start,turn,gas,variant,exit,peak_beta,peak_rear_alpha,peak_slip,yaw,tcs_ticks")
	for start in [40,65]:
		for turn in [0.5,1.0]:
			for gas in [0.0,0.1,0.2,0.35,0.5,1.0]:
				for variant in ["auto","no_tcs","no_tcs_esc","only_speed","off"]:
					await trial(start,turn,gas,variant)
	quit()

func trial(start,turn,gas,variant):
	var car := preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.position.y = 0.15
	car.set_drive_mode(3)
	root.add_child(car)
	car.set_road_wetness(0.0)
	for i in 90:
		await physics_frame
	car.set_command(0, 1, 0, 0)
	for i in 600:
		await physics_frame
		if car.linear_velocity.length() * 3.6 >= start + 2:
			break
	car.set_command(0,0,0,0)
	for tick in 24:
		await physics_frame
	var opts := {}
	if variant != "auto": opts.aid_tcs=1
	if variant in ["no_tcs_esc","only_speed","off"]: opts.aid_esc=1
	if variant in ["only_speed","off"]:
		for key in car.assist_defaults(3): opts["aid_"+key]=1
		if variant=="only_speed": opts.aid_speed=0
	car.set_assists(opts)
	var peak:=0.0
	var alpha:=0.0
	var slip:=0.0
	var yaw:=0.0
	var cuts:=0
	var entry:float=car.linear_velocity.length()*3.6
	for tick in 180:
		car.set_command(turn * minf(1, (tick + 1) / 24.0), gas, 0, 0)
		await physics_frame
		var v: Vector3 = car.global_basis.inverse() * car.linear_velocity
		peak = maxf(peak, absf(rad_to_deg(atan2(v.x, -v.z))))
		yaw += rad_to_deg(car.angular_velocity.y) / 60.0
		cuts += int(car.traction_control)
		for wheel in [car.wheels[2],car.wheels[3]]:
			alpha=maxf(alpha,absf(rad_to_deg(wheel.slip_angle)))
			slip=maxf(slip,absf(wheel.slip))
	print("%.1f,%.1f,%.2f,%s,%.1f,%.2f,%.2f,%.3f,%.2f,%d" % [entry,turn,gas,variant,car.linear_velocity.length()*3.6,peak,alpha,slip,yaw,cuts])
	car.free()

