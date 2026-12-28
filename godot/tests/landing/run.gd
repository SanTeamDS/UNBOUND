extends SceneTree

var car = preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		push_error(label)

func box(at: Vector3, size: Vector3):
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	body.position = at
	body.set_meta("surface","dry")
	root.add_child(body)

func run():
	check(Engine.physics_ticks_per_second == 60,"expected 60 Hz")
	box(Vector3.DOWN*0.5,Vector3(500,1,500))
	box(Vector3(0,2,-20.1),Vector3(400,4,0.2))
	root.add_child(car)
	for height in [0.25,0.6,1.0,1.5]:
		await drop(height,0.0)
	await drop(0.8,0.14)
	for speed in [16.67,30.0,45.0]:
		await impact(speed,0)
	await impact(24,12)
	await weight_transfer()
	print("Landing failures ",failures)
	quit(1 if failures else 0)

func drop(height: float, tilt: float):
	car.reset_vehicle(Transform3D(Basis(Vector3.BACK,tilt),Vector3.UP*height))
	var low := 2.0
	var bounce := 0.0
	var up := 0.0
	var tick := -1
	var settled := 0
	for i in 180:
		await physics_frame
		if i < 3: continue
		if tick < 0 and car.wheels[0].load_n > 0: tick = i
		if tick < 0: continue
		low = minf(low,car.position.y)
		up = maxf(up,car.linear_velocity.y)
		if low < 0: bounce = maxf(bounce,car.position.y)
		if absf(car.position.y)>0.003 or absf(car.linear_velocity.y)>0.04 or car.angular_velocity.length()>0.05: settled=i-tick
		check(car.global_basis.y.y>0.95 and car.position.y > -0.19,"unstable landing")
	print("drop %.2f tilt %.2f low %.4f bounce %.4f up %.3f settle %d" % [height,tilt,low,bounce,up,settled])
	check(tick>0 and low<0 and settled<40 and bounce<0.012 and low > -0.105,"drop recovery")

func impact(speed: float, side: float):
	car.reset_vehicle(Transform3D.IDENTITY)
	for i in 50: await physics_frame
	car.linear_velocity = Vector3(side,0,-speed)
	for w in car.wheels: w.omega=speed/w.rest.y
	var min_z := 0.0
	var peak := 0.0
	var exit_x := 0.0
	var struck := false
	var rebound := 0.0
	for i in 150:
		await physics_frame
		min_z = minf(min_z,car.position.z)
		peak = maxf(peak,car.position.y)
		rebound = maxf(rebound,car.linear_velocity.z)
		if not struck and car.linear_velocity.z > -speed*0.5:
			struck = true
			exit_x = car.linear_velocity.x
		check(car.global_basis.y.y>0.7,"wall rollover")
	print("wall %.1f side %.1f min_z %.3f peak %.3f exit_x %.3f rebound %.3f" % [speed,side,min_z,peak,exit_x,rebound])
	check(struck and min_z < -17.5 and min_z > -18.1 and peak<0.1 and rebound<speed*0.25,"wall response")

	if side > 0:
		check(exit_x > side*0.4 and exit_x < side, "glancing impact")
	else:
		check(absf(exit_x) < 0.6 and rebound > speed*0.01, "straight impact")

func weight_transfer():
	car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(0,0,120)))
	for i in 40: await physics_frame
	car.linear_velocity = Vector3.FORWARD*17
	for w in car.wheels: w.omega=17/w.rest.y
	var peak := 0.0
	var opposite := 0.0
	for i in 250:
		car.set_command(0.45 if i<50 else (-0.45 if i<100 else 0.0),0,0,0)
		await physics_frame
		var roll := rad_to_deg(asin(car.global_basis.x.y))
		peak = maxf(peak,roll)
		opposite = minf(opposite,roll)
	print("peak roll %.3f / %.3f deg, residual %.3f" % [peak,opposite,rad_to_deg(asin(car.global_basis.x.y))])
	check(peak>0.5 and opposite< -0.5 and peak<7 and opposite> -7, "weight transfer")
	check(absf(car.global_basis.x.y)<0.004 and absf(car.angular_velocity.z)<0.02,"roll recovery")
