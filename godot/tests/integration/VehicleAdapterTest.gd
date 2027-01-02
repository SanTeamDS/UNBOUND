extends SceneTree
## Jolt integration test for actual target Sport scene/controller; no mock wheels.
const Adapter = preload("res://game/interaction/VehicleAdapter.gd")
const Sport = preload("res://vehicles/unbound/core/Sport.tscn")
var checks := 0
var failures := 0
var vehicle: RigidBody3D
var adapter: Node3D
var scene: Node3D
var owner: Node
var stranger: Node
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL "), label)
	if not ok:
		failures += 1
func ticks(count: int) -> void:
	for i in count:
		await physics_frame
func road() -> void:
	var floor := StaticBody3D.new()
	floor.collision_layer = 1 | 32
	floor.collision_mask = 0
	floor.set_meta("surface","dry")
	floor.position.y = -0.5
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(100,1,100)
	floor.add_child(shape)
	scene.add_child(floor)
func run() -> void:
	print("engine=",Engine.get_version_info().string," physics=",ProjectSettings.get_setting("physics/3d/physics_engine"), " hz=",Engine.physics_ticks_per_second)
	scene = Node3D.new()
	root.add_child(scene)
	road()
	vehicle = Sport.instantiate()
	Adapter.configure_body(vehicle)
	vehicle.position.y = 0.1
	scene.add_child(vehicle)
	adapter = Adapter.new()
	vehicle.add_child(adapter)
	adapter.bind(vehicle)
	owner = Node.new()
	scene.add_child(owner)
	stranger = Node.new()
	scene.add_child(stranger)
	await ticks(60)
	check(vehicle.collision_layer==16 and vehicle.collision_mask==27, "dedicated chassis world/player/prop/vehicle layers")
	var all_support := true
	for wheel in vehicle.wheels: all_support = all_support and wheel.ray.collision_mask==32 and wheel.grounded and wheel.surface=="dry"
	check(all_support,"actual four suspension rays use support bit32 only and find dry floor")
	check(not adapter.has_seat() and not adapter.get_anchor("seat_driver").origin.is_finite(), "no fake seat/anchor")
	var parked_pos := vehicle.position
	check(not adapter.submit_drive_command(stranger,0.0,1.0,0.0,0.0), "unclaimed command rejected")
	await ticks(60)
	check(vehicle.position.distance_to(parked_pos)<0.03 and absf(adapter.get_speed_mps())<0.03,"parked real chassis holds")
	check(adapter.claim_driver(owner) and not adapter.claim_driver(stranger),"single owner")
	check(not adapter.submit_drive_command(owner,0.0,1.0,0.0,0.0),"held gas requires neutral after transfer")
	check(adapter.submit_drive_command(owner,0,0,0,0),"owner neutral release")
	check(not adapter.submit_drive_command(stranger,0,1,0,0),"foreign command rejected")
	adapter.submit_drive_command(owner,0,1,1,0)
	await ticks(60)
	check(vehicle.wheels[2].omega > 10 and absf(adapter.get_speed_mps()) < 0.1, "held pedals spin rear axle at rest")
	adapter.submit_drive_command(owner,0,0,1,0)
	await ticks(45)
	check(vehicle.gear > 0 and absf(vehicle.wheels[2].omega) < 1, "lifting gas stops burnout without reverse")
	adapter.submit_drive_command(owner,0,0,0,0)
	check(adapter.submit_drive_command(owner,0,1,0,0),"owner normal gas")
	await ticks(100)
	check(adapter.get_speed_mps()>2.0 and float(adapter.get_telemetry().speed_kmh)>7.2,"actual new RigidBody accelerates")
	check(adapter.submit_drive_command(owner,0,0,1,0),"brake")
	await ticks(150)
	check(absf(adapter.get_speed_mps())<0.25 and int(vehicle.gear)>0,"held brake stops without reversing")
	check(adapter.submit_drive_command(owner,0,0,0,0),"release brake")
	await ticks(2)
	for direction in [1,-1]:
		if direction < 0:
			check(adapter.submit_drive_command(owner,0,0,1,0) and int(vehicle.gear)<0,"new brake press selects native reverse")
		var stable := true
		for i in 12:
			adapter.submit_drive_command(owner,0,1,1,0)
			await ticks(1)
			stable = stable and signi(vehicle.gear) == direction and vehicle.service == 1 and vehicle.drive == 0
		check(stable,"conflicting pedals hold brake and preserve direction %s" % direction)
		adapter.submit_drive_command(owner,0,0,0,0)
	adapter.submit_drive_command(owner,0,0,1,0)
	await ticks(100)
	check(adapter.get_speed_mps()<-1.0,"native reverse moves backwards")
	check(adapter.submit_drive_command(owner,0,1,0,0),"forward request brakes in reverse")
	await ticks(160)
	check(int(vehicle.gear)>0 and adapter.get_speed_mps()>1.0,"native forward recovery")
	adapter.set_modal(true)
	check(not adapter.submit_drive_command(owner,0,1,0,0),"modal rejects commands")
	await ticks(160)
	check(absf(adapter.get_speed_mps())<0.25,"no stale throttle after modal")
	adapter.set_modal(false)
	check(not adapter.submit_drive_command(owner,0,1,0,0),"resume requires release")
	check(adapter.submit_drive_command(owner,0,0,0,0),"neutral after modal")
	check(not adapter.submit_drive_command(owner,NAN,0,0,0),"nonfinite input fail-safe")
	check(not adapter.release_driver(stranger) and adapter.release_driver(owner),"owner-only release")
	await ticks(20)
	adapter.reset_at(Transform3D(Basis.IDENTITY, Vector3(2,0.1,3)))
	await ticks(80)
	check(not adapter.is_occupied() and absf(adapter.get_speed_mps())<0.04 and Vector2(vehicle.position.x-2,vehicle.position.z-3).length()<0.03,"native reset and park")
	# Place real dynamic prop in wheel ray volume and verify support remains road.
	var prop := RigidBody3D.new()
	prop.collision_layer = 8
	prop.collision_mask = 1|16
	prop.freeze = true
	var box := CollisionShape3D.new(); box.shape = BoxShape3D.new(); box.shape.size = Vector3(0.15,0.15,0.15)
	prop.add_child(box)
	prop.position = vehicle.to_global(Vector3(vehicle.wheels[0].rest.x,0.09,vehicle.wheels[0].rest.z))
	scene.add_child(prop)
	await ticks(4)
	check(vehicle.wheels[0].surface=="dry" and vehicle.wheels[0].ray.collision_mask==32,"dynamic prop is not suspension road support")
	print("VehicleAdapter checks ",checks,", failures ",failures)
	quit(failures)
