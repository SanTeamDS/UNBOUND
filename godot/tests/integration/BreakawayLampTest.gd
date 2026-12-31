extends SceneTree
## Actual Jolt chassis contact, without synthetic calls to the lamp.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var world = load("res://game/World.tscn").instantiate()
	root.add_child(world)
	world.vehicle_audio.bind_vehicle(null)
	for i in 45:
		await physics_frame
	var district = world.city.district
	var post = district.get_node("lamp_00")
	district.apply_weather_state(true, 0.0, 0.0)
	district.set_lamps_enabled(true)
	var actors := preload("res://game/services/WetRoadActors.gd").new()
	var meshes: Array[PackedVector3Array] = []
	var colors := PackedColorArray()
	actors.capture(world, meshes, colors)
	var slot := actors.parts.find(post)
	var reflective := slot >= 0 and slot < actors._reflective_parts and not meshes[slot].is_empty()
	var lit: bool = post.lantern.visible
	var car: RigidBody3D = world.car
	var start := Vector3(post.position.x, car.global_position.y, post.position.z + 5.0)
	car.global_transform = Transform3D(Basis.IDENTITY, start)
	car.linear_velocity = Vector3(0,0,-15)
	car.angular_velocity = Vector3.ZERO
	car.sleeping = false
	for i in 60:
		await physics_frame
	district.set_lamps_enabled(false)
	district.set_lamps_enabled(true)
	print("Jolt impact ",post.impact_speed," impulse ",post.impact_impulse," broken ",post.broken," car ",car.position," post ",post.position)
	actors.snapshot()
	var ok: bool = reflective and lit and post.broken and not post.freeze and post.collision_layer == 8
	ok = ok and not post.lantern.visible and district.street.disabled.has(0) and district.street.disabled.size() == 1
	ok = ok and district.street.halos.multimesh.visible_instance_count == 5
	print("Lamp reflected ", reflective, " initially lit ", lit, " checks ", ok)
	world.queue_free()
	await process_frame
	quit(0 if ok else 1)
