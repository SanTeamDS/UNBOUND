extends SceneTree
## T3 production map entry, real surface layers, shore join and safe water/bridge semantics.
const Terrain=preload("res://game/world/TomskFlat.gd")
const Island=preload("res://game/world/TomskIsland.gd")
var failures:=0
var checks:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func v3(p:Vector2)->Vector3:return Vector3(p.x,0,p.y)
func ray(w:Node3D,p:Vector3,mask:int=32)->Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(p.x,300,p.z),Vector3(p.x,-20,p.z),mask))
func run()->void:
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	await ticks(55)
	w.open_maps()
	w.radial.choose(w.MAPS.find("Томск"))
	await ticks(95)
	var t:Island=w.tomsk as Island
	check(t!=null and w.map_index==3 and w.get_node("Floor").collision_layer==0,"actual radial Tomsk entry now loads T3; no rectangular floor")
	if not t:quit(1);return
	check(not t.unsafe_position(w.player.position) and not t.unsafe_position(w.car.position) and w.player.grounded and w.car.wheels.all(func(a):return a.grounded),"dry spawn, all supports")
	var dry:=Terrain.new()
	w.set_physics_process(false)
	var intact:=true
	for point in [Vector3.ZERO,Vector3(2368,0,1509),Vector3(4270,0,-1),Vector3(-1200,0,2000),Vector3(5400,0,8800)]:
		t.prepare_focus(point,point);await ticks(2)
		if t.water_contains(point):continue
		var h:=ray(w,point)
		intact=intact and absf(t.height_at(point)-dry.height_at(point))<0.00001
		intact=intact and h.get("collider")==t and absf(float(h.get("position",Vector3.INF).y)-t.height_at(point))<0.035
	check(intact,"unchanged measured dry T2 and physical south neck")
	dry.free()
	var inland:=[Vector3(-3280,0,-2533),Vector3(1931,0,956)]
	var water_ok:=true
	var distinct:=[]
	for p:Vector3 in inland:
		t.prepare_focus(p,p);await ticks(2)
		var level:=t.water_height_at(p)
		distinct.append(level)
		var at:=Vector3(p.x,level,p.z)
		var bridge:=Vector3(p.x,level+6.0,p.z)
		check(t.water_contains(p) and not is_nan(level) and level>Island.SEA and t.unsafe_position(at),"mapped river water and immersion guard at "+str(p))
		check(not t.unsafe_position(bridge) and absf(t.fall_reference(bridge)-level)<0.001,"future raised bridge position does not reset over mapped XZ")
		for mask in [1,32]:water_ok=water_ok and ray(w,p,mask).is_empty()
	check(water_ok and distinct.size()==2 and absf(float(distinct[0])-float(distinct[1]))>5.0,"Tom and Ushaika distinct elevation; no water floor on either support layer")
	var wet_ok:=true
	var wet_count:=0
	for p2:Vector2 in Island.ISLAND.wet_probes:
		var p:=v3(p2)
		t.prepare_focus(p,p);await ticks(2)
		var h:=t.water_height_at(p)
		wet_ok=wet_ok and t.water_contains(p) and not is_nan(h)
		for mask in [1,32]:
			var hit:=ray(w,p,mask)
			# Visible dry bank may project into the mapped wet polygon. A hit
			# above the water surface is real exposed land, never underwater support.
			wet_ok=wet_ok and (hit.is_empty() or float(hit.position.y)>h-0.01)
		wet_count+=1
	check(wet_ok and wet_count>=10,"mapped wet areas, local surfaces/no false traction, %d fixture points"%wet_count)
	# Exposed river-bank triangles inside mapped wet polygons have actual Jolt
	# support; below-water triangles were removed in the offline bake.
	var bank_ok:=false
	for i in range(0,t._bank.size(),3):
		var p:Vector3=(t._bank[i]+t._bank[i+1]+t._bank[i+2])/3.0
		if not t.water_contains(p):continue
		var level:=t.water_height_at(p)
		if is_nan(level) or p.y<level+0.65:continue
		t.prepare_focus(p,p);await ticks(2)
		var h:=ray(w,p)
		bank_ok=not h.is_empty() and absf(float(h.get("position",Vector3.INF).y)-t.height_at(p))<0.045 and not t.unsafe_position(p)
		if bank_ok:break
	check(bank_ok,"exposed river bank has physical support; submerged bank is absent")
	# Outward normal at a verified low dry OSM edge. Exact T2 collar join,
	# intermediate slope and final sea edge are physically supported up to shore.
	var base:=Vector3(-5357.2,0,39.0)
	var normal:=Vector3(-0.886,0,0.464).normalized()
	var seam_ok:=true
	var max_error:=0.0
	for distance:float in [-2.2,2.2,20.0,56.0,85.0,103.0]:
		var p:=base+normal*distance
		t.prepare_focus(p,p);await ticks(2)
		var terrain_y:=t.height_at(p)
		var hits:=[ray(w,p,1),ray(w,p,32)]
		var good:=not t.water_contains(p) and not t.unsafe_position(Vector3(p.x,terrain_y,p.z))
		for h:Dictionary in hits:
			good=good and not h.is_empty()
			if not h.is_empty():max_error=maxf(max_error,absf(float(h.position.y)-terrain_y))
		seam_ok=seam_ok and good
		print("SHORE d=",distance," h=",terrain_y," support=",good)
	check(seam_ok and max_error<0.045,"continuous original/coast join on both masks, max ray/height_at %.4f m"%max_error)
	var sea:=base+normal*155.0
	t.prepare_focus(sea,sea);await ticks(2)
	check(t.unsafe_position(sea) and t.water_height_at(sea)==Island.SEA and ray(w,sea,1).is_empty() and ray(w,sea,32).is_empty(),"exterior sea level is explicit, never a road collider")
	w.set_physics_process(true)
	# Place on the new gentle shore. Normal simulation/standing, no hidden floor.
	var dry_shore:=base+normal*72.0
	var foot:=dry_shore+Vector3(4,0,3)
	dry_shore.y=t.height_at(dry_shore)+0.15;foot.y=t.height_at(foot)+0.15
	t.prepare_focus(foot,dry_shore)
	w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,0.15),dry_shore));w.player.reset_to(foot)
	await ticks(90)
	check(w.player.grounded and w.car.wheels.all(func(a):return a.grounded) and w.car.position.distance_to(dry_shore)<15 and w.player.position.distance_to(foot)<12,"stand on the actual exterior bank")
	# Actual Sport drive from measured T2 ground over the original city edge
	# onto the new collar; no forced pose or velocity while crossing.
	var start:=base-normal*6.0
	start.y=t.height_at(start)+0.15
	t.prepare_focus(w.player.position,start)
	var yaw:=atan2(-normal.x,-normal.z)
	w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,yaw),start))
	await ticks(35)
	var adapter=w.session.car
	var authority:bool=adapter.claim_driver(w)
	var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0)
	var crossed:=false
	var lost:=false
	var worst:=0.0
	for step in 230:
		adapter.submit_drive_command(w,0.0,0.70,0.0,0.0)
		await physics_frame
		var p:Vector3=w.car.position
		crossed=crossed or (p-base).dot(normal)>3.0
		lost=lost or w.car.wheels.all(func(a):return not a.grounded)
		worst=maxf(worst,absf(p.y-t.height_at(p)))
		if crossed:break
	print("ROLL authority=",authority," neutral=",neutral," crossed=",crossed," lost=",lost," signed=", (w.car.position-base).dot(normal)," speed=",w.car.linear_velocity.length()," gear=",w.car.gear," pos=",w.car.position," start=",start)
	adapter.release_driver(w)
	check(authority and neutral and crossed and not lost and worst<0.7,"actual rolling Sport crosses T2/shore seam; max body/ground %.3f m"%worst)
	var river:Vector3=inland[0];river.y=t.water_height_at(river)+0.1
	w.car.reset_vehicle(Transform3D(Basis.IDENTITY,river));await ticks(90)
	check(Vector2(w.car.position.x,w.car.position.z).length()<3 and w.car.wheels.all(func(a):return a.grounded),"vehicle immersed in river returns to dry spawn")
	w.player.reset_to(river);await ticks(90)
	check(Vector2(w.player.position.x,w.player.position.z).length()<6 and w.player.grounded,"player immersed in river returns to dry spawn")
	sea.y=Island.SEA;w.car.reset_vehicle(Transform3D(Basis.IDENTITY,sea));await ticks(90)
	check(Vector2(w.car.position.x,w.car.position.z).length()<3 and w.car.wheels.all(func(a):return a.grounded),"vehicle beyond exterior coast returns")
	w.select_map(1);await ticks(60)
	check(w.tomsk==null and not w.has_node("TomskTerrain") and w.get_node("Floor").collision_layer==33,"island unloading restores other map")
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 40:OS.delay_msec(9);await process_frame
	print("TOMSK_T3 checks=",checks," failures=",failures)
	quit(failures)

