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
	menu._profile(4 if menu.forward else 1)
	menu.state.weather=3
	menu._apply()
	var cam = w.player.camera
	print("RESET ",w.player.reset_to(Vector3(4,0.12,-21)))
	w.player.set_camera_angles(0.0,-0.16)
	await frames(24)
	w.player.set_physics_process(false)
	w.player.set_process(false)
	var rain=w.get_node("Rain")
	print("RAIN_FAR ",rain._fall.global_position," cam=",cam.global_position," current=",cam.current)
	rain.set_process(false)
	await capture("far_orig")
	rain._fall.global_position=cam.global_position
	await capture("far_moved")
	w.queue_free()
	await process_frame
	quit()
