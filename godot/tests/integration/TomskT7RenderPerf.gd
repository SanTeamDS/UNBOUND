extends SceneTree
# Forward+ fixed-camera renderer measurement on isolated World.
# User settings untouched; no gameplay controller or simulated FPS claim.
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
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty() or DisplayServer.get_name()=="headless":quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path))
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	if t==null or w.map_index!=3 or not t.roads.stats().ready:quit(1);return
	w.set_process(false);w.set_physics_process(false);w.player.set_process(false);w.player.set_physics_process(false)
	for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
	w.hud.hide();w.controls.hide();w.pause_panel.hide()
	Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var cam:=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.15
	var rows:Array=[];var taken:Dictionary={}
	for run0:Dictionary in fixture.runs:
		var id:=int(run0.sector)
		if taken.has(id):continue
		taken[id]=true
		var start:=pos(run0.start_xz);var goal:=pos(run0.end_xz);var dir:=(goal-start).normalized();var side:=Vector3(-dir.z,0,dir.x)
		start.y=t.height_at(start)+.15;w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,float(run0.yaw_rad)),start));w.car.freeze=true
		t.prepare_focus(start,start);var mid:=start.lerp(goal,.48);mid.y=t.height_at(mid)+1.2
		cam.position=start-dir*9+side*7+Vector3(0,5,0);cam.look_at(mid)
		await frames(120)
		var last:=Time.get_ticks_usec()
		for i in 180:
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			rows.append({"sector":id,"frame":i,"frame_wall_us":now-last,"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0,"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),"draw_calls":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)})
			last=now
		var f:=root.get_texture().get_image();f.save_png(output.get_basename()+"_"+str(id)+".png")
		print("RENDER PERF sector=",id," done")
	var data:=FileAccess.open(output,FileAccess.WRITE);data.store_string(JSON.stringify({"rows":rows,"mode":OS.get_cmdline_user_args(),"viewport":[root.size.x,root.size.y],"device":RenderingServer.get_video_adapter_name(),"visual_sectors":t._t7_patch.visual_faces.size(),"collision_sectors":t._t7_patch.faces.size()}));data.close()
	w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(10);quit(0)
