extends SceneTree
# T6 actual production World: reviewed source-ID geometry, actual terrain
# layer, source-derived junction overlay, and straight rolling checks.
const Roaded=preload("res://game/world/TomskRoaded.gd")
var checks:=0
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func v(a:Array)->Vector3:return Vector3(float(a[0]),float(a[1]),float(a[2]))
func xz(a:Array)->Vector3:return Vector3(float(a[0]),0,float(a[1]))
func ray(w:Node3D,a:Vector3,b:Vector3,mask:int)->Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,mask))
func building(hit:Dictionary)->bool:
	return not hit.is_empty() and is_instance_valid(hit.get("collider")) and hit.collider.has_meta("tomsk_building_owner")
func vertical(w:Node3D,p:Vector3,mask:int=32)->Dictionary:
	return ray(w,Vector3(p.x,310,p.z),Vector3(p.x,-30,p.z),mask)
func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=2:printerr("Expected absolute building and junction fixture JSON paths");quit(2);return
	var bf:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var jf:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110)
	var t:Roaded=w.tomsk as Roaded
	check(t!=null and w.map_index==3 and t.buildings.stats().ready and t.roads.stats().ready,"actual T6 World has streamed T3/T4/T5 layers")
	if t==null:quit(1);return
	var overlay:=t.roads.graph_derived_junction_qa()
	var e1:=t.roads.graph_edge(9930);var e2:=t.roads.graph_edge(20320)
	check(t.roads.stats().t6_derived_junction_ready and int(e1.way_id)==110520819 and int(e2.way_id)==160755757 and e1.t6_gameplay_parts.size()==2 and e2.t6_gameplay_parts.size()==2 and overlay.derived_node.id=="t6-derived-junction-35899","game-only four-arm derived junction retains original source ways/IDs")
	var level:=t.roads.graph_edge(50534);var passage:=t.roads.graph_edge(40146)
	check(level.t6_effective_structure=="explicit_nonzero_level_unresolved" and str(level.source_tags.level)=="1" and passage.t6_effective_structure=="mapped_provisional_aperture_review" and str(passage.source_tags.tunnel)=="building_passage","nonzero-level and mapped aperture status does not overwrite raw OSM tags")
	var roof_road:=t.roads.graph_edge(760)
	check(t.roads.stats().t6_semantic_edge_count==148 and roof_road.t6_effective_structure=="open_roof_clearance_unverified" and not roof_road.t6_geometry_review.vehicle_clearance_certified and roof_road.t6_geometry_review.modeled_upper_surface_below_policy and int(roof_road.way_id)==23064147,"low modeled roof clearance is explicitly not vehicle-certified, raw OSM source retained")
	var residual_count:=0;var residual_ok:=true
	for item:Dictionary in overlay.road_semantic_overrides:
		if not bool(item.get("residual_ground_volume_conflict",false)):continue
		residual_count+=1
		var edge:=t.roads.graph_edge(int(item.source_edge_id))
		residual_ok=residual_ok and not edge.is_empty() and int(edge.way_id)==int(item.source_osm_way) and not bool(edge.t6_automatic_route_allowed) and not bool(edge.t6_vehicle_clearance_certified) and not bool(edge.t6_pedestrian_clearance_certified) and edge.runtime_support=="blocked_by_retained_volume_review" and bool(edge.t6_geometry_review.residual_ground_volume_conflict)
	check(residual_count==71 and residual_ok,"all 71 actual retained-volume overlaps explicitly fail closed in live graph API, raw source identity retained")
	var garage:=t.roads.graph_edge(47620);var gate:=t.roads.graph_edge(11232);var school:=t.roads.graph_edge(5923)
	check(garage.t6_geometry_review.residual_solid_review.access_status=="source_customer_garage_doors_no_public_through" and garage.t6_geometry_review.residual_solid_review.access_evidence.size()>=2 and gate.t6_geometry_review.residual_solid_review.access_status=="source_private_gate_no_public_through" and gate.t6_geometry_review.residual_solid_review.access_evidence.size()>=1 and school.t6_geometry_review.residual_solid_review.access_status=="source_school_entrance_not_public_through" and school.t6_geometry_review.residual_solid_review.access_evidence.size()>=1 and str(school.source_tags.highway)=="footway","source-supported customer garage, private gate and school entrance remain restricted/review, not public through")
	var original_spawn:=t.gameplay_spawn();var foot:Vector3=original_spawn*Vector3(-2.2,0,1.10);foot.y=t.height_at(foot)+.15
	w.set_physics_process(false)
	var fixture_hits:=0
	var fixture_bad:=0
	for case:Dictionary in bf.cases:
		var pos:=xz(case.fixture_origin_xz);t.prepare_focus(pos,pos);await ticks(3)
		var good:=true
		for rr:Dictionary in case.rays:
			var hit:=ray(w,v(rr.from_world_xyz),v(rr.to_world_xyz),int(rr.mask))
			var actual_hit:=not hit.is_empty() if int(rr.mask)==32 else building(hit)
			var ok:=actual_hit==bool(rr.new_hit_expected)
			if ok and actual_hit and rr.new_expected_y!=null:ok=absf(float(hit.position.y)-float(rr.new_expected_y))<.055
			if ok and actual_hit and rr.new_expected_normal_y!=null and int(rr.mask)==1:
				ok=absf(float(hit.normal.y)-float(rr.new_expected_normal_y))<.12
			if not ok:print("T6_SOURCE_RAY_FAIL ",case.osm_id," ",rr.name," got=",hit," expected=",rr.new_hit_expected," y=",rr.new_expected_y)
			if not ok:fixture_bad+=1
			fixture_hits+=1;good=good and ok
		check(good,"actual building/source fixture "+str(case.osm_id))
	print("T6_PACK_RAYS total=",fixture_hits," failures=",fixture_bad)
	# Known w697605120 T4 aperture remains physically open; group2 is a
	# diagnostic narrow skin, not an independent road-support collision.
	var portal:=Vector3(845.824919,0,-3326.052398)
	t.prepare_focus(portal,portal);await ticks(3)
	var g:=vertical(w,portal);var rs:=t.roads.qa_skin_height(portal,[2])
	check(not g.is_empty() and not is_nan(rs) and absf(rs-float(g.position.y)-.018)<.03,"mapped passage review skin uses original single ground support")
	var node:=xz(jf.junction.xz);t.prepare_focus(node,node);await ticks(3)
	var n:=0;var bad_n:=0;var max_err:=0.0
	for row:Dictionary in jf.source_edge_rows:
		for probe:Dictionary in row.source_probe:
			var p:=xz(probe.xz);var h:=vertical(w,p);var skin:=t.roads.qa_skin_height(p)
			n+=1
			if h.is_empty() or is_nan(skin) or t.water_contains(p):bad_n+=1;continue
			max_err=maxf(max_err,maxf(absf(float(h.position.y)-float(probe.actual_y)),absf(skin-float(h.position.y)-.018)))
	print("T6_JUNCTION_RAYS n=",n," bad=",bad_n," max_err=",max_err)
	check(n==54 and bad_n==0 and max_err<.035,"54 actual junction/lateral probes, single terrain and continuous skin")
	var runs_ok:=true
	var adapter=w.session.car
	for run0:Dictionary in jf.straight_sport_runs:
		var start:=xz(run0.start_xz);var goal:=xz(run0.end_xz);var dir:=(goal-start).normalized()
		var lateral:=Vector3(-dir.z,0,dir.x);start.y=t.height_at(start)+.15
		t.prepare_focus(foot,start);w.player.reset_to(foot);w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,float(run0.yaw_rad)),start))
		w.set_physics_process(true);await ticks(35)
		var authority:bool=adapter.claim_driver(w);var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0)
		var crossed:=false;var loss:=false;var max_lat:=0.0;var max_v:=0.0
		for i in 550:
			adapter.submit_drive_command(w,0.0,.48,0.0,0.0);await physics_frame
			var p:Vector3=w.car.position;max_lat=maxf(max_lat,absf((p-start).dot(lateral)))
			loss=loss or w.car.wheels.all(func(q):return not q.grounded)
			var hh:=t.height_at(p)
			if not is_nan(hh):max_v=maxf(max_v,absf(p.y-hh))
			if (p-goal).dot(dir)>-1.0:crossed=true;break
		adapter.release_driver(w);w.set_physics_process(false)
		var ok:=authority and neutral and crossed and not loss and max_lat<2.1 and max_v<1.0
		runs_ok=runs_ok and ok
		print("T6_JUNCTION_DRIVE edge=",run0.edge," direction=",run0.direction," crossed=",crossed," loss=",loss," lateral=",max_lat," body_y=",max_v)
	check(runs_ok,"four actual straight Sport traversals through the derived dry junction, both source directions")
	w.set_physics_process(true);w.reset();await ticks(100)
	check(w.player.grounded and w.car.wheels.all(func(q):return q.grounded),"reset returns actual safe dry actors")
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 35:OS.delay_msec(8);await process_frame
	print("TOMSK_T6_CORRECTIONS checks=",checks," failures=",failures)
	quit(failures)
