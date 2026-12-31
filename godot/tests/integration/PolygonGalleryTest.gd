extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()

func ticks(count:int) -> void:
	for i in count: await physics_frame

func check(ok:bool, title:String) -> void:
	print("PASS " if ok else "FAIL ",title)
	if not ok: failures += 1

func run() -> void:
	for model in 3:
		var world := preload("res://game/World.tscn").instantiate()
		world.hatch = model == 1
		world.offroad = model == 2
		set_meta("resume_map",2)
		root.add_child(world)
		current_scene = world
		await ticks(90)
		var g = world.gallery
		check(g.parking.cars.size()==2 and not g.parking.cars.has(g.MODELS[model]),"three distinct cars, active %s" % g.MODELS[model])
		for parked in g.parking.cars.values():
			check(parked.body.wheels.all(func(w): return w.grounded) and not parked.is_occupied(),"parked wheels and ownership")
		if model==0:
			check_architecture(world,g.architecture)
			await check_street(world,g)
			check(g.district.target_nodes.size()>0 and g.district.district.props>10,"targets and props")
			check(g.maps.size()>=68,"textures: %d" % g.maps.size())
			world.player.reset_to(Vector3(15,.1,-8))
			await ticks(5)
			world.interact()
			check(g.page==1,"page action")
			for i in ceili(g.maps.size()/6.0):
				g.interact("Далее",world.menu)
				check(g.panels[0].albedo_texture!=null,"panel %d" % g.page)
			world.player.reset_to(Vector3(5,.1,-8.5))
			await ticks(5)
			world.interact()
			await ticks(50)
			check(g.mode==1 and g.rigs[0]._last_mode==1 and g.denim.skeleton.get_bone_count()==55,"paired character poses")
			var space = world.get_world_3d().direct_space_state
			for i in 10:
				var p := Vector3(100+i*12,18,-84)
				var hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(p,p+Vector3.DOWN*20,32))
				check(not hit.is_empty() and hit.position.y>.1,"ramp %d" % i)
			for i in 14:
				var ledge = g.practice.get_node("Ledge_%d" % i)
				check(ledge.collision_layer==1,"ledge %d" % i)
			world.player.reset_to(Vector3(4,.1,0))
			await ticks(8)
			world.interact()
			await ticks(150)
			check(not world.menu.visible and world.session.state=="drive" and world.car==g.parking.cars.Hatch.body,"Board existing Hatch without settings")
			paused=false
		world.queue_free()
		await process_frame
	print("POLYGON failures ",failures)
	quit(failures)

func check_architecture(world, section) -> void:
	var space = world.get_world_3d().direct_space_state
	var tops := [Vector3(-77,20,106),Vector3(70,20,106)]
	for h in section.HOUSES:
		tops.append(Vector3(h[0],20,h[1]))
	for p in tops:
		var ray := PhysicsRayQueryParameters3D.create(p,p+Vector3.DOWN*18,1)
		var hit:Dictionary = space.intersect_ray(ray)
		check(hit.get("collider")==section.static_world,"standalone building %s" % p)
	for i in 8:
		for p in [Vector3(-5.5-i*4,1.08,16),Vector3(-5.5-i*4,2.13,16),Vector3(-5.5-i*4,1.45,26)]:
			var ray := PhysicsRayQueryParameters3D.create(p+Vector3.FORWARD,p+Vector3.BACK,1)
			var hit:Dictionary = space.intersect_ray(ray)
			check(hit.get("collider")==section.static_world,"display %s" % p)
	for x in [0,12]:
		var ray := PhysicsRayQueryParameters3D.create(Vector3(x,1,88.1),Vector3(x,-1,88.1),32)
		var hit:Dictionary = space.intersect_ray(ray)
		check(not hit.is_empty() and absf(hit.position.y-(.116 if x else 0.0))<.002,"pavement and driveway %d" % x)
	check(section.static_world.collision_layer==1,"architecture excluded from wheel support")

func check_street(world, g) -> void:
	var counts := {}
	var bin:RigidBody3D
	for item in g.street.get_children():
		if item is RigidBody3D:
			counts[item.kind] = counts.get(item.kind,0)+1
			if item.kind=="bin": bin=item
			check((item.collision_layer & 32)==0,"no wheel support on "+item.name)
	check(counts=={"bin":2,"cone":2,"crate":4,"bike":2,"pallet":1,"lamp":2},"street inventory")
	var space = world.get_world_3d().direct_space_state
	for p in [Vector3(-9,2,-6),Vector3(-14,4,-6),Vector3(-22,2,-6),Vector3(-27,2,-6)]:
		var ray := PhysicsRayQueryParameters3D.create(p,Vector3(p.x,.2,p.z),1)
		check(not space.intersect_ray(ray).is_empty(),"street collision %s" % p)
	if bin:
		var start := bin.position
		bin.apply_central_impulse(Vector3.BACK*48)
		await ticks(30)
		check(bin.position.distance_to(start)>.3,"push bin")
		g.reset_street()
		await ticks(30)
		check(bin.position.distance_to(start)<.1,"return bin")
	var post = g.street.get_node("lamp_00")
	post.receive_vehicle_impact(1500,Vector3.RIGHT*900,Vector3.RIGHT*9,post.global_position+Vector3.UP)
	await ticks(5)
	check(post.broken and not post.lantern.visible,"breakaway street lamp")
	world.reset()
	await ticks(12)
	check(not g.street.get_node("lamp_00").broken,"replace lamp on reset")
