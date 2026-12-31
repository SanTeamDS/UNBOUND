extends SceneTree

const PARKING = preload("res://game/interaction/RiversideParking.gd")
const SPORT_PROFILE = preload("res://game/interaction/SportSeatProfile.gd")
var failures := 0
var checks := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	checks += 1
	failures += int(not ok)

func run() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var actor := CharacterBody3D.new()
	scene.add_child(actor)
	var world := preload("res://game/world/native_test_world.gd").new()
	scene.add_child(world)
	world.setup(actor)
	var parking := PARKING.new()
	scene.add_child(parking)
	parking.setup()
	for i in 180:
		await physics_frame
	check(parking.cars.size() == 2, "Two parked models")
	parking.set_wetness(0.7)
	for model: String in ["Hatch", "Offroad"]:
		var adapter: Node3D = parking.cars[model]
		var body: RigidBody3D = adapter.body
		check(body.sleeping and not body.freeze, model + " sleeps dynamically in its bay")
		check(adapter.view._rest_pose_synced, model + " final wheel pose cached")
		check(body.spec.hatch == (model == "Hatch") and body.spec.offroad == (model == "Offroad"), model + " spec")
		check(body.collision_layer == 16 and body.collision_mask == 27, model + " layers")
		check(body.wheels.size() == 4 and body.wheels.all(func(w): return w.grounded and w.ray.collision_mask == 32 and w.surface == "dry"), model + " wheel support")
		check(adapter.can_transition() and body.position.distance_to(PARKING.PROFILES[model].bay) < 0.3, model + " parked")
		check(adapter.view.steering_wheel.position.is_equal_approx(PARKING.PROFILES[model].steering), model + " steering marker")
		check(is_equal_approx(body.road_wetness, 0.7) and is_equal_approx(adapter.view.paint.get_shader_parameter("wetness"), 0.7), model + " wet tires and paint")
		var wrong_profile := SPORT_PROFILE.new()
		wrong_profile.allow_unvalidated = true
		check(not adapter.install_profile(wrong_profile) and not adapter.has_seat(), model + " rejects Sport profile")
		check(not adapter.is_occupied() and not adapter.submit_drive_command(actor, 0, 1, 0), model + " no input owner")
		body.apply_central_impulse(Vector3.RIGHT * body.mass * 3.0)
	for i in 20:
		await physics_frame
	for model: String in parking.cars:
		var body: RigidBody3D = parking.cars[model].body
		check(not body.sleeping and body.position.x > PARKING.PROFILES[model].bay.x + 0.1, model + " responds to impulse")
		check(not parking.cars[model].view._rest_pose_synced, model + " wheel animation resumed")
	parking.reset_cars()
	for i in 180:
		await physics_frame
	for model: String in parking.cars:
		var adapter: Node3D = parking.cars[model]
		check(adapter.can_transition() and adapter.body.position.distance_to(PARKING.PROFILES[model].bay) < 0.3, model + " reset after impact")
		check(adapter.body.sleeping, model + " returns to sleep")
	# Hit the side of the sleeping chassis with a loose prop, without
	# calling any method on the vehicle to wake it.
	var prop := RigidBody3D.new()
	prop.collision_layer = 8
	prop.collision_mask = 16
	prop.mass = 100
	prop.gravity_scale = 0.0
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	prop.add_child(shape)
	prop.position = parking.cars.Hatch.body.position + Vector3(-2.2, 0.8, 0)
	scene.add_child(prop)
	prop.linear_velocity = Vector3.RIGHT * 8.0
	for i in 18:
		await physics_frame
	check(not parking.cars.Hatch.body.sleeping, "Contact wakes Hatch")
	check(parking.cars.Offroad.body.sleeping, "Unhit Offroad stays asleep")
	parking.reset_cars()
	for i in 3:
		await physics_frame
	check(not parking.cars.Offroad.body.sleeping and parking.cars.Offroad.body.pending_reset == null, "Reset wakes sleeping chassis")
	print("RIVERSIDE PARKING ", checks - failures, "/", checks)
	scene.queue_free()
	await process_frame
	await process_frame
	quit(int(failures > 0))
