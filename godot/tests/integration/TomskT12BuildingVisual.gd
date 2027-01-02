extends SceneTree
# Diagnostic isolated views of the selected real triangles from production city meshes.
# No map scene, car, physical body, scenery filler or generated model is instantiated.
func _init()->void:
	call_deferred("_go")
func _go()->void:
	var path:=""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):path=arg.trim_prefix("--output=")
	var items:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/visual-fixture.json"))
	var b=load("res://game/world/tomsk/TomskBuildings.gd").new();root.add_child(b)
	var env:=Environment.new();env.background_mode=Environment.BG_COLOR;env.background_color=Color("#b2bcc0")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;env.ambient_light_color=Color("#dce4ef");env.ambient_light_energy=0.56
	var we:=WorldEnvironment.new();we.environment=env;root.add_child(we)
	var light:=DirectionalLight3D.new();root.add_child(light);light.light_energy=1.02;light.shadow_enabled=true
	var camera:=Camera3D.new();camera.fov=39;root.add_child(camera);camera.current=true
	for row:Dictionary in items:
		var id:int=row.owner
		var loaded:Dictionary=b._resource(id,true,false)
		var m:ArrayMesh=loaded.mesh
		var arr:Array=m.surface_get_arrays(0);var idx:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
		var subset:=PackedInt32Array()
		for q:int in row.faces:subset.append(idx[q*3]);subset.append(idx[q*3+1]);subset.append(idx[q*3+2])
		arr[Mesh.ARRAY_INDEX]=subset
		var model:=ArrayMesh.new();model.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr);model.surface_set_material(0,m.surface_get_material(0))
		var building:=MeshInstance3D.new();building.mesh=model;root.add_child(building)
		var center:=Vector3(float(row.center[0]),float(row.center[1]),float(row.center[2]))
		var extent:=Vector3(float(row.extent[0]),float(row.extent[1]),float(row.extent[2]))
		building.position=-center
		var d:=Vector3(float(row.direction[0]),.41,float(row.direction[1])).normalized()
		var arm:=maxf(maxf(extent.x,extent.z)*1.48,extent.y*2.35)
		camera.position=d*arm;camera.look_at(Vector3.ZERO,Vector3.UP)
		light.position=d*42.0+Vector3(-8,24,7);light.look_at(Vector3.ZERO)
		var ground:=MeshInstance3D.new();var pm:=PlaneMesh.new();pm.size=Vector2(1400,1400);ground.mesh=pm
		var gm:=StandardMaterial3D.new();gm.albedo_color=Color("#b8b2a1");ground.material_override=gm;ground.position.y=-extent.y*.5+.07;root.add_child(ground)
		for frame in 7:await RenderingServer.frame_post_draw
		var file:=path+"/qa-building-"+str(row.source)+".png"
		var img:=root.get_texture().get_image()
		if img==null or img.save_png(file)!=OK:quit(3);return
		print("T12 rendered ",row.source," actual source triangles=",subset.size()/3," in ",file)
		ground.free();building.free()
	print("T12 GPU PASS ",RenderingServer.get_video_adapter_name());b.free();quit()
