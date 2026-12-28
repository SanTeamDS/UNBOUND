extends SceneTree
# Baseline: append -- --before. Default checks the corrected roof.
const Parking = preload("res://game/interaction/RiversideParking.gd")
const SCALE := Vector3(0.81, 0.81, 0.91)
const LOW := 2.65 * SCALE.y
const HIGH := 2.80 * SCALE.y
const BEAM := Vector3(4,0.3,0.4)
var before := OS.get_cmdline_user_args().has("--before")
var failed := false
var top := Vector3.ZERO

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	if not ok:
		failed = true
		push_error(label)

func block(size: Vector3, pos: Vector3, layer: int):
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	root.add_child(body)
	return body

func measure(car):
	var shell = car.get_node("VisualBody/Shell")
	var scale := Vector3.ONE if before else SCALE
	var local: Transform3D = car.get_node("VisualBody").transform * shell.transform
	check(car.get_node("VisualBody").scale.is_equal_approx(scale), "VisualBody scale")
	var bounds := AABB()
	var first := true
	for i in shell.mesh.get_surface_count():
		var part := AABB()
		var start := true
		for point in shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			var p: Vector3 = local * point
			if p.y <= 2.55 * scale.y: continue
			if p.y > top.y: top = p
			part = AABB(p,Vector3.ZERO) if start else part.expand(p)
			start = false
		if not start:
			print(shell.mesh.surface_get_material(i).resource_name," ",part)
			bounds = part if first else bounds.merge(part)
			first = false
	print("above Cabin ",bounds," highest vertex ",top)
	check(absf(top.y-2.7365 * scale.y)<0.001,"unexpected Shell height")
	check(absf(collision_top(car) - (2.55 if before else 2.737 * SCALE.y)) < 0.001, "collider height")

func collision_top(car):
	var y := 0.0
	for n in car.get_children():
		if n is CollisionShape3D and not n.disabled:
			y = maxf(y,(n.transform*n.shape.get_debug_mesh().get_aabb()).end.y)
	return y

func parked_hit(car, height):
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = BoxShape3D.new()
	query.shape.size = BEAM
	query.collision_mask = 16
	query.transform = Transform3D(Basis.IDENTITY,car.global_position + Vector3(0,0,top.z))
	query.transform.origin.y = height + BEAM.y/2
	for hit in car.get_world_3d().direct_space_state.intersect_shape(query):
		if hit.collider == car: return true
	return false

func drive(height):
	var beam = block(BEAM,Vector3(0,height+BEAM.y/2,-5),1)
	var car = Parking.CHASSIS.instantiate()
	car.spec = Parking.PROFILES.Offroad.spec
	Parking.ADAPTER.configure_body(car)
	car.position.y = 0.12
	car.contact_monitor = true
	car.max_contacts_reported = 16
	root.add_child(car)
	var view := Parking.VIEW.new()
	car.add_child(view)
	view.attach(car)
	for t in 120: await physics_frame
	var hit := false
	var crossed := false
	var overlap := -INF
	var speed := 0.0
	for t in 420:
		car.set_command(0,0.36 if -car.linear_velocity.z < 2.5 else 0.0,0,0)
		await physics_frame
		var point: Vector3 = car.global_transform * top
		if absf(point.z+5) <= BEAM.z/2:
			overlap = maxf(overlap,point.y-height)
		if beam in car.get_colliding_bodies():
			hit = true
			break
		speed = -car.linear_velocity.z
		if car.position.z < -8:
			crossed = true
			break
	print("drive height=",height," collider_top=",collision_top(car)," contact=",hit," cleared=",crossed," z=",car.position.z," speed_mps=",speed," vertex_overlap_m=",overlap if is_finite(overlap) else "outside")
	var expected: bool = height == LOW and not before
	check(hit == expected and crossed != expected,"beam response")
	if not expected: check((overlap > 0) == (before and height == 2.65) and is_finite(overlap),"vertex clearance")
	car.queue_free()
	beam.queue_free()
	await physics_frame

func run():
	check(Engine.physics_ticks_per_second == 60, "Expected 60 Hz")
	print(Engine.get_version_info().string," hz=",Engine.physics_ticks_per_second," before=",before)
	block(Vector3(100,1,100),Vector3(0,-0.5,0),33)
	var park := Parking.new()
	root.add_child(park)
	park.setup()
	for t in 180: await physics_frame
	var adapter = park.cars.Offroad
	var car = adapter.body
	measure(car)
	var low = parked_hit(car,2.65 if before else LOW)
	var high = parked_hit(car,2.80 if before else HIGH)
	print("parking position=",car.position," collider_top=",collision_top(car)," vertex_world_y=",(car.global_transform*top).y," low=",low," high=",high," seat=",adapter.has_seat())
	check(low != before and not high and not adapter.has_seat(),"parked roof and seat")
	check(car.position.distance_to(Vector3(9.5,0,16.2)) < 0.02,"parking drift")
	for wheel in car.wheels: check(wheel.grounded,"parking wheel support")
	if not before:
		check(not parked_hit(car,2.65) and not parked_hit(car,2.80), "old clearances")
		for h in [LOW,HIGH]: await drive(h)
	for h in [2.65,2.80]: await drive(h)
	print("p0_roof ", "FAIL" if failed else "PASS")
	quit(int(failed))
