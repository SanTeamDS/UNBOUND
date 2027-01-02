extends SceneTree
# Boot configured game menu -> World -> Tomsk. Focus representative real junctions,
# compare exact dry ray support for original road arms and for visual sidewalk joins.
var errors:Array=[]
var checks:=0
var report:Dictionary={}
func test(ok:bool,msg:String,detail:Variant=null)->void:
	checks+=1
	if not ok:errors.append({"test":msg,"detail":detail});printerr("FAIL ",msg," ",detail)
func ticks(n:int)->void:
	for i in n:await physics_frame
func _initialize()->void:run.call_deferred()
func done()->void:
	report["checks"]=checks;report["errors"]=errors
	print("T15_GEOMETRY ",JSON.stringify(report));var out:=FileAccess.open("user://t15-geometry.json",FileAccess.WRITE);out.store_string(JSON.stringify(report,"  "));out.close();quit(0 if errors.is_empty() else 1)
func vec(a:Array)->Vector3:return Vector3(float(a[0]),float(a[1]),float(a[2]))
func ray(t:Node,p:Vector3,mask:int)->Dictionary:
	return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*1.5,p-Vector3.UP*1.5,mask))
func run()->void:
	var menu:Node=load("res://game/ui/shell/MainMenu.tscn").instantiate();root.add_child(menu);current_scene=menu
	await ticks(3);menu.call("_start",false)
	var world:Node
	for i in 2000:
		await process_frame
		if is_instance_valid(current_scene) and current_scene.has_method("open_maps"):world=current_scene;break
	test(world!=null,"real MainMenu starts World")
	if world==null:done();return
	await ticks(20);world.open_maps();world.radial.choose(world.MAPS.find("Томск"));await ticks(35)
	var t:Node=world.tomsk
	test(t!=null and int(world.map_index)==3,"actual World select Tomsk")
	if t==null:done();return
	var layer:Node=t.get_node_or_null("TomskT10T13Layers/TomskT15Geometry")
	test(layer!=null,"T15 opt-in attached")
	if layer==null:done();return
	world.set_physics_process(false);world.set_process(false);world.player.set_physics_process(false);world.player.set_process(false);world.car.freeze=true
	var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT15GeometryRuntimeFixture.json"))
	var cnt:=0
	for site:Dictionary in data.sites:
		var focus:=vec(site.points[0]);t.prepare_focus(focus,focus);await ticks(4)
		for j in 18:
			if layer.pending.is_empty():break
			await process_frame
		var cell:Vector2i=layer.cell(focus);var sec:=cell.y*40+cell.x
		if layer.source.has(sec):test(layer.active.has(sec),"render sector %s"%site.label)
		for arr:Array in site.points:
			var p:=vec(arr);var a:=ray(t,p,1);var b:=ray(t,p,32)
			test(not a.is_empty() and absf(float(a.get("position",Vector3.INF).y)-p.y)<.07,site.label+" original floor",[arr,a.get("position",Vector3.ZERO)])
			test(not b.is_empty() and absf(float(b.get("position",Vector3.INF).y)-p.y)<.07,site.label+" original wheel layer",[arr,b.get("position",Vector3.ZERO)])
			cnt+=1
		test(layer.find_children("*","CollisionObject3D",true,false).is_empty() and layer.find_children("*","CollisionShape3D",true,false).is_empty(),site.label+" visual-only")
	# Decode every packed sector, even remote ones; keep active streaming bounded.
	layer.prepare_focus(Vector3(100000.,0.,100000.),Vector3(100000.,0.,100000.))
	for s:int in layer.source:
		layer._load_sector(s)
		var v:Node=layer.active.get(s)
		test(v!=null and v is MeshInstance3D and v.mesh.get_surface_count()==layer.source[s].size(),"sector %d all groups"%s)
		if v!=null:layer.remove_child(v);v.queue_free();layer.active.erase(s)
	test(layer.active.is_empty() and layer.pending.is_empty(),"no stale sector after stream exit")
	test(int(layer.stats().errors)==0,"archive/mesh decode clean")
	report={"runtime_sites":data.sites.size(),"physics_points":cnt,"sectors":layer.source.size(),"route":"MainMenu -> World -> map radial -> Tomsk -> actual focus", "no_new_traffic_people_or_physics":true}
	world.vehicle_audio.bind_vehicle(null);world.queue_free()
	for i in 20:
		OS.delay_msec(8);await process_frame
	done()

