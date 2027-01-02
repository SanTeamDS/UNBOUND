extends SceneTree
# District streaming QA, actual World in headless or Forward+/Mobile PC renderer.
var w:Node3D
var t:Node3D
var fixture:Dictionary
var output:=""
var failures:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func frames(n:int)->void:
	for i in n:await RenderingServer.frame_post_draw
func pos(a:Array)->Vector3:return Vector3(float(a[0]),0,float(a[1]))
func check(ok:bool,label:String)->void:
	if not ok:failures+=1;printerr("FAIL ",label)
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path))
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55)
	var before:=Time.get_ticks_usec();w.open_maps();w.radial.choose(w.MAPS.find("Томск"));var map_sync_us:=Time.get_ticks_usec()-before
	await ticks(110);t=w.tomsk;check(t!=null and w.map_index==3 and t.roads.stats().ready,"World available")
	if t==null:quit(1);return
	var mobile:=OS.get_cmdline_user_args().has("--tomsk-t7-mobile-budget");var render:=DisplayServer.get_name()!="headless"
	w.set_process(false);w.set_physics_process(false);w.player.set_process(false);w.player.set_physics_process(false);w.car.freeze=true
	var cam:Camera3D
	if render:
		for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
		w.hud.hide();w.controls.hide();w.pause_panel.hide();Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		cam=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.15
	var targets:Array=[];var seen:Dictionary={}
	for r:Dictionary in fixture.runs:
		if seen.has(int(r.sector)):continue
		seen[int(r.sector)]=true;targets.append(r)
	var rows:Array=[];var render_rows:Array=[]
	for cycle in 2:
		for r:Dictionary in targets:
			var id:=int(r.sector);var start:=pos(r.start_xz);var end:=pos(r.end_xz);var center:=start.lerp(end,.5);var dir:=(end-start).normalized();var side:=Vector3(-dir.z,0,dir.x)
			before=Time.get_ticks_usec();t.prepare_focus(center,center);var focus_us:=Time.get_ticks_usec()-before
			await ticks(3)
			var h:float=t.height_at(center);var hit:Dictionary=t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(center.x,300,center.z),Vector3(center.x,-30,center.z),32));check(is_finite(h) and not hit.is_empty() and absf(float(hit.position.y)-h)<.006,"streamed physical support "+str(id))
			var support_count:int=t._support.size();var shape_cache:int=t._shape_cache.size();check(support_count<=25,"single focus active sector budget");check(shape_cache<=(12 if mobile else 24),"shape cache limit")
			if render:
				center.y=h+1.1;cam.position=center-dir*14+side*9+Vector3(0,7,0);cam.look_at(center+dir*25)
				await frames(120)
				var last:=Time.get_ticks_usec()
				for i in 90:
					await RenderingServer.frame_post_draw
					var now:=Time.get_ticks_usec();render_rows.append({"sector":id,"cycle":cycle,"frame":i,"frame_wall_us":now-last,"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),"draw_calls":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)});last=now
			var rs:Dictionary=t.roads.stats();var bs:Dictionary=t.buildings.stats();check(rs.errors==0 and bs.errors==0,"road/building streamer errors")
			if render:check(rs.pending==0 and bs.pending_visual==0,"warm visual owners drained")
			check(t._t7_patch.refs.size()<=(3 if mobile else 6) or not t._t7_patch.lazy_index,"lazy index cache limit")
			rows.append({"sector":id,"cycle":cycle,"focus_us":focus_us,"support":support_count,"shape_cache":shape_cache,"height_index_count":t._t7_patch.refs.size(),"road":rs,"buildings":bs,"actual_height":h,"ray_hit":not hit.is_empty()})
			print("STREAM",cycle," sector=",id," focus_us=",focus_us," support=",support_count," index=",t._t7_patch.refs.size()," road_visual=",rs.visual_sectors)
	var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"mode":OS.get_cmdline_user_args(),"map_sync_us":map_sync_us,"failures":failures,"rows":rows,"render_rows":render_rows,"index_build_us":t._t7_patch.index_build_us,"viewport":[root.size.x,root.size.y],"device":RenderingServer.get_video_adapter_name() if render else "headless","mobile_policy":t.buildings.stats().mobile_policy}));f.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 15:OS.delay_msec(8);await process_frame
	print("STREAM DONE failures=",failures);quit(failures)
