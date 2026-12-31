extends SceneTree
## Actual T5-specific replacement terrain patch, no independent road-support body.
## Aptekarsky deck is a provisional engineering candidate, not measured elevations.
const Roaded=preload("res://game/world/TomskRoaded.gd")
var checks:=0
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func cast_ray(w:Node3D,a:Vector3,b:Vector3,mask:int=32)->Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,mask))
func ray(w:Node3D,p:Vector3,mask:int=32)->Dictionary:
	return cast_ray(w,Vector3(p.x,350,p.z),Vector3(p.x,-40,p.z),mask)
func run()->void:
	var report:=""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--report="):report=a.trim_prefix("--report=")
	var w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110)
	var t:Roaded=w.tomsk as Roaded
	check(t!=null and t.bridge_stats().patch_sectors==1 and t.bridge_stats().deck_triangles==1368,"actual World uses one T5-specific Aptekarsky patch, not altered baseline")
	if t==null:quit(1);return
	var original_spawn:=t.gameplay_spawn();var foot:Vector3=original_spawn*Vector3(-2.2,0,1.10);foot.y=t.height_at(foot)+.15
	var a:=Vector3(-1825.5279,0,-1135.9464);var b:=Vector3(-1865.3486,0,-1121.0493)
	var dir:=(b-a).normalized();var side:=Vector3(-dir.z,0,dir.x);var len:=a.distance_to(b);var mid:=(a+b)*.5
	w.set_physics_process(false);t.prepare_focus(mid,mid);await ticks(3)
	var max_err:=0.0;var max_skin:=0.0;var min_water:=INF;var good:=true;var wet:=0;var underneath_safe:=true
	for s in [0.03,0.12,1.0,5.0,12.0,18.0,21.0,25.0,32.0,38.0,len-1.0,len-.12,len-.03]:
		for off in [-2.7,0.0,2.7]:
			var p:=a+dir*float(s)+side*float(off)
			var h:=t.bridge_height_at(p);var j:=ray(w,p,32);var j1:=ray(w,p,1);var skin:=t.roads.qa_skin_height(p,[4])
			var ok:bool=not is_nan(h) and not j.is_empty() and not j1.is_empty() and j.collider==t and j1.collider==t and not is_nan(skin)
			if ok:
				max_err=maxf(max_err,maxf(absf(j.position.y-h),absf(j1.position.y-h)))
				max_skin=maxf(max_skin,absf(skin-h-.018))
				ok=absf(j.position.y-h)<.025 and absf(j1.position.y-h)<.025 and absf(skin-h-.018)<.03
			if not ok:print("BRIDGE_RAY_FAIL s=",s," off=",off," deck=",h," skin=",skin," ray32=",j," ray1=",j1)
			good=good and ok
			if t.water_contains(p):
				var wh:=t.water_height_at(p)
				if not is_nan(wh):
					wet+=1;min_water=minf(min_water,h-wh)
					var safe_p:=p;safe_p.y=h+.15
					var immersed:=p;immersed.y=wh-.1
					underneath_safe=underneath_safe and not t.unsafe_position(safe_p) and t.unsafe_position(immersed)
	check(good and max_err<.025 and max_skin<.03,"39 cross-section samples ray on same existing terrain body, skin and exact deck agree; max Jolt %.5f m / skin %.5f m"%[max_err,max_skin])
	check(wet>0 and min_water>.85 and underneath_safe,"water remains below provisional deck, >0.85 m top clearance and low water resets; no fake submerged support")
	var seams:=true;var end_err:=0.0
	for endpoint in [a,b]:
		var inward:Vector3=dir if endpoint==a else -dir
		for off in [-2.7,0.0,2.7]:
			var p:Vector3=endpoint+side*float(off)
			var inside:Vector3=p+inward*.03;var outside:Vector3=p-inward*.03
			var ri:=ray(w,inside,32);var ro:=ray(w,outside,32)
			if ri.is_empty() or ro.is_empty():seams=false;continue
			end_err=maxf(end_err,absf(ri.position.y-ro.position.y))
			seams=seams and ri.collider==t and ro.collider==t
	check(seams and end_err<.03,"both full-width abutment joins use single collider without seam step; max %.5f m"%end_err)
	var edge:=t.roads.graph_edge(2095)
	check(int(edge.way_id)==28527500 and edge.handoff_state=="vertical_unresolved" and edge.runtime_support=="provisional_engineered_bridge_single_terrain","source remains unmeasured; runtime candidate status explicit")
	# No unseen side/under-deck wall blocks the top roadway. Side retaining strips below deck are deliberate.
	var clear:=true
	for lane in [-1.4,1.4]:
		var aa:=a+dir*.6+side*float(lane);var bb:=b-dir*.6+side*float(lane)
		aa.y=t.bridge_height_at(aa)+1.2;bb.y=t.bridge_height_at(bb)+1.2
		clear=clear and cast_ray(w,aa,bb,1).is_empty()
	check(clear,"side-retaining faces stay below roadway; both lane clearance rays clear")
	var runs=[]
	var passed:=true
	for reverse in [false,true]:
		var start:Vector3=(b+dir*6.0) if reverse else (a-dir*6.0)
		var direction:Vector3=-dir if reverse else dir
		var goal:Vector3=a if reverse else b
		start.y=t.height_at(start)+.15
		t.prepare_focus(foot,start);w.player.reset_to(foot);w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,atan2(-direction.x,-direction.z)),start))
		w.set_physics_process(true);await ticks(35)
		var adapter=w.session.car
		var authority:bool=adapter.claim_driver(w)
		var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0)
		var crossed:=false;var loss:=false;var max_lateral:=0.0;var max_vertical:=0.0;var seen_wet:=false
		for i in 550:
			adapter.submit_drive_command(w,0.0,.48,0.0,0.0);await physics_frame
			var p:Vector3=w.car.position
			crossed=crossed or (p-goal).dot(direction)>2.0
			loss=loss or w.car.wheels.all(func(q):return not q.grounded)
			max_lateral=maxf(max_lateral,absf((p-a).dot(side)))
			max_vertical=maxf(max_vertical,absf(p.y-t.height_at(p)))
			seen_wet=seen_wet or t.water_contains(p)
			if crossed:break
		adapter.release_driver(w);w.set_physics_process(false)
		var ok:=authority and neutral and crossed and not loss and seen_wet and max_lateral<2.1 and max_vertical<1.0
		passed=passed and ok
		runs.append({"reverse":reverse,"crossed":crossed,"all_wheels_airborne":loss,"max_lateral_m":max_lateral,"max_body_ground_m":max_vertical,"crossed_mapped_water":seen_wet,"pos":str(w.car.position)})
		print("T5_BRIDGE_ROLL ",JSON.stringify(runs[-1]))
	check(passed,"actual Sport bidirectional bridge drive: both dry–water–dry joins, no wheel loss or false reset")
	var r={"checks":checks,"failures":failures,"bridge":t.bridge_stats(),"max_jolt_m":max_err,"max_skin_m":max_skin,"max_end_step_m":end_err,"wet_samples":wet,"minimum_observed_top_water_m":min_water,"runs":runs}
	if not report.is_empty():
		var f:=FileAccess.open(report,FileAccess.WRITE);f.store_string(JSON.stringify(r,"\t"));f.close()
	print("T5 BRIDGE QA ",checks-failures,"/",checks)
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	var until:=Time.get_ticks_msec()+400
	while Time.get_ticks_msec()<until:
		OS.delay_msec(8);await process_frame
	quit(1 if failures>0 else 0)
