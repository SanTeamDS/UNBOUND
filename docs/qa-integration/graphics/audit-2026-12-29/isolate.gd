extends SceneTree
var w
var out: String
var method: String
func _initialize():
	run.call_deferred()

func frames(n):
	for i in n:
		await RenderingServer.frame_post_draw

func capture(label):
	await frames(4)
	var path := out.path_join(method + "-" + label + ".png")
	print("PNG ", path, " ",root.get_texture().get_image().save_png(path))

func run():
	method = RenderingServer.get_current_rendering_method()
	out = OS.get_environment("AUDIT_OUT")
	w = load("res://game/World.tscn").instantiate()
	root.add_child(w)
	w.hud.get_parent().hide()
	var vp := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	await frames(30)
	var menu = w.menu
	var d = w.city.district
	var env = w.get_node("World").environment
	print("AUDIT ",method," default=",menu.state.preset," size=",root.size," adaptive=",menu.state.adaptive," camera=",root.get_camera_3d().get_path()," batches=",d.batches)
	var skin = w.player.rig.character_mesh
	for i in skin.mesh.get_surface_count():
		var m = skin.get_active_material(i)
		print("MAT ",m.resource_name," normal=",m.normal_enabled," rough=",m.roughness_texture!=null," scatter=",m.subsurf_scatter_enabled)
	menu._profile(8)
	for effect in ["full","gi","ssil","color_grade","fog","ao","probe","ssr"]:
		menu._profile(8)
		if effect!="full": menu.state[effect]=0
		menu._apply()
		await frames(32)
		await capture("minus_"+effect)
	menu._profile(4)
	menu.state.weather=3
	menu._apply()
	var cam = Camera3D.new()
	w.add_child(cam)
	cam.position=Vector3(32,2.5,12)
	cam.look_at(Vector3(45,5,12))
	cam.make_current()
	await frames(10)
	var rain=w.get_node("Rain")
	print("RAIN_FAR ",rain._fall.global_position," cam=",cam.global_position)
	await capture("rain_orig")
	rain.set_process(false)
	rain._fall.global_position=cam.global_position
	await capture("rain_moved")
	w.queue_free()
	await process_frame
	quit()
