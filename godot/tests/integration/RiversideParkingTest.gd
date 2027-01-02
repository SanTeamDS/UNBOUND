extends SceneTree

const PARKING = preload("res://game/interaction/RiversideParking.gd")
const SPORT_PROFILE = preload("res://game/interaction/SportSeatProfile.gd")
var failures := 0
var checks := 0
var rc12 := "--rc12" in OS.get_cmdline_user_args()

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
	parking.setup(rc12)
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
		var pose: Transform3D = adapter.body.global_transform
		pose.origin.z -= 0.8
		adapter.reset_at(pose)
	for i in 300:
		await physics_frame
	for model: String in parking.cars:
		var body: RigidBody3D = parking.cars[model].body
		check(absf(body.position.z - PARKING.PROFILES[model].bay.z + 0.8) < 0.05, model + " settled outside its bay")
		check(body.wheels.all(func(w): return w.grounded and w.load_n > 0.0), model + " outside its bay has four loaded wheels")
		check(body.sleeping and not body.freeze, model + " sleeps dynamically outside its bay")
	var offroad: Node3D = parking.cars.Offroad
	check(offroad.claim_driver(actor) and not offroad.body.sleeping, "Driver claim wakes Offroad outside its bay")
	for i in 90:
		await physics_frame
	check(offroad.is_occupied() and not offroad.body.sleeping, "Occupied Offroad stays awake at rest")
	check(offroad.release_driver(actor), "Offroad driver releases command ownership")
	for i in 180:
		await physics_frame
	check(offroad.body.sleeping, "Offroad sleeps again after driver releases it")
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
	check(not parking.cars.Hatch.body.sleeping, "Contact wakes Hatch outside its bay")
	check(parking.cars.Offroad.body.sleeping, "Unhit Offroad stays asleep")
	parking.reset_cars()
	for i in 3:
		await physics_frame
	check(not parking.cars.Offroad.body.sleeping and parking.cars.Offroad.body.pending_reset == null, "Reset wakes sleeping chassis")
	scene.queue_free()
	await process_frame
	await check_unreliable_support()
	print("RIVERSIDE PARKING ", checks - failures, "/", checks)
	await process_frame
	quit(int(failures > 0))

func check_braking(parking: Node3D) -> void:
	var reference_paths := {}
	var reference_wheels := {}
	for sleep_enabled: bool in [false, true]:
		parking.set_physics_process(false)
		parking.reset_cars()
		for adapter in parking.cars.values():
			adapter.body.can_sleep = false
		for i in 180:
			await physics_frame
		parking.set_physics_process(sleep_enabled)
		var paths := {}
		for model: String in parking.cars:
			var body: RigidBody3D = parking.cars[model].body
			body.can_sleep = sleep_enabled
			paths[model] = PackedVector3Array([body.position])
			body.apply_central_impulse(Vector3.FORWARD * body.mass * 4.0)
		for i in 240:
			await physics_frame
			for model: String in parking.cars:
				paths[model].append(parking.cars[model].body.position)
		for model: String in parking.cars:
			var body: RigidBody3D = parking.cars[model].body
			var wheel_centers := PackedVector3Array()
			for wheel in body.wheels:
				wheel_centers.append(wheel.node.global_position)
			var path: PackedVector3Array = paths[model]
			check(path.size() == 241, model + " braking trace has one sample per tick")
			var distance := path[0].distance_to(path[-1])
			check(distance > 0.3 and body.linear_velocity.length() < 0.001, model + " brakes to rest outside its bay")
			if not sleep_enabled:
				reference_paths[model] = path
				reference_wheels[model] = wheel_centers
				continue
			var path_error := 0.0
			for i in path.size():
				path_error = maxf(path_error, path[i].distance_to(reference_paths[model][i]))
			var wheel_error := 0.0
			for i in wheel_centers.size():
				wheel_error = maxf(wheel_error, wheel_centers[i].distance_to(reference_wheels[model][i]))
			print("PARKING BRAKE ", model, " distance_m=", distance, " max_path_error_m=", path_error, " max_wheel_error_m=", wheel_error)
			check(path_error < 0.005 and wheel_error < 0.005, model + " braking path and final wheel centers agree with awake control")

func add_road_slab(scene: Node3D, slab: StaticBody3D) -> CollisionShape3D:
	slab.collision_layer = 1 | 32
	slab.collision_mask = 0
	slab.position = Vector3(7.5, -0.5, 16.2)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(20, 1, 20)
	collider.shape = shape
	slab.add_child(collider)
	scene.add_child(slab)
	return collider

func check_unreliable_support() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var slab := StaticBody3D.new()
	var collider := add_road_slab(scene, slab)
	var parking := PARKING.new()
	scene.add_child(parking)
	parking.setup(rc12)
	await check_braking(parking)
	parking.reset_cars()
	for i in 180:
		await physics_frame
	var hatch: RigidBody3D = parking.cars.Hatch.body
	var offroad: RigidBody3D = parking.cars.Offroad.body
	check(hatch.sleeping and offroad.sleeping, "Both chassis sleep on a level slab before support removal")
	var supported_height := hatch.position.y
	collider.set_deferred("disabled", true)
	for i in 30:
		await physics_frame
	check(not hatch.sleeping and not offroad.sleeping, "Disabling wheel support wakes both chassis")
	check(hatch.position.y < supported_height - 0.2 and hatch.wheels.all(func(w): return not w.grounded), "Airborne Hatch falls without wheel support")
	slab.queue_free()
	await process_frame

	var platform := AnimatableBody3D.new()
	add_road_slab(scene, platform)
	parking.reset_cars()
	for i in 180:
		await physics_frame
	check(hatch.wheels.all(func(w): return w.grounded and w.load_n > 0.0), "Animatable platform carries all Hatch wheels")
	check(not hatch.sleeping and not offroad.sleeping, "Chassis stay awake on a temporarily stationary platform")
	var slept_on_platform := false
	for i in 90:
		platform.position.x += 0.001
		await physics_frame
		slept_on_platform = slept_on_platform or hatch.sleeping or offroad.sleeping
	check(not slept_on_platform, "Chassis stay awake while the level platform moves")
	platform.queue_free()
	await process_frame

	var slope := StaticBody3D.new()
	add_road_slab(scene, slope)
	slope.rotation_degrees.z = 1.5
	for model: String in parking.cars:
		var local_x: float = PARKING.PROFILES[model].bay.x - slope.position.x
		var origin := slope.to_global(Vector3(local_x, 0.62, 0.0))
		parking.cars[model].reset_at(Transform3D(slope.global_basis, origin))
	for i in 180:
		await physics_frame
	var slope_normal_y := slope.global_basis.y.y
	check(hatch.wheels.all(func(w): return w.grounded and absf(w.normal.y - slope_normal_y) < 0.0001), "Hatch has four wheel contacts on the 1.5 degree slope")
	check(not hatch.sleeping and not offroad.sleeping, "Chassis stay awake on the slope")
	scene.queue_free()
	await process_frame
