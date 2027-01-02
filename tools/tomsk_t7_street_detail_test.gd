extends SceneTree
var w:Node3D
var t:Node3D
var fixture:Dictionary
var output:=""
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	if not ok:failures+=1;printerr("FAIL ",label)
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path));w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	if t==null:quit(1);return
	w.set_physics_process(false);var last:=-1;var maxerr:=0.0;var count:=0;var details:Array=[]
	for q:Dictionary in fixture.probes:
		var p:=Vector3(float(q.xz[0]),0,float(q.xz[1]));var id:=int(q.sector)
		if id!=last:
			t.prepare_focus(p,p);await ticks(3);last=id;var d:Dictionary=t.street_detail.stats();check(d.active_sectors>0 and d.triangles>0 and d.physics_nodes==0,"curb mesh visual only");details.append(d)
		var hit:Dictionary=t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x,300,p.z),Vector3(p.x,-30,p.z),32));if hit.is_empty():failures+=1;continue
		var err:=absf(float(hit.position.y)-float(q.solid_y));maxerr=maxf(maxerr,err);check(err<.006,"curb area still has original terrain support");var below:Dictionary=t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x,hit.position.y-.003,p.z),Vector3(p.x,hit.position.y-5,p.z),32));check(below.is_empty(),"one support below visual curb");count+=1
	var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"probes":count,"failures":failures,"max_support_error_m":maxerr,"details":details}));f.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 15:OS.delay_msec(8);await process_frame
	print("CURB QA probes=",count," failures=",failures," max_error_m=",maxerr);quit(failures)
