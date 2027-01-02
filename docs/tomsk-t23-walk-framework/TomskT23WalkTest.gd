extends SceneTree
# T21 actual game entry, read-only T23 query and real Jolt floor probes.
var failures:Array=[]
var checks:=0
var world:Node
func _initialize()->void:run.call_deferred()
func test(ok:bool,label:String,detail:Variant=null)->void:
	checks+=1
	if not ok:failures.append({"label":label,"detail":detail});printerr("FAIL ",label," ",detail)
func ticks(n:int)->void:
	for i in n:await physics_frame
func vec(q:Array)->Vector3:return Vector3(float(q[0]),float(q[1]),float(q[2]))
func ray(t:Node,p:Vector3,mask:int)->Dictionary:
	return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*1.2,p-Vector3.UP*1.2,mask))
func run()->void:
	var menu:Node=load("res://game/ui/shell/MainMenu.tscn").instantiate();root.add_child(menu);current_scene=menu
	await ticks(3);menu.call("_start",false)
	for j in 2000:
		await process_frame
		if is_instance_valid(current_scene) and current_scene.has_method("open_maps"):world=current_scene;break
	test(world!=null,"real MainMenu starts World")
	if world==null:quit(1);return
	await ticks(16);world.open_maps();world.radial.choose(world.MAPS.find("Томск"));await ticks(30)
	var t:Node=world.tomsk
	test(t!=null and int(world.map_index)==3,"actual Tomsk map")
	if t==null:quit(1);return
	world.set_physics_process(false);world.set_process(false);world.player.set_physics_process(false);world.player.set_process(false);world.car.freeze=true
	var query:RefCounted=load("res://game/world/tomsk/t23/TomskT23WalkFramework.gd").new()
	test(query.open(),"T23 query archive opens")
	var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/t23/TomskT23WalkFixture.json"))
	var cnt:Dictionary={};var unique:Dictionary={};var nf:=0;var np:=0;var feature_cases:Dictionary={}
	for s:int in query.sectors:
		var cell:Dictionary=query._get_owner(s)
		test(not cell.is_empty(),"owner chunk %d"%s)
		for e:Dictionary in cell.edges:
			test(not unique.has(e.id),"unique "+str(e.id));unique[e.id]=true;cnt[e.state]=int(cnt.get(e.state,0))+1
		nf+=cell.features.size();np+=cell.proposals.size()
		for f:Dictionary in cell.features:
			if not feature_cases.has(f.kind):feature_cases[f.kind]=f
		test(cell.proposals.all(func(r):return not bool(r.authorized)),"owner proposals withheld %d"%s)
	test(cnt.size()==data.counts.size() and cnt.keys().all(func(k):return int(cnt[k])==int(data.counts[k])),"all state counts",[cnt,data.counts])
	test(nf==int(data.feature_count) and np==int(data.proposal_count),"feature/proposal counts",[nf,np])
	# Mode isolation and queries for actual referenced source edges.
	for state:String in data.state_examples:
		var ex:Dictionary=data.state_examples[state];var s:=int(ex.sector)
		var all:Dictionary=query.query_sector(s,"all")
		test(all.edges.any(func(e):return e.id==ex.id and e.state==state),"all mode exposes "+state)
		var strict:Dictionary=query.query_sector(s,"verified")
		test(strict.edges.all(func(e):return query.verified.has(e.state)) and strict.proposals.is_empty(),"strict excludes review and shared "+state)
		var conditional:Dictionary=query.query_sector(s,"conditional")
		test(conditional.edges.all(func(e):return query.verified.has(e.state) or e.state=="conditional_shared_local"),"conditional mode still excludes review")
		test(strict.edges.any(func(e):return e.id==ex.id)==query.verified.has(state),"strict eligibility for "+state)
	# Dry source support sampled in actual World, with graph verification independent.
	for f:Dictionary in feature_cases.values():
		var p:=Vector2(float(f.xz[0]),float(f.xz[1]))
		test(query.feature_by_id(f.id,p).get("id","")==f.id,"feature_by_id "+str(f.kind))
		test(query.nearby_features(p,1.,f.kind).any(func(rr):return rr.feature.id==f.id),"nearby source feature "+str(f.kind))
	var physics_points:=0
	for site:Dictionary in data.sites:
		var q:=vec(site.points[1]);t.prepare_focus(q,q);await ticks(4)
		var sector:int=query.sector_at(Vector2(q.x,q.z));var mode:="conditional" if site.state=="conditional_shared_local" else "verified";var here:Dictionary=query.query_sector(sector,mode)
		var found:Array=here.edges.filter(func(e):return e.id==site.id)
		test(found.size()==1,"reference query "+str(site.id))
		if found.size()==1:
			var row:Dictionary=found[0];var endpoint:Array=row.coords[0] if str(row.dirs).contains("+") else row.coords[-1];var node:String=row.u if str(row.dirs).contains("+") else row.v
			var connected:Array=query.connections(node,Vector2(float(endpoint[0]),float(endpoint[2])),mode)
			test(connected.any(func(e):return e.id==site.id),"exact source directional node query "+str(site.id))
		for p0:Array in site.points:
			var p:=vec(p0);var near:Dictionary=query.nearest(Vector2(p.x,p.z),2.,mode)
			test(not near.is_empty() and float(near.distance_m)<.05,"nearest existing source path "+str(site.id))
			var a:=ray(t,p,1);var b:=ray(t,p,32)
			test(not a.is_empty() and absf(float(a.get("position",Vector3.INF).y)-p.y)<.07,site.id+" dry floor",[p0,a.get("position",Vector3.ZERO)])
			test(not b.is_empty() and absf(float(b.get("position",Vector3.INF).y)-p.y)<.07,site.id+" original support layer",[p0,b.get("position",Vector3.ZERO)])
			physics_points+=1
	test(query.query_sector(-1,"all").edges.is_empty() and query.nearest(Vector2(1e6,1e6)).is_empty(),"outside map")
	var st:Dictionary=query.stats();test(int(st.errors)==0 and int(st.cache_entries)<=8 and int(st.cached_raw_bytes)<=32*1024*1024,"bounded cache, no parse errors",st)
	var out:Dictionary={"checks":checks,"errors":failures,"owner_tiles":query.sectors.size(),"reference_tiles":query.refs.size(),"states":cnt,"features":nf,"proposals":np,"runtime_sites":data.sites.size(),"physics_points":physics_points,"query":st,"entry":"actual MainMenu -> World map radial -> Tomsk -> RefCounted query; no runtime physics edits"}
	var ff:=FileAccess.open("user://t23-walk-runtime.json",FileAccess.WRITE);ff.store_string(JSON.stringify(out,"  "));ff.close()
	world.vehicle_audio.bind_vehicle(null);world.queue_free()
	for i in 20:
		OS.delay_msec(8);await process_frame
	print("T23_WALK ",JSON.stringify(out));quit(0 if failures.is_empty() else 1)

