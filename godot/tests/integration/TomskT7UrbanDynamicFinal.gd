extends SceneTree
# Isolated graphical frame-wall benchmark of ordinary road-follow commands; physics 60Hz.
var w:Node3D
var t:Node3D
var fixture:Dictionary
var output:=""
var points:=PackedVector3Array()
var distances:=PackedFloat32Array()
var frames:Array=[]
var changes:Array=[]
var cam:Camera3D
var capture:=false
var last_frame_us:=0
var frame_sector:=-1
var frame_progress:=0.0
var frame_tick:=0
var stream_us:=0
func _render_frame()->void:
	if not capture:return
	var now:=Time.get_ticks_usec()
	if last_frame_us>0:
		frames.append([now-last_frame_us,frame_tick,frame_sector,frame_progress,stream_us,RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	last_frame_us=now
func _move_cam()->void:
	if not is_instance_valid(cam):return
	var car:Node3D=w.car
	var v:Vector3=-car.global_basis.z
	v.y=0
	v=v.normalized()
	cam.global_position=car.global_position-v*8.0+Vector3.UP*4.2
	cam.look_at(car.global_position+v*6.0+Vector3.UP*1.1)
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty() or DisplayServer.get_name()=="headless":quit(2);return
	Engine.physics_ticks_per_second=60
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1280,720))
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path))
	for q:Array in fixture.path_xz:points.append(Vector3(float(q[0]),0,float(q[1])))
	for s:float in fixture.s_m:distances.append(s)
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	if t==null or not t.roads.stats().ready:quit(1);return
	var start:=points[0];start.y=t.height_at(start)+.15;var foot:Vector3=t.gameplay_spawn().origin+Vector3(-2,0,1);foot.y=t.height_at(foot)+.15
	var car:RigidBody3D=w.car;var adapter=w.session.car;t.prepare_focus(foot,start);w.player.reset_to(foot);car.reset_vehicle(Transform3D(Basis(Vector3.UP,float(fixture.yaw_rad)),start));await ticks(2)
	var owner:bool=adapter.claim_driver(w);var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0,false)
	# Custom camera and synthetic driver input, not a seat-animation test.
	# Streaming is exactly shared runtime prepare_focus each physical tick with seated focus.
	w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false)
	for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
	w.hud.hide();w.controls.hide();w.pause_panel.hide()
	cam=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.15
	process_frame.connect(_move_cam)
	RenderingServer.frame_post_draw.connect(_render_frame)
	t.prepare_focus(start,start)
	_move_cam()
	for i in 120:await RenderingServer.frame_post_draw
	for i in 45:adapter.submit_drive_command(w,0.0,0.0,1.0,0.0,false);await physics_frame
	var settled:bool=car.wheels.all(func(q):return q.grounded)
	var cursor:=0;var max_lat:=0.0;var all_lost:=false;var cmds_ok:=true;var visited:Dictionary={};var samples:Array=[];var crossed:=false;var contact_frames:=0;var all_contact_frames:=0;var integral:=0.0;var last_checkpoint:=0
	capture=true
	var last_sector:=-1
	for tick in 7200:
		var p:Vector3=car.position;p.y=0
		# Search local path segments (not nearest global point on parallel roads).
		var best:=INF;var best_i:=cursor;var best_u:=0.0
		for k in range(maxi(0,cursor-5),mini(points.size()-1,cursor+50)):
			var v:=points[k+1]-points[k];var fraction:=clampf((p-points[k]).dot(v)/v.length_squared(),0.0,1.0);var q:=points[k]+fraction*v;var err:=p.distance_squared_to(q)
			if err<best:best=err;best_i=k;best_u=fraction
		cursor=maxi(cursor,best_i);var progress:=lerpf(distances[best_i],distances[best_i+1],best_u);var lateral:=sqrt(best);max_lat=maxf(max_lat,lateral)
		var speed:float=car.linear_velocity.length();var lookahead:=3.6+speed*.28;var target_idx:=cursor
		while target_idx<points.size()-1 and distances[target_idx]<progress+lookahead:target_idx+=1
		var want:Vector3=(points[target_idx]-p).normalized();var forward:Vector3=-car.global_basis.z;forward.y=0;forward=forward.normalized()
		var steer:=clampf(-2.8*forward.cross(want).y,-.85,.85)
		# Slow before actual bends, based on the change of upcoming path tangent.
		var base_dir:Vector3=(points[mini(cursor+3,points.size()-1)]-points[cursor]).normalized();var curve:=0.0
		for k in range(cursor,mini(points.size()-2,cursor+28),3):
			var n:Vector3=(points[k+1]-points[k]).normalized();curve=maxf(curve,acos(clampf(base_dir.dot(n),-1.0,1.0)))
		var target_kmh:=lerpf(24.0,9.0,clampf(curve/.85,0.0,1.0));target_kmh=lerpf(target_kmh,8.0,clampf(lateral/3.0,0.0,1.0));var remaining:=float(fixture.distance_m)-progress
		if remaining<8.0:target_kmh=minf(target_kmh,clampf(remaining*1.6,4.0,12.0))
		var desired:=target_kmh/3.6;var error:=desired-speed;integral=clampf(integral+.14*error/60.0,-.55,.65)
		var h0:float=t.height_at(car.position-base_dir);var h1:float=t.height_at(car.position+base_dir);var grade:float=(h1-h0)/2.0 if is_finite(h0) and is_finite(h1) else 0.0
		var command:=clampf(.23*error+integral+.8*grade,-.7,.76)
		cmds_ok=cmds_ok and adapter.submit_drive_command(w,steer,maxf(command,0),maxf(-command,0),0,false)
		await physics_frame
		var cell:Vector2i=t.tile_at(car.position);visited[cell.y*40+cell.x]=true;var grounded:=0
		frame_tick=tick;frame_sector=cell.y*40+cell.x;frame_progress=progress
		var b:=Time.get_ticks_usec()
		t.prepare_focus(car.position,car.position)
		stream_us=Time.get_ticks_usec()-b
		if frame_sector!=last_sector:
			var green:Node=t.urban_details.get_node_or_null("TomskT7ProceduralGreenery")
			var green_stats:Dictionary=green.call("stats") if green!=null else {}
			var green_ids:Array=green.get("active").keys() if green!=null else []
			var floor_ids:Array=[]
			for owner_id:int in t.urban_details.active:
				if t.urban_details.surfaces.get(owner_id,{}).has("forest_floor"):floor_ids.append(owner_id)
			changes.append({"tick":tick,"sector":frame_sector,"progress_m":progress,"stream_us":stream_us,"buildings":t.buildings.stats(),"urban":t.urban_details.stats(),"greenery":green_stats,"greenery_sectors":green_ids,"forest_floor_sectors":floor_ids})
			last_sector=frame_sector
			print("DYNAMIC sector=",frame_sector," progress=",progress," stream_us=",stream_us)
		for wh in car.wheels:
			if wh.grounded:grounded+=1
		contact_frames+=1;if grounded==4:all_contact_frames+=1
		all_lost=all_lost or grounded==0
		if tick%12==0:samples.append([tick,progress,lateral,speed*3.6,car.position.x,car.position.z,grounded,steer,target_kmh])
		if int(progress/100)>last_checkpoint:last_checkpoint=int(progress/100);print("NETWORK progress=",progress," lateral=",lateral," kmh=",speed*3.6," sector=",cell.y*40+cell.x)
		if remaining<1.6 and p.distance_to(points[-1])<2.1:crossed=true;break
		if lateral>3.5 or all_lost or (tick>600 and progress<1.0):break
	capture=false
	adapter.release_driver(w);var ok:bool=owner and neutral and settled and cmds_ok and crossed and not all_lost and max_lat<3.5
	var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"passed":ok,"crossed":crossed,"all_wheels_loss":all_lost,"max_lateral_m":max_lat,"all_four_contact_pct":float(all_contact_frames)/maxi(1,contact_frames)*100.0,"visited_sectors":visited.keys(),"target_m":fixture.distance_m,"last_progress_m":samples[-1][1] if not samples.is_empty() else 0,"columns":["tick","progress_m","lateral_m","speed_kmh","x","z","grounded_count","steer","target_kmh"],"samples":samples,"device":RenderingServer.get_video_adapter_name(),"viewport":[root.size.x,root.size.y],"physics_hz":Engine.physics_ticks_per_second,"mode":OS.get_cmdline_user_args(),"frame_columns":["wall_us","physics_tick","sector","progress_m","focus_us_latest_tick","draw_calls","primitives"],"frames":frames,"sector_changes":changes}));f.close();RenderingServer.frame_post_draw.disconnect(_render_frame);process_frame.disconnect(_move_cam);w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 25:OS.delay_msec(8);await process_frame
	print("NETWORK DONE passed=",ok," max_lateral_m=",max_lat," sectors=",visited.keys());quit(0 if ok else 1)
