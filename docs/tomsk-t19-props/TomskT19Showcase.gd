extends SceneTree
const LIB=preload("res://game/world/tomsk/t19/TomskT19Props.gd")
var camera:Camera3D
var fixtures:Node3D
var stress:Node3D
func _initialize()->void:call_deferred("go")
func model(k:String,p:Vector3,yaw:float=0.)->void:
	var n:=MeshInstance3D.new();n.mesh=LIB.mesh(k,false);n.position=p;n.rotation.y=yaw;fixtures.add_child(n)
func draw(name:String,at:Vector3,target:Vector3)->void:
	camera.position=at;camera.look_at(target)
	for i in 4:await process_frame
	root.get_texture().get_image().save_png("res://showcase-"+name+".png")
func sample(use_far:bool)->Dictionary:
	# Same placements and camera; different model distance tiers. Render-only microbenchmark, not city FPS.
	for n in stress.get_children():
		var mm:MultiMeshInstance3D=n;mm.multimesh.mesh=LIB.mesh(str(mm.name),use_far)
	for i in 12:await process_frame
	var t:=Time.get_ticks_usec();var last:=t;var times:Array[float]=[]
	for i in 100:
		await process_frame
		var now:=Time.get_ticks_usec();times.append((now-last)/1000.);last=now
	times.sort()
	return {"fps":100.0/((last-t)/1000000.0),"p50_ms":times[50],"p95_ms":times[95],"p99_ms":times[99]}
func go()->void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size=Vector2i(1280,720)
	var env:=WorldEnvironment.new();env.environment=Environment.new();env.environment.background_mode=Environment.BG_COLOR;env.environment.background_color=Color("#b7c8d3")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;env.environment.ambient_light_color=Color("#cfd8da");env.environment.ambient_light_energy=.60;root.add_child(env)
	var sun:=DirectionalLight3D.new();sun.rotation_degrees=Vector3(-49,-39,0);sun.light_energy=1.6;sun.shadow_enabled=true;root.add_child(sun)
	var floor_node:=MeshInstance3D.new();var mesh:=PlaneMesh.new();mesh.size=Vector2(350.,350.);var mat:=StandardMaterial3D.new();mat.albedo_color=Color("#94918b");mat.roughness=1.;mesh.material=mat;floor_node.mesh=mesh;root.add_child(floor_node)
	fixtures=Node3D.new();root.add_child(fixtures);camera=Camera3D.new();root.add_child(camera);camera.current=true;camera.fov=52.
	model("bench",Vector3(0,0,0));model("waste_basket",Vector3(1.33,0,.0));model("bicycle_parking",Vector3(-1.6,0,-.55))
	await draw("bench",Vector3(3.75,2.1,4.55),Vector3(-.25,.48,0.))
	model("bus_shelter",Vector3(18,0,0));model("stop_marker",Vector3(20.20,0,.2))
	await draw("shelter",Vector3(23.,2.8,5.7),Vector3(18.5,1.22,-.7))
	model("street_lamp",Vector3(36,0,0));model("signal",Vector3(39.1,0,0));model("give_way",Vector3(41.2,0,.1));model("stop",Vector3(43.2,0,.1))
	await draw("lamp",Vector3(44,5.5,12.5),Vector3(38.9,4.1,0.))
	model("fence_wood",Vector3(55,0,0));model("fence_iron",Vector3(57.2,0,0));model("fence_mesh",Vector3(59.4,0,0));model("guard_rail",Vector3(61.6,0,0))
	await draw("fences",Vector3(61.8,2.7,6.8),Vector3(58.5,.65,0.))
	fixtures.visible=false
	stress=Node3D.new();root.add_child(stress)
	for k in ["bench","street_lamp","fence_mesh","fence_wood","fence_iron","bus_shelter"]:
		var mn:=MultiMeshInstance3D.new();mn.name=k;var mm:=MultiMesh.new();mm.transform_format=MultiMesh.TRANSFORM_3D;mm.mesh=LIB.mesh(k,false);mm.instance_count=90
		for i in 90:
			var row:float=floori(float(i)/15.0)*5.;var x:float=float(i%15)*5.+LIB.TYPES.find(k)*.47
			mm.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3(x,float(0),row+LIB.TYPES.find(k)*5.)))
		mn.multimesh=mm;stress.add_child(mn)
	camera.position=Vector3(39.,22.,104.);camera.look_at(Vector3(38.,1.,45.));camera.fov=72.
	var near:=await sample(false);var far:=await sample(true);var out:=FileAccess.open("res://showcase-perf.json",FileAccess.WRITE)
	out.store_string(JSON.stringify({"note":"540 props, 100 frames/tier, synthetic model-only GPU microbenchmark; not actual city FPS","near":near,"far":far},"  "))
	print("T19 showcase and model-only microbenchmark: ",near," ",far);quit()
