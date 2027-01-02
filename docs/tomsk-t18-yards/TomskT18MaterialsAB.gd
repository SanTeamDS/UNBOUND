extends SceneTree
var layer:Node3D
var cam:Camera3D
var output:=""
func _initialize()->void:run.call_deferred()
func ticks(n:int)->void:
	for i in n:await process_frame
func capture(q:Vector3,label:String)->void:
	cam.position=q+Vector3(0.,25.,18.);cam.look_at(q,Vector3.UP)
	layer.prepare_focus(q,q)
	await ticks(42)
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	if img==null or img.is_empty():push_error("T18 A/B empty image");quit(2);return
	img.save_png(output.path_join(label+".png"))
	print("T18_AB ",label," active=",layer.stats().active," faces=",layer.stats().triangles)
func run()->void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):output=arg.trim_prefix("--output=")
	if output.is_empty():quit(2);return
	var n:=Node3D.new();root.add_child(n)
	var env:=WorldEnvironment.new();env.environment=Environment.new();env.environment.background_mode=Environment.BG_COLOR;env.environment.background_color=Color("#b8c5c6")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR;env.environment.ambient_light_color=Color.WHITE;env.environment.ambient_light_energy=.55;n.add_child(env)
	var sun:=DirectionalLight3D.new();sun.rotation_degrees=Vector3(-50.,-28.,0.);sun.light_energy=1.0;sun.shadow_enabled=false;n.add_child(sun)
	cam=Camera3D.new();cam.fov=52.;cam.current=true;n.add_child(cam)
	for mode in ["Before","After"]:
		layer=load("res://game/world/tomsk/TomskT18Yards"+mode+".gd").new();n.add_child(layer);await ticks(7)
		await capture(Vector3(2478.35,108.71,-3856.15),mode.to_lower()+"_sand")
		await capture(Vector3(3647.59,105.66,459.94),mode.to_lower()+"_paved")
		if layer.stats().errors!=0:quit(3);return
		n.remove_child(layer);layer.free();await ticks(3)
	print("T18_AB_OK")
	quit()
