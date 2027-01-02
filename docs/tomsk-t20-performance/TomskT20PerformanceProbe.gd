extends SceneTree
# Deterministic camera + stream focus on actual OSM road polyline. Not a player/vehicle controller benchmark.
var rows:Array=[]
var out_path:=""
var world:Node
var t:Node
var camera:Camera3D
var coords:Array[Vector3]=[]
var arc:PackedFloat32Array
var mode:=""
var headless:=false
var stride:=2.5
var verify_points:Array[Vector3]=[]
var verify:=false
var validation:Array=[]
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func frame()->void:
	if headless:await process_frame
	else:await RenderingServer.frame_post_draw
func xy(d:float)->Vector3:
	d=clampf(d,0.,arc[arc.size()-1])
	var idx:=clampi(arc.bsearch(d)-1,0,arc.size()-2)
	return coords[idx].lerp(coords[idx+1],(d-arc[idx])/maxf(.001,arc[idx+1]-arc[idx]))
func counters()->Dictionary:
	var r:Dictionary=t.roads.stats();var b:Dictionary=t.buildings.stats()
	var u:Dictionary=t.urban_fill.stats() if t.urban_fill!=null and t.urban_fill.has_method("stats") else {}
	var l:Dictionary=t.late_layers.stats() if t.late_layers!=null else {}
	return {"roads":r,"buildings":b,"urban":u,"late":l}
func ask_route()->void:
	var q:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT20Route.json"))
	arc.resize(q.points.size())
	for i:int in q.points.size():
		var p:Array=q.points[i]
		var v:=Vector3(float(p[0]),0.,float(p[1]));coords.append(v)
		if i>0:arc[i]=arc[i-1]+coords[i-1].distance_to(v)
func focus(p:Vector3,dir:Vector3)->float:
	var f:=Time.get_ticks_usec()
	t.prepare_focus(p,p)
	var elapsed:=float(Time.get_ticks_usec()-f)/1000.
	camera.position=p+Vector3.UP*2.6
	camera.look_at(camera.position+dir+Vector3(0,-.045,0),Vector3.UP)
	return elapsed
func run()->void:
	headless=DisplayServer.get_name()=="headless"
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--t20-output="):out_path=a.trim_prefix("--t20-output=")
		if a.begins_with("--t20-step="):stride=float(a.trim_prefix("--t20-step="))
		if a.begins_with("--t20-case="):mode=a.trim_prefix("--t20-case=")
		if a=="--t20-verify-slots":verify=true
	if out_path.is_empty():quit(2);return
	var menu:Node=load("res://game/ui/shell/MainMenu.tscn").instantiate();root.add_child(menu);current_scene=menu
	await ticks(3);menu.call("_start",false)
	for i in 2000:
		await process_frame
		if is_instance_valid(current_scene) and current_scene.has_method("open_maps"):world=current_scene;break
	if world==null:printerr("T20 menu load failed");quit(2);return
	await ticks(15);world.open_maps();world.radial.choose(world.MAPS.find("Томск"));await ticks(30)
	t=world.tomsk
	if t==null or int(world.map_index)!=3:printerr("T20 map selection failed");quit(2);return
	world.set_process(false);world.set_physics_process(false);world.player.set_process(false);world.player.set_physics_process(false);world.car.freeze=true
	world.hud.hide();world.controls.hide();world.pause_panel.hide()
	world.car.hide();world.player.hide()
	Engine.max_fps=0
	if not headless:DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	camera=Camera3D.new();world.add_child(camera);camera.current=true;camera.far=24000;camera.near=.15;camera.fov=65;camera.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	ask_route()
	var distance:=arc[arc.size()-1];var start:=xy(0.);start.y=t.height_at(start)
	focus(start,(xy(5)-xy(0)).normalized())
	for i in 130:await frame()
	var measured:=not headless and RenderingServer.has_method("viewport_set_measure_render_time")
	if measured:RenderingServer.call("viewport_set_measure_render_time",root.get_viewport_rid(),true)
	var last:=Time.get_ticks_usec();var last_cell:=Vector2i(-200,-200);var cuts:=0;var frame_n:=0
	var n:=ceili(distance/stride);var marks:Dictionary={}
	for leg in 2:
		for i in n+1:
			var d:=minf(float(i)*stride,distance) if leg==0 else maxf(0.,distance-float(i)*stride)
			var p:=xy(d);p.y=t.height_at(p)
			var direction:Vector3=xy(minf(d+4.,distance))-xy(maxf(d-4.,0.))
			direction=direction.normalized()*(1. if leg==0 else -1.)
			var cell:Vector2i=t.tile_at(p);var cross:=cell!=last_cell
			if cross:
				cuts+=1;verify_points.append(p)
			var focus_ms:=focus(p,direction)
			await frame()
			var now:=Time.get_ticks_usec()
			var stamp:Dictionary={"frame":frame_n,"leg":leg,"distance":d,"sector":cell.y*40+cell.x,"boundary":cross,"frame_ms":float(now-last)/1000.,"focus_ms":focus_ms,"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.,"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.,"memory_static":Performance.get_monitor(Performance.MEMORY_STATIC),"object_count":Performance.get_monitor(Performance.OBJECT_COUNT),"node_count":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),"draw":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),"video_mem":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)}
			if measured:
				stamp["viewport_cpu_ms"]=float(RenderingServer.call("viewport_get_measured_render_time_cpu",root.get_viewport_rid()))
				stamp["viewport_gpu_ms"]=float(RenderingServer.call("viewport_get_measured_render_time_gpu",root.get_viewport_rid()))
			if cross or frame_n%30==0:
				stamp["layers"]=counters()
				if t.get("_t20_visual_slots")!=null:stamp["terrain_slots"]=t._t20_visual_slots.stats()
			rows.append(stamp);last=now;last_cell=cell;frame_n+=1
		print("T20 leg=",leg," frames ",frame_n," boundary count ",cuts)
	# Readback only after profiling: no artificial screenshot stall at reversal.
	if not headless:
		for j in 120:await frame()
		root.get_texture().get_image().save_png(out_path.get_basename()+"-end.png")
	if verify:
		for q:Vector3 in verify_points:validation.append(await validate_focus(q,q))
		# Stress a separated two-focus union; exact baseline near/far rule.
		validation.append(await validate_focus(verify_points[0],verify_points[-2]))
		validation.append(await validate_focus(verify_points[-1],verify_points[-1]))
	var f:=FileAccess.open(out_path,FileAccess.WRITE)
	f.store_string(JSON.stringify({"case":mode,"headless":headless,"route_length_m":distance,"stride":stride,"viewport":root.size,"device":RenderingServer.get_video_adapter_name(),"rows":rows,"validation":validation,"boundary_count":cuts,"final":counters(),"engine":Engine.get_version_info()}));f.close()
	world.vehicle_audio.bind_vehicle(null);world.queue_free()
	for i in 20:
		OS.delay_msec(8);await process_frame
	print("T20 DONE ",mode," ",rows.size()," QA ",validation.size());quit(0 if validation.all(func(v):return bool(v.ok)) else 1)


func validate_focus(a:Vector3,b:Vector3)->Dictionary:
	t.prepare_focus(a,b)
	# RenderServer commands and interpolation settle after a focus change.
	for j in 4:await frame()
	var expected:Dictionary={}
	for q:Vector3 in [a,b]:
		var cell:Vector2i=t.tile_at(q)
		for z in range(maxi(0,cell.y-2),mini(43,cell.y+3)):
			for x in range(maxi(0,cell.x-2),mini(40,cell.x+3)):
				if t._kind(z*40+x)!=0:expected[Vector2i(x,z)]=true
	var needed:Array=[{},{}]
	for z in 43:
		for x in 40:
			if t._kind(z*40+x)==1:needed[int(expected.has(Vector2i(x,z)))][Vector2i(x,z)]=true
	var near_count:=0;var far_count:=0;var bad:=0;var issues:Array=[]
	var all_ids:Array=[]
	if not headless:
		for tier in 2:
			var mm:MultiMesh=t._renderers[tier]
			var ids:Dictionary={}
			var instance_n:=mm.visible_instance_count
			if tier==0:far_count=instance_n
			else:near_count=instance_n
			if instance_n!=needed[tier].size():bad+=1
			for i in instance_n:
				var custom:Color=mm.get_instance_custom_data(i)
				var cell:=Vector2i(roundi(custom.r*255.),roundi(custom.g*255.))
				var tr:Transform3D=mm.get_instance_transform(i)
				var pos:Vector2=t.corner(cell)
				if not needed[tier].has(cell) or ids.has(cell) or not tr.basis.is_equal_approx(Basis.IDENTITY) or tr.origin.distance_to(Vector3(pos.x,0.,pos.y))>.001 or absf(custom.r-float(cell.x)/255.)>.00001 or absf(custom.g-float(cell.y)/255.)>.00001 or absf(custom.b)>.00001 or absf(custom.a-1.)>.00001:
					bad+=1
					if issues.size()<8:issues.append({"tier":tier,"cell":[cell.x,cell.y],"expected":needed[tier].has(cell),"previous":ids.has(cell),"transform":[tr.origin.x,tr.origin.y,tr.origin.z],"target":[pos.x,pos.y],"custom":[custom.r,custom.g,custom.b,custom.a]})
				ids[cell]=true
			var encoded:Array=[]
			for q:Vector2i in ids:encoded.append(q.y*40+q.x)
			encoded.sort();all_ids.append(encoded)
			if ids.size()!=needed[tier].size():bad+=1
	var phy_ok:bool=t._support.size()==expected.size() and t._support.keys().all(func(k):return expected.has(k))
	var shape_rows:Array=[]
	for cell:Vector2i in t._support:
		var sh:CollisionShape3D=t._support[cell]
		var faces:PackedVector3Array=sh.shape.get_faces()
		var bytes:=faces.to_byte_array()
		var sha:=HashingContext.new();sha.start(HashingContext.HASH_SHA256);sha.update(bytes)
		shape_rows.append([cell.y*40+cell.x,faces.size(),sha.finish().hex_encode(),[sh.position.x,sh.position.y,sh.position.z]])
	shape_rows.sort_custom(func(x,y):return int(x[0])<int(y[0]))
	var cache:Variant=t.get("_t20_visual_slots")
	return {"ok":phy_ok and bad==0,"a":[a.x,a.y,a.z],"b":[b.x,b.y,b.z],"far":far_count,"near":near_count,"bad":bad,"issues":issues,"slots":all_ids,"physics_shapes":shape_rows,"physics_ok":phy_ok,"incremental":cache.stats() if cache!=null else {}}
