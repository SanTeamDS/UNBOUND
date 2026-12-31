extends SceneTree
const Roaded=preload("res://game/world/TomskRoaded.gd")
var checks:=0
var failures:=0
var results:Dictionary={}
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func v(a:Array)->Vector3:return Vector3(a[0],0,a[1])
func ground(t:Node3D,p:Vector3,offset:=0.15)->Vector3:
	p.y=t.height_at(p)+offset;return p
func ray(w:Node3D,p:Vector3,mask:int)->Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x,350,p.z),Vector3(p.x,-40,p.z),mask))
func xy(p:Vector3)->Vector2:return Vector2(p.x,p.z)
func run()->void:
	var report:=""
	var fixture:=""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--report="):report=a.trim_prefix("--report=")
		if a.begins_with("--fixtures="):fixture=a.trim_prefix("--fixtures=")
	var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(fixture))
	var w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55)
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"))
	await ticks(100)
	var t:Roaded=w.tomsk as Roaded
	check(t!=null and w.map_index==3 and w.get_node("Floor").collision_layer==0,"actual World radial selects T5 and real T3 terrain")
	if t==null:quit(1);return
	var r:=t.roads;var weak_r:WeakRef=weakref(r);var weak_t:WeakRef=weakref(t)
	var ss:=r.stats();print("T5 WORLD stats ",JSON.stringify(ss))
	check(ss.ready and ss.graph_ready and ss.errors==0 and ss.edge_count==62897,"mesh and full geographic graph packs valid in actual World")
	print("T5_SPAWN player=",w.player.grounded," wheels=",w.car.wheels.map(func(q):return q.grounded)," board=",w.session.can_board()," car=",w.car.position," foot=",w.player.position)
	check(w.player.grounded and w.car.wheels.all(func(q):return q.grounded) and w.session.can_board(),"safe spawn player + four wheel contacts + boarding")
	var original_spawn:=t.gameplay_spawn()
	var foot:Vector3=original_spawn*Vector3(-2.2,0,1.10)
	foot.y=t.height_at(foot)+.15
	var spawn_graph:=r.graph_sector(original_spawn.origin)
	var spawn_road:=false
	for e:Dictionary in spawn_graph:
		if int(e.way_id)==136145230:spawn_road=true
	check(spawn_road and r.stats().graph_cached<=6,"real OSM asphalt service spawn loads by geographic sector with bounded graph cache")
	var md:=r.graph_metadata_for_qa()
	check(md.get("turn_restrictions",[]).size()==1284 and md.get("motorcar_turn_candidates",[]).size()>1000,"OSM original turn relations and explicit motorcar candidate rules preserved")
	w.set_physics_process(false)
	var a:=v(data.seam.start);var b:=v(data.seam.end);var mid:=v(data.seam.mid);var forward:=(b-a).normalized()
	var selected:=r.graph_edge(int(data.seam.edge))
	check(not selected.is_empty() and int(selected.way_id)==int(data.seam.osm_way) and selected.handoff_state=="provisional_clean_skin_only" and not selected.source_tags.is_empty(),"exact verified source way, stored geometry, width/lane and provisional confidence")
	var left:=r.graph_sector(a);var right:=r.graph_sector(b)
	var found_left:=false;var found_right:=false
	for e in left:
		if int(e.id)==int(data.seam.edge):found_left=true
	for e in right:
		if int(e.id)==int(data.seam.edge):found_right=true
	check(r.tile_at(a)!=r.tile_at(b) and found_left and found_right,"one road edge referenced from both 500m sectors")
	var max_delta:=0.0;var good:=true
	for d in [-12.0,-2.0,-0.05,0.05,2.0,12.0]:
		var p:=mid+forward*float(d)
		t.prepare_focus(p,p);await ticks(2)
		var h:=t.height_at(p);var skin:=r.qa_skin_height(p,[0])
		var hit1:=ray(w,p,1);var hit32:=ray(w,p,32)
		var ok:bool=not is_nan(h) and not is_nan(skin) and not hit1.is_empty() and not hit32.is_empty() and hit1.collider==t and hit32.collider==t
		if ok:
			max_delta=maxf(max_delta,maxf(absf(float(hit32.position.y)-h),absf(skin-h-.018)))
			ok=absf(float(hit1.position.y)-h)<.04 and absf(float(hit32.position.y)-h)<.04 and absf(skin-h-.018)<.035
		good=good and ok
		print("T5_SEAM ",d," support ",ok," skin ",skin," ground ",h)
	check(good and max_delta<.04,"actual baked road skin meets single terrain wheel/player support both sides of seam; max numerical mismatch %.4f m"%max_delta)
	var j:=v(data.junction.xz)
	t.prepare_focus(j,j);await ticks(3)
	var jh:=t.height_at(j);var js:=r.qa_skin_height(j,[0]);var jr:=ray(w,j,32)
	check(not is_nan(js) and not jr.is_empty() and jr.collider==t and absf(js-jh-.018)<.04,"actual shared-source junction has continuous skin and single wheel-support plane")
	check(r.get_child_count()==0 and r.stats().bridge_bodies==0,"headless road visual-only at grade does not add coplanar collision bodies")
	# Bidirectional physical Sport crossing of real mapped road seam, common terrain support.
	var passed:=true;var runs=[]
	for reverse in [false,true]:
		var start:=b if reverse else a
		var goal:=a if reverse else b
		var direction:Vector3=(goal-start).normalized()
		var yaw:=atan2(-direction.x,-direction.z)
		start=ground(t,start)
		t.prepare_focus(foot,start);w.player.reset_to(foot);w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,yaw),start))
		w.set_physics_process(true);await ticks(45)
		var adapter=w.session.car
		var authority:bool=adapter.claim_driver(w)
		var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0)
		var crossed:=false;var lost:=false;var max_body:=0.0
		for i in 420:
			adapter.submit_drive_command(w,0.0,.62,0.0,0.0);await physics_frame
			var p:Vector3=w.car.position
			crossed=crossed or (p-mid).dot(direction)>4.0
			lost=lost or w.car.wheels.all(func(q):return not q.grounded)
			max_body=maxf(max_body,absf(p.y-t.height_at(p)))
			if crossed:break
		adapter.release_driver(w)
		w.set_physics_process(false)
		var ok:=authority and neutral and crossed and not lost and max_body<1.0
		passed=passed and ok
		runs.append({"reverse":reverse,"crossed":crossed,"all_wheels_airborne":lost,"max_body_ground":max_body,"pos":str(w.car.position)})
		print("T5_ROLL ",JSON.stringify(runs[-1]))
	check(passed,"actual Sport crosses mapped road / sector boundary in both directions without wheel support loss")
	var old:=r.stats()
	for p in [Vector3(8200,0,6100),Vector3(-3000,0,-5000),original_spawn.origin]:
		t.prepare_focus(p,p)
		r.graph_sector(p)
		await ticks(3)
	check(r.stats().graph_cached<=6 and r.stats().errors==0,"far focus transitions keep graph reader bounded and no decode errors")
	var wet:=Vector3(-3989,0,-1610)
	# Exact real water point selected from QA fixture? Use mapped source geometry, no fake T5 ground.
	for e:Dictionary in r.graph_sector(mid):
		pass
	check(r.graph_edge(-1).is_empty() and r.graph_edge(9999999).is_empty(),"invalid edge query safely rejected")
	check(Engine.physics_ticks_per_second==60 and w.car.road_mask==32,"original vehicle physics contract unchanged")
	results={"checks":checks,"failures":failures,"stats":r.stats(),"seam_max_m":max_delta,"drive":runs}
	if not report.is_empty():
		var f:=FileAccess.open(report,FileAccess.WRITE);f.store_string(JSON.stringify(results,"\t"));f.close()
	print("T5 ROAD QA ",checks-failures,"/",checks)
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	var until:=Time.get_ticks_msec()+400
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8)
		await process_frame
	quit(1 if failures>0 else 0)
