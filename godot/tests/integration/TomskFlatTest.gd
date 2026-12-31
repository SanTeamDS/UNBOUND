extends SceneTree

const Flat = preload("res://game/world/TomskFlat.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func ticks(n: int) -> void:
	for i in n:
		await physics_frame

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func run() -> void:
	var world = preload("res://game/World.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	await ticks(60)
	world.open_maps()
	world.radial.choose(world.MAPS.find("Томск"))
	await ticks(60)
	check(world.tomsk != null and not world.get_node("Floor").visible and world.get_node("Floor").collision_layer == 0, "isolated floor")
	var corner := Flat.from_projected(9217.921285, 10647.122078)
	check(Vector2(corner.x, -corner.z).distance_to(Flat.SIZE / 2) < 0.002, "NE extent")
	check(Flat.from_projected(0, 0).distance_to(Flat.from_projected(1000, 0)) == 1000, "1 km scale")
	for x in [-1, 1]:
		for z in [-1, 1]:
			var p := Vector3(x * (corner.x - 12), 0.15, z * (-corner.z - 12))
			world.car.reset_vehicle(Transform3D(Basis.IDENTITY, p))
			world.player.reset_to(p + Vector3.LEFT * 3)
			await ticks(75)
			check(world.car.position.distance_to(p) < 1 and world.car.wheels.all(func(w): return w.grounded), "wheels %s" % p)
			check(world.player.grounded and world.player.position.distance_to(p) < 4, "foot %s" % p)
			var space = world.get_world_3d().direct_space_state
			for mask in [1, 32]:
				var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 5, p + Vector3.DOWN * 5, mask)
				var hit: Dictionary = space.intersect_ray(ray)
				check(hit.get("collider") == world.tomsk and absf(hit.position.y) < 0.002, "support %d at zero" % mask)
	world.car.reset_vehicle(Transform3D(Basis.IDENTITY, Vector3(corner.x + 1, 0.15, 0)))
	await ticks(60)
	check(world.car.position.length() < 1 and world.player.grounded, "vehicle boundary reset")
	world.player.reset_to(Vector3(0, 0.15, corner.z - 1))
	await ticks(60)
	check(world.player.position.length() < 4 and world.player.grounded, "foot boundary reset")
	world.select_map(1)
	await ticks(60)
	check(not world.has_node("TomskFlat") and world.get_node("Floor").collision_layer == 33, "unload")
	world.vehicle_audio.bind_vehicle(null)
	world.queue_free()
	# Allow the audio mixer to release the vehicle streams in wall time.
	for i in 40:
		OS.delay_msec(9)
		await process_frame
	quit(failures)
