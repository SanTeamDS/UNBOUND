extends SceneTree
# Drive the production Sport on a dry pad. No writes to velocity or wheel speed.
const Sport = preload("res://vehicles/unbound/core/Sport.tscn")
const Car = preload("res://vehicles/unbound/core/VehicleController.gd")
const Effects = preload("res://vehicles/unbound/view/effects/TireEffects.gd")
var output: FileAccess
var failed := false
var halves: Array[CollisionShape3D] = []

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	var cases = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join("cases.json")))
	if not cases is Array or cases.is_empty():
		quit(2)
		return
	output = FileAccess.open(args[0].path_join("ticks.csv"), FileAccess.WRITE)
	if not output:
		quit(2)
		return
	output.store_line("case,tick,kmh,gear,steer,gas,brake,hand,rack,limit,counter,beta,yaw,rl_slip,rr_slip,rl_alpha,rr_alpha,tcs,esc,raw_nm,start_nm,esc_nm,tcs_nm,drive_nm,x,z,contacts,force_use,rl_fx,rr_fx,rl_fy,rr_fy,rl_limit,rr_limit,rl_motor,rr_motor,rl_brake,rr_brake,rl_smoke,rr_smoke,fl_smoke,fr_smoke,fl_alpha,fr_alpha,fl_fy,fr_fy,tcs_brake,esc_brake,fl_mu,fr_mu")
	var pad := StaticBody3D.new()
	pad.collision_layer = 33
	pad.set_meta("surface","dry")
	for side in [-1, 1]:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(1500,2,3000)
		shape.position = Vector3(side * 750,-1,0)
		pad.add_child(shape)
		halves.append(shape)
	root.add_child(pad)
	for item in cases:
		await drive(item)
	output.close()
	quit(int(failed))

func drive(item: Dictionary) -> void:
	for half in halves:
		half.set_meta("surface", "dry")
	var car: Car = Sport.instantiate()
	car.collision_layer = 16
	car.collision_mask = 1
	car.road_mask = 32
	car.position.y = 0.15
	root.add_child(car)
	if item.has("grip_scale"):
		car.spec = car.spec.duplicate()
		car.spec.grip *= item.grip_scale
		car.gravity_scale = item.gravity_scale
	car.set_drive_mode(3)
	car.normal_corner_revision = not item.baseline
	car.normal_axle_revision = false
	car.normal_overrun_revision = not item.get("pre_lift", false)
	var fx := Effects.new()
	root.add_child(fx)
	fx.set_quality(Effects.FULL)
	fx.bind_vehicle(car)
	car.set_payload(1,60.0)
	car.ackermann = 1.0
	if item.entry > 0 and item.gear == 1:
		car.set_manual(true)
	for i in 90:
		await physics_frame
	# Same run-up for all profiles, then switch at the start of the manoeuvre.
	if item.entry > 0:
		# High-speed runs need more runway with progressive pedal travel.
		for i in 1800:
			var error: float = item.entry - car.linear_velocity.length() * 3.6
			var cruise := 0.055 + 0.20 * smoothstep(100,160,item.entry)
			car.set_command(0,clampf(cruise + error * 0.045,0,0.65),0,0)
			await physics_frame
			if absf(error) < 0.6 and car.gear == int(item.gear) and car.shift_time <= 0:
				break
		if absf(car.linear_velocity.length()*3.6 - item.entry) > 1.0 or car.gear != int(item.gear):
			push_error("Entry speed/gear: %s %.2f %d" % [item.id,car.linear_velocity.length()*3.6,car.gear])
			failed = true
	car.normal_axle_revision = not item.baseline and not item.get("previous", false)
	if item.has("tires"):
		car.spec = car.spec.duplicate()
		if item.no_drag:
			car.spec.coast_torque = 0.0
		for i in 4:
			var tire = car.wheels[i].condition
			tire.temperature_c = item.tires[i][0]
			tire.wear = item.tires[i][1]
			tire.update(0.00001, 0.0, 0.0, 0.0)
	car.set_manual(item.replay)
	car.set_assists(item.aids)
	for i in 2:
		halves[i].set_meta("surface", item.get("surfaces", ["dry","dry"])[i])
	var origin := car.position
	var radius := float(item.get("radius", 0.0))
	var tick := 0
	for cmd in item.commands:
		if item.replay and car.gear != int(cmd[4]):
			car.shift_manual(signi(int(cmd[4])-car.gear))
		var steering := float(cmd[0])
		if radius > 0.0:
			# Circle tangent to the start line. Use velocity heading, not body
			# yaw, so sideslip cannot masquerade as following the target.
			var pos := car.position - origin
			var outward := Vector2(steering * pos.x - radius, pos.z)
			var velocity := Vector2(steering * car.linear_velocity.x, car.linear_velocity.z)
			var error := outward.length() - radius
			var radial_speed := velocity.dot(outward.normalized())
			var lock := maxf(car.steering_limit, 0.01)
			var angle := atan(car.spec.wheelbase / radius) + 0.12 * error + 0.075 * radial_speed + 0.003 * velocity.length_squared() / radius
			if item.get("fast_arc", false):
				# Test driver only. Scale corrections by the look-ahead distance
				# and unwind early if rotation overtakes the requested curve.
				var speed := maxf(10.0, velocity.length())
				var yaw := -steering * car.angular_velocity.y
				angle = atan(car.spec.wheelbase / radius) + 0.003 * speed * speed / radius
				angle += 9.0 * error / (speed * speed) + 0.52 * radial_speed / speed
				angle += 0.14 * (speed / radius - yaw)
			steering *= clampf(angle / lock, -1.0, 1.0)
			if not car.speed_enabled:
				# The path controller asks for a wheel angle. The manual
				# steering input has a fixed progressive ratio.
				var low := -1.0
				var high := 1.0
				for iteration in 16:
					var mid := (low + high) * 0.5
					if car.steering_rack.direct(mid, lock) < steering * lock:
						low = mid
					else:
						high = mid
				steering = (low + high) * 0.5
		var pedal := float(cmd[1])
		if item.get("steady", false):
			# Test driver only. Hold entry speed with the pedal, never by
			# writing the body's velocity or adding a lateral force.
			pedal = clampf(0.5 + 0.2 * (float(item.entry) - car.linear_velocity.length() * 3.6), 0.0, 1.0)
		car.set_command(steering,pedal,cmd[2],cmd[3],false)
		await physics_frame
		var v := car.global_basis.inverse()*car.linear_velocity
		var trace := car.torque_trace
		var l := car.wheels[2]
		var r := car.wheels[3]
		var contacts := 0
		var use := 0.0
		for wheel in car.wheels:
			contacts += int(wheel.grounded)
			if wheel.limit_n > 0.0:
				use = maxf(use,wheel.force.length()/wheel.limit_n)
		output.store_line(("%s,%d,%.4f,%d,%.5f,%.5f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f," +
				"%.5f,%.5f,%.4f,%.4f,%d,%.5f,%.2f,%.2f,%.2f,%.2f,%.2f,%.4f,%.4f,%d,%.5f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.5f,%.5f,%.5f,%.5f,%.4f,%.4f,%.2f,%.2f,%.4f,%.4f,%.3f,%.3f") % [
			item.id,tick,Vector2(v.x,v.z).length()*3.6,car.gear,car.steer,car.throttle,car.brake,car.handbrake,
			rad_to_deg(car.steering),rad_to_deg(car.steering_limit),rad_to_deg(car.counter_applied),
			rad_to_deg(atan2(v.x,-v.z)),rad_to_deg(car.angular_velocity.dot(car.global_basis.y)),
			l.slip,r.slip,rad_to_deg(l.slip_angle),rad_to_deg(r.slip_angle),int(car.traction_control),
			car.esc_torque_cut,trace.x,trace.y,trace.z,trace.w,l.axle_torque_nm+r.axle_torque_nm,
			car.position.x-origin.x,car.position.z-origin.z,contacts,use,
			l.force.x,r.force.x,l.force.y,r.force.y,l.limit_n,r.limit_n,l.axle_torque_nm,r.axle_torque_nm,
			l.brake_request_nm,r.brake_request_nm,fx._contacts[2].smoke_emitted,fx._contacts[3].smoke_emitted,
			fx._contacts[0].smoke_emitted,fx._contacts[1].smoke_emitted,
			rad_to_deg(car.wheels[0].slip_angle),rad_to_deg(car.wheels[1].slip_angle),car.wheels[0].force.y,car.wheels[1].force.y,
			l.tcs_brake_nm+r.tcs_brake_nm+car.wheels[0].tcs_brake_nm+car.wheels[1].tcs_brake_nm,
			l.esc_brake_nm+r.esc_brake_nm+car.wheels[0].esc_brake_nm+car.wheels[1].esc_brake_nm,
			car.wheels[0].profile.x,car.wheels[1].profile.x])
		tick += 1
	fx.free()
	car.free()
