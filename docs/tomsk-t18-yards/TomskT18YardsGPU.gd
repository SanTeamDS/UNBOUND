extends SceneTree
# Minimal actual GPU shader smoke; source visual layer loaded via public entry point.
var layer:Node3D
var cam:Camera3D
var output:=""
func _initialize()->void: run.call_deferred()
func ticks(n:int)->void:
	for i in n:await process_frame
func capture(q:Vector3,label:String)->void:
	cam.position=q+(Vector3(4.,3.,7.) if label.begins_with("wall") or label=="gatepost" else Vector3(10.,15.,12.));cam.look_at(q,Vector3.UP)
	layer.prepare_focus(q,q)
	await ticks(60)
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img:=get_root().get_texture().get_image()
	if img==null or img.is_empty():push_error("T18 GPU empty image");quit(2);return
	img.save_png(output.path_join(label+".png"))
	print("T18_GPU ",label," active=",layer.stats().active," faces=",layer.stats().triangles)
func run()->void:
	var fixture:=""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fixtures="):fixture=arg.trim_prefix("--fixtures=")
		if arg.begins_with("--output="):output=arg.trim_prefix("--output=")
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(fixture))
	if not data is Dictionary or output.is_empty():quit(2);return
	var n:=Node3D.new();root.add_child(n)
	var env:WorldEnvironment=WorldEnvironment.new();env.environment=Environment.new();env.environment.background_mode=Environment.BG_COLOR;env.environment.background_color=Color("#b8c5c6")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;env.environment.ambient_light_color=Color.WHITE;env.environment.ambient_light_energy=.75;n.add_child(env)
	var sun:=DirectionalLight3D.new();sun.rotation_degrees=Vector3(-50.,-28.,0.);sun.light_energy=1.0;sun.shadow_enabled=false;n.add_child(sun)
	cam=Camera3D.new();cam.fov=52.;cam.current=true;n.add_child(cam)
	layer=load("res://game/world/tomsk/TomskT18Yards.gd").new();n.add_child(layer)
	await ticks(10)
	var rows:Dictionary=data.fixtures_xyz;var ground:=""
	for k in ["asphalt","pavers","rubber","sand","gravel","earth","paved","concrete"]:
		if rows.has(k):ground=k;break
	var wall:=""
	for k in ["wall_brick","wall_neutral","gatepost"]:
		if rows.has(k):wall=k;break
	for k in [ground,wall]:
		if k.is_empty():continue
		var q:Array=rows[k];await capture(Vector3(q[0],q[1],q[2]),k)
	if layer.stats().errors!=0:quit(3);return
	print("T18_GPU_OK")
	quit(0)

