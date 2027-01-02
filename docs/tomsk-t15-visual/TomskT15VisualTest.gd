extends SceneTree
const SCRIPT=preload("res://game/world/tomsk/t15/TomskT15LaneVisual.gd")
const NEW=preload("res://game/world/tomsk/t15/TomskT15CityRoad.gdshader")
const OLD=preload("res://game/world/tomsk/TomskT8CityRoad.gdshader")
const PATH:="res://game/world/tomsk/"
var layer: Node3D
var err:=0
func _initialize()->void:
	call_deferred("go")
func check(v:bool,msg:String)->void:
	if not v:err+=1;printerr("FAIL: "+msg)
func go()->void:
	layer=SCRIPT.new();root.add_child(layer);layer.set_process(false)
	var flags:=OS.get_cmdline_user_args()
	if not flags.has("--tomsk-t15-visual"):
		check(not layer.enabled and layer.get_child_count()==0,"default off")
		print("T15 default off: ",err);quit(1 if err else 0);return
	check(layer.enabled and layer.errors==0 and layer.data.size()>0,"data available")
	if layer.data.is_empty():quit(1);return
	var confirmed:=0;var proposal:=0;var sector0:=-1;var sector1:=-1
	var total:=0
	for k:int in layer.data:
		var r:Array=layer.data[k];confirmed+=int(r[2])/3;proposal+=int(r[3])/3
		if int(r[2])>0:sector0=k
		if int(r[2])==0 and int(r[3])>0:sector1=k
	check(confirmed>0 and proposal>confirmed and sector0>=0 and sector1>=0,"both tiers")
	for k in [sector0,sector1,542,698]:
		var o:Vector2=layer.origin(k)+Vector2(250.,250.)
		var p:=Vector3(o.x,90.,o.y);layer.prepare_focus(p,p)
		while not layer.queue.is_empty():layer._process(.016)
		for n in layer.get_children():
			check(n is MeshInstance3D and not n is CollisionObject3D and n.mesh.get_surface_count()==1,"paint-only render node")
		check(layer.active.size()<=16 and layer.errors==0,"limited packed cells")
		if not layer.proposals:
			for kk in layer.active:check(int(layer.data[kk][2])>0,"tier0 only")
		total+=int(layer.stats().paint_triangles)
	layer.prepare_focus(Vector3(99999.,0.,99999.),Vector3(99999.,0.,99999.));layer._process(.016)
	check(layer.active.is_empty() and total>0,"unload")
	print("T15 runtime geometry off/confirmed/proposal: confirmed=",confirmed," proposal=",proposal," sampled_tris=",total," errors=",err," peak_us=",layer.peak_us)
	if DisplayServer.get_name()=="headless":quit(1 if err else 0);return
	# Optional brief GPU shader compile + A/B capture with identical source textures, camera and lighting.
	var flags_draw:=OS.get_cmdline_user_args()
	if not flags_draw.has("--t15-gpu"):quit(1 if err else 0);return
	# Flat near-camera synthetic patch and adjacent asphalt/gravel/earth for isolating the material change.
	root.size=Vector2i(1280,720)
	var camera:=Camera3D.new();root.add_child(camera);camera.position=Vector3(9.,6.1,13.);camera.look_at(Vector3(6.,0.,1.4));camera.current=true
	var light:=DirectionalLight3D.new();root.add_child(light);light.rotation_degrees=Vector3(-52.,-31.,0.);light.light_energy=1.6
	var env:=WorldEnvironment.new();env.environment=Environment.new();env.environment.background_mode=Environment.BG_COLOR;env.environment.background_color=Color("#b0c5d5");env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;env.environment.ambient_light_color=Color("#b8c2ca");env.environment.ambient_light_energy=.65;root.add_child(env)
	var shader_mat:=ShaderMaterial.new();shader_mat.shader=NEW
	var pairs:=[["asphalt_tex","AsphaltDiffuse"],["asphalt_normal","AsphaltNormal"],["asphalt_arm","AsphaltARM"],["paving_tex","Paving"],["gravel_tex","Gravel"],["earth_tex","Earth"],["concrete_tex","Concrete"],["grass_tex","GrassDiffuse"],["macro_noise","Macro"]]
	for pair in pairs:
		var image:=Image.load_from_file(PATH+"TomskT7City"+pair[1]+".png");image.generate_mipmaps();shader_mat.set_shader_parameter(pair[0],ImageTexture.create_from_image(image))
	var cols:=[Color(1.,0.,0.,0.),Color(0.,0.,1.,0.),Color(0.,0.,0.,1.)]
	for i in 3:
		var st:=SurfaceTool.new();st.begin(Mesh.PRIMITIVE_TRIANGLES);st.set_material(shader_mat)
		for q in [Vector3(i*5,0,-13),Vector3(i*5+5,0,-13),Vector3(i*5+5,0,9),Vector3(i*5,0,-13),Vector3(i*5+5,0,9),Vector3(i*5,0,9)]:
			st.set_normal(Vector3.UP);st.set_color(cols[i]);st.set_uv2(Vector2.ZERO);st.add_vertex(q)
		var mn:=MeshInstance3D.new();mn.mesh=st.commit();root.add_child(mn)
	for i in 4:await process_frame
	root.get_texture().get_image().save_png("res://T15-after.png")
	shader_mat.shader=OLD
	for pair in pairs:
		var image:=Image.load_from_file(PATH+"TomskT7City"+pair[1]+".png");image.generate_mipmaps();shader_mat.set_shader_parameter(pair[0],ImageTexture.create_from_image(image))
	for i in 4:await process_frame
	root.get_texture().get_image().save_png("res://T15-before.png")
	print("T15 GPU A/B captured")
	quit(1 if err else 0)
