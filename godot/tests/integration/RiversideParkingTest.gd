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
	for i in 120:
		await physics_frame
	check(parking.cars.size() == 2, "Two parked models")
	parking.set_wetness(0.7)
	for model: String in ["Hatch", "Offroad"]:
		var adapter: Node3D = parking.cars[model]
		var body: RigidBody3D = adapter.body
		check(body.spec.hatch == (model == "Hatch") and body.spec.offroad == (model == "Offroad"), model + " spec")
		check(body.collision_layer == 16 and body.collision_mask == 27, model + " layers")
		check(body.wheels.size() == 4 and body.wheels.all(func(w): return w.grounded and w.ray.collision_mask == 32 and w.surface == "dry"), model + " wheel support")
		check(adapter.can_transition() and body.position.distance_to(PARKING.PROFILES[model].bay) < 0.3, model + " parked")
		check(adapter.view.steering_wheel.position.is_equal_approx(PARKING.PROFILES[model].steering), model + " steering marker")
		check(is_equal_approx(body.road_wetness, 0.7) and is_equal_approx(adapter.view.paint.get_shader_parameter("wetness"), 0.7), model + " wet tires and paint")
		var wrong_profile := SPORT_PROFILE.new()
		wrong_profile.allow_unvalidated = true
		check(not adapter.install_profile(wrong_profile) and adapter.has_seat() and adapter.uses_static_transfer(), model + " rejects Sport profile")
		check(not adapter.is_occupied() and not adapter.submit_drive_command(actor, 0, 1, 0), model + " no input owner")
		body.apply_central_impulse(Vector3.RIGHT * body.mass * 3.0)
	for i in 20:
		await physics_frame
	parking.reset_cars()
	for i in 120:
		await physics_frame
	for model: String in parking.cars:
		var adapter: Node3D = parking.cars[model]
		check(adapter.can_transition() and adapter.body.position.distance_to(PARKING.PROFILES[model].bay) < 0.3, model + " reset after impact")
	print("RIVERSIDE PARKING ", checks - failures, "/", checks)
	scene.queue_free()
	await process_frame
	await process_frame
	quit(int(failures > 0))
