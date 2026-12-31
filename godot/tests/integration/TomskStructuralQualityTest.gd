extends SceneTree
## T3 quality validation through production map selection, actual Jolt support
## at the shoreline, spatial query coverage, and the water reset/bridge guard.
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
func check_faces(t:Island,surface:int,verts:PackedVector3Array)->bool:
	var samples:=0
	var misses:=0
	var rounded_outside:=0
	var worst:=0.0
	for i in range(0,verts.size()-2,maxi(3,int(verts.size()/350/3)*3)):
		var a:=verts[i];var b:=verts[i+1];var c:=verts[i+2]
		var area:=absf(Vector2(b.x-a.x,b.z-a.z).cross(Vector2(c.x-a.x,c.z-a.z)))
		if area<0.003:continue
		# Construct each test query in scalar 64-bit arithmetic before casting
		# once to the float32 world position. In extremely thin sliver faces,
		# even that final quantization may place a probe outside the triangle.
		var bx:float=float(b.x)-float(a.x);var bz:float=float(b.z)-float(a.z)
		var cx:float=float(c.x)-float(a.x);var cz:float=float(c.z)-float(a.z)
		var den:=bx*cz-bz*cx
		for weight:Vector2 in [Vector2(1.0/3.0,1.0/3.0),Vector2(0.70,0.15),Vector2(0.10,0.80)]:
			var p:=Vector3(float(a.x)+bx*weight.x+cx*weight.y,0,float(a.z)+bz*weight.x+cz*weight.y)
			var dx:float=float(p.x)-float(a.x);var dz:float=float(p.z)-float(a.z)
			var s:float=(dx*cz-dz*cx)/den;var u:float=(bx*dz-bz*dx)/den
			if s<0 or u<0 or s+u>1:
				rounded_outside+=1;continue
			var expected:float=float(a.y)+s*(float(b.y)-float(a.y))+u*(float(c.y)-float(a.y))
			var h:=t._height_in(p,surface)
			if is_nan(h):
				print("INDEX_MISS tri=",i," query=",p," vertices=",a," ",b," ",c," area=",area," barycentric=",s,",",u)
				misses+=1;continue
			worst=maxf(worst,absf(h-expected))
			samples+=1
	print("INDEX surface=",surface," samples=",samples," outside_after_rounding=",rounded_outside," misses=",misses," max_y_error=",worst)
	return misses==0 and samples>=650 and worst<0.055
func select_shallow_bank(t:Island)->Vector3:
	# A broad, nearly level exposed bank within the mapped wet polygon. Its
	# freeboard is below the old 0.38-m water guard; actual feet must still stand.
	for i in range(0,t._bank.size()-2,3):
		var a:=t._bank[i];var b:=t._bank[i+1];var c:=t._bank[i+2]
		var nn:Vector3=(b-a).cross(c-a)
		if nn.length()<0.20 or absf(nn.normalized().y)<0.92:continue
		var p:Vector3=(a+b+c)/3.0
		if not t.water_contains(p):continue
		var level:=t.water_height_at(p)
		if is_nan(level) or not (p.y-level>0.075 and p.y-level<0.30):continue
		var ok:=true
		for d:Vector3 in [Vector3.ZERO,Vector3(0.18,0,0),Vector3(-0.18,0,0),Vector3(0,0,0.18),Vector3(0,0,-0.18)]:
			var h:=t.solid_height_at(p+d)
			ok=ok and not is_nan(h) and absf(h-p.y)<0.09
		if ok:return p
	return Vector3.INF
func run()->void:
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	await ticks(55)
	w.open_maps()
	w.radial.choose(3)
	await ticks(95)
	var t:Island=w.tomsk as Island
	check(t!=null and w.map_index==3,"production radial menu enters T3")
	if not t:quit(1);return
	var map_weak:WeakRef=weakref(t)
	check(not t.unsafe_position(w.player.position) and w.player.grounded and w.car.wheels.all(func(a):return a.grounded),"spawn is supported")
	for group in [[Island.Surface.COAST,t._coast],[Island.Surface.WATER,t._water],[Island.Surface.BANK,t._bank]]:
		check(check_faces(t,group[0],group[1]),"AABB index covers three locations per sampled triangle; surface "+str(group[0]))
	var base:=Vector3(-5357.2,0,39.0)
	var normal:=Vector3(-0.886,0,0.464).normalized()
	var tom:=Vector3(-3280,0,-2533)
	var ushaika:=Vector3(1931,0,956)
	var sea:=base+normal*155.0
	w.set_physics_process(false)
	var no_support:=true
	for p:Vector3 in [tom,ushaika,sea]:
		t.prepare_focus(p,p);await ticks(3)
		no_support=no_support and is_nan(t.solid_height_at(p)) and is_nan(t.height_at(p))
		no_support=no_support and not is_nan(t.water_height_at(p)) and ray(w,p,1).is_empty() and ray(w,p,32).is_empty()
	check(no_support,"no-land height is NAN in both rivers and exterior ocean; explicit water surface, no false collision")
	var valid_pairs:=0
	var both_ok:=true
	var max_err:=0.0
	var pairs:PackedVector2Array=Terrain.BOUNDARY.probes
	for i in range(0,pairs.size(),2):
		var inside:=v3(pairs[i]);var outside:=v3(pairs[i+1])
		if t.water_contains(inside) or t.water_contains(outside):continue
		var h1:=t.solid_height_at(inside)
		var h2:=t.solid_height_at(outside)
		if is_nan(h1) or is_nan(h2):continue
		t.prepare_focus(inside,outside);await ticks(2)
		for p:Vector3 in [inside,outside]:
			for mask in [1,32]:
				var hit:=ray(w,p,mask)
				if hit.is_empty():both_ok=false;continue
				max_err=maxf(max_err,absf(float(hit.position.y)-t.solid_height_at(p)))
		valid_pairs+=1
	check(both_ok and valid_pairs>=10 and max_err<0.045,"physical original/collar seam at %d widely separated edge pairs; max ray error %.4f m"%[valid_pairs,max_err])
	var cache_ok:=true
	for i in range(0,pairs.size(),2):
		var p:=v3(pairs[i])
		t.prepare_focus(p,p);await ticks(2)
		cache_ok=cache_ok and t._shape_cache.size()<=24 and t._coast_shape_cache.size()<=16
		cache_ok=cache_ok and t._support.size()<=50 and t._coast_support.size()<=50
		cache_ok=cache_ok and t._shape_cache.size()==t._shape_cache_order.size() and t._coast_shape_cache.size()==t._coast_shape_order.size()
	print("CACHE inactive land=",t._shape_cache.size()," bank/coast=",t._coast_shape_cache.size()," active land=",t._support.size()," bank/coast=",t._coast_support.size())
	check(cache_ok,"bounded active and inactive supports during long map-wide traversal")
	var bank:=select_shallow_bank(t)
	check(bank!=Vector3.INF,"found physical mapped bank with <0.30 m freeboard")
	if bank!=Vector3.INF:
		var parked:=Vector3.ZERO
		parked.y=t.height_at(parked)+0.15
		t.prepare_focus(bank,parked);await ticks(3)
		w.car.reset_vehicle(Transform3D(Basis.IDENTITY,parked));await ticks(50)
		var water:=t.water_height_at(bank)
		var h:=ray(w,bank)
		var immersed:=Vector3(bank.x,water-0.02,bank.z)
		print("SHALLOW bank=",bank," level=",water," height=",t.solid_height_at(bank)," hit=",h)
		check(not h.is_empty() and absf(float(h.position.y)-bank.y)<0.045 and not t.unsafe_position(bank) and t.unsafe_position(immersed),"shallow exposed bank is safe; same XZ below the water is unsafe")
		var foot:=bank+Vector3(0,0.1,0)
		var placed:bool=w.player.reset_to(foot)
		print("SHALLOW_PLACED ",placed," car=",w.car.position," foot=",w.player.position)
		w.set_physics_process(true)
		await ticks(75)
		print("SHALLOW_ACTOR pos=",w.player.position," grounded=",w.player.grounded," travel=",w.player.position.distance_to(bank))
		check(w.player.grounded and w.player.position.distance_to(bank)<2.0,"real player stands on shallow bank without reset")
	else:
		w.set_physics_process(true)
	# A temporary test-only support verifies the future raised-bridge contract;
	# it adds no infrastructure to the game or asset.
	var level:=t.water_height_at(tom)
	var top:=level+6.0
	var platform:=StaticBody3D.new();platform.collision_layer=33;platform.collision_mask=2
	var shape:=CollisionShape3D.new();var box:=BoxShape3D.new();box.size=Vector3(35,1,45);shape.shape=box
	platform.add_child(shape);w.add_child(platform);platform.position=Vector3(tom.x,top-0.5,tom.z)
	var start:=Vector3(tom.x,top+0.15,tom.z+10)
	var foot:=start+Vector3(3,0,0)
	t.prepare_focus(foot,start)
	w.car.reset_vehicle(Transform3D(Basis.IDENTITY,start));w.player.reset_to(foot);await ticks(65)
	check(w.player.grounded and w.car.wheels.all(func(a):return a.grounded) and w.player.position.distance_to(foot)<1.0 and w.car.position.distance_to(start)<1.0,"real actors stand above river on raised Jolt test support without reset")
	var adapter=w.session.car
	var authority:bool=adapter.claim_driver(w)
	var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0)
	var moved:=false
	var lost:=false
	for i in 115:
		adapter.submit_drive_command(w,0.0,0.60,0.0,0.0)
		await physics_frame
		var moved_dist:float=Vector2(w.car.position.x-start.x,w.car.position.z-start.z).length()
		moved=moved or moved_dist>5.0
		lost=lost or not t.water_contains(w.car.position) or w.car.position.y<top-0.15 or w.car.wheels.all(func(a):return not a.grounded)
		if moved:break
	adapter.release_driver(w)
	print("BRIDGE actual drive pos=",w.car.position," delta=",w.car.position.distance_to(start)," lost=",lost)
	check(authority and neutral and moved and not lost,"live Sport drives at least five metres on raised support over mapped water; no water-XZ reset")
	platform.queue_free()
	w.car.reset_vehicle(Transform3D(Basis.IDENTITY,Vector3(tom.x,level-0.1,tom.z)))
	w.player.reset_to(Vector3(tom.x,level-0.1,tom.z))
	await ticks(95)
	check(Vector2(w.car.position.x,w.car.position.z).length()<3 and Vector2(w.player.position.x,w.player.position.z).length()<6 and w.player.grounded,"both actors really immersed below water return to dry spawn")
	# Actual reverse traversal, from the synthetic apron back onto T2 land.
	start=base+normal*6.0;start.y=t.height_at(start)+0.15
	var dir:Vector3=-normal
	var yaw:=atan2(-dir.x,-dir.z)
	t.prepare_focus(w.player.position,start)
	w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,yaw),start));await ticks(35)
	authority=adapter.claim_driver(w);neutral=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0)
	var crossed:=false
	lost=false
	var worst:=0.0
	for step in 230:
		adapter.submit_drive_command(w,0.0,0.70,0.0,0.0)
		await physics_frame
		var p:Vector3=w.car.position
		crossed=crossed or (p-base).dot(normal)<-3.0
		lost=lost or w.car.wheels.all(func(a):return not a.grounded)
		var floor_y:=t.solid_height_at(p)
		if is_nan(floor_y):lost=true
		else:worst=maxf(worst,absf(p.y-floor_y))
		if crossed:break
	adapter.release_driver(w)
	print("ROLL_IN crossed=",crossed," lost=",lost," body=",worst," signed=", (w.car.position-base).dot(normal))
	check(authority and neutral and crossed and not lost and worst<0.70,"actual Sport reverse crossing coast->T2, no gap")
	t=null
	var loaded_mem:=int(Performance.get_monitor(Performance.MEMORY_STATIC))
	w.select_map(1);await ticks(90)
	var unloaded_mem:=int(Performance.get_monitor(Performance.MEMORY_STATIC))
	print("CACHE_UNLOAD loaded_bytes=",loaded_mem," unloaded_bytes=",unloaded_mem)
	check(map_weak.get_ref()==null and w.tomsk==null and not w.has_node("TomskTerrain") and w.get_node("Floor").collision_layer==33 and unloaded_mem<loaded_mem,"terrain instance, unpacked indices and shape cache released when map changes")
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 40:OS.delay_msec(9);await process_frame
	print("TOMSK_STRUCTURAL checks=",checks," failures=",failures)
	quit(failures)
