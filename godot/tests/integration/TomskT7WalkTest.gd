extends SceneTree
## Actual R4 player, World, and Jolt. Standard set_controls, no forced movement.
var w:Node3D
var t:Node3D
var fixture:Dictionary
var output:=""
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func walk_route(r:Dictionary,reverse:bool)->Dictionary:
	var points:=PackedVector3Array();var ss:=PackedFloat32Array();var L:float=float(r.distance_m)
	for q:Array in r.path_xz:points.append(Vector3(float(q[0]),0,float(q[1])))
	for s in r.s_m:ss.append(float(s))
	if reverse:
		points.reverse();ss.reverse()
		for i in ss.size():ss[i]=L-ss[i]
	var player:CharacterBody3D=w.player;var start:=points[0];start.y=t.height_at(start);var car_pos:Vector3=w.car.position;t.prepare_focus(start,car_pos)
	var reset_ok:bool=player.reset_to(start);player.set_controls(Vector2.ZERO,Vector2.ZERO,false,false,false,false,false,0);await ticks(45)
	var settled:bool=player.is_on_floor() and player.grounded;var cursor:=0;var max_lat:=0.0;var floor_ticks:=0;var count:=0;var visited:Dictionary={};var samples:Array=[];var crossed:=false;var farthest:=0.0;var stalled:=0;var last_cp:=0;var last_prog:=0.0
	for tick in mini(45000,int(80+L/1.1*60.0)):
		var p:Vector3=player.position;p.y=0;var best:=INF;var best_i:=cursor;var best_u:=0.0
		for k in range(maxi(0,cursor-5),mini(points.size()-1,cursor+18)):
			var v:=points[k+1]-points[k];var fraction:=clampf((p-points[k]).dot(v)/v.length_squared(),0.0,1.0);var q:=points[k]+fraction*v;var e:=p.distance_squared_to(q)
			if e<best:best=e;best_i=k;best_u=fraction
		cursor=maxi(cursor,best_i);var progress:=lerpf(ss[best_i],ss[best_i+1],best_u);farthest=maxf(farthest,progress);var lateral:=sqrt(best);max_lat=maxf(max_lat,lateral)
		var goal_i:=cursor
		while goal_i<points.size()-1 and ss[goal_i]<progress+.65:goal_i+=1
		var dir:Vector3=(points[goal_i]-p).normalized();var local:Vector3=Basis(Vector3.UP,float(player.yaw)).inverse()*dir;player.set_controls(Vector2(local.x,local.z)*.22,Vector2.ZERO,false,false,false,false,false,0)
		t.prepare_focus(player.position,car_pos);await physics_frame;var cell:Vector2i=t.tile_at(player.position);visited[cell.y*40+cell.x]=true;count+=1
		if player.is_on_floor():floor_ticks+=1
		if tick%12==0:samples.append([tick,progress,lateral,Vector2(player.velocity.x,player.velocity.z).length(),player.position.x,player.position.y,player.position.z,player.is_on_floor()])
		if progress-last_prog>.20:last_prog=progress;stalled=0
		else:stalled+=1
		if int(progress/100)>last_cp:last_cp=int(progress/100);print("WALK progress=",progress," lateral=",lateral," sector=",cell.y*40+cell.x)
		if L-progress<.85 and p.distance_to(points[-1])<1.0:crossed=true;break
		if lateral>1.3 or stalled>360:break
	player.set_controls(Vector2.ZERO,Vector2.ZERO,false,false,false,false,false,0);await ticks(20)
	var contact:=float(floor_ticks)/maxi(1,count)*100.0;var ok:=reset_ok and settled and crossed and max_lat<1.3 and contact>95.0
	return {"label":r.label,"trail_edge":r.trail_edge,"reverse":reverse,"passed":ok,"crossed":crossed,"target_m":L,"progress_m":farthest,"max_lateral_m":max_lat,"floor_contact_pct":contact,"visited_sectors":visited.keys(),"samples":samples}
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path));w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	if t==null or not t.roads.stats().ready:quit(1);return
	w.set_physics_process(false);w.set_process(false);w.car.freeze=true;var results:Array=[];var failed:=0
	for r:Dictionary in fixture.routes:
		for reverse:bool in [false,true] if float(r.distance_m)<300 else [false]:
			var q:Dictionary=await walk_route(r,reverse);results.append(q);print("WALK DONE ",q.label," reverse=",reverse," pass=",q.passed," progress=",q.progress_m," lateral=",q.max_lateral_m," floor=",q.floor_contact_pct)
			if not q.passed:failed+=1
	var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"runs":results,"failures":failed,"columns":["tick","progress_m","lateral_m","speed_mps","x","y","z","on_floor"]}));f.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 20:OS.delay_msec(8);await process_frame
	quit(failed)
