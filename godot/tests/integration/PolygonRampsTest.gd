extends SceneTree
## Sport, full throttle from rest on the dry approach. No input from World.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var track := preload("res://lab/course/TestCourse.tscn").instantiate()
	root.add_child(track)
	var practice := preload("res://game/world/PolygonPractice.gd").new()
	root.add_child(practice)
	practice.jumps(track)
	for piece in track.find_children("*","StaticBody3D",true,false):
		piece.collision_layer |= 32
	var ground := practice.block("Ground",150,-80,300,1,400,practice.concrete,true)
	ground.position.y = -.5
	var failures := 0
	for i in practice.ANGLES.size():
		var car := preload("res://vehicles/unbound/core/Sport.tscn").instantiate()
		preload("res://game/interaction/VehicleAdapter.gd").configure_body(car)
		car.position = Vector3(100+i*12,.15,-3)
		root.add_child(car)
		car.reset_vehicle(car.transform)
		for j in 35: await physics_frame
		var upward := 0.0
		for j in 450:
			car.set_command(0,1,0,0)
			await physics_frame
			if car.position.z < -80 and car.wheels.all(func(w): return not w.grounded):
				upward = maxf(upward,car.linear_velocity.y)
			if car.position.z < -170: break
		print("Ramp ",practice.ANGLES[i],"° airborne vertical speed ",upward)
		if upward < 1.0: failures += 1
		car.queue_free()
		await process_frame
	print("RAMP failures ",failures)
	quit(failures)
