extends SceneTree
var w:Node3D
var t:Node3D
var fixture:Dictionary
var output:=""
var failures:=0
var green_rows:Array=[]
var shader_rows:Array=[]
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await physics_frame
func check(ok:bool,label:String)->void:
	if not ok:failures+=1;printerr("FAIL ",label)
func ray(a:Vector3,b:Vector3,mask:int)->Dictionary:return t.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,mask))
func pos(q:Array,y:float=0)->Vector3:return Vector3(float(q[0]),y,float(q[1]))
func run()->void:
	var path:=""
	for a:String in OS.get_cmdline_user_args():
		if a.begins_with("--fixture="):path=a.trim_prefix("--fixture=")
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if path.is_empty() or output.is_empty():quit(2);return
	fixture=JSON.parse_string(FileAccess.get_file_as_string(path))
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w;await ticks(55);w.open_maps();w.radial.choose(w.MAPS.find("Томск"));await ticks(110);t=w.tomsk
	if t==null or not t.buildings.stats().ready:quit(1);return
	w.set_physics_process(false);w.set_process(false);w.player.set_physics_process(false);w.player.set_process(false);w.car.freeze=true
	var urban:=OS.get_cmdline_user_args().has("--tomsk-t7-urban-height");var p:=pos(fixture.point);t.prepare_focus(p,p);await ticks(4)
	var roof:=ray(p+Vector3.UP*250,p-Vector3.UP*30,1);var wheel:=ray(p+Vector3.UP*250,p-Vector3.UP*30,32);var low:=ray(pos(fixture.wall_from,float(fixture.wall_low_y)),pos(fixture.wall_to,float(fixture.wall_low_y)),1);var high:=ray(pos(fixture.wall_from,float(fixture.between_y)),pos(fixture.wall_to,float(fixture.between_y)),1)
	check(not roof.is_empty() and not wheel.is_empty(),"roof/ground rays")
	if not roof.is_empty() and not wheel.is_empty():
		check(absf(roof.position.y-(float(fixture.new_top) if urban else float(fixture.old_top)))<.006,"documented roof")
		check(absf(wheel.position.y-t.height_at(p))<.006,"wheel layer remains ground")
	check(not low.is_empty(),"lower wall remains");check((not high.is_empty())==not urban,"overheight wall removed only in fix")
	if DisplayServer.get_name()!="headless":
		for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
		w.hud.hide();w.controls.hide();w.pause_panel.hide();var cam:=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=24000;cam.near=.15;cam.fov=65
		var views:Array=[{"name":"tower","xz":fixture.point,"camera":[105,65,90],"look":33},{"name":"apartment","xz":[-2700.8253,1753.732],"camera":[46,24,46],"look":11},{"name":"lowrise","xz":[-3120.0,1100.0],"camera":[55,38,35],"look":5},{"name":"wood","xz":[-2821,2290],"camera":[100,70,-70],"look":7},{"name":"park","xz":[-1646,2247],"camera":[65,40,-65],"look":5},{"name":"park974","xz":[-2800,1458],"camera":[70,35,-55],"look":5}]
		for v:Dictionary in views:
			var q:=pos(v.xz);q.y=t.height_at(q);t.prepare_focus(q,q);cam.position=q+Vector3(float(v.camera[0]),float(v.camera[1]),float(v.camera[2]));cam.look_at(q+Vector3.UP*float(v.look))
			for i in 100:await RenderingServer.frame_post_draw
			var im:=root.get_texture().get_image();im.save_png(output.get_basename()+"_"+str(v.name)+".png");print("URBAN RENDER ",v.name)
			var g:Node=t.find_child("TomskT7ProceduralGreenery",true,false)
			if g!=null:
				var stats:Dictionary=g.call("stats");check(int(stats.physics_nodes)==0,"greenery physics-free");green_rows.append({"view":v.name,"stats":stats})
				if str(v.name)=="wood":check(int(stats.active_procedural_plants)>0,"wood active")
			var road_count:=0;var facade_count:=0
			for n:Node in t.roads.get_children():
				if n is MeshInstance3D and n.mesh!=null:
					for i in n.mesh.get_surface_count():
						var mat:Material=n.mesh.surface_get_material(i)
						if mat is ShaderMaterial and mat.shader.resource_path.ends_with("TomskT7UrbanRoadSurface.gdshader"):road_count+=1
			for n:Node in t.buildings.get_children():
				if n is MeshInstance3D and n.mesh!=null:
					var mat:Material=n.mesh.surface_get_material(0)
					if mat is ShaderMaterial and mat.shader.resource_path.ends_with("TomskT7UrbanFacadeNext.gdshader"):facade_count+=1
			if OS.get_cmdline_user_args().has("--tomsk-t7-urban-road-materials"):check(road_count>0,"road next shader active")
			if OS.get_cmdline_user_args().has("--tomsk-t7-urban-facade-next"):check(facade_count>0,"facade next shader active")
			shader_rows.append({"view":v.name,"road_surfaces":road_count,"facade_meshes":facade_count})
		if urban and OS.get_cmdline_user_args().has("--tomsk-t7-urban-facades"):
			var n:MeshInstance3D=t.buildings.get_node_or_null("BuildingMesh_0975")
			if n!=null:check(n.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]!=null,"facade UV native ArrayMesh")
	var f:=FileAccess.open(output,FileAccess.WRITE);f.store_string(JSON.stringify({"failures":failures,"greenery":green_rows,"shaders":shader_rows,"urban":urban,"actual_roof":roof.position.y if not roof.is_empty() else 0,"wheel":wheel.position.y if not wheel.is_empty() else 0,"low_wall":not low.is_empty(),"upper_wall":not high.is_empty()}));f.close();w.vehicle_audio.bind_vehicle(null);w.queue_free()
	for i in 15:OS.delay_msec(8);await process_frame
	print("URBAN QA ",failures);quit(failures)
