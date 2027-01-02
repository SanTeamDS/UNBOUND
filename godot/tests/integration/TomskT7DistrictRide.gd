extends SceneTree
# T7/T6 rolling-start A/B measurement in isolated World, not a gameplay controller.
# Set a common physical initial linear/wheel velocity once after stationary
# settle, then only submit ordinary driver commands; never force pose/speed in-run.
const DT:float=1.0/60.0
var targets:Array[float]=[30.0,40.0,50.0]
var routes:Array[int]=[]
const COLUMNS:Array[String]=["tick","distance_m","speed_kmh","lateral_m","accel_x_mps2","accel_y_mps2","accel_z_mps2","pitch_rate_deg_s","roll_rate_deg_s","yaw_rate_deg_s","compression_fl_m","compression_fr_m","compression_rl_m","compression_rr_m","load_fl_n","load_fr_n","load_rl_n","load_rr_n","grounded_count","throttle","brake","gear","world_y","x","z"]
var w:Node3D
var t:Node3D
var repeats:=3
var output:=""
var fixture:Dictionary
var is_patch:=false
var fails:=0
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:fails+=1
func pos(a:Array)->Vector3:return Vector3(float(a[0]),0,float(a[1]))
func sample_row(car:RigidBody3D,tick:int,distance:float,lateral:float,gas:float,brake:float)->Array:
	var a:Vector3=car.acceleration
	var omega:Vector3=car.global_basis.inverse()*car.angular_velocity*180.0/PI
	var wheels:Array=car.wheels
	var grounded:=0
	var row:Array=[tick,distance,car.linear_velocity.length()*3.6,lateral,a.x,a.y,a.z,omega.x,omega.z,omega.y]
	for q in wheels:row.append(float(q.compression))
	for q in wheels:
		row.append(float(q.load_n))
		if q.grounded:grounded+=1
	row.append_array([grounded,gas,brake,int(car.gear),car.position.y,car.position.x,car.position.z])
	return row
func roll_case(run0:Dictionary,route:int,target:float,repeat:int,foot:Vector3)->Dictionary:
	var start:=pos(run0.start_xz);var goal:=pos(run0.end_xz);var dir:=(goal-start).normalized()
	var lateral:=Vector3(-dir.z,0,dir.x);var L:float=float(run0.distance_m)
	start.y=t.height_at(start)+.15
	var car:RigidBody3D=w.car
	var adapter=w.session.car
	t.prepare_focus(foot,start);w.player.reset_to(foot);car.reset_vehicle(Transform3D(Basis(Vector3.UP,float(run0.yaw_rad)),start))
	w.set_physics_process(true);await ticks(2)
	var authority:bool=adapter.claim_driver(w)
	var neutral:bool=adapter.submit_drive_command(w,0.0,0.0,0.0,0.0,false)
	for i in 45:
		adapter.submit_drive_command(w,0.0,0.0,1.0,0.0,false);await physics_frame
	var settled:bool=car.wheels.all(func(q):return q.grounded)
	if not authority or not neutral or not settled:
		adapter.release_driver(w);w.set_physics_process(false)
		return {"route":route,"sector":run0.sector,"target_kmh":target,"repeat":repeat,"passed":false,"reason":"initial contact or owner failed","samples":[]}
	# Initial rolling condition only. World physics handles all subsequent
	# movement and suspension. Ground tangent estimated over 2 m.
	var tangent:Vector3=dir
	var p0:=start-dir;var p1:=start+dir
	var a:float=t.height_at(p0);var b:float=t.height_at(p1)
	if is_finite(a) and is_finite(b):tangent.y=(b-a)/2.0
	tangent=tangent.normalized()
	var speed_mps:=target/3.6
	var v:=tangent*speed_mps
	car.linear_velocity=v
	car.previous_velocity=v
	car.angular_velocity=Vector3.ZERO
	for wheel in car.wheels:
		wheel.omega=speed_mps/maxf(float(wheel.rest.y),0.01)
	var integral:=0.0
	var rows:Array=[]
	var visited:Dictionary={}
	var max_support:=0
	var crossed:=false;var loss:=false;var max_lat:=0.0;var commands_ok:=true
	var trip:=0.0
	for tick in 4200:
		var speed:float=car.linear_velocity.length()
		var error:=speed_mps-speed
		integral=clampf(integral+0.12*error*DT,-.55,.65)
		var p:Vector3=car.position
		var h0:float=t.height_at(p-dir);var h1:float=t.height_at(p+dir)
		var grade:float=(h1-h0)/2.0 if is_finite(h0) and is_finite(h1) else 0.0
		# Soft speed governor; slope feed-forward is same formula in A/B.
		var command:=clampf(0.20*error+integral+0.8*grade,-.6,.72)
		var gas:=maxf(command,0.0);var brake:=maxf(-command,0.0)
		var side_now:float=(p-start).dot(lateral)
		var wanted:Vector3=(dir-lateral*side_now/8.0).normalized()
		var forward:Vector3=-car.global_basis.z
		forward.y=0.0
		forward=forward.normalized()
		var steer:float=clampf(-2.2*forward.cross(wanted).y,-.25,.25)
		commands_ok=commands_ok and adapter.submit_drive_command(w,steer,gas,brake,0.0,false)
		await physics_frame
		p=car.position;trip=(p-start).dot(dir)
		var cell:Vector2i=t.tile_at(p)
		visited[cell.y*40+cell.x]=true
		max_support=maxi(max_support,t._support.size())
		var side:float=(p-start).dot(lateral)
		max_lat=maxf(max_lat,absf(side))
		loss=loss or car.wheels.all(func(q):return not q.grounded)
		rows.append(sample_row(car,tick,trip,side,gas,brake))
		if trip>=L-.8:crossed=true;break
		if max_lat>3.0 or trip < -4.0:break
	adapter.release_driver(w);w.set_physics_process(false)
	var ok:bool=authority and neutral and settled and commands_ok and crossed and not loss and max_lat<2.1
	return {"route":route,"sector":run0.sector,"target_kmh":target,"repeat":repeat,"distance_m":L,"passed":ok,"crossed":crossed,"all_wheels_loss":loss,"max_lateral_m":max_lat,"progress_m":trip,"commands_ok":commands_ok,"visited_sectors":visited.keys(),"max_active_support_sectors":max_support,"samples":rows}
func run()->void:
	var fpath:=""
	for a:String in OS.get_cmdline_user_args():
		if a=="--basanda-only":routes=[0,1]
		if a=="--turgenev-only":routes=[2,3]
		if a=="--holdout40":targets=[40.0]
		if a.begins_with("--fixture="):fpath=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
		if a.begins_with("--repeats="):repeats=clampi(int(a.trim_prefix("--repeats=")),1,10)
	is_patch=OS.get_cmdline_user_args().has("--tomsk-t7-patch")
	if fpath.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(fpath))
	routes.clear()
	for j in fixture.runs.size():routes.append(j)
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110)
	t=w.tomsk
	check(t!=null and w.map_index==3 and t.roads.stats().ready and int(w.vehicle_id)==0,"actual World and Sport")
	if t==null:quit(1);return
	check(t._t7_patch.faces.size()==(7 if is_patch else 0),"correct district mode")
	w.set_physics_process(false)
	var foot:Vector3=t.gameplay_spawn().origin+Vector3(-2,0,1);foot.y=t.height_at(foot)+.15
	var runs:Array=[]
	for i in repeats:
		for route in routes:
			for speed:float in targets:
				var r:Dictionary=await roll_case(fixture.runs[route],route,speed,i,foot)
				runs.append(r)
				print("RIDE_CASE patch=",is_patch," route=",route," speed=",speed," repeat=",i," pass=",r.passed," samples=",r.samples.size()," lateral=",r.get("max_lateral_m",NAN))
				if not r.passed:fails+=1
	var f:=FileAccess.open(output,FileAccess.WRITE)
	f.store_string(JSON.stringify({"patch":is_patch,"physics_hz":60,"targets_kmh":targets,"routes":routes,"half":OS.get_cmdline_user_args().has("--tomsk-t7-half"),"repeats":repeats,"columns":COLUMNS,"failures":fails,"runs":runs}))
	f.close()
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 25:OS.delay_msec(8);await process_frame
	print("T7 RIDE complete runs=",runs.size()," failures=",fails)
	quit(fails)

