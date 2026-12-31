extends SceneTree
## Actual World entry, real Jolt geometry, unchanged vehicle/player modules.
const Built=preload("res://game/world/TomskBuilt.gd")
var failures:=0
var checks:=0
var evidence:Dictionary={}
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func is_building(hit:Dictionary)->bool:
	return not hit.is_empty() and is_instance_valid(hit.get("collider")) and hit.collider.has_meta("tomsk_building_owner")
func vertical(w:Node3D,p:Vector3,mask:int=1)->Dictionary:
	return ray(w,Vector3(p.x,350,p.z),Vector3(p.x,-40,p.z),mask)
func ray(w:Node3D,a:Vector3,b:Vector3,mask:int)->Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,mask))
func xy(p:Vector3)->Vector2:return Vector2(p.x,p.z)
func v3(a:Array)->Vector3:return Vector3(a[0],0,a[1])
func stat_q(v:Array,q:float)->float:
	var x:=v.duplicate();x.sort()
	return float(x[mini(x.size()-1,ceili(float(x.size())*q)-1)])
func run()->void:
	var args:=OS.get_cmdline_user_args()
	var fixture_file:=""
	var output_file:=""
	for a in args:
		if a.begins_with("--fixtures="):fixture_file=a.trim_prefix("--fixtures=")
		if a.begins_with("--report="):output_file=a.trim_prefix("--report=")
	var data:Dictionary={}
	if not fixture_file.is_empty():data=JSON.parse_string(FileAccess.get_file_as_string(fixture_file))
	check(FileAccess.file_exists("res://game/world/tomsk/TomskBuildings.t4b") and not data.is_empty(),"exportable binary and QA fixtures exist")
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	await ticks(55)
	var before_mem:=int(Performance.get_monitor(Performance.MEMORY_STATIC))
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"))
	await ticks(100)
	var t:Built=w.tomsk as Built
	check(t!=null and w.map_index==3 and w.get_node("Floor").collision_layer==0,"actual radial Tomsk now selects T4/unchanged T3 terrain")
	if t==null:quit(1);return
	var b:=t.buildings
	var weakb:WeakRef=weakref(b);var weakt:WeakRef=weakref(t)
	var ss:=b.stats()
	print("T4_SPAWN ",w.car.position," FOOT ",w.player.position," stats ",JSON.stringify(ss))
	check(ss.ready and ss.errors==0 and ss.collision_owners>0,"near building sector owners active and binary index valid")
	check(w.player.grounded and w.car.wheels.all(func(q):return q.grounded) and w.session.can_board() and xy(w.car.position).distance_to(Built.SAFE_XZ)<2.0,"safe replacement spawn has all four wheels, grounded player and boarding")
	var original_spawn:=t.gameplay_spawn()
	var foot_spawn:Vector3=original_spawn*Vector3(-2.2,0,1.10)
	foot_spawn.y=t.height_at(foot_spawn)+0.15
	w.set_physics_process(false)
	var rr:Array=data.get("roof",[])
	var ch:Array=data.get("courtyard",[])
	if rr.size()>=5 and ch.size()>=5:
		var roof:=Vector3(rr[2],rr[3],rr[4]);var courtyard:=Vector3(ch[2],ch[3],ch[4])
		t.prepare_focus(roof,roof);await ticks(3)
		var rh:=vertical(w,roof,1);var wh:=vertical(w,roof,32);var hh:=vertical(w,courtyard,1)
		check(is_building(rh) and absf(float(rh.get("position",Vector3.INF).y)-roof.y)<.035 and rh.normal.y>.99,"roof ray on layer1 matches accepted flat roof height")
		check(not wh.is_empty() and not is_building(wh) and float(wh.position.y)<roof.y-2.0,"building never contaminates wheel support layer32")
		check(not hh.is_empty() and not is_building(hh) and absf(float(hh.position.y)-t.height_at(courtyard))<.04,"actual courtyard has empty volume and original T2 land below")
	# Building belongs to owner20-21 yet its footprint enters 20-22 by 91m.
	var seam:=Vector3(525.3664,88.09,444.04575)
	t.prepare_focus(seam,seam);await ticks(3)
	var sr:=vertical(w,seam,1)
	var sw:=vertical(w,seam,32)
	check(is_building(sr) and int(sr.collider.get_meta("tomsk_building_owner",-1))==21*40+20 and absf(float(sr.position.y)-seam.y)<.04 and b.has_collision_owner(21*40+20),"cross-sector footprint uses one owner and retains roof collision across seam")
	check(not sw.is_empty() and not is_building(sw) and absf(float(sw.position.y)-t.height_at(seam))<.04,"same cross-sector point keeps T2 wheel traction")
	# T4 clips the source w943741880 portion over actual unsupported wet mask,
	# never creates an invisible building or wheel-support floor over the water.
	var unsupported:=Vector3(6908.023662,0,878.978264)
	t.prepare_focus(unsupported,unsupported);await ticks(3)
	check(t.water_contains(unsupported) and is_nan(t.solid_height_at(unsupported)) and vertical(w,unsupported,1).is_empty() and vertical(w,unsupported,32).is_empty(),"reviewed w943741880 wet sliver has no false roof or underwater support")
	# Mapped service passage, provisional width/height because OSM has no dimensions.
	var candidate:Dictionary={}
	for p:Dictionary in data.get("provisional_drive_passages",[]):
		if p.osm_way=="w697605120":candidate=p;break
	check(not candidate.is_empty(),"real mapped vehicle passage fixture found")
	if not candidate.is_empty():
		var start:=v3(candidate.center_route_start);var end:=v3(candidate.center_route_end)
		var mid:Vector3=(start+end)*.5
		var forward:Vector3=(end-start).normalized()
		var lateral:=Vector3(forward.z,0,-forward.x)
		var g:=t.height_at(mid);var ceiling:float=candidate.ceiling_y
		t.prepare_focus(mid,mid);await ticks(3)
		var up:=ray(w,Vector3(mid.x,g+.8,mid.z),Vector3(mid.x,ceiling+1.1,mid.z),1)
		var above:=vertical(w,mid,1)
		var ground:=vertical(w,mid,32)
		check(is_building(up) and absf(float(up.position.y)-ceiling)<.05 and up.normal.y<-.9 and is_building(above),"provisional portal has real underside ceiling and intact roof, correctly sector-positioned")
		check(not ground.is_empty() and not is_building(ground) and absf(float(ground.position.y)-g)<.04,"portal floor is original T2 traction, not building")
		var side_hit:=ray(w,Vector3(mid.x,g+1.1,mid.z),Vector3(mid.x,g+1.1,mid.z)+lateral*4.5,1)
		check(is_building(side_hit) and xy(side_hit.position).distance_to(xy(mid))<3.0,"portal jamb is real solid wall")
		# Live Sport through opening on actual terrain, not a synthetic road support.
		start.y=t.height_at(start)+.15;end.y=t.height_at(end)+.15
		var yaw:=atan2(-forward.x,-forward.z)
		t.prepare_focus(foot_spawn,start)
		w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,yaw),start))
		w.player.reset_to(foot_spawn)
		w.set_physics_process(true);await ticks(40)
		var adapter=w.session.car
		var authority:bool=adapter.claim_driver(w)
		var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0)
		var crossed:=false;var loss:=false;var max_lateral:=0.0;var traveled:=0.0
		for i in 310:
			adapter.submit_drive_command(w,0.0,.48,0.0,0.0)
			await physics_frame
			var pos:Vector3=w.car.position
			traveled=(pos-start).dot(forward)
			max_lateral=maxf(max_lateral,absf((pos-start).dot(lateral)))
			loss=loss or w.car.wheels.all(func(q):return not q.grounded)
			crossed=traveled>(end-start).length()-1.0
			if crossed:break
		adapter.release_driver(w)
		print("T4_DRIVE crossed=",crossed," distance=",traveled," lateral=",max_lateral," lost=",loss," pos=",w.car.position)
		check(authority and neutral and crossed and not loss and max_lateral<1.6,"actual Sport passes through mapped whitebox arch, ground support intact")
		# Actual character attempts walking into portal wall. Direct motion probe
		# checks contact is a BUILDING, not a terrain bump. Keep World input
		# sampler disabled only for this deterministic movement probe.
		w.car.reset_vehicle(original_spawn);w.set_process(false)
		var walk:=Vector3(mid.x,g+.15,mid.z)
		t.prepare_focus(walk,original_spawn.origin);await ticks(3)
		var placed:bool=w.player.reset_to(walk)
		w.player.set_camera_angles(atan2(-lateral.x,-lateral.z),0.0)
		await ticks(30)
		var touch:=KinematicCollision3D.new()
		var blocked:bool=w.player.test_move(w.player.global_transform,lateral*4.0,touch,.004,true)
		var touch_body:Object=touch.get_collider() if blocked else null
		check(placed and blocked and is_instance_valid(touch_body) and touch_body.has_meta("tomsk_building_owner"),"actual character capsule motion touches portal wall on layer1")
		var walk0:Vector3=w.player.global_position
		for i in 115:
			w.player.set_controls(Vector2(0,-1),Vector2.ZERO,false,false,false,false,false,0)
			await physics_frame
		w.player.clear_controls();w.set_process(true);await ticks(8)
		var slide:float=(w.player.global_position-walk0).dot(lateral)
		print("T4_WALK wall attempted displacement=",slide," grounded=",w.player.grounded," pos=",w.player.position)
		check(w.player.grounded and slide>.25 and slide<2.2,"actual character walks to wall but cannot pass through facade")
	# Current T3 immersion reset must return to the new safe street, not origin.
	var river:=Vector3(-3280,0,-2533);river.y=t.water_height_at(river)+.05
	w.car.reset_vehicle(Transform3D(Basis.IDENTITY,river));w.player.reset_to(river)
	await ticks(95)
	check(xy(w.car.position).distance_to(Built.SAFE_XZ)<3.0 and xy(w.player.position).distance_to(xy(foot_spawn))<3.0 and w.player.grounded and w.car.wheels.all(func(q):return q.grounded),"T3 water reset brings actual actors to new safe T4 spawn")
	# Deterministic two-focus route: includes adjacent revisits, a distant split,
	# and return. Headless measurements are CPU/physics only, not Android FPS.
	w.set_physics_process(false)
	var route:Array[Vector3]=[Vector3.ZERO,Vector3(540,0,0),Vector3.ZERO,Vector3(540,0,0),Vector3.ZERO,Vector3(-2500,0,-600),Vector3(3600,0,200),Vector3(-2500,0,-600),Vector3(0,0,4000),Vector3(-3500,0,-3000),Vector3(0,0,0)]
	var ms:Array=[];var max_active:=0;var max_cache:=0;var no_ghost:=true
	for i in range(3):
		for pos in route:
			var other:=pos if i!=2 else pos+Vector3(1200,0,-800)
			var stamp:=Time.get_ticks_usec()
			t.prepare_focus(pos,other)
			ms.append(float(Time.get_ticks_usec()-stamp)/1000.0)
			await ticks(2)
			var s:=b.stats()
			max_active=maxi(max_active,s.collision_owners);max_cache=maxi(max_cache,s.cached_inactive)
			no_ghost=no_ghost and s.errors==0 and s.resident_owners<=s.collision_owners+s.cached_inactive+s.visual_owners and s.cached_inactive<=b.CACHE_PC and s.cached_raw_bytes<=b.CACHE_BYTES_PC
			for c:StaticBody3D in b._collision.values():
				no_ghost=no_ghost and c.is_inside_tree() and c.collision_layer==1
	check(no_ghost and max_active>0,"dual-focus streaming/caches bounded, active owner IDs unique and collisions only layer1")
	evidence["streaming"]={"prepare_ms_p50":stat_q(ms,.5),"prepare_ms_p95":stat_q(ms,.95),"prepare_ms_max":ms.max(),"max_collision_owners":max_active,"max_inactive_cache":max_cache,"building_stats":b.stats(),"headless":true}
	print("T4_STREAM ",JSON.stringify(evidence.streaming))
	var loaded_mem:=int(Performance.get_monitor(Performance.MEMORY_STATIC))
	t=null;b=null
	w.set_physics_process(true);w.select_map(1);await ticks(85)
	var after_mem:=int(Performance.get_monitor(Performance.MEMORY_STATIC))
	check(weakt.get_ref()==null and weakb.get_ref()==null and w.tomsk==null and not w.has_node("TomskTerrain") and w.get_node("Floor").collision_layer==33,"map switch frees T4 data, collision bodies, T3 terrain and restores base map")
	w.select_map(3);await ticks(90)
	var r:Built=w.tomsk as Built
	check(r!=null and r.buildings.stats().ready and r.buildings.stats().errors==0 and w.player.grounded and w.car.wheels.all(func(q):return q.grounded),"re-enter Tomsk gets clean sector provider and safe actual actors")
	evidence["memory_static_bytes"]={"before":before_mem,"loaded":loaded_mem,"after_unload":after_mem}
	evidence["checks"]=checks;evidence["failures"]=failures
	print("T4_RESULT ",JSON.stringify(evidence))
	if not output_file.is_empty():
		var f:=FileAccess.open(output_file,FileAccess.WRITE);f.store_string(JSON.stringify(evidence,"\t"));f.close()
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 30:OS.delay_msec(8);await process_frame
	quit(failures)
