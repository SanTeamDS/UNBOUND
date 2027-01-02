extends SceneTree
# T7 citywide CPU/collision diagnostic: production World and existing source fixtures.
# Headless does not instantiate renderer meshes or measure GPU/Android FPS.
var w:Node3D
var t:Node3D
var checks:=0
var failures:=0
var fail_rows:Array=[]
var rows:Array=[]
var timing:Array=[]
var mobile:=false
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String,detail:Variant=null)->void:
	checks+=1
	if not ok:
		failures+=1;fail_rows.append({"check":label,"detail":detail});printerr("FAIL ",label," ",detail)
func pos(a:Array)->Vector3:return Vector3(float(a[0]),0,float(a[1]))
func vec(p:Vector3)->Array:return [p.x,p.y,p.z]
func finite(x:float)->Variant:return x if is_finite(x) else null
func sector(p:Vector3)->int:
	var c:Vector2i=t.tile_at(p);return c.y*40+c.x
func ray(p:Vector3,mask:int,top:float=350.,bottom:float=-40.,exclude:Array[RID]=[])->Dictionary:
	var query:=PhysicsRayQueryParameters3D.create(Vector3(p.x,top,p.z),Vector3(p.x,bottom,p.z),mask,exclude)
	return t.get_world_3d().direct_space_state.intersect_ray(query)
func ray_summary(hit:Dictionary)->Dictionary:
	if hit.is_empty():return {}
	return {"y":hit.position.y,"normal":vec(hit.normal),"collider":str(hit.collider.name),"shape":hit.shape}
func expected_support(a:Vector3,b:Vector3)->Dictionary:
	var expected:Dictionary={}
	for p:Vector3 in [a,b]:
		var c:Vector2i=t.tile_at(p)
		for z in range(maxi(0,c.y-2),mini(43,c.y+3)):
			for x in range(maxi(0,c.x-2),mini(40,c.x+3)):
				if t._kind(z*40+x)!=0:expected[Vector2i(x,z)]=true
	return expected
func shape_contract(body:CollisionObject3D,store:Dictionary)->bool:
	var seen:Dictionary={}
	var owner_count:=0
	var ok:=true
	for owner_id:int in body.get_shape_owners():
		if body.is_shape_owner_disabled(owner_id):continue
		var owner:Object=body.shape_owner_get_owner(owner_id)
		owner_count+=body.shape_owner_get_shape_count(owner_id)
		if owner is CollisionShape3D:
			seen[owner.get_instance_id()]=true
		else:ok=false
	if seen.size()!=store.size() or owner_count!=store.size():ok=false
	for node:CollisionShape3D in store.values():
		ok=ok and is_instance_valid(node) and node.get_parent()==body and not node.disabled and node.shape!=null and seen.has(node.get_instance_id())
	return ok
func focus(a:Vector3,b:Vector3,label:String,phase:String)->Dictionary:
	var before:=Time.get_ticks_usec()
	t.prepare_focus(a,b)
	var elapsed:=Time.get_ticks_usec()-before
	await ticks(3)
	var wanted:=expected_support(a,b)
	var support:Dictionary=t._support
	var centers:Array[Vector2i]=[t.tile_at(a),t.tile_at(b)]
	var expected_builds:Dictionary=t.buildings._get_owners(centers,1)
	var owners:Dictionary=t.buildings._collision
	var ok:=support.size()==wanted.size() and support.keys().all(func(k):return wanted.has(k))
	check(ok,label+" exact active terrain sector union",{"expected":wanted.size(),"actual":support.size()})
	check(shape_contract(t as CollisionObject3D,support) and shape_contract(t._coast_body,t._coast_support),label+" exactly one active Jolt shape per terrain owner")
	var b_ok:=owners.size()==expected_builds.size() and owners.keys().all(func(k):return expected_builds.has(k))
	for id:int in owners:
		var body:StaticBody3D=owners[id]
		b_ok=b_ok and body.get_meta("tomsk_building_owner",-1)==id and (body.collision_layer&32)==0 and (body.collision_layer&1)==1 and body.get_shape_owners().size()==1
	check(b_ok,label+" active building owner refs and wheel layer exclusion")
	var rs:Dictionary=t.roads.stats();var bs:Dictionary=t.buildings.stats()
	check(bool(rs.ready) and bool(rs.graph_ready) and bool(bs.ready) and int(rs.errors)==0 and int(bs.errors)==0,label+" packed road/graph/buildings ready")
	check(int(rs.bridge_bodies)==0,label+" roads create no duplicate support body")
	check(support.size()<=(25 if t.tile_at(a)==t.tile_at(b) else 50) and t._shape_cache.size()<=(12 if mobile else 24) and t._coast_shape_cache.size()<=(8 if mobile else 16),label+" active and cached support budgets")
	check(int(bs.cached_inactive)<=(10 if mobile else 24) and int(bs.cached_raw_bytes)<=(3 if mobile else 8)*1024*1024,label+" building cache budget")
	check(t._t7_patch.refs.size()<=(3 if mobile else 6) or not t._t7_patch.lazy_index,label+" lazy terrain index budget")
	var result:Dictionary={"label":label,"phase":phase,"foot_sector":sector(a),"vehicle_sector":sector(b),"focus_us":elapsed,"support_active":support.size(),"coast_support_active":t._coast_support.size(),"terrain_cache":t._shape_cache.size(),"coast_cache":t._coast_shape_cache.size(),"index_cache":t._t7_patch.refs.size(),"road":rs,"buildings":bs,"memory_static_bytes":int(Performance.get_monitor(Performance.MEMORY_STATIC))}
	timing.append(result)
	return result
func support_probe(f:Dictionary,label:String,graph_cache:Dictionary)->Dictionary:
	var p:=pos(f.xz)
	var started:=Time.get_ticks_usec()
	var h:float=t.solid_height_at(p)
	var water:float=t.water_height_at(p)
	var wh:=ray(p,32)
	if bool(f.get("wet",false)):
		var static_hit:=ray(p,1)
		check(t.water_contains(p) and is_finite(water) and is_nan(h) and wh.is_empty() and static_hit.is_empty() and t.unsafe_position(Vector3(p.x,water-.10,p.z)),label+" mapped water has no fake support")
		return {"xz":f.xz,"sector":sector(p),"water_y":finite(water),"h":finite(h),"wheel":ray_summary(wh),"static":ray_summary(static_hit),"probe_us":Time.get_ticks_usec()-started}
	check(is_finite(h) and not wh.is_empty(),label+" actual solid wheel support")
	var row:Dictionary={"xz":f.xz,"sector":sector(p),"h":finite(h),"water_y":finite(water),"wheel":ray_summary(wh)}
	if is_finite(h) and not wh.is_empty():
		var hh:=ray(p,1,h+.40,h-.40)
		var excluded:Array[RID]=[wh.rid]
		var second:=ray(p,32,350.,-40.,excluded)
		var err:=absf(float(wh.position.y)-h)
		var se:=absf(float(hh.position.y)-h) if not hh.is_empty() else 999.
		var valid_owner:bool=wh.collider==t or wh.collider==t._coast_body
		check(valid_owner and not hh.is_empty() and hh.rid==wh.rid and err<.020 and se<.020 and second.is_empty(),label+" layer1/32 same physical support; no second wheel body",{"wheel_error":err,"static_error":se,"wheel":row.wheel,"static":ray_summary(hh),"second":ray_summary(second)})
		check(not t.unsafe_position(Vector3(p.x,h+.15,p.z)),label+" safely supported dry/deck actor position")
		row["wheel_error"]=err;row["static_error"]=se;row["second_wheel_body"]=ray_summary(second)
		if f.has("groups"):
			var start_skin:=Time.get_ticks_usec()
			var groups:Array=f.groups
			var skin:float=t.roads.qa_skin_height(p,groups)
			row["skin_y"]=finite(skin);row["skin_query_us"]=Time.get_ticks_usec()-start_skin
			var residual:=absf(skin-h-.018) if is_finite(skin) else 999.
			row["skin_error_m"]=residual
			check(residual<.040,label+" actual serialized road/walk/deck skin +0.018m",{"error":residual,"skin":finite(skin),"ground":h})
			# Historical T6 source value is not a target for changed T7 sectors.
			row["t6_skin_y"]=f.get("t6_skin_y")
			row["skin_delta_from_t6"]=finite(skin-float(f.t6_skin_y))
		if f.has("bridge"):
			var deck:float=t.bridge_height_at(p)
			check(is_finite(deck) and absf(deck-h)<.025 and wh.collider==t,label+" documented provisional deck uses existing terrain body")
			if t.water_contains(p):
				check(is_finite(water) and deck>water+.85 and t.unsafe_position(Vector3(p.x,water-.10,p.z)),label+" deck elevated over real water and immersion guard retained")
			row["deck_y"]=finite(deck)
		if f.has("roof_expected_y"):
			var rh:=ray(p,1)
			check(not rh.is_empty() and rh.collider.has_meta("tomsk_building_owner") and int(rh.collider.get_meta("tomsk_building_owner",-1))==int(f.roof_owner) and absf(float(rh.position.y)-float(f.roof_expected_y))<.04 and rh.rid!=wh.rid,label+" cross-sector structure retains roof and ground as separate layer contracts")
			row["roof"]=ray_summary(rh)
	if f.has("edge"):
		var id:=int(f.edge)
		var key:=str(sector(p))
		if not graph_cache.has(key):
			var before:=Time.get_ticks_usec()
			var ee:Array=t.roads.graph_sector(p)
			var refs:Dictionary={}
			for e:Dictionary in ee:refs[int(e.id)]=true
			graph_cache[key]={"refs":refs,"query_us":Time.get_ticks_usec()-before}
		var e:Dictionary=t.roads.graph_edge(id)
		var refs:Dictionary=graph_cache[key].refs
		check(not e.is_empty() and int(e.get("way_id",-1))==int(f.osm_way) and refs.has(id),label+" original OSM edge ID and geographic graph reference",{"edge":id,"way":e.get("way_id"),"sector":sector(p)})
		row["graph"]={"edge":id,"way":e.get("way_id"),"source_tags":e.get("source_tags",{}),"handoff":e.get("handoff_state"),"sector_graph_query_us":graph_cache[key].query_us,"sector_ref_count":refs.size()}
		check(t.roads.stats().graph_cached<=6,label+" graph cache bound")
	row["probe_us"]=Time.get_ticks_usec()-started
	return row
func actor_test(site:Dictionary)->Dictionary:
	var p:=pos(site.focus_xz);var h:float=t.height_at(p)
	if not is_finite(h):return {"passed":false,"actor":site.actor}
	p.y=h+.15
	if str(site.actor)=="player":
		w.player.set_physics_process(true)
		var ok:bool=w.player.reset_to(p)
		w.player.set_controls(Vector2.ZERO,Vector2.ZERO,false,false,false,false,false,0)
		await ticks(45)
		var feet:Vector3=w.player.position
		var grounded:bool=w.player.is_on_floor() and w.player.grounded
		w.player.set_physics_process(false)
		var passed:bool=ok and grounded and not t.unsafe_position(feet) and Vector2(feet.x-p.x,feet.z-p.z).length()<=1.
		check(passed,site.id+" actual R4 character grounded after reset",{"settled":vec(feet),"grounded":grounded})
		return {"actor":"player","passed":passed,"grounded":grounded,"position":vec(feet)}
	var car:RigidBody3D=w.car
	car.freeze=false
	car.reset_vehicle(Transform3D(Basis(Vector3.UP,float(site.yaw)),p))
	await ticks(2)
	var adapter:Node=w.session.car
	var claimed:bool=adapter.claim_driver(w)
	var neutral:bool=adapter.submit_drive_command(w,0.,0.,0.,0.,false)
	var cmd_ok:=neutral
	for i in 45:
		cmd_ok=adapter.submit_drive_command(w,0.,0.,1.,0.,false) and cmd_ok
		await physics_frame
	var grounded_count:=0
	for q in car.wheels:
		if q.grounded:grounded_count+=1
	var settled:=car.position
	var passed:bool=claimed and cmd_ok and grounded_count==4 and not t.unsafe_position(settled) and Vector2(settled.x-p.x,settled.z-p.z).length()<=3.
	adapter.release_driver(w);car.freeze=true
	check(passed,site.id+" actual Sport grounded four wheels after reset",{"contacts":grounded_count,"claimed":claimed,"neutral":neutral,"commands_ok":cmd_ok,"settled":vec(settled)})
	return {"actor":"car","passed":passed,"contacts":grounded_count,"claimed":claimed,"neutral":neutral,"commands_ok":cmd_ok,"position":vec(settled)}
func summary(phase:String)->Dictionary:
	var vals:Array=[]
	var max_label:=""
	var max_us:=-1
	for r:Dictionary in timing:
		if str(r.phase)!=phase:continue
		var v:=int(r.focus_us);vals.append(v)
		if v>max_us:max_us=v;max_label=r.label
	vals.sort()
	if vals.is_empty():return {}
	return {"n":vals.size(),"p50_us":vals[maxi(0,ceili(vals.size()*.50)-1)],"p95_us":vals[maxi(0,ceili(vals.size()*.95)-1)],"max_us":max_us,"max_label":max_label}
func run()->void:
	var path:="";var output:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty() or DisplayServer.get_name()!="headless":quit(2);return
	var fixture:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	mobile=OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--tomsk-t7-mobile-budget")
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55)
	var started:=Time.get_ticks_usec()
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"))
	var map_sync:=Time.get_ticks_usec()-started
	await ticks(110)
	t=w.tomsk
	if t==null or not t.roads.stats().ready or not t.buildings.stats().ready:quit(1);return
	check(w.map_index==3 and w.get_node("Floor").collision_layer==0,"actual World uses proper Tomsk map")
	check(Engine.physics_ticks_per_second==60 and w.car.road_mask==32,"60Hz and original road wheel layer")
	check(w.player.grounded and w.car.wheels.all(func(q):return q.grounded) and w.session.can_board(),"actual spawn player, Sport four contacts, boarding")
	var spawn:Dictionary={"foot":vec(w.player.position),"vehicle":vec(w.car.position),"player_grounded":w.player.grounded,"all_wheels_grounded":w.car.wheels.all(func(q):return q.grounded),"board":w.session.can_board()}
	w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
	# 19 diverse geographic site jumps (diagnostic focus, not a contiguous route).
	for site:Dictionary in fixture.sites:
		var label:=str(site.id);var p:=pos(site.focus_xz)
		var r:Dictionary=await focus(p,p,label,"cold_sequence")
		var probes:Array=[]
		var graphs:Dictionary={}
		for f:Dictionary in site.probes:probes.append(support_probe(f,label,graphs))
		var act:Dictionary={}
		if site.has("actor"):act=await actor_test(site)
		rows.append({"id":label,"category":site.category,"focus":r,"probes":probes,"actor":act})
		print("CITY site=",label," sector=",sector(p)," focus_us=",r.focus_us," probes=",probes.size()," failures=",failures)
	# Reverse sequence: same points visited again, cached where runtime keeps entries.
	var rev:Array=fixture.sites.duplicate();rev.reverse()
	for site:Dictionary in rev:
		var p:=pos(site.focus_xz)
		await focus(p,p,str(site.id),"revisit_sequence")
		support_probe(site.probes[0],str(site.id)+" revisit",{})
	# Deliberate disjoint player/vehicle centers for worst-case union budgets.
	for pair:Dictionary in fixture.dual_focus:
		var a:=pos(pair.foot_xz);var b:=pos(pair.vehicle_xz)
		await focus(a,b,str(pair.label),"dual_focus")
		support_probe({"xz":pair.foot_xz},str(pair.label)+" foot",{})
		support_probe({"xz":pair.vehicle_xz},str(pair.label)+" vehicle",{})
	# Real mapped adjacent-sector seam repeated without inventing an off-road route.
	var pair:Array=fixture.adjacent_transition_pair
	for i in 12:
		var p:=pos(pair[i%2])
		await focus(p,p,"adjacent_"+str(i),"adjacent_sector")
		support_probe({"xz":pair[i%2]}, "adjacent_"+str(i),{})
	# Restore normal World spawn, use ordinary reset to validate no stale focus state.
	w.set_physics_process(true);w.set_process(true);w.player.set_process(true);w.player.set_physics_process(true);w.car.freeze=false
	w.reset();await ticks(110)
	var reset_ok:bool=w.player.grounded and w.car.wheels.all(func(q):return q.grounded)
	check(reset_ok,"normal World reset restores player and four wheel contacts")
	var report:Dictionary={"method":"Headless CPU focus/real Jolt and actual packed source queries; not GPU mesh/FPS certification and not new connected routes. Active support owners and independent wheel colliders checked, not triangle-level duplicate proof.","fixture_site_count":fixture.site_count,"fixture_probe_count":fixture.probe_count,"map_sync_us":map_sync,"spawn":spawn,"reset_ok":reset_ok,"physics_hz":Engine.physics_ticks_per_second,"mode":OS.get_cmdline_user_args(),"checks":checks,"failures":failures,"failed_checks":fail_rows,"rows":rows,"focus_measurements":timing,"timing_summary":{"cold_sequence":summary("cold_sequence"),"revisit_sequence":summary("revisit_sequence"),"dual_focus":summary("dual_focus"),"adjacent_sector":summary("adjacent_sector")},"final_road":t.roads.stats(),"final_buildings":t.buildings.stats(),"terrain_index_build_us":t._t7_patch.index_build_us}
	var ff:=FileAccess.open(output,FileAccess.WRITE);ff.store_string(JSON.stringify(report,"\t"));ff.close()
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 20:OS.delay_msec(8);await process_frame
	print("CITYWIDE QA checks=",checks," failures=",failures);quit(0 if failures==0 else 1)



