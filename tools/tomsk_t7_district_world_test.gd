extends SceneTree
# T7 actual production World in isolated copy. No save files in original profile.
var w:Node3D
var t:Node3D
var checks:=0
var failures:=0
var fixture:Dictionary
var output:=""
var is_patch:=false
var results:Dictionary={}
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func frames(n:int)->void:
	for i in n:await process_frame
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func pos(a:Array)->Vector3:return Vector3(float(a[0]),0,float(a[1]))
func ray(p:Vector3,top:float,bottom:float)->Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x,top,p.z),Vector3(p.x,bottom,p.z),32))
func stamp()->void:
	var f:=FileAccess.open(output.path_join("patch-test.json" if is_patch else "baseline-test.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(results,"\t"))
func run()->void:
	var fpath:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):fpath=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	is_patch=OS.get_cmdline_user_args().has("--tomsk-t7-patch")
	if fpath.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(fpath))
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110)
	t=w.tomsk
	check(t!=null and w.map_index==3 and t.roads.stats().ready and t.buildings.stats().ready,"actual World T6/T7 layers loaded")
	if t==null:quit(1);return
	check(t._t7_patch.faces.size()==(7 if is_patch else 0),"district sectors loaded")
	if OS.get_cmdline_user_args().has("--t7-render"):
		await views()
		w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(25);quit(failures);return
	w.set_physics_process(false)
	var max_y:=0.0;var max_skin:=0.0;var max_api:=0.0;var missing:=0;var duplicates:=0;var records:Array=[]
	var last_sector:=-1
	for rec:Dictionary in fixture.probes:
		var p:=pos(rec.xz)
		if int(rec.sector)!=last_sector:
			t.prepare_focus(p,p);await ticks(3);last_sector=int(rec.sector)
		var hit:=ray(p,310,-30)
		var skin:float=t.roads.qa_skin_height(p)
		var api:float=t.height_at(p)
		if hit.is_empty() or is_nan(skin) or is_nan(api):missing+=1;continue
		var yy:float=hit.position.y
		var err:=absf(yy-float(rec.solid_y)) if is_patch else absf(yy-api)
		max_y=maxf(max_y,err);max_skin=maxf(max_skin,absf(skin-yy-.018));max_api=maxf(max_api,absf(api-yy))
		if not ray(p,yy-.003,yy-5.0).is_empty():duplicates+=1
		records.append({"sector":rec.sector,"xz":rec.xz,"actual_y":yy,"skin_y":skin,"api_y":api,"expected_patch_y":rec.solid_y})
	print("T7 RAYS patch=",is_patch," n=",records.size()," missing=",missing," duplicates=",duplicates," yerr=",max_y," skinerr=",max_skin," apierr=",max_api)
	check(records.size()==fixture.probes.size() and missing==0 and max_y<.006 and max_skin<.035 and max_api<.006 and duplicates==0,"actual Jolt support, height API and visual skin: one support; all district probes")
	var runs:Array=[]
	var adapter=w.session.car
	var foot:Vector3=t.gameplay_spawn().origin+Vector3(-2,0,1);foot.y=t.height_at(foot)+.15
	for run0:Dictionary in fixture.runs:
		var start:=pos(run0.start_xz);var goal:=pos(run0.end_xz);var dir:=(goal-start).normalized();var lateral:=Vector3(-dir.z,0,dir.x)
		start.y=t.height_at(start)+.15
		t.prepare_focus(foot,start);w.player.reset_to(foot);w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,float(run0.yaw_rad)),start))
		w.set_physics_process(true);await ticks(2)
		var authority:bool=adapter.claim_driver(w)
		var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0,false)
		for i in 30:
			adapter.submit_drive_command(w,0.0,0.0,1.0,0.0,false);await physics_frame
		var crossed:=false;var loss:=false;var max_lat:=0.0;var max_v:=0.0;var max_speed:=0.0;var ticks_used:=0;var travel:=0.0
		for i in 820:
			adapter.submit_drive_command(w,0.0,.72,0.0,0.0);await physics_frame
			var p:Vector3=w.car.position;max_lat=maxf(max_lat,absf((p-start).dot(lateral)))
			loss=loss or w.car.wheels.all(func(q):return not q.grounded)
			var hh:float=t.height_at(p)
			if not is_nan(hh):max_v=maxf(max_v,absf(p.y-hh))
			ticks_used=i+1;max_speed=maxf(max_speed,w.car.linear_velocity.length())
			travel=(p-start).dot(dir)
			if (p-goal).dot(dir)>-1.0:crossed=true;break
			if max_lat>4.0:break
		adapter.release_driver(w);w.set_physics_process(false)
		var ok:=authority and neutral and crossed and not loss and max_lat<2.1 and max_v<1.0
		var logged:Dictionary={"sector":run0.sector,"yaw_rad":run0.yaw_rad,"crossed":crossed,"authority":authority,"neutral_release":neutral,"loss_all_wheels":loss,"max_lateral_m":max_lat,"max_body_height_m":max_v,"max_speed_kmh":max_speed*3.6,"progress_m":travel,"target_m":run0.distance_m,"ticks":ticks_used,"passed":ok}
		runs.append(logged);print("T7 DRIVE ",JSON.stringify(logged))
		check(ok,"Sport traverse sector "+str(run0.sector)+" yaw "+str(run0.yaw_rad))
	results={"patch":is_patch,"checks":checks,"failures":failures,"rays":{"n":records.size(),"missing":missing,"duplicates":duplicates,"max_support_error_m":max_y,"max_skin_error_m":max_skin,"max_api_error_m":max_api,"records":records},"runs":runs}
	stamp();w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 35:OS.delay_msec(8);await process_frame
	print("T7 WORLD checks=",checks," failures=",failures)
	quit(failures)
func views()->void:
	if DisplayServer.get_name()=="headless":check(false,"render display required");return
	w.set_process(false);w.set_physics_process(false);w.player.set_process(false);w.player.set_physics_process(false)
	for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
	w.hud.hide();w.controls.hide();w.pause_panel.hide()
	var cam:=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.15
	var taken:Dictionary={}
	for run0:Dictionary in fixture.runs:
		if taken.has(run0.sector):continue
		taken[run0.sector]=true
		var start:=pos(run0.start_xz);var goal:=pos(run0.end_xz);var dir:=(goal-start).normalized()
		start.y=t.height_at(start)+.15
		w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,float(run0.yaw_rad)),start))
		t.prepare_focus(start,start);await frames(55)
		var mid:=start.lerp(goal,.48);mid.y=t.height_at(mid)+1.2
		var side:=Vector3(-dir.z,0,dir.x)
		cam.position=start-dir*9+side*7+Vector3(0,5,0);cam.look_at(mid)
		await frames(55);await RenderingServer.frame_post_draw
		var image:=root.get_texture().get_image()
		var path:=output.path_join(("T7" if is_patch else "T6")+"_World_sector_"+str(run0.sector)+".png")
		var error:=image.save_png(path)
		check(error==OK,"actual World render "+path)

