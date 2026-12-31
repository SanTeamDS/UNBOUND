extends SceneTree
## The T1 metric fixture remains; T2 now checks the true outline and measured elevations.
const Terrain = preload("res://game/world/TomskFlat.gd")
var failures := 0
var checks := 0
func _initialize() -> void: run.call_deferred()
func ticks(n: int) -> void:
	for i in n: await physics_frame
func check(ok: bool, label: String) -> void:
	checks+=1
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures+=1
func v3(p:Vector2) -> Vector3: return Vector3(p.x,0,p.y)
func probe(w: Node3D,p:Vector3,mask:int) -> Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(p.x,300,p.z),Vector3(p.x,-20,p.z),mask))
func run() -> void:
	var w = preload("res://game/World.tscn").instantiate()
	root.add_child(w); current_scene=w
	await ticks(55)
	w.select_map(w.MAPS.find("Томск"),false,true)
	await ticks(85)
	var t: Terrain = w.tomsk
	check(t!=null and not w.get_node("Floor").visible and w.get_node("Floor").collision_layer==0,"no flat floor")
	if not t: quit(1);return
	var ne:=Terrain.from_projected(9217.921285,10647.122078)
	check(Vector2(ne.x,-ne.z).distance_to(Terrain.SIZE/2)<0.002,"T1 projection / metric extent unchanged")
	check(Terrain.from_projected(1000,0).distance_to(Terrain.from_projected(0,0))==1000,"1 km remains 1000 m")
	var river:=Vector3(-3308,0,-1783)
	var east:=Vector3(4270,0,-1)
	check(t.height_at(east)-t.height_at(river)>85.0,"measured relief: east plateau above Tom floodplain")
	check(not Terrain.outside(Vector3.ZERO) and w.player.grounded and w.car.wheels.all(func(a):return a.grounded),"spawn / foot and four wheels supported")
	w.set_physics_process(false)
	var pairs: PackedVector2Array=Terrain.BOUNDARY.probes
	for i in range(0,pairs.size(),2):
		var inside:=v3(pairs[i]); var outside:=v3(pairs[i+1])
		t.prepare_focus(inside,inside); await ticks(2)
		check(not Terrain.outside(inside) and Terrain.outside(outside),"outline containment pair %d"%i)
		var good:=true
		for mask in [1,32]:
			var h:=probe(w,inside,mask)
			good=good and h.get("collider")==t and absf(float(h.get("position",Vector3.ZERO).y)-t.height_at(inside))<0.035
			good=good and probe(w,outside,mask).is_empty()
		check(good,"clipped edge supports inside only, masks 1/32, pair %d"%i)
	check(Terrain.outside(ne-Vector3(20,0,-20)) and probe(w,ne-Vector3(20,0,-20),32).is_empty(),"bounding rectangle corner is not land")
	w.set_physics_process(true)
	w.reset()
	await ticks(95)
	# Drive the actual Sport across a sector seam with the normal adapter/engine.
	# No forced pose, linear velocity or vertical correction during the drive.
	var seam_x:=Terrain.corner(Vector2i(20,20)).x
	for direction in [1,-1]:
		var start:=Vector3(seam_x-direction*5.0,0,0)
		t.prepare_focus(start,start)
		start.y=t.height_at(start)+0.15
		w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,-direction*PI/2.0),start))
		await ticks(35)
		var adapter=w.session.car
		var owner_ok:bool=adapter.claim_driver(w)
		var neutral_ok:bool=adapter.submit_drive_command(w,0,0,0,0)
		check(owner_ok and neutral_ok,"driving authority / neutral release")
		var crossed:=false
		var worst:=0.0
		var all_lost:=false
		for step in 200:
			adapter.submit_drive_command(w,0.0,0.70,0.0,0.0)
			await physics_frame
			var p:Vector3=w.car.position
			crossed=crossed or (p.x-seam_x)*direction>1.0
			worst=maxf(worst,absf(p.y-t.height_at(p)))
			if w.car.wheels.all(func(a):return not a.grounded): all_lost=true
			if crossed:break
		adapter.release_driver(w)
		print("SEAM dx=",w.car.position.x-start.x," speed=",w.car.linear_velocity.length()," gear=",w.car.gear)
		check(crossed and worst<0.65 and not all_lost,"rolling seam direction %s, max body/terrain delta %.3f, crossed=%s, lost=%s"%[direction,worst,crossed,all_lost])
	var off:=v3(pairs[1]); off.y=t.height_at(off)+0.25
	w.car.reset_vehicle(Transform3D(Basis.IDENTITY,off)); await ticks(80)
	check(Vector2(w.car.position.x,w.car.position.z).length()<2.5 and w.car.wheels.all(func(a):return a.grounded),"vehicle outside polygon returns safely")
	w.player.reset_to(off); await ticks(80)
	check(Vector2(w.player.position.x,w.player.position.z).length()<5.0 and w.player.grounded,"foot outside polygon returns safely")
	w.select_map(1); await ticks(60)
	check(w.tomsk==null and not w.has_node("TomskTerrain") and w.get_node("Floor").collision_layer==33,"map unload and standard floor restoration")
	w.vehicle_audio.bind_vehicle(null)
	w.queue_free()
	for i in 40: OS.delay_msec(9); await process_frame
	print("TOMSK_T2 checks=",checks," failures=",failures)
	quit(failures)
